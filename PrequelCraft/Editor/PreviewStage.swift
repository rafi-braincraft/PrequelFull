//
//  PreviewStage.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  The photo/video area: Metal preview, then text and stickers, the crop box, and taps
//  for Adjust's focus point.
//

import AdjustKit
import CraftKit
import SwiftUI

/// Hosts the session's preview view.
struct MetalStage: UIViewRepresentable {
    let view: AdjustPreviewView
    func makeUIView(context: Context) -> AdjustPreviewView { view }
    func updateUIView(_ uiView: AdjustPreviewView, context: Context) {}
}

struct PreviewStage: View {
    @Bindable var session: EditorSession
    var onEditText: (UUID) -> Void

    var body: some View {
        GeometryReader { geo in
            let fit = AdjustPreviewView.fitRect(imageSize: session.displaySize, in: geo.size)
            ZStack(alignment: .topLeading) {
                MetalStage(view: session.previewView)
                    .ignoresSafeArea(edges: [])

                if session.showsCropBox {
                    CropOverlay(session: session, frame: fit)
                } else if !session.isComparing {
                    if session.tab == .adjust && session.selectedAdjustTool.kind == .point {
                        focusTapLayer(fit)
                    }
                    OverlayLayer(session: session, canvas: fit, onEditText: onEditText)
                        .allowsHitTesting(session.tab == .text || session.tab == .stickers || session.selectedOverlay != nil
                                          || !session.doc.overlays.isEmpty)
                }
                if session.isLoading {
                    ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = session.loadError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .clipped()
        }
    }

    private func focusTapLayer(_ fit: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { tap in
                    guard fit.contains(tap.location), fit.width > 0 else { return }
                    session.setFocusPoint(CGPoint(x: (tap.location.x - fit.minX) / fit.width,
                                                  y: (tap.location.y - fit.minY) / fit.height))
                })
            let p = session.doc.adjust.focusPoint
            Circle()
                .strokeBorder(.white, lineWidth: 2)
                .frame(width: 44, height: 44)
                .overlay(Circle().fill(.white).frame(width: 5, height: 5))
                .shadow(radius: 3)
                .position(x: fit.minX + p.x * fit.width, y: fit.minY + p.y * fit.height)
                .allowsHitTesting(false)
        }
    }
}

/// Crop box over the (turned, straightened) photo: drag inside to move, drag corners to resize.
struct CropOverlay: View {
    @Bindable var session: EditorSession
    let frame: CGRect

    @State private var start: CGRect?

    private var crop: CGRect { session.doc.canvas.crop }
    private var box: CGRect {
        CGRect(x: frame.minX + crop.minX * frame.width, y: frame.minY + crop.minY * frame.height,
               width: crop.width * frame.width, height: crop.height * frame.height)
    }

    var body: some View {
        let b = box
        ZStack(alignment: .topLeading) {
            // Dim outside the crop.
            Path { p in
                p.addRect(frame)
                p.addRect(b)
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            // Rule-of-thirds grid and border.
            Path { p in
                for i in 1...2 {
                    let x = b.minX + b.width * CGFloat(i) / 3, y = b.minY + b.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: b.minY)); p.addLine(to: CGPoint(x: x, y: b.maxY))
                    p.move(to: CGPoint(x: b.minX, y: y)); p.addLine(to: CGPoint(x: b.maxX, y: y))
                }
            }
            .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
            .allowsHitTesting(false)
            Rectangle()
                .strokeBorder(Color.white, lineWidth: 1.5)
                .frame(width: b.width, height: b.height)
                .offset(x: b.minX, y: b.minY)
                .allowsHitTesting(false)

            Color.clear
                .contentShape(Rectangle())
                .frame(width: b.width, height: b.height)
                .offset(x: b.minX, y: b.minY)
                .gesture(moveGesture)

            ForEach(0..<4, id: \.self) { corner in
                handle(corner, b)
            }
        }
    }

    private func handle(_ corner: Int, _ b: CGRect) -> some View {
        let left = corner == 0 || corner == 2, top = corner < 2
        let point = CGPoint(x: left ? b.minX : b.maxX, y: top ? b.minY : b.maxY)
        return CornerMark(left: left, top: top)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(point)
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { g in resize(corner: corner, by: g.translation) }
                .onEnded { _ in finish() })
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { g in
                if start == nil { start = crop; session.setEditing(true) }
                guard let s = start, frame.width > 0 else { return }
                var r = s.offsetBy(dx: g.translation.width / frame.width, dy: g.translation.height / frame.height)
                r.origin.x = min(max(r.minX, 0), 1 - r.width)
                r.origin.y = min(max(r.minY, 0), 1 - r.height)
                session.live { $0.canvas.crop = r }
            }
            .onEnded { _ in finish() }
    }

    private func resize(corner: Int, by t: CGSize) {
        if start == nil { start = crop; session.setEditing(true) }
        guard let s = start, frame.width > 0 else { return }
        let left = corner == 0 || corner == 2, top = corner < 2
        let dx = t.width / frame.width, dy = t.height / frame.height
        var minX = s.minX, maxX = s.maxX, minY = s.minY, maxY = s.maxY
        if left { minX = min(max(0, s.minX + dx), s.maxX - 0.08) } else { maxX = max(min(1, s.maxX + dx), s.minX + 0.08) }
        if top { minY = min(max(0, s.minY + dy), s.maxY - 0.08) } else { maxY = max(min(1, s.maxY + dy), s.minY + 0.08) }
        var r = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

        // Keep the preset's shape: size from the dragged width, clamp to the photo.
        if let ratio = session.doc.canvas.aspect.ratio, frame.height > 0 {
            let imageRatio = frame.width / frame.height
            let normRatio = ratio / imageRatio          // width/height in normalized units
            var w = r.width, h = w / normRatio
            let maxH = top ? s.maxY : 1 - s.minY
            if h > maxH { h = maxH; w = h * normRatio }
            let maxW = left ? s.maxX : 1 - s.minX
            if w > maxW { w = maxW; h = w / normRatio }
            r = CGRect(x: left ? s.maxX - w : s.minX, y: top ? s.maxY - h : s.minY, width: w, height: h)
        }
        session.live { $0.canvas.crop = r }
    }

    private func finish() {
        start = nil
        session.setEditing(false)
    }
}

private struct CornerMark: View {
    let left: Bool
    let top: Bool
    var body: some View {
        Path { p in
            let l: CGFloat = 18, c = CGPoint(x: 22, y: 22)
            p.move(to: CGPoint(x: c.x + (left ? l : -l), y: c.y))
            p.addLine(to: c)
            p.addLine(to: CGPoint(x: c.x, y: c.y + (top ? l : -l)))
        }
        .stroke(Color.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
        .offset(x: left ? 1.5 : -1.5, y: top ? 1.5 : -1.5)
    }
}
