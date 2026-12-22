//
//  TunePanel.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import CraftKit
import SwiftUI

/// Light, colour and detail controls; HSL opens per-colour sliders.
struct TunePanel: View {
    @Bindable var session: EditorSession
    @State private var band: HSLBand = .red

    private var tool: TuneTool { session.selectedTune }
    private var tune: TuneSettings { session.doc.tune }

    var body: some View {
        VStack(spacing: 12) {
            if tool == .hsl {
                hsl
            } else {
                PanelHeader(title: tool.title, valueText: Theme.valueText(tune[tool], bipolar: tool.isBipolar),
                            isModified: tune.isModified(tool), onReset: { session.commit { $0.tune.reset(tool) } })
                RulerSlider(value: Binding(get: { tune[tool] }, set: { v in session.live { $0.tune[tool] = v } }),
                            range: tool.range, defaultValue: 0, onEditingChanged: session.setEditing)
                    .id(tool)
            }

            CenteringScroll(selection: tool) {
                ForEach(TuneTool.Section.allCases) { section in
                    ForEach(section.tools) { t in
                        RoundToolButton(title: t.title, symbol: t.symbol,
                                        amount: t == .hsl ? nil : tune[t],
                                        isModified: tune.isModified(t), isSelected: t == tool) {
                            session.selectedTune = t
                        }
                        .id(t)
                    }
                    if section != TuneTool.Section.allCases.last {
                        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 36)
                    }
                }
            }
        }
    }

    private var hsl: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                ForEach(HSLBand.allCases) { b in
                    let (r, g, bl) = b.rgb
                    Button { band = b } label: {
                        Circle()
                            .fill(Color(red: r, green: g, blue: bl))
                            .frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(.white, lineWidth: band == b ? 2.5 : 0).padding(-4))
                            .overlay(alignment: .bottom) {
                                if tune.hsl.isModified(b) {
                                    Circle().fill(.white).frame(width: 4, height: 4).offset(y: 9)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(b.title)
                }
                Spacer(minLength: 0)
                Button { session.commit { $0.tune.reset(.hsl) } } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(Theme.control, in: Circle())
                }
                .buttonStyle(.plain)
                .opacity(tune.isModified(.hsl) ? 1 : 0.3)
                .accessibilityLabel("Reset HSL")
            }
            .padding(.horizontal, 20)
            .frame(height: 34)
            let i = band.rawValue
            LabeledSlider(title: "Hue", value: Binding(get: { tune.hsl.hue[i] }, set: { v in session.live { $0.tune.hsl.hue[i] = v } }),
                          range: -1...1, onEditingChanged: session.setEditing)
            LabeledSlider(title: "Saturation", value: Binding(get: { tune.hsl.saturation[i] }, set: { v in session.live { $0.tune.hsl.saturation[i] = v } }),
                          range: -1...1, onEditingChanged: session.setEditing)
            LabeledSlider(title: "Luminance", value: Binding(get: { tune.hsl.luminance[i] }, set: { v in session.live { $0.tune.hsl.luminance[i] = v } }),
                          range: -1...1, onEditingChanged: session.setEditing)
        }
    }
}
