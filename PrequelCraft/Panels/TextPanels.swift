//
//  TextPanels.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Text: add, edit, font, colour, style, alignment. Stickers: emoji you can place, scale and
//  rotate like text.
//

import CraftKit
import SwiftUI

enum Palette {
    static let colors: [RGBAColor] = [
        .white, .black, RGBAColor(1, 0.36, 0.42), RGBAColor(1, 0.6, 0.22), RGBAColor(1, 0.86, 0.3),
        RGBAColor(0.45, 0.88, 0.55), RGBAColor(0.35, 0.8, 1), RGBAColor(0.45, 0.5, 1), RGBAColor(0.72, 0.5, 1),
        RGBAColor(1, 0.55, 0.85), RGBAColor(0.96, 0.9, 0.8),
    ]
}

struct TextPanel: View {
    @Bindable var session: EditorSession
    var onEdit: (UUID) -> Void

    private var item: OverlayItem? {
        guard let o = session.overlay(session.selectedOverlay), o.kind == .text else { return nil }
        return o
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    var new = OverlayItem(kind: .text, text: "Your text")
                    new.center = CGPoint(x: 0.5, y: 0.5 + Double(session.doc.overlays.count % 4) * 0.08)
                    session.addOverlay(new)
                    onEdit(new.id)
                } label: {
                    Label("Add text", systemImage: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(Theme.gradient, in: Capsule())
                }
                .buttonStyle(.plain)
                if let item {
                    Button { onEdit(item.id) } label: {
                        Label("Edit", systemImage: "character.cursor.ibeam")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Theme.control, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    alignmentButton(item)
                    Button(role: .destructive) { session.removeOverlay(item.id) } label: {
                        Image(systemName: "trash").font(.system(size: 14, weight: .semibold))
                            .frame(width: 34, height: 34).background(Theme.control, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete text")
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 16)

            if let item {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(OverlayFont.allCases) { font in
                            Button { session.updateOverlay(item.id) { $0.font = font } } label: {
                                OverlayItemView(item: sample(item, font: font), canvasWidth: 160)
                                    .frame(width: 64, height: 34)
                                    .background(item.font == font ? Color.white.opacity(0.18) : Theme.control,
                                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(font.title)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(OverlayStyle.allCases) { style in
                            Chip(title: style.title, isSelected: item.style == style) {
                                session.updateOverlay(item.id) { $0.style = style }
                            }
                        }
                        Divider().frame(height: 18).overlay(Color.white.opacity(0.2))
                        ColorRow(selected: item.color) { c in session.updateOverlay(item.id) { $0.color = c } }
                    }
                    .padding(.horizontal, 16)
                }
            } else {
                Text(session.doc.overlays.contains { $0.kind == .text }
                     ? "Tap text on the photo to style it. Pinch to resize, twist to rotate."
                     : "Add a caption, then drag it into place.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
                    .frame(height: 80)
            }
        }
    }

    private func sample(_ item: OverlayItem, font: OverlayFont) -> OverlayItem {
        var s = OverlayItem(kind: .text, text: "Aa")
        s.font = font
        s.style = .plain
        s.color = .white
        return s
    }

    private func alignmentButton(_ item: OverlayItem) -> some View {
        let next: [OverlayAlignment: OverlayAlignment] = [.leading: .center, .center: .trailing, .trailing: .leading]
        let symbol: String = switch item.alignment {
        case .leading: "text.alignleft"
        case .center: "text.aligncenter"
        case .trailing: "text.alignright"
        }
        return Button { session.updateOverlay(item.id) { $0.alignment = next[item.alignment] ?? .center } } label: {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                .frame(width: 34, height: 34).background(Theme.control, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Alignment")
    }
}

struct ColorRow: View {
    let selected: RGBAColor
    let pick: (RGBAColor) -> Void

    var body: some View {
        ForEach(Palette.colors, id: \.self) { c in
            Button { pick(c) } label: {
                Circle().fill(c.color)
                    .frame(width: 24, height: 24)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    .overlay(Circle().strokeBorder(.white, lineWidth: selected == c ? 2.5 : 0).padding(-4))
            }
            .buttonStyle(.plain)
        }
    }
}

/// Full-screen text entry with a live preview.
struct TextEditorSheet: View {
    @Bindable var session: EditorSession
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
                .onTapGesture { finish() }
            VStack(spacing: 18) {
                HStack {
                    Spacer()
                    Button("Done") { finish() }
                        .font(.system(size: 16, weight: .semibold))
                        .padding(.horizontal, 16).frame(height: 34)
                        .background(Theme.gradient, in: Capsule())
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                Spacer()
                if let item = session.overlay(id) {
                    TextField("Type something", text: $text, axis: .vertical)
                        .font(.system(size: 28, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(item.color.color)
                        .tint(Theme.accent)
                        .focused($focused)
                        .padding(.horizontal, 24)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ColorRow(selected: item.color) { c in session.updateOverlay(id) { $0.color = c } }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                Spacer()
            }
            .padding(.vertical, 20)
        }
        .onAppear {
            text = session.overlay(id)?.text ?? ""
            if text == "Your text" { text = "" }
            focused = true
        }
        .presentationBackground(.clear)
    }

    private func finish() {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            session.removeOverlay(id)
        } else {
            session.updateOverlay(id) { $0.text = value }
        }
        dismiss()
    }
}

struct StickersPanel: View {
    @Bindable var session: EditorSession

    private static let groups: [(String, [String])] = [
        ("Love", ["❤️", "💖", "💘", "💕", "🥰", "😍", "💋", "🌹", "💐", "🫶"]),
        ("Sparkle", ["✨", "⭐️", "🌟", "💫", "⚡️", "🔥", "🌈", "☀️", "🌙", "🪐"]),
        ("Mood", ["😎", "🤩", "😜", "🥳", "😇", "🤍", "👀", "💯", "🙌", "✌️"]),
        ("Nature", ["🌸", "🌼", "🌿", "🍃", "🍒", "🍓", "🍋", "🦋", "🐚", "🌊"]),
        ("Things", ["🎀", "👑", "💎", "📸", "🎧", "🎞️", "🕶️", "🧸", "🍿", "🎉"]),
    ]
    @State private var group = 0

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(Self.groups.enumerated()), id: \.offset) { index, g in
                            Chip(title: g.0, isSelected: group == index) { group = index }
                        }
                    }
                    .padding(.leading, 16)
                }
                if let selected = session.overlay(session.selectedOverlay), selected.kind == .sticker {
                    Button(role: .destructive) { session.removeOverlay(selected.id) } label: {
                        Image(systemName: "trash").font(.system(size: 14, weight: .semibold))
                            .frame(width: 34, height: 34).background(Theme.control, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 16)
                    .accessibilityLabel("Delete sticker")
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                ForEach(Self.groups[group].1, id: \.self) { emoji in
                    Button {
                        var item = OverlayItem(kind: .sticker, text: emoji)
                        item.center = CGPoint(x: Double.random(in: 0.3...0.7), y: Double.random(in: 0.3...0.7))
                        item.rotation = Double.random(in: -0.25...0.25)
                        session.addOverlay(item)
                    } label: {
                        Text(emoji).font(.system(size: 30)).frame(maxWidth: .infinity).frame(height: 46)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
