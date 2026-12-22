//
//  MyApp.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import CraftKit
import SwiftUI

@main
struct MyApp: App {
    @State private var store = ProjectStore()
    @State private var presets = PresetStore()

    init() {
        // Compile Metal kernels before the first frame needs them.
        Task.detached(priority: .userInitiated) { CraftPipeline.warmUp() }
        PhotoExporter.removeOldExports()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(presets)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}
