//
//  ExportModel.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Runs a full-quality render off the main thread and saves it.
//

import AVFoundation
import AdjustKit
import CoreImage
import CraftKit
import Foundation
import Observation

enum PhotoSize: Int, CaseIterable, Identifiable {
    case original = 0, large = 4096, medium = 2048, small = 1080
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .original: "Original"
        case .large: "4096"
        case .medium: "2048"
        case .small: "1080"
        }
    }
    var maxPixelSize: Int? { self == .original ? nil : rawValue }
}

@Observable
final class ExportModel {
    enum Status: Equatable {
        case idle
        case working(Double)
        case done(URL, String)
        case saved
        case failed(String)
    }

    let session: EditorSession
    var photoOptions = ExportOptions()
    var photoSize: PhotoSize = .original
    var videoOptions = VideoExportOptions()
    private(set) var status: Status = .idle
    private(set) var lastURL: URL?

    init(session: EditorSession) {
        self.session = session
        photoOptions.format = ExportFormat.available.contains(.heic) ? .heic : .jpeg
        if let rate = session.playback?.info.frameRate { videoOptions.frameRate = rate > 45 ? 60 : 30 }
    }

    var isVideo: Bool { session.isVideo }

    /// "3024 × 4032" for the current options.
    var sizeDescription: String {
        if isVideo, let info = session.playback?.info {
            let s = VideoExporter.outputSize(doc: session.doc, info: info, resolution: videoOptions.resolution)
            return "\(Int(s.width)) × \(Int(s.height))"
        }
        guard let source = session.source else { return "" }
        let s = PhotoExporter.outputSize(doc: session.doc, sourceSize: source.pixelSize, maxPixelSize: photoSize.maxPixelSize)
        return "\(Int(s.width)) × \(Int(s.height))"
    }

    var isWorking: Bool { if case .working = status { true } else { false } }

    /// Render, then add to the photo library.
    func exportAndSave() async {
        guard let url = await render() else { return }
        do {
            try await PhotoLibrarySaver.save(fileAt: url, isVideo: isVideo)
            status = .saved
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Render to a file (for sharing). Returns nil on failure.
    func render() async -> URL? {
        status = .working(0)
        let start = Date()
        do {
            let url = isVideo ? try await renderVideo() : try await renderPhoto()
            lastURL = url
            let ms = Date().timeIntervalSince(start)
            let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            let info = "\(sizeDescription) · \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)) · \(String(format: "%.1f", ms)) s"
            status = .done(url, info)
            return url
        } catch {
            status = .failed(error.localizedDescription)
            return nil
        }
    }

    private func renderPhoto() async throws -> URL {
        guard let source = session.source else { throw AdjustError.unreadableImage }
        var options = photoOptions
        options.maxPixelSize = photoSize.maxPixelSize
        let doc = session.doc
        let outSize = PhotoExporter.outputSize(doc: doc, sourceSize: source.pixelSize, maxPixelSize: options.maxPixelSize)
        let overlay = session.overlayImage(size: outSize)
        let analysis = session.adjustAnalysis, faces = session.faces
        let result = try await Task.detached(priority: .userInitiated) {
            try PhotoExporter().export(source: source, doc: doc, adjustAnalysis: analysis, faces: faces,
                                       options: options, overlay: overlay)
        }.value
        return result.url
    }

    private func renderVideo() async throws -> URL {
        guard let asset = session.asset, let info = session.playback?.info else { throw AdjustError.unreadableImage }
        let doc = session.doc
        let size = VideoExporter.outputSize(doc: doc, info: info, resolution: videoOptions.resolution)
        let overlay = session.overlayImage(size: size).map { CIImage(cgImage: $0) }
        let options = videoOptions
        let update: @MainActor (Double) -> Void = { [weak self] p in
            guard let self, case .working = self.status else { return }
            self.status = .working(p)
        }
        return try await VideoExporter.export(asset: asset, info: info, doc: doc, overlay: overlay, options: options) { p in
            Task { @MainActor in update(p) }
        }
    }
}
