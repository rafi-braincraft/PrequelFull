//
//  DebugLaunch.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Debug-only launch arguments to open the editor in a known state (screenshots, device checks):
//
//    -CraftDemoImage photo.jpg         absolute path, or a file in Documents (reuses one demo project)
//    -CraftDemoVideo clip.mov          same, for a video
//    -CraftDemoLook film.amber         -CraftDemoLookAmount 0.8
//    -CraftDemoEffects "sparkle:0.8:2,vhs:0.5"     kind:amount[:variant]
//    -CraftDemoTune "contrast=0.3,hsl.hue.0=0.5"
//    -CraftDemoBeauty "smooth=0.7,slim=0.4"
//    -CraftDemoAdjust "mist=0.5"
//    -CraftDemoCanvas "fit:story" | "crop:square" | "turn"
//    -CraftDemoText "Hello"            -CraftDemoSticker "✨"
//    -CraftDemoTab effects             -CraftDemoCamera YES
//    -CraftDemoAutoExport YES          render, copy to Documents/debug-export.*, log timings
//    -CraftDemoSnapshot 4              after N s, save the preview render to Documents/preview.jpg
//    -CraftDemoSheetRace YES           open the editor while a sheet is closing (as after the photo picker)
//    -CraftNoSafeAreaFallback YES      turn off the editor's safe-area fallback
//    -CraftDemoWindowSnapshot 5        after N s, save the whole window to Documents/window.png
//

#if DEBUG
import AdjustKit
import CraftKit
import Foundation
import UIKit

@MainActor
enum DebugLaunch {
    private static let defaults = UserDefaults.standard
    private static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    static func run(store: ProjectStore, open: (ProjectMeta) -> EditorSession, openCamera: () -> Void,
                    showSheet: (Bool) -> Void) async {
        if defaults.bool(forKey: "CraftDemoCamera") { openCamera(); return }
        guard let meta = await demoProject(store: store) else { return }
        if defaults.bool(forKey: "CraftDemoSheetRace") {
            showSheet(true)
            try? await Task.sleep(for: .seconds(1.2))
            showSheet(false)
            try? await Task.sleep(for: .milliseconds(60))
        }
        let session = open(meta)
        // Reset the demo project so each launch starts from the arguments.
        while session.isLoading && session.loadError == nil { try? await Task.sleep(for: .milliseconds(50)) }
        session.applyDebug { doc in
            let trim = doc.trim
            doc = EditDocument()
            doc.trim = trim
            apply(to: &doc, size: session.preview?.extent.size ?? .zero)
        }
        if let tab = defaults.string(forKey: "CraftDemoTab").flatMap(EditorTab.init(rawValue:)) { session.tab = tab }
        if let first = session.doc.overlays.first { session.selectedOverlay = first.id }
        print("[CraftDemo] opened \(meta.kind.rawValue) \(meta.id) doc look=\(session.doc.look?.id ?? "-") effects=\(session.doc.effects.map(\.kind.rawValue))")

        await session.waitForAnalysis()
        print("[CraftDemo] faces=\(session.faces?.faces.count ?? -1) subject=\(session.adjustAnalysis?.subjectSource.rawValue ?? "-")")

        let windowDelay = defaults.double(forKey: "CraftDemoWindowSnapshot")
        if windowDelay > 0 {
            Task {
                try? await Task.sleep(for: .seconds(windowDelay))
                saveWindow()
            }
        }

        let snapshotDelay = defaults.double(forKey: "CraftDemoSnapshot")
        if snapshotDelay > 0 {
            try? await Task.sleep(for: .seconds(snapshotDelay))
            savePreview(session)
        }
        if defaults.bool(forKey: "CraftDemoAutoExport") { await autoExport(session) }
    }

    private static func demoProject(store: ProjectStore) async -> ProjectMeta? {
        let isVideo = defaults.string(forKey: "CraftDemoVideo") != nil
        guard let path = defaults.string(forKey: isVideo ? "CraftDemoVideo" : "CraftDemoImage"), !path.isEmpty else { return nil }
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : documents.appendingPathComponent(path)
        let key = "CraftDemoProject.\(path)"
        if let id = defaults.string(forKey: key).flatMap(UUID.init(uuidString:)), let meta = store.meta(id) { return meta }
        do {
            let meta = isVideo ? try await store.createVideo(from: url) : try store.createPhoto(data: Data(contentsOf: url))
            defaults.set(meta.id.uuidString, forKey: key)
            return meta
        } catch {
            print("[CraftDemo] can't open \(url.path): \(error)")
            return nil
        }
    }

