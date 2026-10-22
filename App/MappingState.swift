import Foundation
import Metal
import QuartzCore
import KasaneCore

/// 状態変化の通知を受け取る側。弱参照で保持されるので登録解除は不要。
@MainActor
protocol MappingStateObserver: AnyObject {
    /// 確定した変更。
    func mappingStateDidChange(_ state: MappingState)
    /// ドラッグ中などの一時的な変更 (毎イベント来る)。既定では確定と同じ扱い。
    /// 重い更新をする側 (SwiftUI、ウィンドウタイトル) はこれを間引くか無視する。
    func mappingStateDidPreview(_ state: MappingState)
    /// ライブ素材 (動画、カメラ、Syphon) が新しいフレームを出した。描画するビューだけが反応する。既定では何もしない。
    func mappingStateDidAdvanceFrame(_ state: MappingState)
}

extension MappingStateObserver {
    func mappingStateDidPreview(_ state: MappingState) {
        mappingStateDidChange(state)
    }

    func mappingStateDidAdvanceFrame(_ state: MappingState) {}
}

/// 1 つの書類の編集状態。サーフェス一覧、素材ライブラリ、選択を持つ。
///
/// サーフェスの編集は Undo に載せ、素材ライブラリへの追加は Undo に載せずに変更フラグだけ立てる。
@MainActor
final class MappingState {
    static let defaultQuad = Quad(
        p0: [-0.6, 0.6],
        p1: [0.6, 0.6],
        p2: [0.6, -0.6],
        p3: [-0.6, -0.6]
    )

    /// Undo の登録先。書類が持つ UndoManager を差し込む。
    weak var undoManager: UndoManager?
    /// Undo に載せない変更 (素材の追加など) が起きたときに呼ばれる。
    var onNonUndoableChange: (@MainActor () -> Void)?

    /// 描画順 (奥から手前)。保存時は添字を zIndex にする。
    private(set) var surfaces: [Surface] = []
    /// 素材ライブラリ。
    private(set) var sources: [MediaSource] = []
    private var runtimeSources: [UUID: any TextureSource] = [:]
    /// ライブラリから外した素材の実行時オブジェクト。Undo で戻せるように保持する。
    private var detachedRuntimes: [UUID: any TextureSource] = [:]
    private(set) var selectedSurfaceID: UUID?
    /// 複数選択。主選択 (`selectedSurfaceID`) を必ず含む。移動 / 微調整 / 削除は全部に効き、インスペクタとハンドルは主選択に効く。
    private(set) var selectedSurfaceIDs: Set<UUID> = []
    /// サイドバーの素材の一覧で選んでいる素材 (Delete で外す対象)。保存しない。面を選ぶと外れる。
    private(set) var selectedLibrarySourceID: UUID?

    private func setSelection(_ id: UUID?) {
        selectedSurfaceID = id
        selectedSurfaceIDs = id.map { [$0] } ?? []
    }

    /// マスクの編集状態。保存しない。
    struct MaskEditing: Equatable {
        var surfaceID: UUID
        var maskIndex: Int
        var selectedPoint: Int?
    }

    private(set) var maskEditing: MaskEditing? {
        didSet {
            if oldValue != maskEditing { notifyObservers() }
        }
    }

    private var maskTextureCache: [UUID: (masks: [SurfaceMask], texture: MTLTexture)] = [:]
    private var geometryCache: [UUID: SurfaceGeometry] = [:]

    /// 全ての出力を黒にする (本番中の緊急停止)。保存しない。
    var isBlackedOut = false {
        didSet {
            if oldValue != isBlackedOut { notifyObservers() }
        }
    }

    /// 素材の割り当てを保ったまま、全ての面をテストパターンで描く (位置合わせ用)。保存しない。
    var showsAlignmentPattern = false {
        didSet {
            if oldValue != showsAlignmentPattern { notifyObservers() }
        }
    }
    /// 位置合わせパターンの「動く線」の時刻。映像が止まっていないことを目で確かめるため。
    private(set) var alignmentPhase: Double = 0

    /// 出力ペインでフォーカス中のハンドル (四隅かメッシュの制御点の添字)。Tab で巡回し、矢印キーとインスペクタの座標欄が対象にする。保存しない。
    var focusedHandleIndex: Int? {
        didSet {
            if oldValue != focusedHandleIndex { notifyObservers() }
        }
    }

    /// 選択中の面のハンドル数の範囲に収まっていればその添字。
    var validFocusedHandleIndex: Int? {
        guard let index = focusedHandleIndex, let shape = selectedSurface?.shape,
              SurfaceOutline.handles(of: shape).indices.contains(index)
        else { return nil }
        return index
    }

    // MARK: - Scenes

    /// 名前付きのスナップショット。書類に保存する。
    private(set) var scenes: [Scene] = []

    func setScenes(_ scenes: [Scene]) {
        self.scenes = scenes
    }

    /// いまの面の状態をシーンとして保存する。フェード時間は直前のシーンに合わせる (一度決めれば以降も同じになる)。
    @discardableResult
    func captureScene(named name: String? = nil) -> Scene {
        let scene = Scene(
            name: name ?? String(format: L("Scene %lld"), scenes.count + 1),
            capturing: surfaces,
            fadeDuration: scenes.last?.fadeDuration ?? 0
        )
        insertScene(scene, at: scenes.count, actionName: L("Add Scene"))
        return scene
    }

