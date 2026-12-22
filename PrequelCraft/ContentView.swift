//
//  ContentView.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import CraftKit
import SwiftUI

/// Home, with the editor and camera presented full screen.
struct ContentView: View {
    @Environment(ProjectStore.self) private var store
    @State private var session: EditorSession?
    @State private var showsCamera = false
    #if DEBUG
    @State private var debugSheet = false
    #endif

    var body: some View {
        HomeView(open: { open($0) }, openCamera: { showsCamera = true })
            .fullScreenCover(item: $session) { session in
                EditorView(session: session) { self.session = nil }
            }
            .fullScreenCover(isPresented: $showsCamera) {
                CameraView(onCapture: { meta in
                    showsCamera = false
                    // Open once the camera has gone.
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        open(meta)
                    }
                }, onClose: { showsCamera = false })
            }
            #if DEBUG
            .sheet(isPresented: $debugSheet) { Color.gray.ignoresSafeArea() }
            .task {
                await DebugLaunch.run(store: store, open: open, openCamera: { showsCamera = true },
                                      showSheet: { debugSheet = $0 })
            }
            #endif
    }

    @discardableResult
    private func open(_ meta: ProjectMeta) -> EditorSession {
        let new = EditorSession(meta: meta, store: store)
        session = new
        return new
    }
}

#Preview {
    ContentView()
        .environment(ProjectStore())
        .environment(PresetStore())
        .preferredColorScheme(.dark)
}