    private static func pairs(_ key: String) -> [(String, Double)] {
        (defaults.string(forKey: key) ?? "").split(separator: ",").compactMap { pair in
            let parts = pair.split(separator: "=")
            guard parts.count == 2, let v = Double(parts[1]) else { return nil }
            return (parts[0].trimmingCharacters(in: .whitespaces), v)
        }
    }

    private static func apply(to doc: inout EditDocument, size: CGSize) {
        if let look = defaults.string(forKey: "CraftDemoLook") {
            let amount = defaults.object(forKey: "CraftDemoLookAmount") as? Double ?? 1
            doc.look = LookSelection(id: look, amount: amount)
        }
        for spec in (defaults.string(forKey: "CraftDemoEffects") ?? "").split(separator: ",") {
            let parts = spec.split(separator: ":")
            guard let kind = parts.first.flatMap({ EffectKind(rawValue: String($0)) }) else { continue }
            let amount = parts.count > 1 ? Double(parts[1]) : nil
            let variant = parts.count > 2 ? Int(parts[2]) ?? 0 : 0
            doc.effects.append(EffectInstance(kind: kind, amount: amount, variant: variant, seed: 7))
        }
        for (name, v) in pairs("CraftDemoTune") {
            if name.hasPrefix("hsl.") {
                let p = name.split(separator: ".")
                guard p.count == 3, let i = Int(p[2]), (0..<8).contains(i) else { continue }
                switch p[1] {
                case "hue": doc.tune.hsl.hue[i] = v
                case "sat": doc.tune.hsl.saturation[i] = v
                default: doc.tune.hsl.luminance[i] = v
                }
            } else if let tool = TuneTool(rawValue: name) { doc.tune[tool] = v }
        }
        for (name, v) in pairs("CraftDemoBeauty") { if let tool = BeautyTool(rawValue: name) { doc.beauty[tool] = v } }
        for (name, v) in pairs("CraftDemoAdjust") { if let tool = AdjustTool(rawValue: name) { doc.adjust[tool] = v } }
        if let canvas = defaults.string(forKey: "CraftDemoCanvas") {
            let p = canvas.split(separator: ":").map(String.init)
            if p.first == "turn" { doc.canvas.quarterTurns = 1 }
            if p.count == 2, let preset = AspectPreset(rawValue: p[1]) {
                doc.canvas.aspect = preset
                if p[0] == "fit" { doc.canvas.mode = .fit } else {
                    doc.canvas.crop = CanvasSettings.centeredCrop(ratio: preset.ratio, in: doc.canvas.orientedSize(for: size))
                }
            }
        }
        if let text = defaults.string(forKey: "CraftDemoText") {
            var item = OverlayItem(kind: .text, text: text)
            item.center = CGPoint(x: 0.5, y: 0.82)
            item.style = .neon
            item.color = RGBAColor(0.75, 0.55, 1)
            item.font = .futura
            doc.overlays.append(item)
        }
        if let sticker = defaults.string(forKey: "CraftDemoSticker") {
            var item = OverlayItem(kind: .sticker, text: sticker)
            item.center = CGPoint(x: 0.78, y: 0.2)
            item.rotation = 0.2
            doc.overlays.append(item)
        }
    }

    /// The key window as drawn (the Metal stage may come out black; this is for layout).
    private static func saveWindow() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let url = documents.appendingPathComponent("window.png")
        try? image.pngData()?.write(to: url)
        print("[CraftDemo] window \(window.bounds.size) safeArea \(window.safeAreaInsets) -> \(url.lastPathComponent)")
    }

    private static func savePreview(_ session: EditorSession) {
        guard let image = session.displayImage(), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        var out = image
        if !session.doc.overlays.isEmpty, let overlay = session.overlayImage(size: image.extent.size) {
            out = CIImage(cgImage: overlay).resized(toFit: image.extent.size).composited(over: image)
        }
        let url = documents.appendingPathComponent("preview.jpg")
        try? AdjustRenderer.shared.exportContext.writeJPEGRepresentation(of: out, to: url, colorSpace: space, options: [:])
        print("[CraftDemo] preview \(Int(out.extent.width))×\(Int(out.extent.height)) → \(url.lastPathComponent)")
    }

    private static func autoExport(_ session: EditorSession) async {
        let model = ExportModel(session: session)
        let formats: [ExportFormat] = session.isVideo ? [.jpeg] : ExportFormat.available
        for format in formats {
            model.photoOptions.format = format
            let start = Date()
            guard let url = await model.render() else {
                print("[CraftDemo] export failed: \(model.status)")
                continue
            }
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let copy = documents.appendingPathComponent("debug-export.\(url.pathExtension)")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: url, to: copy)
            let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            print("[CraftDemo] export \(session.isVideo ? "video" : format.title) \(model.sizeDescription) \(bytes) bytes in \(ms) ms")
        }
    }
}
#endif
