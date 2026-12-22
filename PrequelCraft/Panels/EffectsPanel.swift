//
//  EffectsPanel.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import CraftKit
import SwiftUI

/// Effects stack: tap a thumbnail to add (or select) an effect, tune its amount and variant,
/// remove it with the × on its chip.
struct EffectsPanel: View {
    @Bindable var session: EditorSession

    private var selected: EffectInstance? {
        guard let id = session.selectedEffect else { return session.doc.effects.last }
        return session.doc.effects.first { $0.id == id } ?? session.doc.effects.last
    }

    var body: some View {
        VStack(spacing: 10) {
            if let fx = selected {
                controls(fx)
            } else {
                PanelHeader(title: "Effects", note: "Stack up to 5")
                Text("Light, film, glitch and more — animated in videos")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(height: 46 + 30)
            }

            CenteringScroll(selection: selected?.kind.rawValue, spacing: 10) {
                ForEach(session.effectCategory.kinds) { kind in
                    let active = session.doc.effects.contains { $0.kind == kind }
                    Thumb(title: kind.title, image: session.effectThumbnails[kind.rawValue],
                          isSelected: selected?.kind == kind, badge: active ? "checkmark" : nil) {
                        guard active || session.doc.effects.count < 5 else { return }
                        session.addEffect(kind)
                    }
                    .id(kind.rawValue)
                }
            }
            .frame(height: 96)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(EffectCategory.allCases) { category in
                        let used = session.doc.effects.contains { $0.kind.category == category }
                        Chip(title: category.title, isSelected: session.effectCategory == category, dot: used) {
                            session.effectCategory = category
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private func controls(_ fx: EffectInstance) -> some View {
        // Active stack.
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(session.doc.effects) { item in
                    HStack(spacing: 6) {
                        Text(item.kind.title).font(.system(size: 12, weight: .semibold))
                        Button { session.removeEffect(item.id) } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(item.kind.title)")
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .foregroundStyle(item.id == fx.id ? Color.black : Color.white)
                    .background(item.id == fx.id ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.control), in: Capsule())
                    .onTapGesture { session.selectedEffect = item.id; session.effectCategory = item.kind.category }
                }
                if !fx.kind.variants.isEmpty {
                    Divider().frame(height: 18).overlay(Color.white.opacity(0.2))
                    ForEach(Array(fx.kind.variants.enumerated()), id: \.offset) { index, name in
                        Chip(title: name, isSelected: fx.variant == index) {
                            update(fx.id) { $0.variant = index }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 30)

        if fx.kind.hasAmount(variant: fx.variant) {
            RulerSlider(value: Binding(get: { fx.amount }, set: { v in update(fx.id, live: true) { $0.amount = v } }),
                        range: 0...1, defaultValue: fx.kind.defaultAmount, onEditingChanged: session.setEditing)
                .id(fx.id)
        } else {
            Text("Pick a side to mirror")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
                .frame(height: 46)
        }
    }

    private func update(_ id: UUID, live: Bool = false, _ change: @escaping (inout EffectInstance) -> Void) {
        let body: (inout EditDocument) -> Void = { doc in
            if let i = doc.effects.firstIndex(where: { $0.id == id }) { change(&doc.effects[i]) }
        }
        if live { session.live(body) } else { session.commit(body) }
    }
}
