//
//  HomeView.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import CoreTransferable
import CraftKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A video picked from Photos, copied to a temporary file.
struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Imports", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = dir.appendingPathComponent("\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

struct HomeView: View {
    @Environment(ProjectStore.self) private var store
    var open: (ProjectMeta) -> Void
    var openCamera: () -> Void

    @State private var photoItem: PhotosPickerItem?
    @State private var videoItem: PhotosPickerItem?
    @State private var importing = false
    @State private var error: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                createRow
                projects
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .overlay {
            if importing {
                ZStack {
                    Color.black.opacity(0.5).ignoresSafeArea()
                    ProgressView("Importing…").tint(.white).padding(24).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .onChange(of: photoItem) { _, item in if let item { Task { await importPhoto(item) } } }
        .onChange(of: videoItem) { _, item in if let item { Task { await importVideo(item) } } }
        .alert("Couldn't open that", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Lumicraft")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.gradient)
            Spacer()
            Text("\(store.projects.count) projects")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.top, 12)
    }

    private var createRow: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                CreateCard(title: "Photo", subtitle: "Edit a photo", symbol: "photo.on.rectangle.angled", highlighted: true)
            }
            PhotosPicker(selection: $videoItem, matching: .videos, photoLibrary: .shared()) {
                CreateCard(title: "Video", subtitle: "Edit a clip", symbol: "film.stack", highlighted: false)
            }
            Button(action: openCamera) {
                CreateCard(title: "Camera", subtitle: "Shoot with a look", symbol: "camera.aperture", highlighted: false)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var projects: some View {
        Text("Projects").font(.system(size: 20, weight: .bold))
        if store.projects.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "sparkles.rectangle.stack").font(.system(size: 34)).foregroundStyle(Theme.gradient)
                Text("Your edits will show up here").font(.system(size: 15, weight: .semibold))
                Text("Pick a photo or a video to start. Everything is saved as you go, and you can always change it later.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
            .cardBackground(18)
        } else {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(store.projects) { meta in
                    Button { open(meta) } label: {
                        ProjectCell(meta: meta, revision: store.thumbnailRevision[meta.id] ?? 0)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicate(meta.id) }
                        Button("Delete", systemImage: "trash", role: .destructive) { store.delete(meta.id) }
                    }
                }
            }
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        let picked = ContinuousClock.now
        importing = true
        defer { importing = false; photoItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
            let meta = try store.createPhoto(data: data)
            await waitForPickerToClose(since: picked)
            open(meta)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func importVideo(_ item: PhotosPickerItem) async {
        let picked = ContinuousClock.now
        importing = true
        defer { importing = false; videoItem = nil }
        do {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw CocoaError(.fileReadCorruptFile) }
            defer { try? FileManager.default.removeItem(at: movie.url) }
            let meta = try await store.createVideo(from: movie.url)
            await waitForPickerToClose(since: picked)
            open(meta)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The picker sheet is still closing when its selection arrives. Presenting the editor during
/// that animation can leave the editor without safe-area insets, so let it finish first.
@MainActor
private func waitForPickerToClose(since picked: ContinuousClock.Instant) async {
    let settle = Duration.milliseconds(650)
    let elapsed = ContinuousClock.now - picked
    if elapsed < settle { try? await Task.sleep(for: settle - elapsed) }
}

private struct CreateCard: View {
    let title: String
    let subtitle: String
    let symbol: String
    let highlighted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 42, height: 42)
                .background(highlighted ? AnyShapeStyle(Color.white.opacity(0.22)) : AnyShapeStyle(Theme.gradient),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Spacer(minLength: 0)
            Text(title).font(.system(size: 16, weight: .bold))
            Text(subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 136, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(highlighted ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.card))
        }
        .foregroundStyle(.white)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct ProjectCell: View {
    @Environment(ProjectStore.self) private var store
    let meta: ProjectMeta
    let revision: Int
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(0.8, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Theme.card.overlay(Image(systemName: meta.kind == .video ? "film" : "photo").foregroundStyle(Theme.tertiaryText))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .bottomLeading) {
                if meta.kind == .video {
                    Label(duration, systemImage: "play.fill")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(6)
                }
            }
            .task(id: revision) {
                let url = store.thumbnailURL(meta.id)
                image = await Task.detached(priority: .utility) { UIImage(contentsOfFile: url.path) }.value
            }
    }

    private var duration: String {
        let s = Int((meta.duration ?? 0).rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
