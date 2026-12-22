//
//  Theme.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import CraftKit
import SwiftUI

/// Lumicraft's colours: near-black surfaces with a violet → rose accent.
enum Theme {
    static let background = Color(red: 0.035, green: 0.035, blue: 0.05)
    static let panel = Color(red: 0.07, green: 0.07, blue: 0.095)
    static let card = Color.white.opacity(0.06)
    static let control = Color.white.opacity(0.09)
    static let accent = Color(red: 0.66, green: 0.5, blue: 1.0)
    static let accent2 = Color(red: 1.0, green: 0.47, blue: 0.7)
    static let secondaryText = Color.white.opacity(0.55)
    static let tertiaryText = Color.white.opacity(0.35)

    static let gradient = LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Slider values are shown ×100, signed for two-sided tools: "+45", "−12", "0".
    static func valueText(_ value: Double, bipolar: Bool) -> String {
        let n = Int((value * 100).rounded())
        guard bipolar, n != 0 else { return "\(n)" }
        return n > 0 ? "+\(n)" : "−\(-n)"
    }
}

extension RGBAColor {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    /// Relative luminance, for choosing readable text on top.
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}

extension View {
    /// Card-like rounded panel background.
    func cardBackground(_ radius: CGFloat = 14) -> some View {
        background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
