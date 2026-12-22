//
//  VideoExporter.swift
//  CraftKit
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Video: frame orientation, a Core Image video composition running the same pipeline as
//  photos, and export with trim, mute, resolution, codec and frame rate.
//

import AVFoundation
import AdjustKit
import CoreImage
import Foundation

public struct VideoInfo: Sendable {
    public let duration: Double
    /// Upright size (preferred transform applied).
    public let size: CGSize
    public let naturalSize: CGSize
    public let transform: CGAffineTransform
    public let frameRate: Float
    public let hasAudio: Bool

    public static func load(_ asset: AVAsset) async throws -> VideoInfo {
        let duration = try await asset.load(.duration).seconds
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw AdjustError.unreadableImage
        }
        let (natural, transform, rate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let rect = CGRect(origin: .zero, size: natural).applying(transform)
        let hasAudio = !(try await asset.loadTracks(withMediaType: .audio)).isEmpty
        return VideoInfo(duration: duration, size: CGSize(width: abs(rect.width).rounded(), height: abs(rect.height).rounded()),
                         naturalSize: natural, transform: transform, frameRate: rate > 0 ? rate : 30, hasAudio: hasAudio)
    }

    /// A frame from AVFoundation (natural orientation) turned upright, origin (0, 0).
    /// Core Image is y-up and the track transform is y-down, so the transform is conjugated.
    public func upright(_ frame: CIImage) -> CIImage {
        guard transform != .identity else { return frame.atOrigin }
        let h = naturalSize.height
        let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
        let outH = size.height
        let flipOut = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: outH)
        let t = flip.concatenating(transform).concatenating(flipOut)
        return frame.atOrigin.transformed(by: t).atOrigin
    }
}

public enum VideoResolution: String, CaseIterable, Codable, Sendable, Identifiable {
    case original, uhd, fullHD, hd
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .original: "Original"
        case .uhd: "4K"
        case .fullHD: "1080p"
        case .hd: "720p"
        }
    }
    /// Short side of the output.
    public var shortSide: CGFloat? {
        switch self {
        case .original: nil
        case .uhd: 2160
        case .fullHD: 1080
        case .hd: 720
        }
    }
}

public enum VideoCodec: String, CaseIterable, Codable, Sendable, Identifiable {
    case hevc, h264
    public var id: String { rawValue }
    public var title: String { self == .hevc ? "HEVC" : "H.264" }
}

public struct VideoExportOptions: Hashable, Codable, Sendable {
    public var resolution: VideoResolution = .fullHD
    public var codec: VideoCodec = .hevc
    public var frameRate: Int = 30
    public init() {}
}

/// Thread-safe holder the composition handler reads from (so playback follows edits live).
public final class VideoRenderState: @unchecked Sendable {
    private let lock = NSLock()
    private var _doc = EditDocument()
    private var _overlay: CIImage?
    public init() {}

    public var doc: EditDocument {
        get { lock.lock(); defer { lock.unlock() }; return _doc }
        set { lock.lock(); _doc = newValue; lock.unlock() }
    }
    public var overlay: CIImage? {
        get { lock.lock(); defer { lock.unlock() }; return _overlay }
        set { lock.lock(); _overlay = newValue; lock.unlock() }
    }
}

public enum VideoExporter {
    /// Output size for a video edit (even numbers, scaled to the chosen resolution).
    public static func outputSize(doc: EditDocument, info: VideoInfo, resolution: VideoResolution) -> CGSize {
        var size = CanvasRenderer.outputSize(doc.canvas, sourceSize: info.size)
        if let short = resolution.shortSide, min(size.width, size.height) > short {
            let s = short / min(size.width, size.height)
            size = CGSize(width: size.width * s, height: size.height * s)
        }
        // Encoders want even dimensions.
        return CGSize(width: max(2, (size.width / 2).rounded() * 2), height: max(2, (size.height / 2).rounded() * 2))
    }

