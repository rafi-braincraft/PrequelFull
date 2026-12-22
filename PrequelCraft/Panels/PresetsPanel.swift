//
//  PresetsPanel.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import AdjustKit
import CraftKit
import SwiftUI

/// Save the current look + effects + tune + adjust as a preset, and apply saved or starter ones.
struct PresetsPanel: View {
    @Bindable var session: EditorSession
    @Environment(PresetStore.self) private var presets
    @State private var naming = false
    @State private var name = ""
    @State private var thumbs: [UUID: CGImage] = [:]

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Presets").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { name = ""; naming = true } label: {
                    Label("Save current", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(Theme.gradient, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(session.doc.style.isEmpty)
                .opacity(session.doc.style.isEmpty ? 0.4 : 1)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(presets.presets) { preset in
                        Thumb(title: preset.name, image: thumbs[preset.id], isSelected: session.doc.style == preset.style) {
                            session.commit { $0.apply(preset.style) }
                        }
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { presets.delete(preset.id) }
                        }
                    }
                    if !presets.presets.isEmpty {
                        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 50)
                    }
                    ForEach(PresetStore.starters) { preset in
                        Thumb(title: preset.name, image: thumbs[preset.id], isSelected: false, badge: "star.fill") {
                            session.commit { $0.apply(preset.style) }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 96)

            Text("Presets keep the look, effects, tune and adjust — not crop or text.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.tertiaryText)
        }
        .task(id: presets.presets.count) { await renderThumbs() }
        .alert("Save preset", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { presets.add(name: name, style: session.doc.style) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Save this style to use on other photos and videos.")
        }
    }

    private func renderThumbs() async {
        guard let base = session.thumbnailBase else { return }
        let all = presets.presets + PresetStore.starters
        let rendered = await Task.detached(priority: .utility) { () -> [UUID: CGImage] in
            let context = AdjustRenderer.shared.exportContext
            let space = CGColorSpace(name: CGColorSpace.sRGB)
            var out: [UUID: CGImage] = [:]
            for preset in all {
                var doc = EditDocument()
                doc.apply(preset.style)
                let img = CraftPipeline.render(doc, image: base, context: RenderContext(time: 0.8))
                out[preset.id] = context.createCGImage(img, from: img.extent, format: .RGBA8, colorSpace: space)
            }
            return out
        }.value
        thumbs = rendered
    }
}
