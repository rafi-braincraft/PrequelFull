//
//  TrimPanel.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import AVFoundation
import CraftKit
import SwiftUI

/// Video: play/pause, a filmstrip with trim handles and a playhead, and sound on/off.
struct TrimPanel: View {
    @Bindable var session: EditorSession
    @State private var frames: [CGImage] = []
    @State private var dragStart: TrimRange?

    private var duration: Double { session.playback?.info.duration ?? 1 }
    private var trim: TrimRange { session.doc.trim ?? TrimRange(start: 0, end: duration) }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Button { session.playback?.togglePlay() } label: {
                    Image(systemName: session.playback?.isPlaying == true ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 40, height: 40)
                        .background(Theme.gradient, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(session.playback?.isPlaying == true ? "Pause" : "Play")

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(time(session.playback?.currentTime ?? 0)) / \(time(duration))")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    Text("Clip \(String(format: "%.1f", trim.duration)) s")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Button { session.commit { $0.muted.toggle() } } label: {
                    Image(systemName: session.doc.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(Theme.control, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(session.doc.muted ? "Sound off" : "Sound on")
                .disabled(session.playback?.info.hasAudio == false)
            }
            .padding(.horizontal, 20)

            GeometryReader { geo in
                let w = geo.size.width
                let x0 = CGFloat(trim.start / duration) * w, x1 = CGFloat(trim.end / duration) * w
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(Array(frames.enumerated()), id: \.offset) { _, frame in
                            Image(decorative: frame, scale: 1).resizable().scaledToFill()
                                .frame(width: w / CGFloat(max(frames.count, 1)), height: 52).clipped()
                        }
                    }
                    .frame(width: w, height: 52, alignment: .leading)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                    Rectangle().fill(Color.black.opacity(0.6)).frame(width: max(x0, 0), height: 52)
                    Rectangle().fill(Color.black.opacity(0.6)).frame(width: max(w - x1, 0), height: 52).offset(x: x1)

                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Theme.gradient, lineWidth: 3)
                        .frame(width: max(x1 - x0, 12), height: 52)
                        .offset(x: x0)
                        .allowsHitTesting(false)

                    if let t = session.playback?.currentTime {
                        Capsule().fill(.white).frame(width: 3, height: 62)
                            .offset(x: CGFloat(t / duration) * w - 1.5)
                            .allowsHitTesting(false)
                    }
                    handle(x: x0, isStart: true, width: w)
                    handle(x: x1, isStart: false, width: w)
                }
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { tap in
                    session.playback?.pause()
                    session.playback?.seek(to: Double(tap.location.x / w) * duration)
                })
            }
            .frame(height: 62)
            .padding(.horizontal, 24)
        }
        .task(id: session.asset != nil) { await loadFrames() }
    }

    private func handle(x: CGFloat, isStart: Bool, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(.white)
            .frame(width: 8, height: 34)
            .overlay(Capsule().fill(Color.black.opacity(0.4)).frame(width: 2, height: 14))
            .frame(width: 34, height: 62)
            .contentShape(Rectangle())
            .offset(x: x - 17)
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { g in
                    if dragStart == nil { dragStart = trim; session.setEditing(true); session.playback?.pause() }
                    guard let s = dragStart else { return }
                    let delta = Double(g.translation.width / width) * duration
                    var r = s
                    if isStart { r.start = min(max(0, s.start + delta), s.end - 0.5) }
                    else { r.end = max(min(duration, s.end + delta), s.start + 0.5) }
                    session.live { $0.trim = r }
                    session.playback?.seek(to: isStart ? r.start : r.end)
                }
                .onEnded { _ in
                    dragStart = nil
                    session.setEditing(false)
                })
            .accessibilityLabel(isStart ? "Trim start" : "Trim end")
    }

    private func time(_ s: Double) -> String {
        let total = Int(s.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func loadFrames() async {
        guard frames.isEmpty, let asset = session.asset else { return }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        let count = 10
        var result: [CGImage] = []
        for i in 0..<count {
            let t = CMTime(seconds: duration * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)
            if let image = try? await generator.image(at: t).image { result.append(image) }
        }
        frames = result
    }
}
