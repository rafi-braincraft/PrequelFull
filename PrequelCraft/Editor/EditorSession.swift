//
//  EditorSession.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  One open project: the document with undo/redo and autosave, the decoded media, face and
//  subject analysis, and the preview. The preview view is owned here so video frames and
//  edits reach the GPU without going through SwiftUI.
//

import AVFoundation
import AdjustKit
import CoreImage
import CraftKit
import Foundation
import ImageIO
import Observation
import UIKit

enum EditorTab: String, CaseIterable, Identifiable {
    case looks, effects, tune, adjust, beauty, canvas, text, stickers, presets, trim

    var id: String { rawValue }

    var title: String {
        switch self {
        case .looks: "Looks"
        case .effects: "Effects"
        case .tune: "Tune"
        case .adjust: "Adjust"
        case .beauty: "Beauty"
        case .canvas: "Canvas"
        case .text: "Text"
        case .stickers: "Stickers"
        case .presets: "Presets"
        case .trim: "Trim"
        }
    }

    var symbol: String {
        switch self {
        case .looks: "camera.filters"
        case .effects: "sparkles"
        case .tune: "slider.horizontal.3"
        case .adjust: "dial.medium"
        case .beauty: "face.smiling"
        case .canvas: "crop.rotate"
        case .text: "textformat"
        case .stickers: "face.dashed"
        case .presets: "square.stack.3d.up"
        case .trim: "timeline.selection"
        }
    }

    static func tabs(isVideo: Bool) -> [EditorTab] {
        isVideo ? [.trim, .looks, .effects, .tune, .adjust, .canvas, .text, .stickers, .presets]
                : [.looks, .effects, .tune, .adjust, .beauty, .canvas, .text, .stickers, .presets]
    }
}

@Observable
final class EditorSession: Identifiable {
    let meta: ProjectMeta
    @ObservationIgnored let store: ProjectStore
    var id: UUID { meta.id }
    var isVideo: Bool { meta.kind == .video }

    // MARK: State

    private(set) var doc: EditDocument {
        didSet { if doc != oldValue { documentChanged(from: oldValue) } }
    }
    private(set) var isLoading = true
    private(set) var loadError: String?
    /// The photo proxy, or the latest video frame (upright, preview-sized). Not observed:
    /// video frames arrive every display refresh and only reach the Metal view.
    @ObservationIgnored private(set) var preview: CIImage? { didSet { previewChanged() } }
    /// Size of `preview`, observed (it changes once, when the media loads).
    private(set) var previewSize: CGSize = .zero
    /// A small square crop used for look/effect thumbnails.
    private(set) var thumbnailBase: CIImage?
    private(set) var source: AdjustSource?
    private(set) var adjustAnalysis: AdjustAnalysis? { didSet { refreshPreview() } }
    private(set) var faces: FaceAnalysis? { didSet { refreshPreview() } }
    private(set) var isAnalyzing = false
    private(set) var playback: VideoPlayback?
    private(set) var asset: AVURLAsset?

    var tab: EditorTab { didSet { refreshPreview() } }
    var isComparing = false { didSet { refreshPreview() } }
    var selectedOverlay: UUID?
    var selectedEffect: UUID?
    var selectedTune: TuneTool = .exposure
    var selectedBeauty: BeautyTool = .smooth
    var selectedAdjustGroup: AdjustGroup = .blur
    var selectedAdjustTool: AdjustTool = .mist
    var lookCategory: LookCategory = .film
    var effectCategory: EffectCategory = .light

    /// Rendered thumbnails, by look/effect id.
    private(set) var lookThumbnails: [String: CGImage] = [:]
    private(set) var effectThumbnails: [String: CGImage] = [:]

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    @ObservationIgnored let previewView = AdjustPreviewView()
    @ObservationIgnored private var undoStack: [EditDocument] = []
    @ObservationIgnored private var redoStack: [EditDocument] = []
    @ObservationIgnored private var editStart: EditDocument?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var frameTime: Double = 0

    static let previewMaxPixelSize = 1600

