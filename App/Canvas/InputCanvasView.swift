import AppKit
import MetalKit
import KasaneCore

/// 入力側のキャンバス。選択中のサーフェスの素材を全体表示し、入力クロップの 4 隅を編集する。
///
/// クロップ座標は素材の UV (0...1、v は下向き) で `Surface.inputCrop` に持つ。
/// 表示は上下反転を適用したあとの向きなので、クロップは見たままの位置で編集できる。
@MainActor
final class InputCanvasView: MTKView, MappingStateObserver {
    private let state: MappingState
    private let renderer: QuadRenderer
    private var draggingCorner: Int?
    private var hoveredCorner: Int?
    private var dragStartSurface: Surface?
    private var isMovingCrop = false
    private var lastDragPoint: CGPoint = .zero
    /// 素材を収めた矩形の頂点バッファ。サイズが変わったときだけ作り直す。
    private var fitGeometry: SurfaceGeometry?

    /// 動画や画像のファイルがドロップされたときに呼ばれる (選択中の面に貼る)。
    var onOpenMedia: (@MainActor (URL) -> Void)?
    /// 素材をドラッグして、この上に来ている間は true (枠を白く出す)。
    private var isDropTargeted = false {
        didSet {
            if oldValue != isDropTargeted { needsDisplay = true }
        }
    }

    /// ハンドルの当たり判定半径 (ポイント)。
    private let hitRadius: CGFloat = 14
    /// 素材の周囲に空ける余白 (NDC の比率)。
    private let margin = 0.92

    init(frame: CGRect, state: MappingState, renderer: QuadRenderer) {
        self.state = state
        self.renderer = renderer
        super.init(frame: frame, device: renderer.device)

        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1)
        isPaused = true
        enableSetNeedsDisplay = true
        registerForDraggedTypes(CanvasDrop.types)

