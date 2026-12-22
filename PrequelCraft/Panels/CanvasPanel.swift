//
//  CanvasPanel.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import CraftKit
import SwiftUI

/// Crop (shape, rotate, flip, straighten) or Frame (fit on a background).
struct CanvasPanel: View {
    @Bindable var session: EditorSession

    private var canvas: CanvasSettings { session.doc.canvas }
    private var sourceSize: CGSize { session.previewSize.width > 0 ? session.previewSize : CGSize(width: 1, height: 1) }

    private static let swatches: [(String, CanvasBackground)] = [
        ("Blur", .blur), ("Black", .black), ("White", .white),
        ("Blush", .color(r: 0.97, g: 0.82, b: 0.84)), ("Sage", .color(r: 0.76, g: 0.84, b: 0.74)),
        ("Sky", .color(r: 0.74, g: 0.84, b: 0.95)), ("Butter", .color(r: 0.98, g: 0.93, b: 0.72)),
        ("Ink", .color(r: 0.12, g: 0.13, b: 0.2)),
    ]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Picker("Mode", selection: Binding(get: { canvas.mode }, set: { setMode($0) })) {
                    Text("Crop").tag(CanvasMode.crop)
                    Text("Frame").tag(CanvasMode.fit)
                }
                .pickerStyle(.segmented)
                .frame(width: 160)
                Spacer()
                if canvas.mode == .crop {
                    iconButton("rotate.left", "Rotate left") { turn(-1) }
                    iconButton("rotate.right", "Rotate right") { turn(1) }
                    iconButton("arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip horizontal") {
                        session.commit { $0.canvas.flipH.toggle() }
                    }
                    iconButton("arrow.up.and.down.righttriangle.up.righttriangle.down", "Flip vertical") {
                        session.commit { $0.canvas.flipV.toggle() }
                    }
                }
                iconButton("arrow.counterclockwise", "Reset canvas") { session.commit { $0.canvas = CanvasSettings() } }
                    .opacity(canvas.isIdentity ? 0.35 : 1)
            }
            .padding(.horizontal, 16)
            .frame(height: 32)

            if canvas.mode == .crop {
                HStack {
                    Text("Straighten").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondaryText)
                    Spacer()
                    Text(String(format: "%+.1f°", canvas.straighten))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(abs(canvas.straighten) > 0.01 ? Theme.accent : Theme.secondaryText)
                }
                .padding(.horizontal, 20)
                RulerSlider(value: Binding(get: { canvas.straighten / 45 },
                                           set: { v in session.live { $0.canvas.straighten = (v * 450).rounded() / 10 } }),
                            range: -1...1, defaultValue: 0, onEditingChanged: session.setEditing)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Self.swatches, id: \.0) { name, bg in
                            Button { session.commit { $0.canvas.background = bg } } label: {
                                VStack(spacing: 4) {
                                    swatch(bg)
                                        .frame(width: 34, height: 34)
                                        .clipShape(Circle())
                                        .overlay(Circle().strokeBorder(.white, lineWidth: canvas.background == bg ? 2.5 : 0).padding(-4))
                                    Text(name).font(.system(size: 10)).foregroundStyle(Theme.secondaryText)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
                }
                .frame(height: 56)
                LabeledSlider(title: "Border", value: Binding(get: { canvas.padding / 0.25 },
                                                               set: { v in session.live { $0.canvas.padding = v * 0.25 } }),
                              range: 0...1, onEditingChanged: session.setEditing)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(AspectPreset.allCases) { preset in
                        if !(canvas.mode == .fit && preset == .free) {
                            AspectButton(preset: preset, isSelected: canvas.aspect == preset) { setAspect(preset) }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private func swatch(_ bg: CanvasBackground) -> some View {
        switch bg {
        case .blur: LinearGradient(colors: [Theme.accent.opacity(0.7), Theme.accent2.opacity(0.5)], startPoint: .top, endPoint: .bottom)
        case .black: Color.black.overlay(Circle().strokeBorder(Color.white.opacity(0.3)))
        case .white: Color.white
        case .color(let r, let g, let b): Color(red: r, green: g, blue: b)
        }
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(Theme.control, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func setMode(_ mode: CanvasMode) {
        session.commit {
            $0.canvas.mode = mode
            if mode == .fit {
                if $0.canvas.aspect == .free || $0.canvas.aspect == .original { $0.canvas.aspect = .square }
            }
        }
    }

    private func setAspect(_ preset: AspectPreset) {
        session.commit {
            $0.canvas.aspect = preset
            if $0.canvas.mode == .crop {
                let oriented = $0.canvas.orientedSize(for: sourceSize)
                if preset != .free { $0.canvas.crop = CanvasSettings.centeredCrop(ratio: preset.ratio, in: oriented) }
            }
        }
    }

    private func turn(_ direction: Int) {
        session.commit {
            $0.canvas.quarterTurns = (($0.canvas.quarterTurns + direction) % 4 + 4) % 4
            let oriented = $0.canvas.orientedSize(for: sourceSize)
            $0.canvas.crop = CanvasSettings.centeredCrop(ratio: $0.canvas.aspect.ratio, in: oriented)
        }
    }
}

private struct AspectButton: View {
    let preset: AspectPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    let r = preset.ratio ?? (preset == .original ? 0.75 : 1)
                    let w: CGFloat = r >= 1 ? 26 : 26 * r, h: CGFloat = r >= 1 ? 26 / r : 26
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.6, dash: preset == .free ? [3, 2] : []))
                        .frame(width: w, height: h)
                    if preset == .original {
                        Image(systemName: "photo").font(.system(size: 10, weight: .semibold))
                    }
                }
                .frame(width: 34, height: 30)
                Text(preset.title).font(.system(size: 11, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? Theme.accent : Color.white.opacity(0.8))
            .frame(minWidth: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
