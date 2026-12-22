//
//  ProjectStore.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Projects live in Application Support/Projects/<id>/: the original media, the edit
//  (edit.json), a summary (project.json) and a thumbnail. Nothing leaves the device.
//

import AVFoundation
import CraftKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

enum MediaKind: String, Codable {
    case photo, video
}

struct ProjectMeta: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: MediaKind
    var sourceFile: String
    var created = Date()
    var modified = Date()
    /// Seconds, for videos.
    var duration: Double?
}

@Observable
final class ProjectStore {
    private(set) var projects: [ProjectMeta] = []
    /// Bumped when a thumbnail is rewritten, so grids reload it.
    private(set) var thumbnailRevision: [UUID: Int] = [:]

    let root: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = support.appendingPathComponent("Projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        projects = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("project.json")) else { return nil }
            return try? decoder.decode(ProjectMeta.self, from: data)
        }
        .sorted { $0.modified > $1.modified }
    }

    // MARK: Paths

    func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func sourceURL(_ meta: ProjectMeta) -> URL { folder(meta.id).appendingPathComponent(meta.sourceFile) }
    func thumbnailURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("thumb.jpg") }
    private func documentURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("edit.json") }
    private func metaURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("project.json") }

    func meta(_ id: UUID) -> ProjectMeta? { projects.first { $0.id == id } }

    // MARK: Create

    /// A new photo project from image data (HEIC, JPEG, PNG… as delivered).
    func createPhoto(data: Data, document: EditDocument = EditDocument()) throws -> ProjectMeta {
        let ext: String = {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let type = CGImageSourceGetType(source) as String?,
                  let ext = UTType(type)?.preferredFilenameExtension else { return "jpg" }
            return ext
        }()
        var meta = ProjectMeta(kind: .photo, sourceFile: "source.\(ext)")
        try FileManager.default.createDirectory(at: folder(meta.id), withIntermediateDirectories: true)
        try data.write(to: sourceURL(meta))
        meta.modified = Date()
        try write(meta)
        save(document, for: meta.id, touch: false)
        projects.insert(meta, at: 0)
        return meta
    }

    /// A new video project; the file is copied in.
    func createVideo(from url: URL) async throws -> ProjectMeta {
        let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension.lowercased()
        var meta = ProjectMeta(kind: .video, sourceFile: "source.\(ext)")
        try FileManager.default.createDirectory(at: folder(meta.id), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: url, to: sourceURL(meta))
        let asset = AVURLAsset(url: sourceURL(meta))
        meta.duration = try? await asset.load(.duration).seconds
        try write(meta)
        save(EditDocument(), for: meta.id, touch: false)
        projects.insert(meta, at: 0)
        return meta
    }

    func duplicate(_ id: UUID) {
        guard let original = meta(id) else { return }
        var copy = original
        copy.id = UUID()
        copy.created = Date()
        copy.modified = Date()
        do {
            try FileManager.default.copyItem(at: folder(id), to: folder(copy.id))
            try write(copy)
            projects.insert(copy, at: 0)
        } catch {
            try? FileManager.default.removeItem(at: folder(copy.id))
        }
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(id))
        projects.removeAll { $0.id == id }
    }

    // MARK: Documents

    func loadDocument(_ id: UUID) -> EditDocument {
        guard let data = try? Data(contentsOf: documentURL(id)),
              let doc = try? JSONDecoder().decode(EditDocument.self, from: data) else { return EditDocument() }
        return doc
    }

    func save(_ doc: EditDocument, for id: UUID, touch: Bool = true) {
        guard let data = try? JSONEncoder().encode(doc) else { return }
        try? data.write(to: documentURL(id), options: .atomic)
        if touch, let index = projects.firstIndex(where: { $0.id == id }) {
            projects[index].modified = Date()
            try? write(projects[index])
            let meta = projects.remove(at: index)
            projects.insert(meta, at: 0)
        }
    }

    func saveThumbnail(_ jpeg: Data, for id: UUID) {
        try? jpeg.write(to: thumbnailURL(id), options: .atomic)
        thumbnailRevision[id, default: 0] += 1
    }

    private func write(_ meta: ProjectMeta) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        try encoder.encode(meta).write(to: metaURL(meta.id), options: .atomic)
    }
}
