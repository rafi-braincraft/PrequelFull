//
//  CameraView.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import AdjustKit
import CoreImage
import CraftKit
import SwiftUI

/// Live camera with looks applied in real time. The shot opens in the editor with the same look.
struct CameraView: View {
    @Environment(ProjectStore.self) private var store
    var onCapture: (ProjectMeta) -> Void
    var onClose: () -> Void

    @State private var controller = CameraController()
    @State private var preview = AdjustPreviewView()
    @State private var lookID: String?
    @State private var error: String?
    @State private var flash = false
    @State private var capturing = false
    private let lookBox = LookBox()

    private var looks: [Look] { LookLibrary.all }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close camera")
                    Spacer()
                    Text(lookID.flatMap { LookLibrary.look(id: $0)?.name } ?? "No look")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                    Button { controller.switchCamera() } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Switch camera")
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)

                ZStack {
                    MetalStage(view: preview)
                    if let error {
                        VStack(spacing: 10) {
                            Image(systemName: "camera.fill").font(.system(size: 30))
                            Text(error).font(.system(size: 14)).multilineTextAlignment(.center)
                        }
                        .foregroundStyle(Theme.secondaryText)
                        .padding(30)
                    }
                    Color.white.opacity(flash ? 0.8 : 0).allowsHitTesting(false)
                }
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.top, 8)

                Spacer(minLength: 10)
                lookStrip
                shutter.padding(.vertical, 18)
            }
            .foregroundStyle(.white)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .task { await start() }
        .onDisappear { controller.stop() }
    }

    private var lookStrip: some View {
        CenteringScroll(selection: lookID ?? "none", spacing: 8) {
            Chip(title: "None", isSelected: lookID == nil) { setLook(nil) }.id("none")
            ForEach(looks) { look in
                Chip(title: look.name, isSelected: lookID == look.id) { setLook(look.id) }.id(look.id)
            }
        }
        .frame(height: 34)
    }

    private var shutter: some View {
        Button(action: capture) {
            ZStack {
                Circle().strokeBorder(Theme.gradient, lineWidth: 4).frame(width: 78, height: 78)
                Circle().fill(.white).frame(width: 62, height: 62).scaleEffect(capturing ? 0.85 : 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(error != nil || capturing)
        .accessibilityLabel("Take photo")
    }

    private func setLook(_ id: String?) {
        lookID = id
        lookBox.look = id.flatMap { LookLibrary.look(id: $0) }
    }

    private func start() async {
        let view = preview, box = lookBox
        controller.onFrame = { frame in
            // Fit the frame to roughly screen size before grading: cheaper and crisp enough.
            let side = max(frame.extent.width, frame.extent.height)
            var img = frame
            if side > 1440 { img = img.transformed(by: CGAffineTransform(scaleX: 1440 / side, y: 1440 / side)) }
            if let look = box.look { img = CraftPipeline.preview(look: look, on: img) }
            DispatchQueue.main.async { view.image = img }
        }
        do {
            try await controller.start()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func capture() {
        capturing = true
        withAnimation(.easeOut(duration: 0.08)) { flash = true }
        withAnimation(.easeIn(duration: 0.25).delay(0.08)) { flash = false }
        controller.capture { data in
            capturing = false
            guard let data else { error = "The photo couldn't be captured."; return }
            var doc = EditDocument()
            if let lookID { doc.look = LookSelection(id: lookID) }
            if let meta = try? store.createPhoto(data: data, document: doc) {
                controller.stop()
                onCapture(meta)
            }
        }
    }

    private func close() {
        controller.stop()
        onClose()
    }
}

/// The current look, readable from the camera queue.
nonisolated final class LookBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _look: Look?
    var look: Look? {
        get { lock.lock(); defer { lock.unlock() }; return _look }
        set { lock.lock(); _look = newValue; lock.unlock() }
    }
}