    init(meta: ProjectMeta, store: ProjectStore) {
        self.meta = meta
        self.store = store
        doc = store.loadDocument(meta.id)
        tab = meta.kind == .video ? .trim : .looks
        previewView.backgroundColor = .black
        // Open the panels on what's already applied.
        if let look = doc.look.flatMap({ LookLibrary.look(id: $0.id) }) { lookCategory = look.category }
        if let fx = doc.effects.last { effectCategory = fx.kind.category; selectedEffect = fx.id }
    }

    // MARK: Loading

    func load() async {
        let url = store.sourceURL(meta)
        if isVideo { await loadVideo(url) } else { await loadPhoto(url) }
    }

    private func loadPhoto(_ url: URL) async {
        let max = Self.previewMaxPixelSize
        let result = await Task.detached(priority: .userInitiated) { () -> Result<(AdjustSource, CIImage, CIImage), Error> in
            Result {
                let source = try AdjustSource(contentsOf: url)
                let proxy = try source.image(maxPixelSize: max)
                return (source, proxy, Self.squareThumbnail(proxy))
            }
        }.value
        switch result {
        case .failure(let error):
            loadError = error.localizedDescription
        case .success(let (source, proxy, thumb)):
            self.source = source
            thumbnailBase = thumb
            preview = proxy
            isLoading = false
            analyze(proxy, source: source)
            renderThumbnails()
        }
    }

