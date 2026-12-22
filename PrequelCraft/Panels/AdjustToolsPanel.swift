//
//  AdjustToolsPanel.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  AdjustKit's tools (blur, light, colour, details, stylize, depth, refocus, optical) inside
//  the editor.
//

import AdjustKit
import CraftKit
import SwiftUI

struct AdjustToolsPanel: View {
    @Bindable var session: EditorSession

    private var tool: AdjustTool { session.selectedAdjustTool }
    private var settings: AdjustSettings { session.doc.adjust }

    var body: some View {
        VStack(spacing: 12) {
            PanelHeader(title: tool.title, note: note,
                        valueText: tool.kind == .slider ? Theme.valueText(settings[tool], bipolar: tool.isBipolar) : nil,
                        isModified: settings.isModified(tool),
                        onReset: { session.commit { $0.adjust.reset(tool) } })
            if tool.kind == .point {
                Label("Tap the photo to set the focus point", systemImage: "hand.tap")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(height: 46)
            } else {
                RulerSlider(value: Binding(get: { settings[tool] }, set: { v in session.live { $0.adjust[tool] = v } }),
                            range: tool.range, defaultValue: tool.defaultValue, onEditingChanged: session.setEditing)
                    .id(tool)
            }

            CenteringScroll(selection: tool) {
                ForEach(session.selectedAdjustGroup.tools) { t in
                    RoundToolButton(title: t.title, symbol: t.symbol, amount: t.kind == .slider ? magnitude(t) : nil,
                                    isModified: settings.isModified(t), isSelected: t == tool) {
                        session.selectedAdjustTool = t
                    }
                    .id(t)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AdjustGroup.allCases) { group in
                        Chip(title: group.title, isSelected: group == session.selectedAdjustGroup,
                             dot: settings.isModified(group)) {
                            session.selectedAdjustGroup = group
                            session.selectedAdjustTool = group.tools[0]
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func magnitude(_ t: AdjustTool) -> Double {
        let v = settings[t]
        let span = v >= t.defaultValue ? t.range.upperBound - t.defaultValue : t.defaultValue - t.range.lowerBound
        guard span > 0 else { return 0 }
        return (v - t.defaultValue) / span
    }

    /// Where subject/depth comes from (Depth and Refocus need it).
    private var note: String? {
        guard session.selectedAdjustGroup.needsAnalysis else { return nil }
        if session.isVideo { return "Photos only" }
        guard let analysis = session.adjustAnalysis else { return session.isAnalyzing ? "Analyzing…" : nil }
        if tool.needsDepth {
            switch analysis.depthSource {
            case .portrait: return "Portrait depth"
            case .model: return "AI depth"
            case .estimated: return "Estimated depth"
            }
        }
        return analysis.subjectSource == .fallbackEllipse ? "No subject found" : "Subject"
    }
}
