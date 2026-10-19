import AppKit
import SwiftUI
import UniformTypeIdentifiers
import KasaneCore

/// 左サイドバー。サーフェス (手前が上) と素材ライブラリの一覧。
///
/// - サーフェスはドラッグで並べ替え、ダブルクリックで名前を編集、目のアイコンで表示切替。
/// - 素材はサーフェスの行へドラッグすると割り当てられる。未使用の素材は選んで Delete か、右クリックで外せる。
struct SidebarView: View {
    let observation: StateObservation

    /// 名前を編集中の面。Return キーか右クリックで入る (行のダブルクリックはドラッグ並べ替えを邪魔するので使わない)。
    @State private var renamingID: UUID?

    private var state: MappingState { observation.state }

    /// 出力のタブに合わせて、その出力に載る面だけを手前から並べる。
    private var displayedSurfaces: [Surface] {
        state.surfaces.filter { state.surface($0, appearsOn: state.editingOutputID) }.reversed()
    }

    private var editingOutputName: String? {
        state.editingOutputID.flatMap { observation.outputs.output(id: $0)?.name }
    }

    /// 面がどの出力に載るかの表示。出力が 1 つだけなら出さない。
    /// 「すべて」のタブでは出力名を、どの出力にも載る面は重なった四角のアイコンを出す。
    private func outputBadge(for surface: Surface) -> SurfaceRow.Badge? {
        guard observation.outputs.savedOutputs.count > 1 else { return nil }
        if let id = surface.outputID {
            // 出力のタブでは自明なので出さない
            guard state.editingOutputID == nil, let name = observation.outputs.output(id: id)?.name else { return nil }
            return .text(name)
        }
        return .allOutputs
    }