    private func loadVideo(_ url: URL) async {
        let asset = AVURLAsset(url: url)
        do {
            let info = try await VideoInfo.load(asset)
            self.asset = asset
            let playback = VideoPlayback(url: url, info: info)
            playback.trim = doc.trim
            playback.player.isMuted = doc.muted
            playback.onFrame = { [weak self] frame, time in
                guard let self else { return }
                self.frameTime = time
                if self.thumbnailBase == nil {
                    self.thumbnailBase = Self.squareThumbnail(frame)
                    self.renderThumbnails()
                }
                self.preview = frame
            }
            self.playback = playback
            playback.start()
            isLoading = false
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Subject/depth for Adjust and faces for Beauty, in the background.
    private func analyze(_ proxy: CIImage, source: AdjustSource) {
        isAnalyzing = true
        Task {
            async let facesResult = Task.detached(priority: .userInitiated) { FaceAnalysis.detect(in: proxy) }.value
            async let adjustResult = Task.detached(priority: .utility) { AdjustAnalyzer.analyze(proxy, source: source) }.value
            faces = await facesResult
            adjustAnalysis = await adjustResult
            isAnalyzing = false
        }
    }

    func close() {
        playback?.stop()
        saveTask?.cancel()
        store.save(doc, for: meta.id, touch: doc.hasChanges || canUndo)
        writeThumbnail()
    }

    // MARK: Preview

    /// What the stage shows. In Canvas (crop) the photo is shown uncropped under the crop box.
    var showsCropBox: Bool { tab == .canvas && doc.canvas.mode == .crop && !isComparing }

    func displayImage() -> CIImage? {
        guard let preview else { return nil }
        if isComparing { return preview }
        let context = RenderContext(adjustAnalysis: adjustAnalysis, faces: faces, time: isVideo ? frameTime : 0)
        if showsCropBox {
            return CanvasRenderer.oriented(CraftPipeline.develop(doc, image: preview, context: context), doc.canvas)
        }
        return CraftPipeline.render(doc, image: preview, context: context)
    }

    /// Size of `displayImage()` (for laying out overlays and the crop box).
    var displaySize: CGSize {
        let size = previewSize
        guard size.width > 0, size.height > 0 else { return .zero }
        if isComparing { return size }
        if showsCropBox { return doc.canvas.orientedSize(for: size) }
        return CanvasRenderer.outputSize(doc.canvas, sourceSize: size)
    }

    private func refreshPreview() {
        previewView.image = displayImage()
    }

    private func previewChanged() {
        let size = preview?.extent.size ?? .zero
        if size != previewSize { previewSize = size }
        refreshPreview()
    }

    // MARK: Editing

    /// Wrap a continuous change (slider drag, gesture) so it becomes one undo step.
    func setEditing(_ editing: Bool) {
        if editing {
            if editStart == nil { editStart = doc }
        } else if let start = editStart {
            editStart = nil
            record(start)
        }
    }

    /// A live change during a drag (no undo step of its own).
    func live(_ change: (inout EditDocument) -> Void) {
        var copy = doc
        change(&copy)
        doc = copy
    }

    /// A discrete change: one undo step.
    func commit(_ change: (inout EditDocument) -> Void) {
        let before = doc
        var copy = doc
        change(&copy)
        doc = copy
        record(before)
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(doc)
        doc = previous
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(doc)
        doc = next
    }

    private func record(_ before: EditDocument) {
        guard before != doc else { return }
        undoStack.append(before)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func documentChanged(from old: EditDocument) {
        // Text and stickers are drawn by SwiftUI over the stage, and trim/mute only affect
        // playback: those edits don't need a new render.
        if !doc.rendersSameImage(as: old) { refreshPreview() }
        if let playback {
            playback.trim = doc.trim
            playback.player.isMuted = doc.muted
        }
        saveTask?.cancel()
        let doc = doc, id = meta.id, store = store
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            store.save(doc, for: id)
        }
    }

    // MARK: Helpers for panels

    func addEffect(_ kind: EffectKind) {
        if let existing = doc.effects.first(where: { $0.kind == kind }) {
            selectedEffect = existing.id
            return
        }
        let fx = EffectInstance(kind: kind)
        commit { $0.effects.append(fx) }
        selectedEffect = fx.id
    }

    func removeEffect(_ id: UUID) {
        commit { $0.effects.removeAll { $0.id == id } }
        if selectedEffect == id { selectedEffect = doc.effects.last?.id }
    }

    func addOverlay(_ item: OverlayItem) {
        commit { $0.overlays.append(item) }
        selectedOverlay = item.id
    }

    func removeOverlay(_ id: UUID) {
        commit { $0.overlays.removeAll { $0.id == id } }
        if selectedOverlay == id { selectedOverlay = nil }
    }

    func duplicateOverlay(_ id: UUID) {
        guard var copy = overlay(id) else { return }
        copy.id = UUID()
        copy.center = CGPoint(x: min(copy.center.x + 0.05, 1.05), y: min(copy.center.y + 0.05, 1.05))
        addOverlay(copy)
    }

    /// A finished move / pinch / twist, as one undo step.
    func transformOverlay(_ id: UUID, center: CGPoint, scale: Double, rotation: Double) {
        updateOverlay(id) {
            $0.center = CGPoint(x: min(max(center.x, -0.1), 1.1), y: min(max(center.y, -0.1), 1.1))
            $0.scale = scale
            $0.rotation = rotation
        }
    }

    func overlay(_ id: UUID?) -> OverlayItem? {
        guard let id else { return nil }
        return doc.overlays.first { $0.id == id }
    }

    func updateOverlay(_ id: UUID, live isLive: Bool = false, _ change: (inout OverlayItem) -> Void) {
        let body: (inout EditDocument) -> Void = { doc in
            if let i = doc.overlays.firstIndex(where: { $0.id == id }) { change(&doc.overlays[i]) }
        }
        if isLive { live(body) } else { commit(body) }
    }

    /// The Adjust tool's focus point: a tap on the photo (normalized, top-left origin).
    func setFocusPoint(_ point: CGPoint) {
        commit {
            $0.adjust.focusPoint = point
            if $0.adjust[.blurAmount] == 0 { $0.adjust[.blurAmount] = 0.5 }
        }
    }

    // MARK: Thumbnails

    nonisolated private static func squareThumbnail(_ image: CIImage) -> CIImage {
        let e = image.extent
        let side = min(e.width, e.height)
        // Portraits: keep the upper part (faces); landscapes: the centre.
        let y = e.height > e.width ? e.minY + (e.height - side) * 0.7 : e.minY
        let x = e.minX + (e.width - side) / 2
        let square = image.cropped(to: CGRect(x: x, y: y, width: side, height: side))
            .transformed(by: CGAffineTransform(translationX: -x, y: -y))
        let s = 200 / side
        return square.transformed(by: CGAffineTransform(scaleX: s, y: s))
            .cropped(to: CGRect(x: 0, y: 0, width: 200, height: 200))
    }

    private func renderThumbnails() {
        guard let base = thumbnailBase else { return }
        Task {
            let (looks, effects) = await Task.detached(priority: .utility) { () -> ([String: CGImage], [String: CGImage]) in
                let context = AdjustRenderer.shared.exportContext
                let space = CGColorSpace(name: CGColorSpace.sRGB)
                var looks: [String: CGImage] = [:]
                if let cg = context.createCGImage(base, from: base.extent, format: .RGBA8, colorSpace: space) { looks["none"] = cg }
                for look in LookLibrary.all {
                    let img = CraftPipeline.preview(look: look, on: base)
                    looks[look.id] = context.createCGImage(img, from: base.extent, format: .RGBA8, colorSpace: space)
                }
                var effects: [String: CGImage] = [:]
                for kind in EffectKind.allCases {
                    let fx = EffectInstance(kind: kind, amount: kind == .mirror ? 0 : 0.85, variant: kind == .mirror ? 3 : 0, seed: 4)
                    let img = CraftPipeline.preview(effect: fx, on: base, time: 0.8)
                    effects[kind.rawValue] = context.createCGImage(img, from: base.extent, format: .RGBA8, colorSpace: space)
                }
                return (looks, effects)
            }.value
            lookThumbnails = looks
            effectThumbnails = effects
        }
    }

    /// Project thumbnail for the home grid (with text and stickers).
    private func writeThumbnail() {
        guard let preview else { return }
        let context = RenderContext(adjustAnalysis: adjustAnalysis, faces: faces, time: frameTime)
        var image = CraftPipeline.render(doc, image: preview, context: context)
        let size = image.extent.size
        let s = 480 / max(size.width, size.height)
        let target = CGSize(width: (size.width * s).rounded(), height: (size.height * s).rounded())
        if !doc.overlays.isEmpty, let overlay = OverlayRasterizer.render(doc.overlays, size: target) {
            image = CIImage(cgImage: overlay).resized(toFit: size).composited(over: image)
        }
        image = image.transformed(by: CGAffineTransform(scaleX: s, y: s))
        let store = store, id = meta.id
        Task.detached(priority: .utility) {
            let context = AdjustRenderer.shared.exportContext
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let data = context.jpegRepresentation(of: image, colorSpace: space,
                                                        options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.8])
            else { return }
            await MainActor.run { store.saveThumbnail(data, for: id) }
        }
    }

    // MARK: Export

    /// Text and stickers drawn for an output of `size` pixels.
    func overlayImage(size: CGSize) -> CGImage? {
        guard !doc.overlays.isEmpty else { return nil }
        let long = max(size.width, size.height)
        let s = min(1, 4096 / long)
        return OverlayRasterizer.render(doc.overlays, size: CGSize(width: (size.width * s).rounded(), height: (size.height * s).rounded()))
    }

    #if DEBUG
    func applyDebug(_ change: (inout EditDocument) -> Void) { commit(change) }

    func waitForAnalysis() async {
        while isLoading || isAnalyzing { try? await Task.sleep(for: .milliseconds(50)) }
    }
    #endif
}

private extension EditDocument {
    /// Whether the rendered photo/frame is the same (overlays, trim and mute aside).
    func rendersSameImage(as other: EditDocument) -> Bool {
        look == other.look && effects == other.effects && tune == other.tune
            && adjust == other.adjust && beauty == other.beauty && canvas == other.canvas
    }
}

extension CIImage {
    /// Scaled to exactly `size`, origin (0, 0).
    func resized(toFit size: CGSize) -> CIImage {
        let e = extent
        guard e.width > 0, e.height > 0 else { return self }
        return transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
            .transformed(by: CGAffineTransform(scaleX: size.width / e.width, y: size.height / e.height))
    }
}
