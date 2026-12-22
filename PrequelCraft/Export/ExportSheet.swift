//
//  ExportSheet.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import AdjustKit
import CraftKit
import SwiftUI

struct ExportSheet: View {
    @State var model: ExportModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text(model.isVideo ? "Save video" : "Save photo").font(.system(size: 18, weight: .bold))
                Spacer()
                Text(model.sizeDescription)
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }

            if model.isVideo { videoOptions } else { photoOptions }

            status

            HStack(spacing: 12) {
                if let url = model.lastURL, !model.isWorking {
                    ShareLink(item: url) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(Theme.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button { Task { _ = await model.render() } } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(Theme.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isWorking)
                }
                Button { Task { await model.exportAndSave() } } label: {
                    Label("Save to Photos", systemImage: "arrow.down.to.line")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Theme.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(model.isWorking)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .foregroundStyle(.white)
        .background(Theme.panel.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var photoOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("Format") {
                Picker("Format", selection: $model.photoOptions.format) {
                    ForEach(ExportFormat.available) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if model.photoOptions.format.isLossy {
                row("Quality") {
                    Slider(value: $model.photoOptions.quality, in: 0.6...1).tint(Theme.accent)
                    Text("\(Int(model.photoOptions.quality * 100))")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .frame(width: 34, alignment: .trailing)
                }
            }
            row("Size") {
                Picker("Size", selection: $model.photoSize) {
                    ForEach(PhotoSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Toggle("Keep location", isOn: $model.photoOptions.includeLocation)
                .font(.system(size: 14, weight: .medium))
                .tint(Theme.accent)
        }
        .disabled(model.isWorking)
    }

    private var videoOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("Resolution") {
                Picker("Resolution", selection: $model.videoOptions.resolution) {
                    ForEach(VideoResolution.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            row("Codec") {
                Picker("Codec", selection: $model.videoOptions.codec) {
                    ForEach(VideoCodec.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            row("Frame rate") {
                Picker("Frame rate", selection: $model.videoOptions.frameRate) {
                    ForEach([24, 25, 30, 60], id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
        .disabled(model.isWorking)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 82, alignment: .leading)
            content()
        }
    }

    @ViewBuilder
    private var status: some View {
        Group {
            switch model.status {
            case .idle:
                Text(model.isVideo ? "Rendered with every effect, at full quality." : "Rendered from the original at full quality.")
                    .foregroundStyle(Theme.secondaryText)
            case .working(let p):
                HStack(spacing: 10) {
                    if model.isVideo {
                        ProgressView(value: p).tint(Theme.accent)
                        Text("\(Int(p * 100))%").monospacedDigit()
                    } else {
                        ProgressView().tint(.white)
                        Text("Rendering…")
                    }
                }
            case .done(_, let info):
                Label(info, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.secondaryText)
            case .saved:
                Label("Saved to Photos", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accent)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 22)
    }
}
