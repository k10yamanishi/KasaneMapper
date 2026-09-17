import AppKit
import MetalKit
import UniformTypeIdentifiers
import KasaneCore

/// 出力側のマッピングキャンバス。
///
/// 全サーフェスを出力 NDC で描き、選択中のサーフェスの 4 隅をドラッグして透視ワープする。
/// 座標は出力 NDC (-1...1、y 上向き) で `MappingState` に持ち、出力ウィンドウと共有する。
@MainActor
final class MappingCanvasView: MTKView, MappingStateObserver {
    private let state: MappingState
    private let renderer: QuadRenderer
    private var draggingCorner: Int?
    private var hoveredCorner: Int?
    /// ドラッグ開始時のサーフェス。確定時に Undo を登録するために持つ。
    private var dragStartSurface: Surface?
    /// 面の内側を掴んで全体を動かしている最中か。
    private var isMovingSurface = false
    /// マスク編集中にドラッグしている点。
    private var draggingMaskPoint: Int?
    private var hoveredMaskPoint: Int?
    /// 直前のドラッグ位置 (ビュー座標)。全体移動の差分に使う。
    private var lastDragPoint: CGPoint = .zero

    /// 動画や画像のファイルがドロップされたときに呼ばれる。
    var onOpenMedia: (@MainActor (URL) -> Void)?
    /// 編集中の出力のアスペクト比 (幅 / 高さ)。nil なら 16:9 とみなす。
    var outputAspectRatio: (@MainActor () -> Double?)?

    /// 出力の枠の周囲に空ける余白 (NDC の比率)。
    private let stageMargin = 0.95

    /// ハンドルの当たり判定半径 (ポイント)。
    private let hitRadius: CGFloat = 14

    init(frame: CGRect, state: MappingState, renderer: QuadRenderer) {
        self.state = state
        self.renderer = renderer
        super.init(frame: frame, device: renderer.device)

        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0.09, green: 0.09, blue: 0.10, alpha: 1)
        preferredFramesPerSecond = 60
        registerForDraggedTypes([.fileURL])

