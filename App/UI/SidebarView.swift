import AppKit
import SwiftUI
import UniformTypeIdentifiers
import KasaneCore

/// 左サイドバー。サーフェス (手前が上) と素材ライブラリの一覧。
///
/// - サーフェスはドラッグで並べ替え、ダブルクリックで名前を編集、目のアイコンで表示切替。
/// - 素材はサーフェスの行へドラッグすると割り当てられる。未使用の素材は右クリックで外せる。
struct SidebarView: View {
    let observation: StateObservation

    /// 名前を編集中の面。Return キーか右クリックで入る (行のダブルクリックはドラッグ並べ替えを邪魔するので使わない)。
    @State private var renamingID: UUID?

    private var state: MappingState { observation.state }

    var body: some View {
        let _ = observation.revision
        List(selection: selectionBinding) {
            Section {
                ForEach(state.surfaces.reversed()) { surface in
                    SurfaceRow(surface: surface, state: state, renamingID: $renamingID)
                        .tag(surface.id)
                        .dropDestination(for: String.self) { items, _ in
                            assign(items, to: surface)
                        }
                }
                .onMove { offsets, destination in
                    moveSurfaces(from: offsets, to: destination)
                }
            } header: {
                HStack {
                    Text("Surfaces")
                    Spacer()
                    Button {
                        NSApp.sendAction(#selector(KasaneDocument.addSurface(_:)), to: nil, from: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.plain)
                    .help("Add Surface")
                }
            }

            Section {
                ForEach(state.sources) { source in
                    SourceRow(source: source, state: state)
                        .tag(source.id)
                        .draggable(source.id.uuidString)
                }
            } header: {
                HStack {
                    Text("Sources")
                    Spacer()
                    Button {
                        NSApp.sendAction(#selector(KasaneDocument.importMedia(_:)), to: nil, from: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.plain)
                    .help("Import Media…")
                }
            }
        }
        .listStyle(.sidebar)
        .onKeyPress(.return) {
            guard renamingID == nil, let id = state.selectedSurfaceID else { return .ignored }
            renamingID = id
            return .handled
        }
    }

    // MARK: - Selection

    private var selectionBinding: Binding<UUID?> {
        Binding(
            get: { state.selectedSurfaceID },
            set: { id in
                // 素材の行は選べないので、サーフェス以外は無視する
                if let id, state.surface(id: id) != nil {
                    state.select(id)
                }
            }
        )
    }

    // MARK: - Reorder

    /// 表示は手前が上なので、モデル (奥→手前) との添字を変換する。
    private func moveSurfaces(from offsets: IndexSet, to destination: Int) {
        var displayed = Array(state.surfaces.reversed())
        guard let first = offsets.first, displayed.indices.contains(first) else { return }
        let moved = displayed[first]
        displayed.move(fromOffsets: offsets, toOffset: destination)
        let modelOrder = Array(displayed.reversed())
        if let newIndex = modelOrder.firstIndex(where: { $0.id == moved.id }) {
            state.move(surfaceID: moved.id, to: newIndex)
        }
    }

    // MARK: - Drop

    private func assign(_ items: [String], to surface: Surface) -> Bool {
        guard let first = items.first, let sourceID = UUID(uuidString: first), state.source(id: sourceID) != nil else {
            return false
        }
        var updated = surface
        updated.sourceID = sourceID
        state.updateSurface(updated, undoingFrom: surface, actionName: L("Change Source"))
        state.select(surface.id)
        return true
    }

    static func icon(for kind: SourceKind) -> String {
        switch kind {
        case .testPattern: return "checkerboard.rectangle"
        case .image: return "photo"
        case .video: return "film"
        case .syphon: return "antenna.radiowaves.left.and.right"
        case .camera: return "camera"
        }
    }
}

// MARK: - Rows

private struct SurfaceRow: View {
    let surface: Surface
    let state: MappingState
    @Binding var renamingID: UUID?

    @State private var draft = ""
    @FocusState private var isNameFocused: Bool

    private var isEditing: Bool { renamingID == surface.id }

    var body: some View {
        HStack {
            Button {
                var updated = surface
                updated.isVisible.toggle()
                state.updateSurface(updated, undoingFrom: surface, actionName: surface.isVisible ? "Hide Surface" : "Show Surface")
            } label: {
                Image(systemName: surface.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(surface.isVisible ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .help(surface.isVisible ? "Hide" : "Show")

            Button {
                toggleLock()
            } label: {
                Image(systemName: surface.isLocked ? "lock.fill" : "lock.open")
                    .foregroundStyle(surface.isLocked ? .primary : .quaternary)
            }
            .buttonStyle(.plain)
            .help(surface.isLocked ? "Unlock" : "Lock")

            if isEditing {
                TextField("Name", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($isNameFocused)
                    .onSubmit { commitRename() }
                    .onChange(of: isNameFocused) { _, focused in
                        if !focused { commitRename() }
                    }
                    .onAppear {
                        draft = surface.name
                        isNameFocused = true
                    }
            } else {
                // 文字にジェスチャを付けるとドラッグ並べ替えが始まらないので、名前の編集は Return と右クリックから
                Text(surface.name)
                    .lineLimit(1)
                    .foregroundStyle(surface.isVisible ? .primary : .secondary)
            }

            Spacer()

            if let sourceID = surface.sourceID, let source = state.source(id: sourceID) {
                Image(systemName: SidebarView.icon(for: source.kind))
                    .foregroundStyle(.secondary)
                    .help(source.name)
            }
        }
        .contextMenu {
            Button("Rename") { renamingID = surface.id }
            Button(surface.isVisible ? "Hide" : "Show") {
                var updated = surface
                updated.isVisible.toggle()
                state.updateSurface(updated, undoingFrom: surface, actionName: surface.isVisible ? "Hide Surface" : "Show Surface")
            }
            Button(surface.isLocked ? "Unlock" : "Lock") { toggleLock() }
            Button("Duplicate") {
                state.select(surface.id)
                state.duplicateSelectedSurface()
            }
            Divider()
            Button("Delete", role: .destructive) {
                state.remove(surfaceID: surface.id)
            }
            .disabled(state.surfaces.count <= 1)
        }
    }

    private func toggleLock() {
        var updated = surface
        updated.isLocked.toggle()
        state.updateSurface(updated, undoingFrom: surface, actionName: surface.isLocked ? L("Unlock Surface") : L("Lock Surface"))
    }

    private func commitRename() {
        defer {
            if renamingID == surface.id { renamingID = nil }
            // 編集欄にフォーカスが残ると Edit > Undo が欄側の Undo を見てしまうので、ウィンドウに戻す
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != surface.name else { return }
        var updated = surface
        updated.name = trimmed
        state.updateSurface(updated, undoingFrom: surface, actionName: L("Rename Surface"))
    }
}

private struct SourceRow: View {
    let source: MediaSource
    let state: MappingState

    var body: some View {
        HStack {
            Label(source.name, systemImage: SidebarView.icon(for: source.kind))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if !state.isSourceUsed(source.id) {
                Text("unused")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .help(source.name)
        .contextMenu {
            Button("Assign to Selected Surface") {
                state.assignSource(source.id, toSelectedSurface: ())
            }
            .disabled(state.selectedSurface == nil)
            Divider()
            Button("Remove from Library", role: .destructive) {
                state.removeSource(id: source.id)
            }
            .disabled(!state.canRemoveSource(source.id))
        }
    }
}
