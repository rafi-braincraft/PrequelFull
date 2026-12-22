//
//  LooksPanel.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import CraftKit
import SwiftUI

/// Category chips, a strip of rendered look thumbnails and the intensity ruler.
struct LooksPanel: View {
    @Bindable var session: EditorSession

    private var selection: LookSelection? { session.doc.look }

    var body: some View {
        VStack(spacing: 12) {
            if let selection, let look = LookLibrary.look(id: selection.id) {
                PanelHeader(title: look.name, valueText: "\(Int((selection.amount * 100).rounded()))",
                            isModified: true)
                RulerSlider(value: Binding(get: { selection.amount },
                                           set: { v in session.live { $0.look?.amount = v } }),
                            range: 0...1, defaultValue: 1, onEditingChanged: session.setEditing)
                    .id(look.id)
            } else {
                PanelHeader(title: "Looks", note: "Tap to try")
                Text("Color grades for every mood")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(height: 46)
            }

            CenteringScroll(selection: selection?.id ?? "none", spacing: 10) {
                Thumb(title: "None", image: session.lookThumbnails["none"], isSelected: selection == nil) {
                    session.commit { $0.look = nil }
                }
                .id("none")
                ForEach(LookLibrary.looks(in: session.lookCategory)) { look in
                    Thumb(title: look.name, image: session.lookThumbnails[look.id], isSelected: selection?.id == look.id) {
                        if selection?.id == look.id { return }
                        session.commit { $0.look = LookSelection(id: look.id) }
                    }
                    .id(look.id)
                }
            }
            .frame(height: 96)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LookCategory.allCases) { category in
                        let hasSelection = selection.flatMap { LookLibrary.look(id: $0.id) }?.category == category
                        Chip(title: category.title, isSelected: session.lookCategory == category, dot: hasSelection) {
                            session.lookCategory = category
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

/// A square rendered thumbnail with a caption.
struct Thumb: View {
    let title: String
    let image: CGImage?
    let isSelected: Bool
    var badge: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                    } else {
                        Theme.card
                    }
                }
                .frame(width: 66, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isSelected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.clear), lineWidth: 2.5)
                )
                .overlay(alignment: .topTrailing) {
                    if let badge {
                        Image(systemName: badge)
                            .font(.system(size: 9, weight: .bold))
                            .padding(4)
                            .background(Theme.gradient, in: Circle())
                            .padding(4)
                    }
                }
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.white : Theme.secondaryText)
                    .lineLimit(1)
                    .frame(width: 70)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
