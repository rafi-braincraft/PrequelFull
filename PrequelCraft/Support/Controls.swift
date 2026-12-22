//
//  Controls.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Shared controls: the ruler slider, round tool buttons, chips and the panel header.
//

import SwiftUI

/// A ruler that scrolls under a fixed needle. Drag to change the value; double-tap to reset.
/// The default value is marked with a dot and snaps with a haptic tick.
struct RulerSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    var onEditingChanged: (Bool) -> Void = { _ in }

    @State private var dragStart: Double?
    @State private var feedbackTick = 0

    /// Points of ruler per 1.0 of value.
    private let pointsPerUnit: CGFloat = 260
    private let tickStep = 0.025

    var body: some View {
        Canvas { context, size in
            let mid = size.width / 2, y = size.height / 2
            func x(_ v: Double) -> CGFloat { mid + CGFloat(v - value) * pointsPerUnit }

            let from = x(defaultValue)
            if abs(from - mid) > 0.5 {
                context.fill(Path(CGRect(x: min(from, mid), y: y - 1.5, width: abs(from - mid), height: 3)),
                             with: .color(Theme.accent.opacity(0.85)))
            }
            let count = Int(((range.upperBound - range.lowerBound) / tickStep).rounded())
            for i in 0...count {
                let px = x(range.lowerBound + Double(i) * tickStep)
                guard px > -1, px < size.width + 1 else { continue }
                let major = i % 10 == 0
                let fade = 1 - min(1, abs(px - mid) / mid) * 0.9
                let h: CGFloat = major ? 18 : 10
                context.fill(Path(CGRect(x: px - 0.5, y: y - h / 2, width: 1, height: h)),
                             with: .color(.white.opacity((major ? 0.8 : 0.4) * fade)))
            }
            context.fill(Path(ellipseIn: CGRect(x: from - 2.5, y: y - 19, width: 5, height: 5)),
                         with: .color(.white.opacity(0.85)))
            context.fill(Path(roundedRect: CGRect(x: mid - 1.5, y: y - 15, width: 3, height: 30), cornerRadius: 1.5),
                         with: .color(Theme.accent))
        }
        .frame(height: 46)
        .contentShape(Rectangle())
        .gesture(drag)
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            onEditingChanged(true)
            value = defaultValue
            onEditingChanged(false)
            feedbackTick += 1
        })
        .sensoryFeedback(.selection, trigger: feedbackTick)
        .accessibilityElement()
        .accessibilityValue(Theme.valueText(value, bipolar: range.lowerBound < 0))
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 0.05 : -0.05
            onEditingChanged(true)
            value = min(max(value + step, range.lowerBound), range.upperBound)
            onEditingChanged(false)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { gesture in
                if dragStart == nil {
                    dragStart = value
                    onEditingChanged(true)
                }
                var next = (dragStart ?? value) - Double(gesture.translation.width / pointsPerUnit)
                next = min(max(next, range.lowerBound), range.upperBound)
                if abs(next - defaultValue) < 0.012 { next = defaultValue }
                let landed = { (v: Double) in v == defaultValue || v == range.lowerBound || v == range.upperBound }
                if landed(next), next != value { feedbackTick += 1 }
                value = next
            }
            .onEnded { _ in
                dragStart = nil
                onEditingChanged(false)
            }
    }
}

/// Round icon button with a ring showing how far the tool is set.
struct RoundToolButton: View {
    let title: String
    let symbol: String
    /// −1…1 (sign flips the ring), nil for no ring.
    let amount: Double?
    let isModified: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(Color.white.opacity(isSelected ? 0.16 : 0.07))
                    Circle().strokeBorder(Color.white.opacity(isSelected ? 0.85 : 0), lineWidth: 1.5)
                    if isModified {
                        if let amount {
                            Circle()
                                .trim(from: 0, to: min(abs(amount), 1))
                                .stroke(Theme.gradient, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .scaleEffect(x: amount < 0 ? -1 : 1)
                                .padding(3)
                        } else {
                            Circle().fill(Theme.accent).frame(width: 6, height: 6).offset(y: -20)
                        }
                    }
                    Image(systemName: symbol)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.75))
                }
                .frame(width: 54, height: 54)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Theme.secondaryText)
                    .lineLimit(1)
                    .fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A pill used for categories and options.
struct Chip: View {
    let title: String
    var symbol: String?
    let isSelected: Bool
    var dot = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
                Text(title).font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                if dot { Circle().fill(Theme.accent).frame(width: 5, height: 5) }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.85))
            .background(isSelected ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.control), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Title, value and reset button above a slider.
struct PanelHeader: View {
    let title: String
    var note: String?
    var valueText: String?
    var isModified = false
    var onReset: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 15, weight: .semibold))
            if let note {
                Text(note)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Theme.control, in: Capsule())
            }
            Spacer()
            if let valueText {
                Text(valueText)
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isModified ? Theme.accent : Theme.secondaryText)
            }
            if let onReset {
                Button(action: onReset) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(Theme.control, in: Circle())
                }
                .buttonStyle(.plain)
                .opacity(isModified ? 1 : 0)
                .disabled(!isModified)
                .accessibilityLabel("Reset \(title)")
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 28)
    }
}

/// A labelled thin slider for secondary values (HSL, opacity, padding).
struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var tint: Color = Theme.accent
    var onEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 74, alignment: .leading)
            Slider(value: $value, in: range, onEditingChanged: onEditingChanged)
                .tint(tint)
            Text(Theme.valueText(value, bipolar: range.lowerBound < 0))
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 36, alignment: .trailing)
        }
        .padding(.horizontal, 20)
    }
}

/// A horizontally scrolling row that keeps the selection centred.
struct CenteringScroll<ID: Hashable, Content: View>: View {
    let selection: ID?
    var spacing: CGFloat = 14
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: spacing) { content() }
                    .padding(.horizontal, 16)
            }
            .onChange(of: selection) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}
