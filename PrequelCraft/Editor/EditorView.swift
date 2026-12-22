//
//  EditorView.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import AdjustKit
import CraftKit
import SwiftUI

/// Top bar, stage, the active tool's panel and the tool tabs.
struct EditorView: View {
    @Bindable var session: EditorSession
    var onClose: () -> Void

    @State private var editingText: UUID?
    @State private var exporting = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            PreviewStage(session: session, onEditText: { editingText = $0 })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomTrailing) { compareButton }
            panel
                .frame(height: 236)
                .frame(maxWidth: .infinity)
                .background(Theme.panel)
            tabBar
                .background(Theme.panel.ignoresSafeArea(edges: .bottom))
        }
        .safeAreaFallback(bottomFill: Theme.panel)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task { await session.load() }
        .fullScreenCover(item: Binding(get: { editingText.map(TextEditID.init) }, set: { editingText = $0?.id })) { edit in
            TextEditorSheet(session: session, id: edit.id)
        }
        .sheet(isPresented: $exporting) {
            ExportSheet(model: ExportModel(session: session))
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: session.tab) { _, tab in
            if tab != .text && tab != .stickers { session.selectedOverlay = nil }
        }
    }

    private var topBar: some View {
        HStack(spacing: 6) {
            Button { session.close(); onClose() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel("Close")
            Spacer()
            Button { session.undo() } label: {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40)
            }
            .disabled(!session.canUndo)
            .accessibilityLabel("Undo")
            Button { session.redo() } label: {
                Image(systemName: "arrow.uturn.forward").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40)
            }
            .disabled(!session.canRedo)
            .accessibilityLabel("Redo")
            Spacer()
            Button { session.playback?.pause(); exporting = true } label: {
                Text("Save")
                    .font(.system(size: 15, weight: .bold))
                    .padding(.horizontal, 18)
                    .frame(height: 34)
                    .background(Theme.gradient, in: Capsule())
            }
            .disabled(session.isLoading)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .frame(height: 50)
    }

    private var compareButton: some View {
        Image(systemName: "square.split.2x1")
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 38, height: 38)
            .background(.ultraThinMaterial, in: Circle())
            .padding(12)
            .opacity(session.doc.hasChanges ? 1 : 0)
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 60, perform: {}, onPressingChanged: { pressing in
                session.isComparing = pressing
            })
            .accessibilityLabel("Hold to compare with the original")
    }

    @ViewBuilder
    private var panel: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            switch session.tab {
            case .looks: LooksPanel(session: session)
            case .effects: EffectsPanel(session: session)
            case .tune: TunePanel(session: session)
            case .adjust: AdjustToolsPanel(session: session)
            case .beauty: BeautyPanel(session: session)
            case .canvas: CanvasPanel(session: session)
            case .text: TextPanel(session: session, onEdit: { editingText = $0 })
            case .stickers: StickersPanel(session: session)
            case .presets: PresetsPanel(session: session)
            case .trim: TrimPanel(session: session)
            }
            Spacer(minLength: 0)
        }
        .animation(.easeOut(duration: 0.15), value: session.tab)
    }

    private var tabBar: some View {
        CenteringScroll(selection: session.tab, spacing: 4) {
            ForEach(EditorTab.tabs(isVideo: session.isVideo)) { tab in
                Button { session.tab = tab } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.symbol).font(.system(size: 18, weight: .medium)).frame(height: 22)
                        Text(tab.title).font(.system(size: 10, weight: .semibold))
                    }
                    .frame(width: 62, height: 52)
                    .foregroundStyle(session.tab == tab ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.white.opacity(0.6)))
                    .overlay(alignment: .top) {
                        if isUsed(tab) { Circle().fill(Theme.accent).frame(width: 4, height: 4).offset(x: 14, y: 2) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .id(tab)
                .accessibilityAddTraits(session.tab == tab ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
    }

    private func isUsed(_ tab: EditorTab) -> Bool {
        let d = session.doc
        switch tab {
        case .looks: return d.look != nil
        case .effects: return !d.effects.isEmpty
        case .tune: return !d.tune.isNeutral
        case .adjust: return d.adjust.hasChanges
        case .beauty: return d.beauty.hasChanges
        case .canvas: return !d.canvas.isIdentity
        case .text: return d.overlays.contains { $0.kind == .text }
        case .stickers: return d.overlays.contains { $0.kind == .sticker }
        case .presets: return false
        case .trim: return d.trim != nil || d.muted
        }
    }
}

private struct TextEditID: Identifiable {
    let id: UUID
}