    /// Builds the trimmed (and optionally muted) composition plus a CI video composition.
    public static func makeComposition(asset: AVAsset, info: VideoInfo, doc: EditDocument, state: VideoRenderState,
                                       renderSize: CGSize, frameRate: Int) async throws -> (AVAsset, AVVideoComposition) {
        let composition = AVMutableComposition()
        let range: CMTimeRange = {
            let total = CMTime(seconds: info.duration, preferredTimescale: 600)
            guard let trim = doc.trim, trim.duration > 0.05 else { return CMTimeRange(start: .zero, duration: total) }
            return CMTimeRange(start: CMTime(seconds: trim.start, preferredTimescale: 600),
                               end: CMTime(seconds: trim.end, preferredTimescale: 600))
        }()
        guard let sourceVideo = try await asset.loadTracks(withMediaType: .video).first,
              let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw AdjustError.unreadableImage }
        try video.insertTimeRange(range, of: sourceVideo, at: .zero)
        video.preferredTransform = info.transform
        if !doc.muted, let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first,
           let audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try audio.insertTimeRange(range, of: sourceAudio, at: .zero)
        }

        let start = range.start.seconds
        let videoComposition = AVMutableVideoComposition(asset: composition) { request in
            let source = request.sourceImage
            // Frames may arrive upright already (AVFoundation applies the track transform for
            // CI compositions) or in natural orientation: decide by size.
            let e = source.extent.size
            let upright: CIImage
            if abs(e.width - info.size.width) < 2, abs(e.height - info.size.height) < 2 {
                upright = source.atOrigin
            } else {
                upright = info.upright(source)
            }
            let context = RenderContext(time: request.compositionTime.seconds + start, overlay: state.overlay)
            var out = CraftPipeline.render(state.doc, image: upright, context: context)
            let s = renderSize.width / max(out.extent.width, 1)
            if abs(s - 1) > 0.001 {
                out = out.transformed(by: CGAffineTransform(scaleX: s, y: renderSize.height / max(out.extent.height, 1)))
            }
            let black = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: renderSize))
            request.finish(with: out.composited(over: black).cropped(to: CGRect(origin: .zero, size: renderSize)), context: nil)
        }
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(frameRate, 1)))
        return (composition, videoComposition)
    }

    /// Exports to a temporary .mov / .mp4. `progress` is called on an arbitrary thread.
    public static func export(asset: AVAsset, info: VideoInfo, doc: EditDocument, overlay: CIImage?,
                              options: VideoExportOptions, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let state = VideoRenderState()
        state.doc = doc
        state.overlay = overlay
        let size = outputSize(doc: doc, info: info, resolution: options.resolution)
        let (composition, videoComposition) = try await makeComposition(asset: asset, info: info, doc: doc, state: state,
                                                                        renderSize: size, frameRate: options.frameRate)
        let preset = options.codec == .hevc ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: composition, presetName: preset) else {
            throw AdjustError.encodingFailed("video")
        }
        try FileManager.default.createDirectory(at: PhotoExporter.exportDirectory, withIntermediateDirectories: true)
        let url = PhotoExporter.exportDirectory.appendingPathComponent("Lumicraft_\(PhotoExporter.timestamp()).mov")
        session.videoComposition = videoComposition
        session.shouldOptimizeForNetworkUse = true

        let box = SessionBox(session)
        let poll = Task.detached {
            while !Task.isCancelled {
                progress(Double(box.session.progress))
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        defer { poll.cancel() }
        if #available(iOS 18.0, macOS 15.0, *) {
            try await session.export(to: url, as: .mov)
        } else {
            session.outputURL = url
            session.outputFileType = .mov
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                box.session.exportAsynchronously { done.resume() }
            }
            if let error = box.session.error { throw error }
            guard box.session.status == .completed else { throw AdjustError.encodingFailed("video") }
        }
        progress(1)
        return url
    }

    private final class SessionBox: @unchecked Sendable {
        let session: AVAssetExportSession
        init(_ s: AVAssetExportSession) { session = s }
    }
}