    /// シーンをいまの状態で上書きする。
    func recaptureScene(id: UUID) {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return }
        var updated = scenes[index]
        updated.surfaces = Scene(name: updated.name, capturing: surfaces).surfaces
        replaceScene(at: index, with: updated, actionName: L("Update Scene"))
    }

    func renameScene(id: UUID, to name: String) {
        guard let index = scenes.firstIndex(where: { $0.id == id }), scenes[index].name != name else { return }
        var updated = scenes[index]
        updated.name = name
        replaceScene(at: index, with: updated, actionName: L("Rename Scene"))
    }

    /// シーンを呼び出すときのフェード時間 (秒)。
    func setSceneFadeDuration(id: UUID, to duration: Double) {
        guard let index = scenes.firstIndex(where: { $0.id == id }), scenes[index].fadeDuration != duration else { return }
        var updated = scenes[index]
        updated.fadeDuration = max(duration, 0)
        replaceScene(at: index, with: updated, actionName: L("Change Fade Time"))
    }

    func deleteScene(id: UUID) {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return }
        let scene = scenes[index]
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated { target.insertScene(scene, at: index, actionName: L("Delete Scene")) }
        }
        undoManager?.setActionName(L("Delete Scene"))
        scenes.remove(at: index)
        if activeSceneID == id {
            activeSceneID = nil
        }
        onNonUndoableChange?()
        notifyObservers()
    }

    /// 最後に呼び出したシーン。サイドバーと Web リモコンで印を付ける。保存しない。
    private(set) var activeSceneID: UUID?

    /// フェード中のシーンの切り替え。
    private struct SceneTransition {
        var sceneID: UUID
        /// 切り替え前の面 (Undo の戻り先)。
        var start: [Surface]
        var targets: [UUID: SceneSurfaceState]
        var startTime: CFTimeInterval
        var duration: Double
    }

    private var sceneTransition: SceneTransition?
    private var sceneTimer: Timer?

    /// シーンを適用する。フェード時間があれば、その秒数をかけて不透明度と形をなめらかに変える。
    /// 面ごとの変更は 1 つの Undo にまとめる (フェードは終わったときに確定する)。
    func applyScene(id: UUID) {
        guard let scene = scenes.first(where: { $0.id == id }) else { return }
        // 前のフェードが途中なら、いまの状態で確定してから次へ
        finishSceneTransition()
        activeSceneID = scene.id
        var targets: [UUID: SceneSurfaceState] = [:]
        for surface in surfaces {
            guard let saved = scene.state(for: surface), saved != SceneSurfaceState(surface) else { continue }
            targets[surface.id] = saved
        }
        guard !targets.isEmpty else {
            notifyObservers()
            return
        }
        let start = surfaces.filter { targets[$0.id] != nil }
        guard scene.fadeDuration > 0 else {
            commitScene(from: start, targets: targets)
            return
        }
        sceneTransition = SceneTransition(sceneID: scene.id, start: start, targets: targets, startTime: CACurrentMediaTime(), duration: scene.fadeDuration)
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.advanceSceneTransition() }
        }
        // メニューを開いている間やスライダーのドラッグ中も進める
        RunLoop.main.add(timer, forMode: .common)
        sceneTimer = timer
        notifyObservers()
    }

    /// フェード中か。
    var isFadingScene: Bool { sceneTransition != nil }

    private func advanceSceneTransition() {
        guard let transition = sceneTransition else { return }
        let linear = (CACurrentMediaTime() - transition.startTime) / transition.duration
        guard linear < 1 else {
            finishSceneTransition(jumpToEnd: true)
            return
        }
        // 始まりと終わりをゆっくりにする
        let t = linear * linear * (3 - 2 * linear)
        for start in transition.start {
            guard let target = transition.targets[start.id], var surface = surface(id: start.id) else { continue }
            let state = SceneSurfaceState(start).interpolated(to: target, t: t)
            surface.isVisible = state.isVisible
            surface.opacity = state.opacity
            surface.shape = state.shape
            store(surface)
        }
        // 確定ではないのでプレビューとして知らせる (SwiftUI は間引かれる)
        notifyObservers(preview: true)
    }

    /// フェードを終える。`jumpToEnd` なら最後の状態にしてから、そうでなければいまの途中の状態で確定する。
    private func finishSceneTransition(jumpToEnd: Bool = false) {
        sceneTimer?.invalidate()
        sceneTimer = nil
        guard let transition = sceneTransition else { return }
        sceneTransition = nil
        if jumpToEnd {
            commitScene(from: transition.start, targets: transition.targets)
        } else {
            performGrouped(actionName: L("Apply Scene")) {
                for start in transition.start {
                    guard let current = surface(id: start.id) else { continue }
                    updateSurface(current, undoingFrom: start, actionName: L("Apply Scene"))
                }
            }
        }
    }

    /// 切り替え前の面からシーンの状態へ確定し、1 つの Undo に載せる。
    private func commitScene(from start: [Surface], targets: [UUID: SceneSurfaceState]) {
        performGrouped(actionName: L("Apply Scene")) {
            for original in start {
                guard let target = targets[original.id], var updated = surface(id: original.id) else { continue }
                updated.isVisible = target.isVisible
                updated.opacity = target.opacity
                updated.shape = target.shape
                updateSurface(updated, undoingFrom: original, actionName: L("Apply Scene"))
            }
        }
    }

    private func insertScene(_ scene: Scene, at index: Int, actionName: String) {
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated { target.deleteScene(id: scene.id) }
        }
        undoManager?.setActionName(actionName)
        scenes.insert(scene, at: min(index, scenes.count))
        onNonUndoableChange?()
        notifyObservers()
    }

    private func replaceScene(at index: Int, with scene: Scene, actionName: String) {
        let old = scenes[index]
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                if let current = target.scenes.firstIndex(where: { $0.id == old.id }) {
                    target.replaceScene(at: current, with: old, actionName: actionName)
                }
            }
        }
        undoManager?.setActionName(actionName)
        scenes[index] = scene
        onNonUndoableChange?()
        notifyObservers()
    }

    /// 出力ペインの背景に敷く現場写真。出力には出ない。書類に保存する (Undo には載せない)。
    struct Reference {
        var url: URL
        var texture: MTLTexture
        var opacity: Double
        var isVisible: Bool
    }

    private(set) var reference: Reference?
    private var referenceGeometry: SurfaceGeometry?

    /// 写真を読み込んで背景にする。
    func setReference(url: URL, opacity: Double = 0.5, isVisible: Bool = true) throws {
        let image = try ImageSource(url: url, device: AppServices.shared.device)
        guard let texture = image.currentTexture() else { return }
        reference = Reference(url: url, texture: texture, opacity: opacity, isVisible: isVisible)
        onNonUndoableChange?()
        notifyObservers()
    }

    func updateReference(_ change: (inout Reference) -> Void) {
        guard var current = reference else { return }
        change(&current)
        guard current.opacity != reference?.opacity || current.isVisible != reference?.isVisible else { return }
        reference = current
        onNonUndoableChange?()
        notifyObservers()
    }

    func clearReference() {
        guard reference != nil else { return }
        reference = nil
        onNonUndoableChange?()
        notifyObservers()
    }

    /// 出力ペインで最初に描く背景写真。枠いっぱいに敷く。
    func referenceDrawItem() -> SurfaceDrawItem? {
        guard let reference, reference.isVisible, reference.opacity > 0 else { return nil }
        let key = SurfaceGeometryKey(
            shape: .quad(Quad(p0: [-1, 1], p1: [1, 1], p2: [1, -1], p3: [-1, -1])),
            inputCrop: .unitSquare,
            isFlippedVertically: false
        )
        if referenceGeometry?.key != key {
            referenceGeometry = SurfaceGeometryBuilder.build(key: key, device: AppServices.shared.device, reusing: referenceGeometry)
        }
        guard let geometry = referenceGeometry else { return nil }
        return SurfaceDrawItem(
            geometry: geometry,
            texture: reference.texture,
            maskTexture: nil,
            params: SurfaceParams(opacity: reference.opacity, color: .identity),
            blendMode: .normal
        )
    }

    /// 出力ウィンドウにも選択中の面の輪郭とハンドルを描く (壁を見ながら合わせる)。保存しない。
    var showsControlsInOutput = false {
        didSet {
            if oldValue != showsControlsInOutput { notifyObservers() }
        }
    }

    /// OUTPUT ペインで編集中の出力。nil なら全サーフェスを表示する。保存しない。
    var editingOutputID: UUID? {
        didSet {
            guard oldValue != editingOutputID else { return }
            // 選択中の面がこの出力に載っていなければ、載っている一番手前の面を選び直す
            if let selected = selectedSurface, !surface(selected, appearsOn: editingOutputID) {
                setSelection(surfaces.last { surface($0, appearsOn: editingOutputID) }?.id)
            }
            notifyObservers()
        }
    }

    private let observers = NSHashTable<AnyObject>.weakObjects()
    /// ライブ素材があるあいだだけ回し、新しいフレームのあるフレームでだけ再描画を頼む。
    private let frameClock = FrameClock()

    init(testPattern: TestPatternSource) {
        let media = MediaSource(name: "Test Pattern", kind: .testPattern)
        sources = [media]
        runtimeSources[media.id] = testPattern

        let surface = Surface(name: "Surface 1", sourceID: media.id, shape: .quad(Self.defaultQuad))
        surfaces = [surface]
        setSelection(surface.id)
    }

    func addObserver(_ observer: MappingStateObserver) {
        observers.add(observer)
    }

    func removeObserver(_ observer: MappingStateObserver) {
        observers.remove(observer)
    }

    // MARK: - Surfaces

    var selectedSurface: Surface? {
        selectedSurfaceID.flatMap { surface(id: $0) }
    }

    func surface(id: UUID) -> Surface? {
        surfaces.first { $0.id == id }
    }

    func index(of surfaceID: UUID) -> Int? {
        surfaces.firstIndex { $0.id == surfaceID }
    }

    /// その出力に描くサーフェスか。出力が未割り当て (nil) のサーフェスは全出力に描く。
    func surface(_ surface: Surface, appearsOn outputID: UUID?) -> Bool {
        guard let outputID else { return true }
        return surface.outputID == nil || surface.outputID == outputID
    }

    func select(_ surfaceID: UUID?) {
        let ids: Set<UUID> = surfaceID.map { [$0] } ?? []
        let clearedLibrary = clearLibrarySelection()
        guard surfaceID != selectedSurfaceID || ids != selectedSurfaceIDs || clearedLibrary else { return }
        setSelection(surfaceID)
        if let editing = maskEditing, editing.surfaceID != surfaceID {
            maskEditing = nil
        }
        notifyObservers()
    }

    /// 複数の面を選ぶ。`primary` はインスペクタとハンドルの対象 (集合に無ければ一番手前の面)。
    func select(ids: Set<UUID>, primary: UUID?) {
        let valid = ids.filter { surface(id: $0) != nil }
        var primaryID = primary.flatMap { valid.contains($0) ? $0 : nil }
        if primaryID == nil {
            primaryID = surfaces.last { valid.contains($0.id) }?.id
        }
        let clearedLibrary = clearLibrarySelection()
        guard primaryID != selectedSurfaceID || valid != selectedSurfaceIDs || clearedLibrary else { return }
        selectedSurfaceID = primaryID
        selectedSurfaceIDs = valid
        if let editing = maskEditing, editing.surfaceID != primaryID {
            maskEditing = nil
        }
        notifyObservers()
    }

    /// サイドバーの素材の一覧で素材を選ぶ (面の選択はそのまま)。
    func selectLibrarySource(_ id: UUID?) {
        guard id != selectedLibrarySourceID else { return }
        selectedLibrarySourceID = id
        notifyObservers()
    }

    /// 素材の選択を外す。外したら true。
    private func clearLibrarySelection() -> Bool {
        guard selectedLibrarySourceID != nil else { return false }
        selectedLibrarySourceID = nil
        return true
    }

    /// Shift+クリック: 選択に足す / 外す。
    func toggleSelection(_ id: UUID) {
        var ids = selectedSurfaceIDs
        if ids.contains(id) {
            ids.remove(id)
        } else {
            ids.insert(id)
        }
        select(ids: ids, primary: ids.contains(id) ? id : selectedSurfaceID)
    }

    func isSelected(_ id: UUID) -> Bool {
        selectedSurfaceIDs.contains(id)
    }

    /// 選択中の面 (奥→手前)。
    var selectedSurfaces: [Surface] {
        surfaces.filter { selectedSurfaceIDs.contains($0.id) }
    }

    /// 複数の変更を 1 つの Undo にまとめる。
    func performGrouped(actionName: String, _ body: () -> Void) {
        undoManager?.beginUndoGrouping()
        body()
        undoManager?.endUndoGrouping()
        undoManager?.setActionName(actionName)
    }

    /// 選択中の面を全部消す (最後の 1 枚は残す)。
    func removeSelectedSurfaces() {
        let ids = surfaces.filter { selectedSurfaceIDs.contains($0.id) }.map(\.id)
        guard !ids.isEmpty else { return }
        performGrouped(actionName: L("Delete Surface")) {
            for id in ids where surfaces.count > 1 {
                remove(surfaceID: id)
            }
        }
    }

    // MARK: - Masks

    /// 選択中のサーフェスで編集中のマスクの添字。編集中でなければ nil。
    var activeMaskIndex: Int? {
        guard let editing = maskEditing, let surface = selectedSurface, editing.surfaceID == surface.id,
              surface.masks.indices.contains(editing.maskIndex)
        else { return nil }
        return editing.maskIndex
    }

    func beginMaskEditing(maskIndex: Int) {
        guard let surface = selectedSurface, surface.masks.indices.contains(maskIndex) else { return }
        maskEditing = MaskEditing(surfaceID: surface.id, maskIndex: maskIndex, selectedPoint: nil)
    }

    func endMaskEditing() {
        maskEditing = nil
    }

    /// 空のマスクを足して、その編集を始める。
    func beginNewMask() {
        guard let surface = selectedSurface else { return }
        updateSelectedSurface(actionName: L("Add Mask")) { $0.masks.append(SurfaceMask()) }
        beginMaskEditing(maskIndex: surface.masks.count)
    }

    func selectMaskPoint(_ index: Int?) {
        guard var editing = maskEditing else { return }
        editing.selectedPoint = index
        maskEditing = editing
    }

    func deleteMask(at index: Int) {
        guard let surface = selectedSurface, surface.masks.indices.contains(index) else { return }
        if maskEditing?.maskIndex == index {
            maskEditing = nil
        }
        updateSelectedSurface(actionName: L("Delete Mask")) { $0.masks.remove(at: index) }
    }

    /// マスク群のカバレッジテクスチャ。内容が変わったときだけ GPU で描き直す。
    func maskTexture(for surface: Surface) -> MTLTexture? {
        guard surface.masks.contains(where: \.isUsable) else { return nil }
        if let cached = maskTextureCache[surface.id], cached.masks == surface.masks {
            return cached.texture
        }
        let renderer = AppServices.shared.maskRenderer
        // 同じ面のテクスチャは使い回す。描画と同じキューなので、前のフレームの参照が終わってから描き直される
        let texture: MTLTexture
        if let existing = maskTextureCache[surface.id]?.texture {
            texture = existing
        } else {
            guard let created = renderer.makeCoverageTexture(label: "Mask \(surface.name)") else { return nil }
            texture = created
        }
        renderer.render(masks: surface.masks, into: texture)
        maskTextureCache[surface.id] = (surface.masks, texture)
        return texture
    }

    /// ドラッグ中の一時的な更新。Undo には載せない。確定時に `updateSurface` を呼ぶ。
    func previewSurface(_ surface: Surface) {
        guard store(surface) else { return }
        notifyObservers(preview: true)
    }

    /// サーフェスを確定し、`old` へ戻す Undo を登録する。
    /// プレビュー済みで値が変わらなくても確定の通知は送る (間引かれた SwiftUI 側を最新にするため)。
    func updateSurface(_ surface: Surface, undoingFrom old: Surface, actionName: String) {
        if old != surface {
            undoManager?.registerUndo(withTarget: self) { target in
                MainActor.assumeIsolated {
                    target.updateSurface(old, undoingFrom: surface, actionName: actionName)
                }
            }
            undoManager?.setActionName(actionName)
        }
        store(surface)
        notifyObservers()
    }

    /// 配列へ書き込む。変わらなければ false。
    @discardableResult
    private func store(_ surface: Surface) -> Bool {
        guard let index = index(of: surface.id), surfaces[index] != surface else { return false }
        surfaces[index] = surface
        return true
    }

    /// 選択中のサーフェスを変更して確定する。
    func updateSelectedSurface(actionName: String, _ change: (inout Surface) -> Void) {
        guard let old = selectedSurface else { return }
        var new = old
        change(&new)
        updateSurface(new, undoingFrom: old, actionName: actionName)
    }

    /// - Parameter outline: 「多角形」「曲線」の面の輪郭。面の最初のマスク (内側だけ残す) として持ち、点はそのままドラッグで動かせる。
    /// - Parameter vertices: 三角形や六角形の面の頂点 (パラメータ座標)。四隅ではなく頂点で形を決め、頂点を動かすと素材も沿って伸びる。
    @discardableResult
    func addSurface(clipShape: ClipShape = .none, outline: SurfaceMask? = nil, vertices: [SIMD2<Double>]? = nil) -> Surface {
        // 新しい面は必ずテストパターンから始める。素材を貼る前に位置合わせに入れる。
        // 出力のタブを選んでいれば、その出力の面になる (「すべて」ならどの出力にも載る)
        let surface = Surface(
            name: "Surface \(surfaces.count + 1)",
            sourceID: testPatternSourceID ?? sources.first?.id,
            outputID: editingOutputID,
            shape: vertices.map { .polygon(PolygonWarp(params: $0, placedIn: Self.defaultQuad)) } ?? .quad(Self.defaultQuad),
            masks: outline.map { [$0] } ?? [],
            clipShape: clipShape
        )
        insert(surface, at: surfaces.count, actionName: L("Add Surface"))
        select(surface.id)
        return surface
    }

    /// 選択中の面を複製して手前に置き、選択する。重なりが分かるように少しずらす。ロックは引き継がない。
    @discardableResult
    func duplicateSelectedSurface() -> Surface? {
        guard let source = selectedSurface, let index = index(of: source.id) else { return nil }
        var copy = source
        copy.id = UUID()
        copy.name = String(format: L("%@ copy"), source.name)
        copy.isLocked = false
        copy.shape = source.shape.translated(by: SIMD2(0.04, -0.04))
        insert(copy, at: index + 1, actionName: L("Duplicate Surface"))
        select(copy.id)
        return copy
    }

    /// 面を丸ごと入れ替える (テンプレート用。Undo には載せない)。
    func replaceSurfaces(_ newSurfaces: [Surface]) {
        surfaces = newSurfaces
        setSelection(newSurfaces.first?.id)
        undoManager?.removeAllActions()
        onNonUndoableChange?()
        notifyObservers()
    }

    func insert(_ surface: Surface, at index: Int, actionName: String) {
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.remove(surfaceID: surface.id, actionName: actionName)
            }
        }
        undoManager?.setActionName(actionName)
        surfaces.insert(surface, at: min(index, surfaces.count))
        notifyObservers()
    }

    func remove(surfaceID: UUID, actionName: String = L("Delete Surface")) {
        guard let index = index(of: surfaceID) else { return }
        let surface = surfaces[index]
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.insert(surface, at: index, actionName: actionName)
                target.select(surface.id)
            }
        }
        undoManager?.setActionName(actionName)
        surfaces.remove(at: index)
        selectedSurfaceIDs.remove(surfaceID)
        if selectedSurfaceID == surfaceID {
            // 他にも選んでいればその中から、無ければ隣の面を選ぶ
            let next = surfaces.last { selectedSurfaceIDs.contains($0.id) }?.id
                ?? (surfaces.indices.contains(index) ? surfaces[index].id : surfaces.last?.id)
            selectedSurfaceID = next
            if let next { selectedSurfaceIDs.insert(next) }
        }
        notifyObservers()
    }

    /// 描画順を変える。`newIndex` が大きいほど手前。
    func move(surfaceID: UUID, to newIndex: Int, actionName: String = L("Reorder Surface")) {
        guard let index = index(of: surfaceID) else { return }
        let clamped = max(0, min(newIndex, surfaces.count - 1))
        guard clamped != index else { return }
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.move(surfaceID: surfaceID, to: index, actionName: actionName)
            }
        }
        undoManager?.setActionName(actionName)
        let surface = surfaces.remove(at: index)
        surfaces.insert(surface, at: clamped)
        notifyObservers()
    }

    // MARK: - Geometry

    /// 面の頂点バッファ。形、クロップ、反転が変わったときだけ作り直す。
    func geometry(for surface: Surface) -> SurfaceGeometry? {
        let key = SurfaceGeometryKey(shape: surface.shape, inputCrop: surface.inputCrop, isFlippedVertically: surface.isFlippedVertically)
        let cached = geometryCache[surface.id]
        if let cached, cached.key == key {
            return cached
        }
        guard let built = SurfaceGeometryBuilder.build(key: key, device: AppServices.shared.device, reusing: cached) else { return nil }
        geometryCache[surface.id] = built
        return built
    }

    static let defaultMeshDivisions = 4
    /// 出力全面 (出力 NDC)。
    static let fullStage = Quad(p0: [-1, 1], p1: [1, 1], p2: [1, -1], p3: [-1, -1])

    /// 出力全体にかかる黒い面を一番手前に足し、マスクの点打ちを始める (柱や窓を避けるための「黒い面」)。
    func addMaskSurface(sourceID: UUID) {
        let surface = Surface(name: L("Mask Surface"), sourceID: sourceID, outputID: editingOutputID, shape: .quad(Self.fullStage))
        insert(surface, at: surfaces.count, actionName: L("Add Mask Surface"))
        select(surface.id)
        beginNewMask()
    }

    /// 選択中の面を、いまの形を保ったままメッシュにする。
    func convertSelectedToMesh() {
        guard let surface = selectedSurface else { return }
        let mesh: MeshWarp
        switch surface.shape {
        case .quad(let quad):
            mesh = MeshWarp.fromQuad(quad, columns: Self.defaultMeshDivisions, rows: Self.defaultMeshDivisions)
        case .mesh(var existing):
            // 「辺を曲げる」から全部の点を触れるメッシュへ (点はそのまま)
            guard existing.boundaryOnly else { return }
            existing.boundaryOnly = false
            mesh = existing
        case .polygon:
            // 頂点の面は頂点で形を決めるので、メッシュにはしない
            return
        }
        updateSelectedSurface(actionName: L("Convert to Mesh")) { $0.shape = .mesh(mesh) }
    }

    /// 選択中の面を「辺を曲げる」(外周の制御点だけ動かす 3×3 のメッシュ) にする。
    func convertSelectedToCurvedEdges() {
        guard let surface = selectedSurface else { return }
        var mesh: MeshWarp
        switch surface.shape {
        case .quad(let quad):
            mesh = MeshWarp.fromQuad(quad, columns: 3, rows: 3)
        case .mesh(let existing):
            guard !existing.boundaryOnly else { return }
            mesh = existing
        case .polygon:
            return
        }
        mesh.boundaryOnly = true
        mesh.fillInteriorFromBoundary()
        updateSelectedSurface(actionName: L("Convert to Curved Edges")) { $0.shape = .mesh(mesh) }
    }

    /// 選択中のメッシュを四隅の面に戻す (制御点の四隅を使う)。
    func convertSelectedToQuad() {
        guard let surface = selectedSurface, case .mesh(let mesh) = surface.shape else { return }
        updateSelectedSurface(actionName: L("Convert to Quad")) { $0.shape = .quad(mesh.cornerQuad) }
    }

    /// 選択中の面 (ロック中は除く) の形を、まとめた外接矩形の中心を基準に変える。Undo は 1 つにまとめる。
    func transformSelectedSurfaces(actionName: String, _ transform: (SurfaceShape, SIMD2<Double>) -> SurfaceShape) {
        let targets = selectedSurfaces.filter { !$0.isLocked }
        guard !targets.isEmpty else { return }
        let center = ShapeTransform.center(of: targets.flatMap { $0.shape.allPoints })
        performGrouped(actionName: actionName) {
            for surface in targets {
                var updated = surface
                updated.shape = transform(surface.shape, center)
                updateSurface(updated, undoingFrom: surface, actionName: actionName)
            }
        }
    }

    /// 選択中の面を回す (正で反時計回り)。`aspect` は出力の幅 / 高さ (縦横の比をそろえて回すため)。
    func rotateSelectedSurfaces(byDegrees degrees: Double, aspect: Double) {
        transformSelectedSurfaces(actionName: L("Rotate Surface")) { shape, center in
            shape.rotated(by: degrees * .pi / 180, around: center, aspect: aspect)
        }
    }

    /// 選択中の面を中心から拡大 / 縮小する。
    func scaleSelectedSurfaces(by factor: Double) {
        guard factor > 0 else { return }
        transformSelectedSurfaces(actionName: L("Scale Surface")) { shape, center in
            shape.scaled(by: SIMD2(factor, factor), around: center)
        }
    }

    /// 選択中の面の形を既定の位置に戻す。メッシュなら分割数、三角形や六角形なら形の種類は保つ。
    func resetSelectedShape() {
        let actionName = selectedSurface?.shape.isPolygon == true ? L("Reset Vertices") : L("Reset Corners")
        updateSelectedSurface(actionName: actionName) { surface in
            switch surface.shape {
            case .quad:
                surface.shape = .quad(Self.defaultQuad)
            case .mesh(let mesh):
                var reset = MeshWarp.fromQuad(Self.defaultQuad, columns: mesh.columns, rows: mesh.rows, interpolation: mesh.interpolation)
                reset.boundaryOnly = mesh.boundaryOnly
                surface.shape = .mesh(reset)
            case .polygon(let polygon):
                surface.shape = .polygon(PolygonWarp(params: polygon.params, placedIn: Self.defaultQuad))
            }
        }
    }

    // MARK: - Sources

    func source(id: UUID) -> MediaSource? {
        sources.first { $0.id == id }
    }

    func runtimeSource(for sourceID: UUID?) -> (any TextureSource)? {
        sourceID.flatMap { runtimeSources[$0] }
    }

    func texture(for surface: Surface) -> MTLTexture? {
        if showsAlignmentPattern, let pattern = runtimeSource(for: testPatternSourceID)?.currentTexture() {
            return pattern
        }
        return runtimeSource(for: surface.sourceID)?.currentTexture()
    }

    var testPatternSourceID: UUID? {
        sources.first {
            if case .testPattern = $0.kind { return true }
            return false
        }?.id
    }

    /// ライブラリに素材を加える。Undo には載せない。
    func addSource(_ media: MediaSource, runtime: (any TextureSource)?) {
        sources.append(media)
        if let runtime {
            runtimeSources[media.id] = runtime
            applySettings(of: media, to: runtime)
        }
        notifyObservers()
        onNonUndoableChange?()
    }

    /// 素材の設定 (音声など) を変更して確定し、Undo を登録する。
    func updateSource(_ media: MediaSource, undoingFrom old: MediaSource, actionName: String) {
        guard let index = sources.firstIndex(where: { $0.id == media.id }) else { return }
        if old != media {
            undoManager?.registerUndo(withTarget: self) { target in
                MainActor.assumeIsolated {
                    target.updateSource(old, undoingFrom: media, actionName: actionName)
                }
            }
            undoManager?.setActionName(actionName)
        }
        store(media, at: index)
        notifyObservers()
    }

    /// ドラッグ中などの一時的な更新。Undo には載せない。
    func previewSource(_ media: MediaSource) {
        guard let index = sources.firstIndex(where: { $0.id == media.id }), store(media, at: index) else { return }
        notifyObservers(preview: true)
    }

    /// 配列へ書き込み、実行中の素材へ設定を反映する。変わらなければ false。
    @discardableResult
    private func store(_ media: MediaSource, at index: Int) -> Bool {
        guard sources[index] != media else { return false }
        sources[index] = media
        if let runtime = runtimeSources[media.id] {
            applySettings(of: media, to: runtime)
        }
        return true
    }

    func updateSource(id: UUID, actionName: String, _ change: (inout MediaSource) -> Void) {
        guard let old = source(id: id) else { return }
        var new = old
        change(&new)
        updateSource(new, undoingFrom: old, actionName: actionName)
    }

    /// 素材の実体 (ファイル) を差し替える。素材の収集で、コピー先を参照させるときに使う。
    func replaceRuntimeSource(id: UUID, with runtime: any TextureSource) {
        guard let media = source(id: id) else { return }
        runtimeSources[id]?.stop()
        runtimeSources[id] = runtime
        applySettings(of: media, to: runtime)
        notifyObservers()
    }

    private func applySettings(of media: MediaSource, to runtime: any TextureSource) {
        if let audio = runtime as? AudioAdjustableSource {
            audio.applyAudio(isMuted: media.isMuted, volume: media.volume, outputDeviceUID: media.audioOutputDeviceUID)
        }
        if let shader = runtime as? ShaderSource {
            shader.textureProvider = { [weak self] id in self?.runtimeSources[id]?.currentTexture() }
            shader.setValues(media.shaderValues)
            shader.setImageInputs(media.shaderImageInputs)
            shader.setAudioInput(deviceUID: media.audioInputDeviceUID, gain: media.audioInputGain)
        }
    }

    /// ライブラリに加えて、選択中のサーフェスに割り当てる。
    func addSourceAndAssign(_ media: MediaSource, runtime: any TextureSource) {
        addSource(media, runtime: runtime)
        assignSource(media.id, toSelectedSurface: ())
    }

    /// 出力を書類から外すとき、その出力に割り当てていた面を「すべての出力」に戻す (Undo 対応)。
    func detachSurfaces(fromOutput outputID: UUID) {
        for surface in surfaces where surface.outputID == outputID {
            var updated = surface
            updated.outputID = nil
            updateSurface(updated, undoingFrom: surface, actionName: L("Remove Output"))
        }
        if editingOutputID == outputID {
            editingOutputID = nil
        }
    }

    func assignSource(_ sourceID: UUID, toSelectedSurface: Void) {
        updateSelectedSurface(actionName: L("Change Source")) { $0.sourceID = sourceID }
    }

    /// 面に貼られているか、シェーダー素材の画像の入力に選ばれているか。
    func isSourceUsed(_ sourceID: UUID) -> Bool {
        surfaces.contains { $0.sourceID == sourceID } || sources.contains { $0.shaderImageInputs.values.contains(sourceID) }
    }

    /// テストパターン以外で、どのサーフェスにも使われていない素材は外せる。
    func canRemoveSource(_ sourceID: UUID) -> Bool {
        guard let media = source(id: sourceID), !isSourceUsed(sourceID) else { return false }
        if case .testPattern = media.kind { return false }
        return true
    }

    /// 未使用の素材をライブラリから外す。Undo で戻せる。
    func removeSource(id: UUID, actionName: String = L("Remove Source")) {
        guard canRemoveSource(id), let index = sources.firstIndex(where: { $0.id == id }) else { return }
        let media = sources[index]
        if let runtime = runtimeSources.removeValue(forKey: id) {
            runtime.setPaused(true)
            detachedRuntimes[id] = runtime
        }
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.restoreSource(media, at: index, actionName: actionName)
            }
        }
        undoManager?.setActionName(actionName)
        sources.remove(at: index)
        if selectedLibrarySourceID == id {
            selectedLibrarySourceID = nil
        }
        notifyObservers()
    }

    /// 外せる (どの面にもエフェクトの入力にも使われていない) 素材があるか。
    var hasRemovableSources: Bool {
        sources.contains { canRemoveSource($0.id) }
    }

    /// 未使用の素材をまとめて外す。1 回の Undo で全部戻る。
    /// 未使用のエフェクトを外すと、その入力だった素材も未使用になるので、外せるものが無くなるまで繰り返す。
    func removeUnusedSources() {
        guard hasRemovableSources else { return }
        let actionName = L("Remove Unused Sources")
        undoManager?.beginUndoGrouping()
        while let media = sources.first(where: { canRemoveSource($0.id) }) {
            removeSource(id: media.id, actionName: actionName)
        }
        undoManager?.endUndoGrouping()
        undoManager?.setActionName(actionName)
    }

    private func restoreSource(_ media: MediaSource, at index: Int, actionName: String) {
        sources.insert(media, at: min(index, sources.count))
        if let runtime = detachedRuntimes.removeValue(forKey: media.id) {
            runtimeSources[media.id] = runtime
            runtime.setPaused(isPlaybackPaused)
        }
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.removeSource(id: media.id, actionName: actionName)
            }
        }
        undoManager?.setActionName(actionName)
        notifyObservers()
    }

    /// 表示中 (または選択中: INPUT ペインが描く) のサーフェスのどれかが動画などのライブ素材を使っていれば true。
    var isLive: Bool {
        surfaces.contains { surface in
            isDrawn(surface) && (runtimeSource(for: surface.sourceID)?.isLive ?? false)
        }
    }

    /// どこかのビューに描かれうる面か。非表示でも選択中なら INPUT ペインが描く。
    private func isDrawn(_ surface: Surface) -> Bool {
        surface.isVisible || surface.id == selectedSurfaceID
    }

    func stopAllSources() {
        frameClock.stop()
        sceneTimer?.invalidate()
        sceneTimer = nil
        sceneTransition = nil
        for source in runtimeSources.values {
            source.stop()
        }
        for source in detachedRuntimes.values {
            source.stop()
        }
        detachedRuntimes.removeAll()
    }

    // MARK: - Playback

    private var liveSources: [any TextureSource] {
        runtimeSources.values.filter { $0.isLive }
    }

    var isPlaybackPaused: Bool {
        let live = liveSources
        return !live.isEmpty && live.allSatisfy { $0.isPaused }
    }

    /// 動いている素材があれば全て止め、全て止まっていれば全て再開する。
    func togglePlayback() {
        let live = liveSources
        let shouldPause = live.contains { !$0.isPaused }
        for source in live {
            source.setPaused(shouldPause)
        }
        notifyObservers()
    }

    // MARK: - Loading

    /// 読み込み時に Undo を登録せず丸ごと差し替える。
    func load(surfaces: [Surface], sources: [MediaSource], runtimes: [UUID: any TextureSource]) {
        stopAllSources()
        self.surfaces = surfaces
        self.sources = sources
        runtimeSources = runtimes
        for media in sources {
            if let runtime = runtimes[media.id] {
                applySettings(of: media, to: runtime)
            }
        }
        setSelection(surfaces.first?.id)
        notifyObservers()
    }

    private func notifyObservers(preview: Bool = false) {
        for case let observer as MappingStateObserver in observers.allObjects {
            if preview {
                observer.mappingStateDidPreview(self)
            } else {
                observer.mappingStateDidChange(self)
            }
        }
        updateFrameClock()
    }

    // MARK: - Frame clock

    private func updateFrameClock() {
        releaseUnusedAudioInputs()
        if isLive || showsAlignmentPattern {
            if !frameClock.isRunning {
                frameClock.tick = { [weak self] in self?.pollLiveFrames() }
                frameClock.start()
            }
        } else {
            frameClock.stop()
        }
    }

    /// どの面にも (エフェクトの入力としても) 映らなくなった音声のシェーダーから、マイクを返させる。
    /// 映らない素材はフレームを進めないので、音を聞き続ける理由が無い。また映れば、次に描くときに借り直す。
    private func releaseUnusedAudioInputs() {
        var drawn: Set<UUID> = []
        var pending = surfaces.filter(isDrawn).compactMap(\.sourceID)
        while let id = pending.popLast() {
            guard drawn.insert(id).inserted else { continue }
            if let shader = runtimeSources[id] as? ShaderSource {
                pending += shader.inputSourceIDs
            }
        }
        for (id, runtime) in runtimeSources where !drawn.contains(id) {
            (runtime as? ShaderSource)?.stopListening()
        }
    }

    /// 直近の tick で新しいフレームを取り込んだ素材。`mappingStateDidAdvanceFrame` の中で参照する。
    private(set) var advancedSourceIDs: Set<UUID> = []

    /// 描かれうるサーフェスの素材ごとに 1 回だけフレームを取り込み、どれかが進んでいれば描画するビューに知らせる。
    /// 取り込みをここに集約するので、複数のビューが同じ tick で同じフレームを描ける。
    private func pollLiveFrames() {
        var advanced: Set<UUID> = []
        var polled: Set<UUID> = []
        for surface in surfaces where isDrawn(surface) {
            if let id = surface.sourceID {
                pollFrame(of: id, polled: &polled, advanced: &advanced)
            }
        }
        if showsAlignmentPattern {
            alignmentPhase = CACurrentMediaTime()
        }
        guard !advanced.isEmpty || showsAlignmentPattern else { return }
        advancedSourceIDs = advanced
        for case let observer as MappingStateObserver in observers.allObjects {
            observer.mappingStateDidAdvanceFrame(self)
        }
    }

    /// 素材のフレームを 1 tick に 1 回だけ取り込む。シェーダー素材は、画像の入力に選んだ素材 (面に貼られていなくても) を先に進めてから描く。
    private func pollFrame(of id: UUID, polled: inout Set<UUID>, advanced: inout Set<UUID>) {
        guard polled.insert(id).inserted, let source = runtimeSources[id] else { return }
        if let shader = source as? ShaderSource {
            var inputsAdvanced = false
            for inputID in shader.inputSourceIDs {
                pollFrame(of: inputID, polled: &polled, advanced: &advanced)
                inputsAdvanced = inputsAdvanced || advanced.contains(inputID)
            }
            if shader.advanceFrame(inputsAdvanced: inputsAdvanced) {
                advanced.insert(id)
            }
        } else if source.isLive, source.advanceFrame() {
            advanced.insert(id)
        }
    }

    /// 直近の tick で進んだ素材が、指定した出力に載る表示中の面に使われているか。
    func hasAdvancedFrame(on outputID: UUID?) -> Bool {
        surfaces.contains { surface in
            surface.isVisible && self.surface(surface, appearsOn: outputID)
                && surface.sourceID.map(advancedSourceIDs.contains) == true
        }
    }
}
