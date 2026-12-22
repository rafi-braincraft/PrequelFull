//
//  OverlayViews.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Text and stickers. The same view draws them on the stage (interactive) and into the
//  exported image (ImageRenderer), so what you see is what you save.
//

import CraftKit
import SwiftUI

/// One text or sticker, sized for a canvas `canvasWidth` points wide.
struct OverlayItemView: View {
    let item: OverlayItem
    let canvasWidth: CGFloat

    var body: some View {
        let size = item.pointSize(forCanvasWidth: canvasWidth)
        Group {
            if item.kind == .sticker {
                Text(item.text).font(.system(size: size))
            } else {
                styled(size)
            }
        }
        .fixedSize()
        .opacity(item.opacity)
        .rotationEffect(.radians(item.rotation))
    }

    private func font(_ size: CGFloat) -> Font {
        if let name = item.font.fontName { return .custom(name, fixedSize: size) }
        switch item.font {
        case .rounded: return .system(size: size, weight: .bold, design: .rounded)
        case .serif: return .system(size: size, weight: .semibold, design: .serif)
        case .mono: return .system(size: size, weight: .medium, design: .monospaced)
        case .heavy: return .system(size: size, weight: .black)
        case .condensed: return .system(size: size, weight: .bold).width(.condensed)
        default: return .system(size: size, weight: .semibold)
        }
    }

    private var alignment: TextAlignment {
        switch item.alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    @ViewBuilder
    private func styled(_ size: CGFloat) -> some View {
        let text = Text(item.text.isEmpty ? " " : item.text)
            .font(font(size))
            .multilineTextAlignment(alignment)
            .lineSpacing(size * 0.05)
        let color = item.color.color
        switch item.style {
        case .plain:
            text.foregroundStyle(color)
        case .shadow:
            text.foregroundStyle(color)
                .shadow(color: .black.opacity(0.55), radius: size * 0.08, x: 0, y: size * 0.03)
        case .label:
            text.foregroundStyle(item.color.luminance > 0.6 ? Color.black : Color.white)
                .padding(.horizontal, size * 0.35)
                .padding(.vertical, size * 0.15)
                .background(color, in: RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        case .neon:
            text.foregroundStyle(Color.white.opacity(0.95))
                .shadow(color: color, radius: size * 0.06)
                .shadow(color: color, radius: size * 0.18)
                .shadow(color: color.opacity(0.8), radius: size * 0.4)
        case .outline:
            let w = max(size * 0.045, 1)
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    let a = Double(i) * .pi / 4
                    text.foregroundStyle(Color.black)
                        .offset(x: CGFloat(cos(a)) * w, y: CGFloat(sin(a)) * w)
                }
                text.foregroundStyle(color)
            }
        }
    }
}

/// All overlays laid out on a canvas of `size` points (static: for export and thumbnails).
struct OverlayCanvas: View {
    let items: [OverlayItem]
    let size: CGSize

    var body: some View {
        ZStack {
            ForEach(items) { item in
                OverlayItemView(item: item, canvasWidth: size.width)
                    .position(x: item.center.x * size.width, y: item.center.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

enum OverlayRasterizer {
    /// Draws the overlays into a transparent image of `size` pixels.
    @MainActor
    static func render(_ items: [OverlayItem], size: CGSize) -> CGImage? {
        guard !items.isEmpty, size.width >= 1, size.height >= 1 else { return nil }
        let renderer = ImageRenderer(content: OverlayCanvas(items: items, size: size).environment(\.colorScheme, .dark))
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(size)
        renderer.isOpaque = false
        return renderer.cgImage
    }
}

/// The interactive layer on the stage: tap to select, drag to move, pinch to scale, twist to
/// rotate, double-tap text to edit.
struct OverlayLayer: View {
    @Bindable var session: EditorSession
    let canvas: CGRect
    var onEditText: (UUID) -> Void

    @State private var gestureStart: OverlayItem?

    var body: some View {
        ZStack {
            // Taps on empty canvas clear the selection.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { session.selectedOverlay = nil }
                .allowsHitTesting(session.selectedOverlay != nil)
            ForEach(session.doc.overlays) { item in
                let selected = session.selectedOverlay == item.id
                OverlayItemView(item: item, canvasWidth: canvas.width)
                    .padding(6)
                    .overlay {
                        if selected {
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                .foregroundStyle(.white.opacity(0.9))
                                .rotationEffect(.radians(item.rotation))
                        }
                    }
                    .contentShape(Rectangle())
                    .position(x: canvas.minX + item.center.x * canvas.width, y: canvas.minY + item.center.y * canvas.height)
                    .gesture(move(item))
                    .simultaneousGesture(pinch(item))
                    .simultaneousGesture(twist(item))
                    .onTapGesture(count: 2) { if item.kind == .text { onEditText(item.id) } }
                    .onTapGesture { session.selectedOverlay = item.id }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func begin(_ item: OverlayItem) {
        if gestureStart == nil {
            gestureStart = item
            session.selectedOverlay = item.id
            session.setEditing(true)
        }
    }

    private func end() {
        gestureStart = nil
        session.setEditing(false)
    }

    private func move(_ item: OverlayItem) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { g in
                begin(item)
                guard let start = gestureStart else { return }
                var x = start.center.x + g.translation.width / canvas.width
                var y = start.center.y + g.translation.height / canvas.height
                // Snap to the centre lines.
                if abs(x - 0.5) < 0.015 { x = 0.5 }
                if abs(y - 0.5) < 0.015 { y = 0.5 }
                session.updateOverlay(item.id, live: true) {
                    $0.center = CGPoint(x: min(max(x, -0.1), 1.1), y: min(max(y, -0.1), 1.1))
                }
            }
            .onEnded { _ in end() }
    }

    private func pinch(_ item: OverlayItem) -> some Gesture {
        MagnifyGesture()
            .onChanged { g in
                begin(item)
                guard let start = gestureStart else { return }
                session.updateOverlay(item.id, live: true) { $0.scale = min(max(start.scale * g.magnification, 0.2), 8) }
            }
            .onEnded { _ in end() }
    }

    private func twist(_ item: OverlayItem) -> some Gesture {
        RotateGesture()
            .onChanged { g in
                begin(item)
                guard let start = gestureStart else { return }
                var r = start.rotation + g.rotation.radians
                // Snap to straight.
                let quarter = Double.pi / 2
                let nearest = (r / quarter).rounded() * quarter
                if abs(r - nearest) < 0.05 { r = nearest }
                session.updateOverlay(item.id, live: true) { $0.rotation = r }
            }
            .onEnded { _ in end() }
    }
}
