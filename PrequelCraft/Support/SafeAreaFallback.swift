//
//  SafeAreaFallback.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  A full-screen cover presented while another sheet is still animating away (the photo
//  picker closes itself as its selection arrives) can be laid out with no safe-area insets,
//  putting the editor's top bar under the status bar and its tabs under the home indicator.
//  This pads a view by whatever the window's insets say is missing.
//

import SwiftUI
import UIKit

private struct SafeAreaFallback: ViewModifier {
    var bottomFill: Color

    func body(content: Content) -> some View {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "CraftNoSafeAreaFallback") { return AnyView(content) }
        #endif
        return AnyView(GeometryReader { geo in
            let window = Self.windowInsets
            let top = Self.missing(window.top, geo.safeAreaInsets.top)
            let bottom = Self.missing(window.bottom, geo.safeAreaInsets.bottom)
            content
                .padding(.top, top)
                .padding(.bottom, bottom)
                .background(alignment: .bottom) { bottomFill.frame(height: bottom) }
                #if DEBUG
                .onAppear { print("[CraftDemo] editor safe area laid out \(geo.safeAreaInsets) window \(window) padding top \(top) bottom \(bottom)") }
                #endif
        })
    }

    private static func missing(_ window: CGFloat, _ laidOut: CGFloat) -> CGFloat {
        window - laidOut > 1 ? window - laidOut : 0
    }

    @MainActor private static var windowInsets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        return (windows.first(where: \.isKeyWindow) ?? windows.first)?.safeAreaInsets ?? .zero
    }
}

extension View {
    /// Keeps the content inside the device's safe area even if SwiftUI reports none.
    func safeAreaFallback(bottomFill: Color = .clear) -> some View {
        modifier(SafeAreaFallback(bottomFill: bottomFill))
    }
}
