//
//  BeautyPanel.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import CraftKit
import SwiftUI

/// Skin, teeth, eyes and face shape for detected faces.
struct BeautyPanel: View {
    @Bindable var session: EditorSession

    private var tool: BeautyTool { session.selectedBeauty }
    private var beauty: BeautySettings { session.doc.beauty }

    private static let eyeHues: [(String, Double)] = [
        ("Ocean", 0.58), ("Sky", 0.53), ("Jade", 0.38), ("Hazel", 0.11), ("Amber", 0.08), ("Violet", 0.75), ("Grey", 0.6),
    ]

    var body: some View {
        VStack(spacing: 12) {
            PanelHeader(title: tool.title, note: faceNote,
                        valueText: Theme.valueText(beauty[tool], bipolar: tool.isBipolar),
                        isModified: beauty.isModified(tool), onReset: { session.commit { $0.beauty.reset(tool) } })
            RulerSlider(value: Binding(get: { beauty[tool] }, set: { v in session.live { $0.beauty[tool] = v } }),
                        range: tool.range, defaultValue: 0, onEditingChanged: session.setEditing)
                .id(tool)
                .disabled(session.faces?.isEmpty ?? true)
                .opacity(session.faces?.isEmpty ?? true ? 0.4 : 1)

            if tool == .eyeColor {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Self.eyeHues, id: \.0) { name, hue in
                            Button {
                                session.commit {
                                    $0.beauty.eyeHue = hue
                                    if $0.beauty[.eyeColor] == 0 { $0.beauty[.eyeColor] = 0.7 }
                                }
                            } label: {
                                Circle()
                                    .fill(Color(hue: hue, saturation: name == "Grey" ? 0.1 : 0.65, brightness: 0.8))
                                    .frame(width: 28, height: 28)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: abs(beauty.eyeHue - hue) < 0.001 ? 2.5 : 0).padding(-4))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(name)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
                }
                .frame(height: 38)
            }

            CenteringScroll(selection: tool) {
                ForEach(BeautyTool.allCases) { t in
                    RoundToolButton(title: t.title, symbol: t.symbol, amount: beauty[t],
                                    isModified: beauty.isModified(t), isSelected: t == tool) {
                        session.selectedBeauty = t
                    }
                    .id(t)
                }
            }
        }
    }

    private var faceNote: String? {
        guard let faces = session.faces else { return session.isAnalyzing ? "Finding faces…" : nil }
        if faces.isEmpty { return "No face found" }
        return faces.faces.count == 1 ? "1 face" : "\(faces.faces.count) faces"
    }
}
