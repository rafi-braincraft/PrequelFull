//
//  OverlayViews.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Text and stickers. The same content view draws them on the stage and into the exported
//  image (ImageRenderer), so what you see is what you save.
//
//  Moving, pinching and turning live in gesture state and are drawn as transforms; the
//  document changes once, when the fingers lift. Nothing else in the editor (photo pipeline,
//  panels, tab bar, other overlays) redraws during a gesture.
//

import CraftKit
import SwiftUI

// MARK: - Content

/// The styled text or sticker at its document size, without placement.
struct OverlayContent: View {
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

/// One overlay as it is exported: content, opacity and rotation.
struct OverlayItemView: View {
    let item: OverlayItem
    let canvasWidth: CGFloat

    var body: some View {
        OverlayContent(item: item, canvasWidth: canvasWidth)
            .opacity(item.opacity)
            .rotationEffect(.radians(item.rotation))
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

// MARK: - Interactive layer

/// An in-flight change to one overlay, relative to its document values.
struct OverlayTransform: Equatable {
    /// Points on the stage.
    var translation: CGSize = .zero
    var scale: CGFloat = 1
    /// Radians, clockwise.
    var rotation: Double = 0

    static let identity = OverlayTransform()
}

/// The interactive layer on the stage. Tap to select (tap selected text to edit it), drag to
/// move with centre snapping, pinch and twist anywhere on the stage, or use the corner handle
/// to resize and rotate with one finger.
struct OverlayLayer: View {
    let session: EditorSession
    let canvas: CGRect
    var onEditText: (UUID) -> Void

    @State private var liveID: UUID?
    @State private var live = OverlayTransform.identity
    @State private var itemGestureActive = false
    @GestureState private var pinching = false
    @State private var snappedX = false
    @State private var snappedY = false
    @State private var snapTick = 0

    static let space = "overlay-stage"
    private static let scaleRange = 0.2...8.0
    private static let snapDistance: CGFloat = 6

    var body: some View {
        let selected = session.selectedOverlay
        ZStack(alignment: .topLeading) {
            // Taps on empty canvas clear the selection; pinches there still reach the selection.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { session.selectedOverlay = nil }
                .allowsHitTesting(selected != nil)

            guides

            ForEach(session.doc.overlays) { item in
                let t = liveID == item.id ? live : .identity
                OverlayItemHost(item: item, canvas: canvas, isSelected: selected == item.id,
                                liveScale: t.scale, rotation: item.rotation + t.rotation,
                                actions: actions(for: item))
                    .equatable()
                    .position(x: canvas.minX + item.center.x * canvas.width + t.translation.width,
                              y: canvas.minY + item.center.y * canvas.height + t.translation.height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(.named(Self.space))
        .simultaneousGesture(pinchAndTwist)
        .onChange(of: pinching) { _, active in
            if !active && !itemGestureActive { commitLive() }
        }
        .sensoryFeedback(.selection, trigger: snapTick)
    }

    // MARK: Guides

    @ViewBuilder
    private var guides: some View {
        if snappedX {
            Rectangle().fill(Theme.accent).frame(width: 1, height: canvas.height)
                .position(x: canvas.midX, y: canvas.midY)
                .allowsHitTesting(false)
        }
        if snappedY {
            Rectangle().fill(Theme.accent).frame(width: canvas.width, height: 1)
                .position(x: canvas.midX, y: canvas.midY)
                .allowsHitTesting(false)
        }
    }

    // MARK: Gestures

    private func actions(for item: OverlayItem) -> OverlayItemHost.Actions {
        OverlayItemHost.Actions(
            tap: {
                if session.selectedOverlay == item.id {
                    if item.kind == .text { onEditText(item.id) }
                } else {
                    session.selectedOverlay = item.id
                }
            },
            drag: { moved(item, $0) },
            handle: { handled(item, $0) },
            gestureActive: { active in
                itemGestureActive = active
                if !active && !pinching { commitLive() }
            },
            delete: { session.removeOverlay(item.id) },
            duplicate: { session.duplicateOverlay(item.id) },
            edit: item.kind == .text ? { onEditText(item.id) } : nil)
    }

    private var pinchAndTwist: some Gesture {
        MagnifyGesture().simultaneously(with: RotateGesture())
            .updating($pinching) { _, state, _ in state = true }
            .onChanged { value in
                guard let item = session.overlay(session.selectedOverlay) else { return }
                begin(item)
                if let m = value.first?.magnification { live.scale = clampedScale(item, m) }
                if let r = value.second?.rotation.radians { live.rotation = snappedRotation(item, r) }
            }
    }

    private func moved(_ item: OverlayItem, _ value: DragGesture.Value) {
        begin(item)
        let base = stagePoint(item)
        var t = value.translation
        let snapX = abs(base.x + t.width - canvas.midX) < Self.snapDistance
        let snapY = abs(base.y + t.height - canvas.midY) < Self.snapDistance
        if snapX { t.width = canvas.midX - base.x }
        if snapY { t.height = canvas.midY - base.y }
        // Keep the centre on (or just off) the canvas.
        let margin = CGSize(width: canvas.width * 0.1, height: canvas.height * 0.1)
        t.width = min(max(base.x + t.width, canvas.minX - margin.width), canvas.maxX + margin.width) - base.x
        t.height = min(max(base.y + t.height, canvas.minY - margin.height), canvas.maxY + margin.height) - base.y
        if (snapX && !snappedX) || (snapY && !snappedY) { snapTick += 1 }
        if snappedX != snapX { snappedX = snapX }
        if snappedY != snapY { snappedY = snapY }
        live.translation = t
    }

    /// One-finger resize and rotate: the handle's distance and angle from the centre.
    private func handled(_ item: OverlayItem, _ value: DragGesture.Value) {
        begin(item)
        let c = stagePoint(item)
        let v0 = CGPoint(x: value.startLocation.x - c.x, y: value.startLocation.y - c.y)
        let v = CGPoint(x: value.location.x - c.x, y: value.location.y - c.y)
        let d0 = hypot(v0.x, v0.y), d = hypot(v.x, v.y)
        guard d0 > 1 else { return }
        live.scale = clampedScale(item, d / d0)
        live.rotation = snappedRotation(item, Double(atan2(v.y, v.x) - atan2(v0.y, v0.x)))
    }

    private func stagePoint(_ item: OverlayItem) -> CGPoint {
        CGPoint(x: canvas.minX + item.center.x * canvas.width, y: canvas.minY + item.center.y * canvas.height)
    }

    private func clampedScale(_ item: OverlayItem, _ factor: CGFloat) -> CGFloat {
        let s = min(max(item.scale * Double(factor), Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        return CGFloat(s / item.scale)
    }

    /// Rotation delta, snapped so the total lands on a quarter turn when close.
    private func snappedRotation(_ item: OverlayItem, _ delta: Double) -> Double {
        let total = item.rotation + delta
        let quarter = Double.pi / 2
        let nearest = (total / quarter).rounded() * quarter
        if abs(total - nearest) < 0.05 {
            if abs(item.rotation + live.rotation - nearest) >= 0.001 { snapTick += 1 }
            return nearest - item.rotation
        }
        return delta
    }

    private func begin(_ item: OverlayItem) {
        guard liveID != item.id else { return }
        if liveID != nil { commitLive() }
        liveID = item.id
        live = .identity
        if session.selectedOverlay != item.id { session.selectedOverlay = item.id }
    }

    /// Writes the finished gesture into the document as one undo step.
    private func commitLive() {
        guard let id = liveID else { return }
        let t = live
        liveID = nil
        live = .identity
        snappedX = false
        snappedY = false
        guard t != .identity, let item = session.overlay(id), canvas.width > 0, canvas.height > 0 else { return }
        let center = CGPoint(x: item.center.x + t.translation.width / canvas.width,
                             y: item.center.y + t.translation.height / canvas.height)
        let rotation = item.rotation + t.rotation
        session.transformOverlay(id, center: center, scale: item.scale * Double(t.scale),
                                 rotation: atan2(sin(rotation), cos(rotation)))
    }
}

// MARK: - One overlay on the stage

/// An overlay with its selection box. Equatable on what it draws, so the layer can redraw
/// during a gesture without redrawing every other overlay.
struct OverlayItemHost: View, Equatable {
    struct Actions {
        var tap: () -> Void
        var drag: (DragGesture.Value) -> Void
        var handle: (DragGesture.Value) -> Void
        var gestureActive: (Bool) -> Void
        var delete: () -> Void
        var duplicate: () -> Void
        var edit: (() -> Void)?
    }

    let item: OverlayItem
    let canvas: CGRect
    let isSelected: Bool
    let liveScale: CGFloat
    let rotation: Double
    let actions: Actions

    @GestureState private var dragging = false
    @GestureState private var handling = false

    private static let padding: CGFloat = 8
    private static let hitSize: CGFloat = 40

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.item == b.item && a.canvas == b.canvas && a.isSelected == b.isSelected
            && a.liveScale == b.liveScale && a.rotation == b.rotation
    }

    var body: some View {
        ScaledFrame(scale: liveScale) {
            OverlayContent(item: item, canvasWidth: canvas.width)
                .opacity(item.opacity)
                .padding(Self.padding)
                .contentShape(Rectangle())
                .scaleEffect(liveScale)
        }
        .gesture(move)
        .onTapGesture(perform: actions.tap)
        .overlay { if isSelected { selectionBox } }
        .rotationEffect(.radians(rotation))
        .onChange(of: dragging || handling) { _, active in actions.gestureActive(active) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.kind == .text ? "Text \(item.text)" : "Sticker \(item.text)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Delete", actions.delete)
        .accessibilityAction(named: "Duplicate", actions.duplicate)
    }

    private var move: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(OverlayLayer.space))
            .updating($dragging) { _, state, _ in state = true }
            .onChanged(actions.drag)
    }

    private var selectionBox: some View {
        RoundedRectangle(cornerRadius: 3)
            .strokeBorder(Color.white, lineWidth: 1.5)
            .shadow(color: .black.opacity(0.4), radius: 1.5)
            .frame(minWidth: 44, minHeight: 44)
            .allowsHitTesting(false)
            .overlay(alignment: .topLeading) {
                cornerButton("xmark", "Delete", actions.delete).offset(x: -Self.hitSize / 2, y: -Self.hitSize / 2)
            }
            .overlay(alignment: .topTrailing) {
                Group {
                    if let edit = actions.edit {
                        cornerButton("pencil", "Edit text", edit)
                    } else {
                        cornerButton("plus.square.on.square", "Duplicate", actions.duplicate)
                    }
                }
                .offset(x: Self.hitSize / 2, y: -Self.hitSize / 2)
            }
            .overlay(alignment: .bottomLeading) {
                if actions.edit != nil {
                    cornerButton("plus.square.on.square", "Duplicate", actions.duplicate)
                        .offset(x: -Self.hitSize / 2, y: Self.hitSize / 2)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                transformHandle.offset(x: Self.hitSize / 2, y: Self.hitSize / 2)
            }
    }

    private func cornerButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .rotationEffect(.radians(-rotation))     // glyphs stay upright
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color(white: 0.1).opacity(0.92)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                .frame(width: Self.hitSize, height: Self.hitSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var transformHandle: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Circle().fill(Theme.gradient))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
            .frame(width: Self.hitSize, height: Self.hitSize)
            .contentShape(Circle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(OverlayLayer.space))
                    .updating($handling) { _, state, _ in state = true }
                    .onChanged(actions.handle))
            .accessibilityLabel("Resize and rotate")
    }
}

/// Lays its one subview out at its natural size and reports that size times `scale`, so a
/// `scaleEffect` preview gets a matching frame (for the selection box) in the same pass.
private struct ScaledFrame: Layout {
    var scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let size = subviews.first?.sizeThatFits(.unspecified) else { return .zero }
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let view = subviews.first else { return }
        let size = view.sizeThatFits(.unspecified)
        view.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(size))
    }
}
