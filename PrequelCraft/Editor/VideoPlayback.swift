//
//  VideoPlayback.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Plays a video with sound and hands each frame (upright, preview-sized) to the editor,
//  which runs it through the same Core Image pipeline as photos. Loops inside the trim.
//

import AVFoundation
import CoreImage
import CraftKit
import Observation
import QuartzCore

@Observable
final class VideoPlayback {
    let player: AVPlayer
    let info: VideoInfo
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0

    /// Called on the main thread with each new frame.
    @ObservationIgnored var onFrame: ((CIImage, Double) -> Void)?
    @ObservationIgnored var trim: TrimRange?

    @ObservationIgnored private let output: AVPlayerItemVideoOutput
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var linkTarget: DisplayLinkTarget?
    @ObservationIgnored private let maxSide: CGFloat

    init(url: URL, info: VideoInfo, maxSide: CGFloat = 1280) {
        self.info = info
        self.maxSide = maxSide
        let item = AVPlayerItem(asset: AVURLAsset(url: url))
        output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        item.add(output)
        player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .pause
    }

    func start() {
        let target = DisplayLinkTarget { [weak self] in self?.tick() }
        let link = CADisplayLink(target: target, selector: #selector(DisplayLinkTarget.fire))
        link.add(to: .main, forMode: .common)
        displayLink = link
        linkTarget = target
        seek(to: trim?.start ?? 0)
    }

    func stop() {
        player.pause()
        displayLink?.invalidate()
        displayLink = nil
        isPlaying = false
    }

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        let start = trim?.start ?? 0, end = trim?.end ?? info.duration
        if currentTime >= end - 0.05 || currentTime < start { seek(to: start) }
        player.play()
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func seek(to seconds: Double) {
        let t = CMTime(seconds: max(0, min(seconds, info.duration)), preferredTimescale: 600)
        player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = t.seconds
    }

    private func tick() {
        let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
        if isPlaying {
            let end = trim?.end ?? info.duration
            if itemTime.seconds >= end - 0.02 || player.timeControlStatus == .paused && player.rate == 0 && itemTime.seconds >= info.duration - 0.05 {
                seek(to: trim?.start ?? 0)          // loop
                player.play()
            }
        }
        guard output.hasNewPixelBuffer(forItemTime: itemTime),
              let buffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) else { return }
        var frame = info.upright(CIImage(cvPixelBuffer: buffer))
        let side = max(frame.extent.width, frame.extent.height)
        if side > maxSide {
            let s = maxSide / side
            frame = frame.transformed(by: CGAffineTransform(scaleX: s, y: s))
            frame = frame.cropped(to: CGRect(x: 0, y: 0, width: floor(frame.extent.width), height: floor(frame.extent.height)))
        }
        if isPlaying { currentTime = itemTime.seconds }
        onFrame?(frame, itemTime.seconds)
    }
}

private final class DisplayLinkTarget: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func fire() { action() }
}