    var body: some View {
        let _ = observation.revision
        List(selection: selectionBinding) {
            Section {
                ForEach(displayedSurfaces) { surface in
                    SurfaceRow(surface: surface, state: state, renamingID: $renamingID, badge: outputBadge(for: surface))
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
                    if let name = editingOutputName {
                        Text("· \(name)")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    // 形を選んで追加。四角以外は四隅の枠の中を図形で切り抜く
                    Menu {
                        ForEach(KasaneDocument.SurfaceShapeChoice.allCases, id: \.self) { shape in
                            Button(shape.title) { shape.add(to: state) }
                            if shape == .hexagon { Divider() }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Add Surface")
                }
            }

            Section {
                ForEach(state.scenes) { scene in
                    SceneRow(
                        scene: scene,
                        state: state,
                        index: state.scenes.firstIndex(where: { $0.id == scene.id }) ?? 0,
                        isActive: state.activeSceneID == scene.id,
                        renamingID: $renamingID
                    )
                        .tag(scene.id)
                }
                if state.scenes.isEmpty {
                    Text("Save the current layout as a scene with +, then recall it with the number keys. Right-click a scene to set a fade time.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            } header: {
                HStack {
                    Text("Scenes")
                    Spacer()
                    Button {
                        state.captureScene()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.plain)
                    .help("Save Current Layout as Scene")
                }
            }

            Section {
                ForEach(state.sources) { source in
                    // 使い方は値で渡す (state は Observable でないので、渡す値が変わらないと行が描き直されない)
                    SourceRow(
                        source: source,
                        state: state,
                        usageCount: state.surfaces.filter { $0.sourceID == source.id }.count,
                        isUsed: state.isSourceUsed(source.id),
                        canRemove: state.canRemoveSource(source.id)
                    )
                        .tag(source.id)
                        .draggable(source.id.uuidString)
                }
            } header: {
                HStack {
                    Text("Sources")
                    Spacer()
                    Button {
                        PresetBrowserWindowController.shared.show()
                    } label: {
                        Image(systemName: "sparkles.rectangle.stack")
                    }
                    .buttonStyle(.plain)
                    .help("Browse Preset Visuals…")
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
        .onKeyPress(characters: .decimalDigits) { press in
            // 1〜9 でシーンを呼び出す (出力ペインでも同じ)
            guard let digit = press.characters.first?.wholeNumberValue, digit >= 1, state.scenes.indices.contains(digit - 1) else { return .ignored }
            state.applyScene(id: state.scenes[digit - 1].id)
            return .handled
        }
        .onDeleteCommand {
            // 素材の行を選んでいるときの Delete で、その素材をライブラリから外す (使用中なら何もしない)
            if let id = state.selectedLibrarySourceID {
                state.removeSource(id: id)
            }
        }
    }

    // MARK: - Selection

    /// ⌘クリック / Shift クリックで複数選択。素材の行を選ぶと素材が選択になり (Delete で外す)、面の選択はそのまま。シーンの行は選択に影響しない。
    private var selectionBinding: Binding<Set<UUID>> {
        Binding(
            // 素材の行を選んでいる間は、その素材だけを選択として見せる (Delete で外す対象)
            get: { state.selectedLibrarySourceID.map { [$0] } ?? state.selectedSurfaceIDs },
            set: { ids in
                let surfaceIDs = ids.filter { state.surface(id: $0) != nil }
                guard !surfaceIDs.isEmpty else {
                    if let sourceID = ids.first(where: { state.source(id: $0) != nil }) {
                        state.selectLibrarySource(sourceID)
                    }
                    return
                }
                let primary = state.selectedSurfaceID.flatMap { surfaceIDs.contains($0) ? $0 : nil }
                state.select(ids: surfaceIDs, primary: primary)
            }
        )
    }

    // MARK: - Reorder

    /// 表示は手前が上で、出力のタブで絞られている。動かした面を、表示上すぐ下 (奥側) の面の手前に入れる。
    private func moveSurfaces(from offsets: IndexSet, to destination: Int) {
        var displayed = displayedSurfaces
        guard let first = offsets.first, displayed.indices.contains(first) else { return }
        let moved = displayed[first]
        displayed.move(fromOffsets: offsets, toOffset: destination)
        guard let newPosition = displayed.firstIndex(where: { $0.id == moved.id }) else { return }
        let behind = displayed.indices.contains(newPosition + 1) ? displayed[newPosition + 1] : nil
        let others = state.surfaces.filter { $0.id != moved.id }
        let insertAt = behind.flatMap { b in others.firstIndex { $0.id == b.id } }.map { $0 + 1 } ?? 0
        state.move(surfaceID: moved.id, to: insertAt)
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
        case .generator: return "sparkles"
        case .shader: return "wand.and.rays"
        }
    }
}

// MARK: - Rows

private struct SurfaceRow: View {
    let surface: Surface
    let state: MappingState
    @Binding var renamingID: UUID?
    enum Badge {
        case text(String)
        case allOutputs
    }

    /// どの出力に載るか (出力が複数あるときだけ)。
    var badge: Badge? = nil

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
                    .layoutPriority(1)
            }

            Spacer()

            switch badge {
            case .text(let name):
                Text(name)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 80, alignment: .trailing)
                    .help(name)
            case .allOutputs:
                Image(systemName: "square.on.square")
                    .foregroundStyle(.tertiary)
                    .help("Shown on all outputs")
            case nil:
                EmptyView()
            }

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
    /// この素材を貼っている面の数。
    let usageCount: Int
    /// 面に貼られているか、シェーダーのエフェクトの入力に選ばれているか。
    let isUsed: Bool
    let canRemove: Bool

    @State private var thumbnail: NSImage?

    private var runtime: (any TextureSource)? { state.runtimeSource(for: source.id) }
    private var fileURL: URL? { (runtime as? FileBackedSource)?.url }
    /// 素材の実体が見つからない (ファイルが無い、Syphon サーバーやカメラが居ない)。
    private var isMissing: Bool {
        if case .testPattern = source.kind { return false }
        return runtime == nil
    }
    private var resolution: String? {
        if case .testPattern = source.kind { return nil }
        return runtime?.currentTexture().map { "\($0.width)×\($0.height)" }
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: SidebarView.icon(for: source.kind))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 36, height: 24)
            .background(Color.black.opacity(0.25))
            .clipShape(RoundedRectangle(cornerRadius: 3))

            VStack(alignment: .leading, spacing: 1) {
                Text(source.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let resolution {
                    Text(resolution)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if isMissing {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.yellow)
                    .help("Not found")
            } else if !isUsed {
                // シェーダーのエフェクトの入力にだけ使われている素材は「未使用」にしない (外せないので)
                Text("unused")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else if usageCount > 1 {
                Text("×\(usageCount)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .help("Used by \(usageCount) surfaces")
            }
        }
        .help(fileURL?.path ?? source.name)
        .task(id: fileURL) {
            // シェーダーはテキストなのでサムネイルにしない
            if case .shader = source.kind { return }
            guard let url = fileURL else { return }
            if let cached = ThumbnailStore.shared.cached(for: url) {
                thumbnail = cached
                return
            }
            thumbnail = await ThumbnailStore.shared.load(for: url)
        }
        .contextMenu {
            Button("Assign to Selected Surface") {
                state.assignSource(source.id, toSelectedSurface: ())
            }
            .disabled(state.selectedSurface == nil)
            Divider()
            Button("Remove from Library", role: .destructive) {
                state.removeSource(id: source.id)
            }
            .disabled(!canRemove)
            Button("Remove Unused Sources", role: .destructive) {
                state.removeUnusedSources()
            }
            .disabled(!state.hasRemovableSources)
        }
    }
}


/// シーンの行。クリックで適用、Return か右クリックで名前を変える。
private struct SceneRow: View {
    let scene: KasaneCore.Scene
    let state: MappingState
    let index: Int
    /// 最後に呼び出したシーン (state は参照なので、変化が子に伝わるよう値で受け取る)。
    let isActive: Bool
    @Binding var renamingID: UUID?

    @State private var draft = ""
    @FocusState private var isNameFocused: Bool

    private var isEditing: Bool { renamingID == scene.id }

    static let fadeChoices: [Double] = [0.5, 1, 2, 3, 5, 10]

    static func fadeLabel(_ seconds: Double) -> String {
        String(format: L("%@ s"), seconds.formatted(.number.precision(.fractionLength(0...1))))
    }

    var body: some View {
        HStack {
            Text(index < 9 ? "\(index + 1)" : "·")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .frame(width: 14)
            if isEditing {
                TextField("Name", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($isNameFocused)
                    .onSubmit { commitRename() }
                    .onChange(of: isNameFocused) { _, focused in
                        if !focused { commitRename() }
                    }
                    .onAppear {
                        draft = scene.name
                        isNameFocused = true
                    }
            } else {
                Text(scene.name)
                    .lineLimit(1)
                    .fontWeight(isActive ? .semibold : .regular)
            }
            Spacer()
            if scene.fadeDuration > 0 {
                Text(Self.fadeLabel(scene.fadeDuration))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .help("Fade time")
            }
            Button {
                state.applyScene(id: scene.id)
            } label: {
                Image(systemName: isActive ? "play.circle.fill" : "play.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(isActive ? Color.accentColor : .secondary)
            .help("Apply Scene")
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("Apply Scene") { state.applyScene(id: scene.id) }
            Button("Update Scene with Current Layout") { state.recaptureScene(id: scene.id) }
            Picker("Fade Time", selection: Binding(
                get: { scene.fadeDuration },
                set: { state.setSceneFadeDuration(id: scene.id, to: $0) }
            )) {
                Text("Cut (No Fade)").tag(0.0)
                ForEach(Self.fadeChoices, id: \.self) { seconds in
                    Text(Self.fadeLabel(seconds)).tag(seconds)
                }
            }
            Button("Rename") { renamingID = scene.id }
            Divider()
            Button("Delete Scene", role: .destructive) { state.deleteScene(id: scene.id) }
        }
    }

    private func commitRename() {
        defer {
            if renamingID == scene.id { renamingID = nil }
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.renameScene(id: scene.id, to: trimmed)
    }
}