        let tracking = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)

        state.addObserver(self)
        applyRenderMode()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var acceptsFirstResponder: Bool { true }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        let outputID = state.editingOutputID
        var overlay = OverlaySpec()
        overlay.stage = stageQuad
        overlay.outlines = visibleSurfaces.compactMap { surface in
            guard case .quad(let quad) = surface.shape else { return nil }
            return (quad.mapped(toStage), surface.id == state.selectedSurfaceID)
        }

        if let surface = state.selectedSurface, let quad = selectedQuad, let activeIndex = state.activeMaskIndex {
            // マスク編集モード: 四隅のハンドルは出さず、マスクの多角形と点を出す
            let toView = { (p: SIMD2<Double>) in self.toStage(self.paramToOutput(p, quad: quad)) }
            overlay.maskPolygons = surface.masks.map { $0.points.map(toView) }
            overlay.maskHandles = surface.masks[activeIndex].points.map(toView)
            overlay.highlightedMaskPoint = draggingMaskPoint ?? hoveredMaskPoint ?? state.maskEditing?.selectedPoint
        } else {
            if let surface = state.selectedSurface, let quad = selectedQuad, !surface.masks.isEmpty {
                let toView = { (p: SIMD2<Double>) in self.toStage(self.paramToOutput(p, quad: quad)) }
                overlay.maskPolygons = surface.masks.map { $0.points.map(toView) }
            }
            overlay.handlesQuad = selectedQuad?.mapped(toStage)
            overlay.highlightedCorner = draggingCorner ?? hoveredCorner
        }
        renderer.draw(items: state.drawItems(for: outputID, transform: toStage), overlay: overlay, in: self)
    }

    // MARK: - Mask editing

    private var isEditingMask: Bool {
        state.activeMaskIndex != nil
    }

    /// 面のパラメータ座標 (0...1) → 出力 NDC。
    private func paramToOutput(_ p: SIMD2<Double>, quad: Quad) -> SIMD2<Double> {
        Homography.squareToQuad(quad).apply(p)
    }

    /// 出力 NDC → 面のパラメータ座標。
    private func outputToParam(_ p: SIMD2<Double>, quad: Quad) -> SIMD2<Double> {
        Homography.squareToQuad(quad).inverse.apply(p)
    }

    private func maskPointIndex(near point: CGPoint) -> Int? {
        guard let surface = state.selectedSurface, let quad = selectedQuad, let index = state.activeMaskIndex else { return nil }
        var best: (index: Int, distance: CGFloat)?
        for (i, p) in surface.masks[index].points.enumerated() {
            let v = viewPoint(from: toStage(paramToOutput(p, quad: quad)))
            let d = hypot(v.x - point.x, v.y - point.y)
            if d <= hitRadius, best.map({ d < $0.distance }) ?? true {
                best = (i, d)
            }
        }
        return best?.index
    }

    private func maskMouseDown(at point: CGPoint) {
        guard let quad = selectedQuad, let index = state.activeMaskIndex else { return }
        if let pointIndex = maskPointIndex(near: point) {
            draggingMaskPoint = pointIndex
            dragStartSurface = state.selectedSurface
            state.selectMaskPoint(pointIndex)
        } else {
            let param = outputToParam(fromStage(ndc(from: point)), quad: quad)
            state.updateSelectedSurface(actionName: L("Add Mask Point")) { $0.masks[index].points.append(param) }
            state.selectMaskPoint((state.selectedSurface?.masks[index].points.count ?? 1) - 1)
        }
        needsDisplay = true
    }

    private func maskMouseDragged(to point: CGPoint) {
        guard let pointIndex = draggingMaskPoint, var surface = state.selectedSurface, let quad = selectedQuad,
              let index = state.activeMaskIndex, surface.masks[index].points.indices.contains(pointIndex)
        else { return }
        surface.masks[index].points[pointIndex] = outputToParam(fromStage(ndc(from: point)), quad: quad)
        state.previewSurface(surface)
    }

    private func maskMouseUp() {
        if draggingMaskPoint != nil, let start = dragStartSurface, let current = state.selectedSurface, current.id == start.id {
            state.updateSurface(current, undoingFrom: start, actionName: L("Move Mask Point"))
        }
        draggingMaskPoint = nil
        dragStartSurface = nil
        needsDisplay = true
    }

    private func deleteSelectedMaskPoint() {
        guard let surface = state.selectedSurface, let index = state.activeMaskIndex else { return }
        let points = surface.masks[index].points
        guard !points.isEmpty else { return }
        let target = hoveredMaskPoint ?? state.maskEditing?.selectedPoint ?? points.count - 1
        guard points.indices.contains(target) else { return }
        state.updateSelectedSurface(actionName: L("Delete Mask Point")) { $0.masks[index].points.remove(at: target) }
        state.selectMaskPoint(nil)
        hoveredMaskPoint = nil
    }

    // MARK: - Stage (出力範囲のプレビュー枠)

    /// 編集中の出力のアスペクト比で、ビューに収まる枠 (NDC)。
    private var stageQuad: Quad {
        let aspect = outputAspectRatio?() ?? (16.0 / 9.0)
        guard bounds.width > 0, bounds.height > 0 else {
            return Quad(p0: [-1, 1], p1: [1, 1], p2: [1, -1], p3: [-1, -1])
        }
        let viewAspect = Double(bounds.width / bounds.height)
        var halfWidth = stageMargin
        var halfHeight = stageMargin
        if aspect > viewAspect {
            halfHeight = stageMargin * viewAspect / aspect
        } else {
            halfWidth = stageMargin * aspect / viewAspect
        }
        return Quad(
            p0: [-halfWidth, halfHeight],
            p1: [halfWidth, halfHeight],
            p2: [halfWidth, -halfHeight],
            p3: [-halfWidth, -halfHeight]
        )
    }

    /// 出力 NDC → ビュー NDC (枠の中に縮める)。
    private func toStage(_ p: SIMD2<Double>) -> SIMD2<Double> {
        let stage = stageQuad
        return SIMD2(p.x * stage.p1.x, p.y * stage.p0.y)
    }

    /// ビュー NDC → 出力 NDC。
    private func fromStage(_ p: SIMD2<Double>) -> SIMD2<Double> {
        let stage = stageQuad
        return SIMD2(p.x / stage.p1.x, p.y / stage.p0.y)
    }

    /// 編集中の出力に載っているサーフェス (奥から手前)。
    private var visibleSurfaces: [Surface] {
        state.surfaces.filter { state.surface($0, appearsOn: state.editingOutputID) }
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    func mappingStateDidChange(_ state: MappingState) {
        applyRenderMode()
        needsDisplay = true
    }

    /// 静止画だけなら必要なときだけ、ライブ素材があれば連続的に描く。
    private func applyRenderMode() {
        let live = state.isLive
        isPaused = !live
        enableSetNeedsDisplay = !live
    }

    // MARK: - Selection helpers

    private var selectedQuad: Quad? {
        if case .quad(let quad)? = state.selectedSurface?.shape {
            return quad
        }
        return nil
    }

    private func previewSelectedQuad(_ quad: Quad) {
        guard var surface = state.selectedSurface else { return }
        surface.shape = .quad(quad)
        state.previewSurface(surface)
    }

    // MARK: - Actions

    @objc func resetQuad(_ sender: Any?) {
        state.updateSelectedSurface(actionName: L("Reset Corners")) { $0.shape = .quad(MappingState.defaultQuad) }
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        if isEditingMask {
            maskMouseDown(at: point)
            return
        }

        let candidates = visibleSurfaces

        // 1. 選択中のサーフェスのハンドル
        if let selected = state.selectedSurface, candidates.contains(where: { $0.id == selected.id }),
           let quad = selectedQuad, let index = cornerIndex(of: quad, near: point) {
            beginDrag(corner: index)
            return
        }

        // 2. 他のサーフェスのハンドル: 選択してそのままドラッグ
        for surface in candidates.reversed() where surface.id != state.selectedSurfaceID {
            guard case .quad(let quad) = surface.shape, let index = cornerIndex(of: quad, near: point) else { continue }
            state.select(surface.id)
            beginDrag(corner: index)
            return
        }

        // 3. 内側クリックで選択し、そのままドラッグで全体を動かす (手前のものを優先)
        let ndcPoint = fromStage(ndc(from: point))
        let hit = candidates.reversed().first { surface in
            if case .quad(let quad) = surface.shape {
                return quad.contains(ndcPoint)
            }
            return false
        }
        if let hit {
            state.select(hit.id)
            isMovingSurface = true
            dragStartSurface = state.selectedSurface
            lastDragPoint = point
            NSCursor.closedHand.set()
        }
        needsDisplay = true
    }

    private func beginDrag(corner: Int) {
        draggingCorner = corner
        dragStartSurface = state.selectedSurface
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isEditingMask {
            maskMouseDragged(to: point)
            return
        }
        guard var quad = selectedQuad else { return }

        if let index = draggingCorner {
            quad[index] = fromStage(ndc(from: point))
            previewSelectedQuad(quad)
        } else if isMovingSurface {
            let delta = fromStage(ndc(from: point)) - fromStage(ndc(from: lastDragPoint))
            lastDragPoint = point
            previewSelectedQuad(quad.translated(by: delta))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isEditingMask {
            maskMouseUp()
            return
        }
        if let start = dragStartSurface, let current = state.selectedSurface, current.id == start.id {
            let actionName = isMovingSurface ? L("Move Surface") : L("Move Corner")
            state.updateSurface(current, undoingFrom: start, actionName: actionName)
        }
        dragStartSurface = nil
        draggingCorner = nil
        isMovingSurface = false
        updateCursor(at: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isEditingMask {
            let index = maskPointIndex(near: point)
            if index != hoveredMaskPoint {
                hoveredMaskPoint = index
                needsDisplay = true
            }
            NSCursor.crosshair.set()
            return
        }
        let index = selectedQuad.flatMap { cornerIndex(of: $0, near: point) }
        if index != hoveredCorner {
            hoveredCorner = index
            needsDisplay = true
        }
        updateCursor(at: point)
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredCorner != nil {
            hoveredCorner = nil
            needsDisplay = true
        }
        NSCursor.arrow.set()
    }

    /// ハンドルの上では十字、面の内側では手のひら、それ以外は矢印。
    private func updateCursor(at point: CGPoint) {
        if hoveredCorner != nil {
            NSCursor.crosshair.set()
        } else if let quad = selectedQuad, quad.contains(fromStage(ndc(from: point))) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        guard let key = event.charactersIgnoringModifiers?.unicodeScalars.first else {
            super.keyDown(with: event)
            return
        }

        if isEditingMask {
            switch key.value {
            case 0x1B, 0x0D, 0x03: // Esc / Return / Enter: マスク編集を終える
                state.endMaskEditing()
                hoveredMaskPoint = nil
                NSCursor.arrow.set()
                return
            case 0x7F, 0x08, UInt32(NSDeleteFunctionKey):
                deleteSelectedMaskPoint()
                return
            default:
                break
            }
        }

        switch key.value {
        case 0x1B: // Esc: 全ての出力ウィンドウを閉じる
            NSApp.sendAction(#selector(KasaneDocument.closeAllOutputs(_:)), to: nil, from: self)
            return
        case 0x20: // Space: 再生 / 一時停止
            NSApp.sendAction(#selector(KasaneDocument.togglePlayback(_:)), to: nil, from: self)
            return
        case 0x7F, 0x08, UInt32(NSDeleteFunctionKey): // Delete: 選択中のサーフェスを削除
            NSApp.sendAction(#selector(KasaneDocument.deleteSurface(_:)), to: nil, from: self)
            return
        default:
            break
        }

        guard let quad = selectedQuad else {
            super.keyDown(with: event)
            return
        }

        // 矢印キーで 1px (Shift で 10px) 微調整。ハンドルに乗っていればその角、そうでなければ面全体。
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        var delta = CGPoint.zero
        switch Int(key.value) {
        case NSLeftArrowFunctionKey: delta.x = -step
        case NSRightArrowFunctionKey: delta.x = step
        case NSUpArrowFunctionKey: delta.y = step
        case NSDownArrowFunctionKey: delta.y = -step
        default:
            super.keyDown(with: event)
            return
        }

        if let index = draggingCorner ?? hoveredCorner {
            let current = viewPoint(from: toStage(quad[index]))
            var nudged = quad
            nudged[index] = fromStage(ndc(from: CGPoint(x: current.x + delta.x, y: current.y + delta.y)))
            state.updateSelectedSurface(actionName: L("Nudge Corner")) { $0.shape = .quad(nudged) }
        } else {
            let origin = viewPoint(from: toStage(quad.p0))
            let moved = fromStage(ndc(from: CGPoint(x: origin.x + delta.x, y: origin.y + delta.y)))
            let nudged = quad.translated(by: moved - quad.p0)
            state.updateSelectedSurface(actionName: L("Nudge Surface")) { $0.shape = .quad(nudged) }
        }
    }

    // MARK: - Drag & Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        mediaURLs(from: sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = mediaURLs(from: sender)
        guard !urls.isEmpty else { return false }
        for url in urls {
            onOpenMedia?(url)
        }
        return true
    }

    private func mediaURLs(from info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: KasaneDocument.importableTypes.map(\.identifier),
        ]
        return info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }

    // MARK: - Coordinate helpers

    private func ndc(from point: CGPoint) -> SIMD2<Double> {
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        return SIMD2(
            Double(point.x / bounds.width) * 2 - 1,
            Double(point.y / bounds.height) * 2 - 1
        )
    }

    private func viewPoint(from ndc: SIMD2<Double>) -> CGPoint {
        CGPoint(
            x: CGFloat(ndc.x + 1) / 2 * bounds.width,
            y: CGFloat(ndc.y + 1) / 2 * bounds.height
        )
    }

    /// `quad` は出力 NDC。枠の変換を通してビュー座標で当たり判定する。
    private func cornerIndex(of quad: Quad, near point: CGPoint) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (index, corner) in quad.corners.enumerated() {
            let p = viewPoint(from: toStage(corner))
            let d = hypot(p.x - point.x, p.y - point.y)
            if d <= hitRadius, best.map({ d < $0.distance }) ?? true {
                best = (index, d)
            }
        }
        return best?.index
    }
}