        let tracking = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)

        state.addObserver(self)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var acceptsFirstResponder: Bool { true }
    /// 別のウィンドウが手前でも、最初のクリックをそのまま操作として受ける。
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        // 素材を落とせるときは、ペインの縁を白い枠で囲む
        let dropFrame: [SIMD2<Double>]? = isDropTargeted ? [[-0.98, 0.98], [0.98, 0.98], [0.98, -0.98], [-0.98, -0.98]] : nil
        guard let surface = state.selectedSurface, let texture = state.texture(for: surface) else {
            var overlay = OverlaySpec()
            overlay.dropTarget = dropFrame
            renderer.draw(items: [], overlay: overlay, in: self)
            return
        }

        let fit = fittedQuad(textureWidth: texture.width, textureHeight: texture.height)
        let key = SurfaceGeometryKey(shape: .quad(fit), inputCrop: .unitSquare, isFlippedVertically: surface.isFlippedVertically)
        if fitGeometry?.key != key {
            fitGeometry = SurfaceGeometryBuilder.build(key: key, device: renderer.device, reusing: fitGeometry)
        }
        guard let geometry = fitGeometry else { return }
        let item = SurfaceDrawItem(geometry: geometry, texture: texture, maskTexture: nil, params: SurfaceParams(opacity: 1, color: .identity), blendMode: .normal)

        let crop = ndcQuad(fromUV: surface.inputCrop, fit: fit)
        var overlay = OverlaySpec()
        overlay.outlines = [(crop.corners, true)]
        overlay.handles = crop.corners
        overlay.highlightedHandle = draggingCorner ?? hoveredCorner
        overlay.dropTarget = dropFrame

        renderer.draw(items: [item], overlay: overlay, in: self)
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    func mappingStateDidChange(_ state: MappingState) {
        needsDisplay = true
    }

    func mappingStateDidAdvanceFrame(_ state: MappingState) {
        // 選んでいるサーフェスの素材が進んだときだけ描き直す
        guard let id = state.selectedSurface?.sourceID, state.advancedSourceIDs.contains(id) else { return }
        needsDisplay = true
    }

    // MARK: - Actions

    @objc func resetCrop(_ sender: Any?) {
        state.updateSelectedSurface(actionName: L("Reset Crop")) { $0.inputCrop = .unitSquare }
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        guard let crop = currentCropNDC else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let index = cornerIndex(of: crop, near: point) {
            draggingCorner = index
            dragStartSurface = state.selectedSurface
        } else if crop.contains(ndc(from: point)) {
            // 枠の内側を掴んだら全体を動かす
            isMovingCrop = true
            dragStartSurface = state.selectedSurface
            lastDragPoint = point
            NSCursor.closedHand.set()
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard var surface = state.selectedSurface, let fit = currentFit else { return }
        let point = convert(event.locationInWindow, from: nil)

        if let index = draggingCorner {
            var uv = uv(fromNDC: ndc(from: point), fit: fit)
            uv.x = min(max(uv.x, 0), 1)
            uv.y = min(max(uv.y, 0), 1)
            surface.inputCrop[index] = uv
            state.previewSurface(surface)
        } else if isMovingCrop {
            let delta = uv(fromNDC: ndc(from: point), fit: fit) - uv(fromNDC: ndc(from: lastDragPoint), fit: fit)
            lastDragPoint = point
            surface.inputCrop = Self.translate(surface.inputCrop, by: delta)
            state.previewSurface(surface)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if let start = dragStartSurface, let current = state.selectedSurface, current.id == start.id {
            let actionName = isMovingCrop ? L("Move Crop") : L("Move Crop Corner")
            state.updateSurface(current, undoingFrom: start, actionName: actionName)
        }
        dragStartSurface = nil
        draggingCorner = nil
        isMovingCrop = false
        updateCursor(at: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    /// クロップ全体を動かす。はみ出さないように移動量を素材の範囲 (0...1) に収める。
    private static func translate(_ crop: Quad, by delta: SIMD2<Double>) -> Quad {
        let box = crop.boundingBox
        let dx = min(max(delta.x, -box.min.x), 1 - box.max.x)
        let dy = min(max(delta.y, -box.min.y), 1 - box.max.y)
        return crop.translated(by: SIMD2(dx, dy))
    }

    private func updateCursor(at point: CGPoint) {
        guard !CanvasEdge.isNearSide(point, in: bounds) else { return }
        if hoveredCorner != nil {
            NSCursor.crosshair.set()
        } else if let crop = currentCropNDC, crop.contains(ndc(from: point)) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = currentCropNDC.flatMap { cornerIndex(of: $0, near: point) }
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
        // 左右へ出たときは区切り線のカーソルに任せる
        if !CanvasEdge.isNearSide(convert(event.locationInWindow, from: nil), in: bounds) {
            NSCursor.arrow.set()
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let key = event.charactersIgnoringModifiers?.unicodeScalars.first,
              var surface = state.selectedSurface,
              let fit = currentFit
        else {
            super.keyDown(with: event)
            return
        }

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
            let current = viewPoint(from: ndc(fromUV: surface.inputCrop[index], fit: fit))
            var uv = uv(fromNDC: ndc(from: CGPoint(x: current.x + delta.x, y: current.y + delta.y)), fit: fit)
            uv.x = min(max(uv.x, 0), 1)
            uv.y = min(max(uv.y, 0), 1)
            surface.inputCrop[index] = uv
            state.updateSurface(surface, undoingFrom: state.selectedSurface ?? surface, actionName: L("Nudge Crop Corner"))
        } else {
            let origin = viewPoint(from: ndc(fromUV: surface.inputCrop.p0, fit: fit))
            let moved = uv(fromNDC: ndc(from: CGPoint(x: origin.x + delta.x, y: origin.y + delta.y)), fit: fit)
            surface.inputCrop = Self.translate(surface.inputCrop, by: moved - surface.inputCrop.p0)
            state.updateSurface(surface, undoingFrom: state.selectedSurface ?? surface, actionName: L("Nudge Crop"))
        }
    }

    // MARK: - Geometry

    private var currentFit: Quad? {
        guard let surface = state.selectedSurface, let texture = state.texture(for: surface) else { return nil }
        return fittedQuad(textureWidth: texture.width, textureHeight: texture.height)
    }

    private var currentCropNDC: Quad? {
        guard let surface = state.selectedSurface, let fit = currentFit else { return nil }
        return ndcQuad(fromUV: surface.inputCrop, fit: fit)
    }

    /// 素材のアスペクト比を保ってビューに収めた矩形 (NDC)。
    private func fittedQuad(textureWidth: Int, textureHeight: Int) -> Quad {
        guard bounds.width > 0, bounds.height > 0, textureWidth > 0, textureHeight > 0 else {
            return Quad(p0: [-1, 1], p1: [1, 1], p2: [1, -1], p3: [-1, -1])
        }
        let viewAspect = Double(bounds.width / bounds.height)
        let textureAspect = Double(textureWidth) / Double(textureHeight)
        var halfWidth = margin
        var halfHeight = margin
        if textureAspect > viewAspect {
            halfHeight = margin * viewAspect / textureAspect
        } else {
            halfWidth = margin * textureAspect / viewAspect
        }
        return Quad(
            p0: [-halfWidth, halfHeight],
            p1: [halfWidth, halfHeight],
            p2: [halfWidth, -halfHeight],
            p3: [-halfWidth, -halfHeight]
        )
    }

    private func ndc(fromUV uv: SIMD2<Double>, fit: Quad) -> SIMD2<Double> {
        SIMD2(
            fit.p0.x + uv.x * (fit.p1.x - fit.p0.x),
            fit.p0.y - uv.y * (fit.p0.y - fit.p3.y)
        )
    }

    private func uv(fromNDC ndc: SIMD2<Double>, fit: Quad) -> SIMD2<Double> {
        SIMD2(
            (ndc.x - fit.p0.x) / (fit.p1.x - fit.p0.x),
            (fit.p0.y - ndc.y) / (fit.p0.y - fit.p3.y)
        )
    }

    private func ndcQuad(fromUV crop: Quad, fit: Quad) -> Quad {
        Quad(
            p0: ndc(fromUV: crop.p0, fit: fit),
            p1: ndc(fromUV: crop.p1, fit: fit),
            p2: ndc(fromUV: crop.p2, fit: fit),
            p3: ndc(fromUV: crop.p3, fit: fit)
        )
    }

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

    private func cornerIndex(of quad: Quad, near point: CGPoint) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (index, corner) in quad.corners.enumerated() {
            let p = viewPoint(from: corner)
            let d = hypot(p.x - point.x, p.y - point.y)
            if d <= hitRadius, best.map({ d < $0.distance }) ?? true {
                best = (index, d)
            }
        }
        return best?.index
    }

    // MARK: - Drag & Drop (サイドバーの素材、Finder のファイル)

    /// 素材は選択中の面に貼る。面を選んでいなければ受けない。
    private func dropOperation(for info: NSDraggingInfo) -> NSDragOperation {
        guard state.selectedSurface != nil else { return [] }
        if CanvasDrop.sourceID(from: info, in: state) != nil { return .copy }
        return CanvasDrop.mediaURLs(from: info).isEmpty ? [] : .copy
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = dropOperation(for: sender)
        isDropTargeted = !operation.isEmpty
        return operation
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTargeted = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTargeted = false
        guard state.selectedSurface != nil else { return false }
        if let id = CanvasDrop.sourceID(from: sender, in: state) {
            state.assignSource(id, toSelectedSurface: ())
            return true
        }
        let urls = CanvasDrop.mediaURLs(from: sender)
        for url in urls {
            onOpenMedia?(url)
        }
        return !urls.isEmpty
    }
}
