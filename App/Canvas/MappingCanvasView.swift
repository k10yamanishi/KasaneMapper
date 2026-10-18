import AppKit
import MetalKit
import UniformTypeIdentifiers
import KasaneCore

/// 出力側のマッピングキャンバス。
///
/// 全サーフェスを出力 NDC で描き、選択中のサーフェスのハンドル (四隅、またはメッシュの制御点) をドラッグして変形する。
/// 面の内側を掴めば全体が動く。マスク編集モードでは点を打つ。
/// 座標は出力 NDC (-1...1、y 上向き) で `MappingState` に持ち、出力ウィンドウと共有する。
@MainActor
final class MappingCanvasView: MTKView, MappingStateObserver {
    private let state: MappingState
    private let renderer: QuadRenderer

    private var draggingHandle: Int?
    private var hoveredHandle: Int?
    /// ドラッグ開始時のサーフェス。確定時に Undo を登録するために持つ。
    private var dragStartSurface: Surface?
    /// 面の内側を掴んで全体を動かしている最中か。
    private var isMovingSurface = false
    /// 直前のドラッグ位置 (ビュー座標)。全体移動の差分に使う。
    private var lastDragPoint: CGPoint = .zero
    /// マスク編集中にドラッグしている点。
    private var draggingMaskPoint: Int?
    private var hoveredMaskPoint: Int?
    /// マスク編集モードでないときに直接ドラッグしているマスクの点 (マスク番号, 点番号)。
    private var draggingMaskRef: (mask: Int, point: Int)?
    private var hoveredMaskRef: (mask: Int, point: Int)?
    /// マスク編集モードで、多角形の内側を掴んでマスク全体を動かしている最中か。
    private var isMovingMask = false
    /// マスク全体のドラッグが動かずに終わったときに点を打つ位置 (パラメータ座標)。
    private var pendingMaskPoint: SIMD2<Double>?
    private var maskDragMoved = false
    private var maskDragStart: CGPoint = .zero
    private var lastMaskParam: SIMD2<Double> = .zero

    /// 動画や画像のファイルがドロップされたときに呼ばれる (選択中の面に貼る)。
    var onOpenMedia: (@MainActor (URL) -> Void)?
    /// 素材をドラッグしてきたときに、落とすと貼られる面 (カーソルの下の面)。
    private var dropTargetSurfaceID: UUID? {
        didSet {
            if oldValue != dropTargetSurfaceID { needsDisplay = true }
        }
    }
    /// 初回ガイド。新規書類で、最初のドラッグかクリックまで出す。
    var showsGuide = false {
        didSet {
            guideCard.isHidden = !showsGuide
            needsLayout = true
        }
    }
    private let guideCard = GuideCardView()

    /// 面の中身を描かず、輪郭とハンドルだけを出す (位置合わせ中に素材が邪魔なとき)。出力ウィンドウには影響しない。
    var isXRay = false {
        didSet {
            if oldValue != isXRay { needsDisplay = true }
        }
    }
    /// 編集中の出力のアスペクト比 (幅 / 高さ)。nil なら 16:9 とみなす。
    var outputAspectRatio: (@MainActor () -> Double?)?
    /// 編集中の出力のエッジブレンド。nil なら描かない。
    var outputEdgeBlend: (@MainActor () -> EdgeBlend?)?
    /// 編集中の出力の明るさ。nil なら 1。
    var outputBrightness: (@MainActor () -> Double?)?
    /// 座標表示に使う出力のピクセル数。nil なら 1920×1080 とみなす。
    var outputPixelSize: (@MainActor () -> (width: Int, height: Int)?)?

    /// 左下の状態表示 (カーソルの出力ピクセル座標とズーム率)。
    private let statusPill = StatusPillView()
    private var cursorPoint: CGPoint?

    private func updateStatus() {
        var parts: [String] = []
        if let transientStatus {
            parts.append(transientStatus)
        } else if let point = cursorPoint {
            let size = outputPixelSize?() ?? (1920, 1080)
            let ndc = fromStage(ndc(from: point))
            let x = (ndc.x + 1) / 2 * Double(size.width)
            let y = (1 - ndc.y) / 2 * Double(size.height)
            parts.append("\(Int(x.rounded())), \(Int(y.rounded())) px")
        }
        parts.append("\(Int((zoom * 100).rounded()))%")
        statusPill.text = parts.joined(separator: "   ")
    }

    /// ハンドルの当たり判定半径 (ポイント)。
    private let hitRadius: CGFloat = 14
    /// 出力の枠の周囲に空ける余白 (NDC の比率)。
    private let stageMargin = 0.95
    /// 外周と格子線は形が変わったときだけ計算する (メッシュの評価は毎フレームやると重い)。
    private var outlineCache: [UUID: (shape: SurfaceShape, outline: [SIMD2<Double>], grid: [[SIMD2<Double>]])] = [:]

    // MARK: Snapping (他の面の角と出力枠への吸着)

    static let snapDefaultsKey = "KasaneSnapEnabled"
    /// アプリ全体の設定。表示メニューで切り替える。⌘ を押しながらドラッグすると一時的に切れる。
    static var isSnappingEnabled: Bool {
        get { UserDefaults.standard.object(forKey: snapDefaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: snapDefaultsKey) }
    }
    /// 吸着する距離 (ポイント)。
    private let snapRadius: CGFloat = 8
    /// ドラッグ中に吸着したガイド (ビュー NDC の折れ線)。
    private var snapGuides: [[SIMD2<Double>]] = []
    /// 面全体を動かしているときの、動かす面ごとの開始時の状態と吸着前の形 (複数選択なら全部)。
    private var movingSurfaces: [(start: Surface, unsnapped: SurfaceShape)] = []
    /// 矩形選択のドラッグ開始点とその枠 (ビュー座標)。
    private var marqueeStart: CGPoint?
    private var marqueeRect: CGRect?

    // MARK: Transform gizmo (選択中の面を回す / 拡縮するつまみ)

    private enum GizmoKnob {
        case rotate, scale
    }

    /// つまみの位置 (ビュー座標)。選択中の面をまとめた外接矩形の外側に置く。
    private struct Gizmo {
        var box: CGRect
        var rotateStem: CGPoint
        var rotateKnob: CGPoint
        var scaleStem: CGPoint
        var scaleKnob: CGPoint

        func position(of knob: GizmoKnob) -> CGPoint {
            knob == .rotate ? rotateKnob : scaleKnob
        }
    }

    /// つまみをドラッグしている間の基準。
    private struct GizmoDrag {
        var knob: GizmoKnob
        /// 回す / 拡縮する中心 (出力 NDC とビュー座標)。
        var center: SIMD2<Double>
        var centerView: CGPoint
        var startAngle: Double
        var startDistance: Double
        var surfaces: [Surface]
    }

    private var hoveredKnob: GizmoKnob?
    private var gizmoDrag: GizmoDrag?
    /// ドラッグ中やつまみに触れているときに状態表示へ出す説明。
    private var transientStatus: String? {
        didSet {
            if oldValue != transientStatus { updateStatus() }
        }
    }

    init(frame: CGRect, state: MappingState, renderer: QuadRenderer) {
        self.state = state
        self.renderer = renderer
        super.init(frame: frame, device: renderer.device)

        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0.09, green: 0.09, blue: 0.10, alpha: 1)
        // 必要なときだけ描く。ライブ素材のフレームは MappingState のクロックが needsDisplay で知らせる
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

        guideCard.isHidden = true
        guideCard.onDismiss = { [weak self] in self?.showsGuide = false }
        addSubview(guideCard)
        addSubview(statusPill)
        updateStatus()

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
        let outputID = state.editingOutputID
        let stage = stageQuad
        var overlay = OverlaySpec()
        overlay.stage = Quad(p0: toStage([-1, 1]), p1: toStage([1, 1]), p2: toStage([1, -1]), p3: toStage([-1, -1]))
        overlay.outlines = visibleSurfaces.map { surface in
            (outline(for: surface).map(toStage), state.isSelected(surface.id))
        }
        // 図形で切り抜いている面は、その輪郭も出す (四角の枠は位置合わせ用に残す)
        for surface in visibleSurfaces where surface.clipShape != .none {
            let points = surface.clipShape.outline.map { toStage(paramToOutput($0, shape: surface.shape)) }
            overlay.outlines.append((points, state.isSelected(surface.id)))
        }

        if let surface = state.selectedSurface {
            if case .mesh = surface.shape {
                overlay.gridLines = gridLines(for: surface).map { $0.map(toStage) }
            }
            if let activeIndex = state.activeMaskIndex {
                // マスク編集モード: 形のハンドルは出さず、マスクの多角形と点を出す
                let toView = { (p: SIMD2<Double>) in self.toStage(self.paramToOutput(p, shape: surface.shape)) }
                overlay.maskPolygons = surface.masks.map { $0.outline.map(toView) }
                overlay.maskHandles = surface.masks[activeIndex].points.map(toView)
                overlay.highlightedMaskPoint = draggingMaskPoint ?? hoveredMaskPoint ?? state.maskEditing?.selectedPoint
            } else {
                if !surface.masks.isEmpty {
                    let toView = { (p: SIMD2<Double>) in self.toStage(self.paramToOutput(p, shape: surface.shape)) }
                    overlay.maskPolygons = surface.masks.map { $0.outline.map(toView) }
                    if !surface.isLocked {
                        // 編集モードでなくてもマスクの点は直接掴める
                        overlay.maskHandles = surface.masks.flatMap { $0.points.map(toView) }
                        overlay.highlightedMaskPoint = flattenedMaskIndex(of: draggingMaskRef ?? hoveredMaskRef, in: surface)
                    }
                }
                if !surface.isLocked {
                    overlay.handles = handles(of: surface.shape).map(toStage)
                    overlay.highlightedHandle = draggingHandle ?? hoveredHandle ?? state.validFocusedHandleIndex
                }
            }
        }
        overlay.snapGuides = snapGuides
        if let gizmo = gizmo() {
            overlay.gizmo = gizmoPaths(gizmo)
        }
        if let id = dropTargetSurfaceID, let target = state.surface(id: id) {
            overlay.dropTarget = outline(for: target).map(toStage)
        }
        if state.showsAlignmentPattern {
            let t = (state.alignmentPhase / 4).truncatingRemainder(dividingBy: 1)
            let x = -1 + 2 * t
            overlay.snapGuides.append([toStage(SIMD2(x, -1)), toStage(SIMD2(x, 1))])
        }
        if let rect = marqueeRect {
            overlay.selectionRect = [
                ndc(from: CGPoint(x: rect.minX, y: rect.minY)), ndc(from: CGPoint(x: rect.maxX, y: rect.minY)),
                ndc(from: CGPoint(x: rect.maxX, y: rect.maxY)), ndc(from: CGPoint(x: rect.minX, y: rect.maxY)),
            ]
        }

        let transform = StageTransform(
            scale: SIMD2(Float(stage.p1.x * zoom), Float(stage.p0.y * zoom)),
            offset: SIMD2(Float(pan.x), Float(pan.y))
        )
        let referenceItems = state.referenceDrawItem().map { [$0] } ?? []
        renderer.draw(
            items: referenceItems + (isXRay ? [] : state.drawItems(for: outputID)),
            overlay: overlay,
            stage: transform,
            edgeBlend: outputEdgeBlend?(),
            brightness: outputBrightness?() ?? 1,
            in: self
        )
    }

    override func layout() {
        super.layout()
        if !guideCard.isHidden {
            let width = min(bounds.width - 32, 380)
            let size = guideCard.preferredSize(width: width)
            guideCard.frame = NSRect(x: (bounds.width - size.width) / 2, y: bounds.height - size.height - 16, width: size.width, height: size.height)
        }
        let pill = statusPill.preferredSize
        statusPill.frame = NSRect(x: 10, y: 10, width: pill.width, height: pill.height)
        needsDisplay = true
    }

    func mappingStateDidChange(_ state: MappingState) {
        needsDisplay = true
    }

    func mappingStateDidAdvanceFrame(_ state: MappingState) {
        guard state.hasAdvancedFrame(on: state.editingOutputID) || state.showsAlignmentPattern else { return }
        needsDisplay = true
    }

    // MARK: - Shape helpers (出力 NDC)

    private var selectedShape: SurfaceShape? {
        state.selectedSurface?.shape
    }

    /// ドラッグできる点。四隅、またはメッシュの制御点。
    private func handles(of shape: SurfaceShape) -> [SIMD2<Double>] {
        SurfaceOutline.handles(of: shape)
    }

    private func shape(_ shape: SurfaceShape, movingHandle index: Int, to point: SIMD2<Double>) -> SurfaceShape {
        SurfaceOutline.shape(shape, movingHandle: index, to: point)
    }

    /// 面の外周と格子線。形が同じならキャッシュを返す。
    private func cachedCurves(for surface: Surface) -> (outline: [SIMD2<Double>], grid: [[SIMD2<Double>]]) {
        if let cached = outlineCache[surface.id], cached.shape == surface.shape {
            return (cached.outline, cached.grid)
        }
        let outline = outline(of: surface.shape)
        let grid: [[SIMD2<Double>]]
        if case .mesh(let mesh) = surface.shape {
            grid = gridLines(of: mesh)
        } else {
            grid = []
        }
        outlineCache[surface.id] = (surface.shape, outline, grid)
        return (outline, grid)
    }

    private func outline(for surface: Surface) -> [SIMD2<Double>] {
        cachedCurves(for: surface).outline
    }

    private func gridLines(for surface: Surface) -> [[SIMD2<Double>]] {
        cachedCurves(for: surface).grid
    }

    private func outline(of shape: SurfaceShape) -> [SIMD2<Double>] {
        SurfaceOutline.outline(of: shape)
    }

    private func gridLines(of mesh: MeshWarp) -> [[SIMD2<Double>]] {
        SurfaceOutline.gridLines(of: mesh)
    }

    private func shapeContains(_ surface: Surface, _ point: SIMD2<Double>) -> Bool {
        Quad.polygon(outline(for: surface), contains: point)
    }

    private func previewSelectedShape(_ shape: SurfaceShape) {
        guard var surface = state.selectedSurface else { return }
        surface.shape = shape
        state.previewSurface(surface)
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

    /// ズーム倍率 (1 = 枠がビューに収まる)。
    private var zoom = 1.0
    private let zoomRange = 0.25...8.0
    /// パン (ビュー NDC)。
    private var pan = SIMD2<Double>(0, 0)
    /// 中ボタン (ホイールのクリック) のドラッグで表示位置を動かしている最中か。
    private var isPanning = false
    private var lastPanPoint: CGPoint = .zero

    /// ビュー座標の差分だけ表示位置を動かす。
    private func panBy(dx: CGFloat, dy: CGFloat) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        pan.x += Double(dx / bounds.width) * 2
        pan.y += Double(dy / bounds.height) * 2
        needsDisplay = true
    }

    /// 中ボタンのドラッグでパン (Blender や TouchDesigner と同じ)。
    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            super.otherMouseDown(with: event)
            return
        }
        isPanning = true
        lastPanPoint = convert(event.locationInWindow, from: nil)
        NSCursor.closedHand.set()
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard isPanning else {
            super.otherMouseDragged(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        panBy(dx: point.x - lastPanPoint.x, dy: point.y - lastPanPoint.y)
        lastPanPoint = point
    }

    override func otherMouseUp(with event: NSEvent) {
        guard isPanning else {
            super.otherMouseUp(with: event)
            return
        }
        isPanning = false
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    /// 出力 NDC → ビュー NDC (枠の中に縮め、ズームとパンをかける)。
    private func toStage(_ p: SIMD2<Double>) -> SIMD2<Double> {
        let stage = stageQuad
        return SIMD2(p.x * stage.p1.x * zoom + pan.x, p.y * stage.p0.y * zoom + pan.y)
    }

    /// ビュー NDC → 出力 NDC。
    private func fromStage(_ p: SIMD2<Double>) -> SIMD2<Double> {
        let stage = stageQuad
        return SIMD2((p.x - pan.x) / (stage.p1.x * zoom), (p.y - pan.y) / (stage.p0.y * zoom))
    }

    // MARK: - Zoom / Pan

    /// カーソルの下の出力座標を固定したままズームする。
    private func setZoom(_ newZoom: Double, around point: CGPoint) {
        let clamped = min(max(newZoom, zoomRange.lowerBound), zoomRange.upperBound)
        guard clamped != zoom else { return }
        let anchorView = ndc(from: point)
        let anchorOutput = fromStage(anchorView)
        zoom = clamped
        let stage = stageQuad
        pan = SIMD2(anchorView.x - anchorOutput.x * stage.p1.x * zoom, anchorView.y - anchorOutput.y * stage.p0.y * zoom)
        updateStatus()
        needsDisplay = true
    }

    func zoomToFit() {
        zoom = 1
        pan = .zero
        updateStatus()
        needsDisplay = true
    }

    func zoomIn() {
        setZoom(zoom * 1.25, around: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    func zoomOut() {
        setZoom(zoom / 1.25, around: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    /// トラックパッドのピンチ。
    override func magnify(with event: NSEvent) {
        setZoom(zoom * (1 + Double(event.magnification)), around: convert(event.locationInWindow, from: nil))
    }

    /// マウスのホイール回転はズーム、トラックパッドの 2 本指スクロールはパン。
    /// 見分けは「ジェスチャの段階 (phase) があるか」で行う。トラックパッドと Magic Mouse のスクロールは began / changed / ended の段階を持ち、
    /// ホイール回転には無い。移動量の細かさ (hasPreciseScrollingDeltas) は Logi Options+ などのドライバがホイールでも細かくするので使えない。
    /// ⌘ を押していればどちらでもズーム。
    override func scrollWheel(with event: NSEvent) {
        let isGesture = !event.phase.isEmpty || !event.momentumPhase.isEmpty
        if isGesture && !event.modifierFlags.contains(.command) {
            panBy(dx: event.scrollingDeltaX, dy: -event.scrollingDeltaY)
        } else {
            let multiplier = event.hasPreciseScrollingDeltas ? 1.0 : 10.0
            let factor = pow(1.0025, Double(event.scrollingDeltaY) * multiplier)
            setZoom(zoom * factor, around: convert(event.locationInWindow, from: nil))
        }
    }

    /// 編集中の出力に載っているサーフェス (奥から手前)。
    private var visibleSurfaces: [Surface] {
        state.surfaces.filter { state.surface($0, appearsOn: state.editingOutputID) }
    }

    // MARK: - Mask editing

    private var isEditingMask: Bool {
        state.activeMaskIndex != nil
    }

    /// 面のパラメータ座標 (0...1) → 出力 NDC。
    private func paramToOutput(_ p: SIMD2<Double>, shape: SurfaceShape) -> SIMD2<Double> {
        switch shape {
        case .quad(let quad): return Homography.squareToQuad(quad).apply(p)
        case .mesh(let mesh): return mesh.evaluate(u: p.x, v: p.y)
        }
    }

    /// 出力 NDC → 面のパラメータ座標。
    private func outputToParam(_ p: SIMD2<Double>, shape: SurfaceShape) -> SIMD2<Double> {
        switch shape {
        case .quad(let quad): return Homography.squareToQuad(quad).inverse.apply(p)
        case .mesh(let mesh): return mesh.parameter(for: p)
        }
    }

    private func maskPointIndex(near point: CGPoint) -> Int? {
        guard let surface = state.selectedSurface, let index = state.activeMaskIndex else { return nil }
        var best: (index: Int, distance: CGFloat)?
        for (i, p) in surface.masks[index].points.enumerated() {
            let v = viewPoint(from: toStage(paramToOutput(p, shape: surface.shape)))
            let d = hypot(v.x - point.x, v.y - point.y)
            if d <= hitRadius, best.map({ d < $0.distance }) ?? true {
                best = (i, d)
            }
        }
        return best?.index
    }

    /// 選択中の面の全マスクから、近い点を探す (編集モード外の直接操作用)。
    private func maskPointRef(near point: CGPoint) -> (mask: Int, point: Int)? {
        guard let surface = state.selectedSurface else { return nil }
        var best: (ref: (mask: Int, point: Int), distance: CGFloat)?
        for (m, mask) in surface.masks.enumerated() {
            for (i, p) in mask.points.enumerated() {
                let v = viewPoint(from: toStage(paramToOutput(p, shape: surface.shape)))
                let d = hypot(v.x - point.x, v.y - point.y)
                if d <= hitRadius, best.map({ d < $0.distance }) ?? true {
                    best = ((m, i), d)
                }
            }
        }
        return best?.ref
    }

    /// 選択中の面のマスクの辺のうち、カーソルに近いもの。戻り値は (マスク番号, 挿入位置, 辺上の点のパラメータ座標)。
    /// `only` を渡すとそのマスクだけを見る (編集モード用)。
    private func maskEdgeHit(near point: CGPoint, only: Int? = nil) -> (mask: Int, insertAt: Int, param: SIMD2<Double>)? {
        guard let surface = state.selectedSurface else { return nil }
        var best: (mask: Int, insertAt: Int, view: CGPoint, distance: CGFloat)?
        for (m, mask) in surface.masks.enumerated() where only.map({ $0 == m }) ?? true {
            // 曲線のマスクは、見えている曲線そのものに当てる (点 i と i+1 の間の折れ線)
            for (i, segment) in mask.segmentPolylines().enumerated() {
                let views = segment.map { viewPoint(from: toStage(paramToOutput($0, shape: surface.shape))) }
                for k in 0..<(views.count - 1) {
                    let (q, d) = Self.closestPoint(on: views[k], views[k + 1], to: point)
                    if d <= hitRadius, best.map({ d < $0.distance }) ?? true {
                        best = (m, i + 1, q, d)
                    }
                }
            }
        }
        guard let best else { return nil }
        return (best.mask, best.insertAt, outputToParam(fromStage(ndc(from: best.view)), shape: surface.shape))
    }

    /// 線分 ab 上で p に最も近い点と、その距離。
    private static func closestPoint(on a: CGPoint, _ b: CGPoint, to p: CGPoint) -> (CGPoint, CGFloat) {
        let ab = CGPoint(x: b.x - a.x, y: b.y - a.y)
        let length2 = ab.x * ab.x + ab.y * ab.y
        let t = length2 > 0 ? max(0, min(1, ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / length2)) : 0
        let q = CGPoint(x: a.x + ab.x * t, y: a.y + ab.y * t)
        return (q, hypot(q.x - p.x, q.y - p.y))
    }

    /// マスクの点を消す。`minimum` 個は残す (編集モード外では 3 点を下回らせない)。
    private func deleteMaskPoint(mask: Int, point: Int, minimum: Int) {
        guard let surface = state.selectedSurface, surface.masks.indices.contains(mask),
              surface.masks[mask].points.indices.contains(point), surface.masks[mask].points.count > minimum
        else { return }
        state.updateSelectedSurface(actionName: L("Delete Mask Point")) { $0.masks[mask].points.remove(at: point) }
        state.selectMaskPoint(nil)
        hoveredMaskRef = nil
        hoveredMaskPoint = nil
        needsDisplay = true
    }

    /// 辺の上に点を挿入して、そのままドラッグを始める。Undo は挿入前の形へ戻す。
    private func insertMaskPoint(_ edge: (mask: Int, insertAt: Int, param: SIMD2<Double>)) {
        guard let surface = state.selectedSurface else { return }
        dragStartSurface = surface
        var updated = surface
        updated.masks[edge.mask].points.insert(edge.param, at: edge.insertAt)
        state.previewSurface(updated)
    }

    /// 全マスクの点を 1 列に並べたときの添字 (オーバーレイの強調用)。
    private func flattenedMaskIndex(of ref: (mask: Int, point: Int)?, in surface: Surface) -> Int? {
        guard let ref, surface.masks.indices.contains(ref.mask) else { return nil }
        return surface.masks.prefix(ref.mask).reduce(0) { $0 + $1.points.count } + ref.point
    }

    private func maskMouseDown(at point: CGPoint, clickCount: Int) {
        guard let shape = selectedShape, let index = state.activeMaskIndex else { return }
        if let pointIndex = maskPointIndex(near: point) {
            if clickCount == 2 {
                deleteMaskPoint(mask: index, point: pointIndex, minimum: 0)
                return
            }
            draggingMaskPoint = pointIndex
            dragStartSurface = state.selectedSurface
            state.selectMaskPoint(pointIndex)
        } else if clickCount == 1, let edge = maskEdgeHit(near: point, only: index) {
            // 辺をクリックすると、そこに点を足してそのまま動かせる
            insertMaskPoint(edge)
            draggingMaskPoint = edge.insertAt
            state.selectMaskPoint(edge.insertAt)
        } else {
            let param = outputToParam(fromStage(ndc(from: point)), shape: shape)
            if let mask = state.selectedSurface?.masks[index], mask.isUsable, Quad.polygon(mask.outline, contains: param) {
                // 多角形の内側: ドラッグならマスク全体を動かし、動かさなければ点を打つ
                isMovingMask = true
                maskDragMoved = false
                maskDragStart = point
                lastMaskParam = param
                pendingMaskPoint = param
                dragStartSurface = state.selectedSurface
                NSCursor.closedHand.set()
            } else {
                state.updateSelectedSurface(actionName: L("Add Mask Point")) { $0.masks[index].points.append(param) }
                state.selectMaskPoint((state.selectedSurface?.masks[index].points.count ?? 1) - 1)
            }
        }
        needsDisplay = true
    }

    private func maskMouseDragged(to point: CGPoint) {
        if isMovingMask, var surface = state.selectedSurface, let index = state.activeMaskIndex, surface.masks.indices.contains(index) {
            if !maskDragMoved {
                // 少し動かすまでは「クリック」として扱う
                guard hypot(point.x - maskDragStart.x, point.y - maskDragStart.y) > 3 else { return }
                maskDragMoved = true
            }
            let param = outputToParam(fromStage(ndc(from: point)), shape: surface.shape)
            let delta = param - lastMaskParam
            lastMaskParam = param
            surface.masks[index].points = surface.masks[index].points.map { $0 + delta }
            state.previewSurface(surface)
            return
        }
        guard let pointIndex = draggingMaskPoint, var surface = state.selectedSurface,
              let index = state.activeMaskIndex, surface.masks[index].points.indices.contains(pointIndex)
        else { return }
        surface.masks[index].points[pointIndex] = outputToParam(fromStage(ndc(from: point)), shape: surface.shape)
        state.previewSurface(surface)
    }

    private func maskMouseUp() {
        if isMovingMask {
            isMovingMask = false
            if maskDragMoved {
                if let start = dragStartSurface, let current = state.selectedSurface, current.id == start.id {
                    state.updateSurface(current, undoingFrom: start, actionName: L("Move Mask"))
                }
            } else if let param = pendingMaskPoint, let index = state.activeMaskIndex {
                state.updateSelectedSurface(actionName: L("Add Mask Point")) { $0.masks[index].points.append(param) }
                state.selectMaskPoint((state.selectedSurface?.masks[index].points.count ?? 1) - 1)
            }
            pendingMaskPoint = nil
            dragStartSurface = nil
            NSCursor.crosshair.set()
            needsDisplay = true
            return
        }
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

    // MARK: - Snapping

    private struct SnapTargets {
        var points: [SIMD2<Double>] = []
        let xs: [Double] = [-1, 0, 1]
        let ys: [Double] = [-1, 0, 1]
    }

    /// 動かしている面以外の表示中の面の角 (出力 NDC)。
    private func snapTargets(excluding ids: Set<UUID>) -> SnapTargets {
        var targets = SnapTargets()
        for surface in visibleSurfaces where !ids.contains(surface.id) && surface.isVisible {
            targets.points += handles(of: surface.shape)
        }
        return targets
    }

    /// 点を吸着させる。角が近ければ角へ、なければ枠の縁 / 中心線へ x と y を別々に寄せる。
    private func snap(_ p: SIMD2<Double>, targets: SnapTargets) -> (point: SIMD2<Double>, guides: [[SIMD2<Double>]]) {
        let v = viewPoint(from: toStage(p))
        var best: (point: SIMD2<Double>, distance: CGFloat)?
        for target in targets.points {
            let tv = viewPoint(from: toStage(target))
            let d = hypot(tv.x - v.x, tv.y - v.y)
            if d <= snapRadius, best.map({ d < $0.distance }) ?? true {
                best = (target, d)
            }
        }
        if let best {
            return (best.point, [crossGuide(at: toStage(best.point))])
        }

        var result = p
        var guides: [[SIMD2<Double>]] = []
        if let x = targets.xs.first(where: { abs(viewPoint(from: toStage(SIMD2($0, 0))).x - v.x) <= snapRadius }) {
            result.x = x
            guides.append([toStage(SIMD2(x, -1)), toStage(SIMD2(x, 1))])
        }
        if let y = targets.ys.first(where: { abs(viewPoint(from: toStage(SIMD2(0, $0))).y - v.y) <= snapRadius }) {
            result.y = y
            guides.append([toStage(SIMD2(-1, y)), toStage(SIMD2(1, y))])
        }
        return (result, guides)
    }

    /// 面全体を動かすときの補正。どれかの角が吸着先に近ければ、その分だけ全体をずらす。
    private func snapTranslation(ofPoints points: [SIMD2<Double>], targets: SnapTargets) -> (delta: SIMD2<Double>, guides: [[SIMD2<Double>]]) {
        var best: (delta: SIMD2<Double>, guides: [[SIMD2<Double>]], distance: CGFloat)?
        for handle in points {
            let snapped = snap(handle, targets: targets)
            let delta = snapped.point - handle
            guard delta != .zero else { continue }
            let a = viewPoint(from: toStage(handle))
            let b = viewPoint(from: toStage(snapped.point))
            let distance = hypot(a.x - b.x, a.y - b.y)
            if best.map({ distance < $0.distance }) ?? true {
                best = (delta, snapped.guides, distance)
            }
        }
        return best.map { ($0.delta, $0.guides) } ?? (.zero, [])
    }

    /// 吸着した角に描く小さな十字 (ビュー NDC)。
    private func crossGuide(at p: SIMD2<Double>) -> [SIMD2<Double>] {
        guard bounds.width > 0, bounds.height > 0 else { return [] }
        let dx = 12 / Double(bounds.width) * 2
        let dy = 12 / Double(bounds.height) * 2
        return [SIMD2(p.x - dx, p.y), SIMD2(p.x + dx, p.y), p, SIMD2(p.x, p.y - dy), SIMD2(p.x, p.y + dy)]
    }

    // MARK: - Transform gizmo

    /// つまみで動かす面 (選択中で、ロックされておらず、編集中の出力に載る面)。マスク編集中は出さない。
    private var gizmoTargets: [Surface] {
        guard !isEditingMask else { return [] }
        let shown = Set(visibleSurfaces.map(\.id))
        return state.selectedSurfaces.filter { !$0.isLocked && shown.contains($0.id) }
    }

    /// 外接矩形の上 (入らなければ下、それも無理なら内側) に回転のつまみ、右下 (入らなければ反対側) に拡縮のつまみを置く。
    private func gizmo() -> Gizmo? {
        let points = gizmoTargets.flatMap { $0.shape.allPoints }.map { viewPoint(from: toStage($0)) }
        guard let first = points.first else { return nil }
        var box = CGRect(origin: first, size: .zero)
        for p in points.dropFirst() {
            box = box.union(CGRect(origin: p, size: .zero))
        }
        let margin: CGFloat = 10
        let offset: CGFloat = 30
        let rotateY: CGFloat
        let stemY: CGFloat
        if box.maxY + offset <= bounds.height - margin {
            (stemY, rotateY) = (box.maxY, box.maxY + offset)
        } else if box.minY - offset >= margin {
            (stemY, rotateY) = (box.minY, box.minY - offset)
        } else {
            (stemY, rotateY) = (box.maxY, box.maxY - offset)
        }
        let diagonal = offset * 0.7
        let right = box.maxX + diagonal <= bounds.width - margin
        let below = box.minY - diagonal >= margin
        let scaleStem = CGPoint(x: right ? box.maxX : box.minX, y: below ? box.minY : box.maxY)
        let scaleKnob = CGPoint(x: scaleStem.x + (right ? diagonal : -diagonal), y: scaleStem.y + (below ? -diagonal : diagonal))
        return Gizmo(
            box: box,
            rotateStem: CGPoint(x: box.midX, y: stemY),
            rotateKnob: CGPoint(x: box.midX, y: rotateY),
            scaleStem: scaleStem,
            scaleKnob: scaleKnob
        )
    }

    /// 回転のつまみは丸、拡縮のつまみは四角。柄で枠とつなぐ。
    private func gizmoPaths(_ gizmo: Gizmo) -> [OverlayPath] {
        let active = gizmoDrag?.knob ?? hoveredKnob
        func toward(_ from: CGPoint, _ to: CGPoint, stoppingShortBy distance: CGFloat) -> CGPoint {
            let length = hypot(to.x - from.x, to.y - from.y)
            guard length > distance else { return from }
            let t = (length - distance) / length
            return CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
        }
        var paths: [OverlayPath] = []
        let rotateLit = active == .rotate
        let r = gizmo.rotateKnob
        paths.append(OverlayPath(points: [gizmo.rotateStem, toward(gizmo.rotateStem, r, stoppingShortBy: 7)].map(ndc(from:)), isClosed: false, isHighlighted: rotateLit))
        for radius in [7.0, 6.3] {
            let circle = (0..<24).map { i -> SIMD2<Double> in
                let angle = Double(i) / 24 * 2 * .pi
                return ndc(from: CGPoint(x: r.x + radius * cos(angle), y: r.y + radius * sin(angle)))
            }
            paths.append(OverlayPath(points: circle, isClosed: true, isHighlighted: rotateLit))
        }
        let scaleLit = active == .scale
        let k = gizmo.scaleKnob
        paths.append(OverlayPath(points: [gizmo.scaleStem, toward(gizmo.scaleStem, k, stoppingShortBy: 7)].map(ndc(from:)), isClosed: false, isHighlighted: scaleLit))
        for half in [5.5, 4.8] as [CGFloat] {
            let square = [
                CGPoint(x: k.x - half, y: k.y - half), CGPoint(x: k.x + half, y: k.y - half),
                CGPoint(x: k.x + half, y: k.y + half), CGPoint(x: k.x - half, y: k.y + half),
            ]
            paths.append(OverlayPath(points: square.map(ndc(from:)), isClosed: true, isHighlighted: scaleLit))
        }
        return paths
    }

    private func gizmoKnob(near point: CGPoint) -> GizmoKnob? {
        guard let gizmo = gizmo() else { return nil }
        for knob in [GizmoKnob.rotate, .scale] {
            let p = gizmo.position(of: knob)
            if hypot(p.x - point.x, p.y - point.y) <= hitRadius { return knob }
        }
        return nil
    }

    private func beginGizmoDrag(_ knob: GizmoKnob, at point: CGPoint) {
        guard let gizmo = gizmo() else { return }
        let centerView = CGPoint(x: gizmo.box.midX, y: gizmo.box.midY)
        let dx = Double(point.x - centerView.x), dy = Double(point.y - centerView.y)
        gizmoDrag = GizmoDrag(
            knob: knob,
            center: fromStage(ndc(from: centerView)),
            centerView: centerView,
            startAngle: atan2(dy, dx),
            startDistance: max(hypot(dx, dy), 1),
            surfaces: gizmoTargets
        )
        state.focusedHandleIndex = nil
        showsGuide = false
        needsDisplay = true
    }

    /// つまみのドラッグ。回転は中心から見たカーソルの角度の変化、拡縮は中心からの距離の比。`constrained` (Shift) で 15° / 5% 刻み。
    private func updateGizmoDrag(_ drag: GizmoDrag, to point: CGPoint, constrained: Bool) {
        let dx = Double(point.x - drag.centerView.x), dy = Double(point.y - drag.centerView.y)
        let transform: (SurfaceShape) -> SurfaceShape
        switch drag.knob {
        case .rotate:
            var angle = atan2(dy, dx) - drag.startAngle
            angle = atan2(sin(angle), cos(angle))
            if constrained {
                let step = Double.pi / 12
                angle = (angle / step).rounded() * step
            }
            let aspect = outputAspectRatio?() ?? 16.0 / 9.0
            transform = { $0.rotated(by: angle, around: drag.center, aspect: aspect) }
            transientStatus = String(format: L("Rotate %@°"), (angle * 180 / .pi).formatted(.number.precision(.fractionLength(1))))
        case .scale:
            var factor = max(hypot(dx, dy) / drag.startDistance, 0.05)
            if constrained {
                factor = max((factor * 20).rounded() / 20, 0.05)
            }
            transform = { $0.scaled(by: SIMD2(factor, factor), around: drag.center) }
            transientStatus = String(format: L("Scale %lld%%"), Int((factor * 100).rounded()))
        }
        for start in drag.surfaces {
            guard var surface = state.surface(id: start.id) else { continue }
            surface.shape = transform(start.shape)
            state.previewSurface(surface)
        }
    }

    private func endGizmoDrag(_ drag: GizmoDrag) {
        gizmoDrag = nil
        let name = drag.knob == .rotate ? L("Rotate Surface") : L("Scale Surface")
        state.performGrouped(actionName: name) {
            for start in drag.surfaces {
                guard let current = state.surface(id: start.id) else { continue }
                state.updateSurface(current, undoingFrom: start, actionName: name)
            }
        }
        transientStatus = nil
    }

    // MARK: - Actions

    @objc func resetQuad(_ sender: Any?) {
        state.resetSelectedShape()
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        if isEditingMask {
            maskMouseDown(at: point, clickCount: event.clickCount)
            return
        }

        let candidates = visibleSurfaces

        // 1. 選択中のサーフェスのハンドル (ロック中は掴めない)
        if let selected = state.selectedSurface, !selected.isLocked, candidates.contains(where: { $0.id == selected.id }),
           let index = handleIndex(of: selected.shape, near: point) {
            beginDrag(handle: index)
            return
        }

        // 1.5 回転 / 拡縮のつまみ
        if let knob = gizmoKnob(near: point) {
            beginGizmoDrag(knob, at: point)
            return
        }

        // 2. 他のサーフェスのハンドル: 選択してそのままドラッグ
        for surface in candidates.reversed() where surface.id != state.selectedSurfaceID && !surface.isLocked {
            guard let index = handleIndex(of: surface.shape, near: point) else { continue }
            state.select(surface.id)
            beginDrag(handle: index)
            return
        }

        // 2.5 選択中の面のマスクの点と辺 (編集モードでなくても直接動かせる)。点のダブルクリックで削除、辺のクリックで点を追加
        if let selected = state.selectedSurface, !selected.isLocked {
            if let ref = maskPointRef(near: point) {
                if event.clickCount == 2 {
                    deleteMaskPoint(mask: ref.mask, point: ref.point, minimum: 3)
                    return
                }
                draggingMaskRef = ref
                dragStartSurface = selected
                needsDisplay = true
                return
            }
            if event.clickCount == 1, let edge = maskEdgeHit(near: point) {
                insertMaskPoint(edge)
                draggingMaskRef = (edge.mask, edge.insertAt)
                needsDisplay = true
                return
            }
        }

        // 3. 内側クリックで選択し、そのままドラッグで全体を動かす (手前のものを優先)。
        //    Shift+クリックで選択に足す / 外す。複数選んでいれば全部一緒に動く。⌥ を押していれば複製してから動かす
        let ndcPoint = fromStage(ndc(from: point))
        if let hit = candidates.reversed().first(where: { shapeContains($0, ndcPoint) }) {
            if event.modifierFlags.contains(.shift) {
                state.toggleSelection(hit.id)
                needsDisplay = true
                return
            }
            if state.isSelected(hit.id), state.selectedSurfaceIDs.count > 1 {
                state.select(ids: state.selectedSurfaceIDs, primary: hit.id)
            } else {
                state.select(hit.id)
            }
            guard !hit.isLocked else {
                needsDisplay = true
                return
            }
            if event.modifierFlags.contains(.option) {
                state.duplicateSelectedSurface()
            }
            state.focusedHandleIndex = nil
            isMovingSurface = true
            movingSurfaces = state.selectedSurfaces.filter { !$0.isLocked }.map { ($0, $0.shape) }
            lastDragPoint = point
            NSCursor.closedHand.set()
        } else if event.clickCount == 2 {
            // 空白のダブルクリックで全体表示に戻す
            zoomToFit()
        } else {
            // 何もない所からのドラッグは矩形選択。動かさずに離せば選択を解除 (Shift なら残す)
            marqueeStart = point
            marqueeRect = nil
        }
        needsDisplay = true
    }

    private func beginDrag(handle index: Int) {
        draggingHandle = index
        dragStartSurface = state.selectedSurface
        state.focusedHandleIndex = index
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isPanning {
            panBy(dx: point.x - lastPanPoint.x, dy: point.y - lastPanPoint.y)
            lastPanPoint = point
            return
        }
        if isEditingMask {
            maskMouseDragged(to: point)
            return
        }
        if let drag = gizmoDrag {
            updateGizmoDrag(drag, to: point, constrained: event.modifierFlags.contains(.shift))
            return
        }
        if let start = marqueeStart {
            marqueeRect = CGRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: abs(point.y - start.y))
            needsDisplay = true
            return
        }
        if let ref = draggingMaskRef, var surface = state.selectedSurface, surface.masks.indices.contains(ref.mask),
           surface.masks[ref.mask].points.indices.contains(ref.point) {
            surface.masks[ref.mask].points[ref.point] = outputToParam(fromStage(ndc(from: point)), shape: surface.shape)
            state.previewSurface(surface)
            return
        }
        guard let shape = selectedShape else { return }
        let snapping = Self.isSnappingEnabled && !event.modifierFlags.contains(.command)
        snapGuides = []

        if let index = draggingHandle {
            var target = fromStage(ndc(from: point))
            if snapping {
                let snapped = snap(target, targets: snapTargets(excluding: Set(state.selectedSurfaceID.map { [$0] } ?? [])))
                target = snapped.point
                snapGuides = snapped.guides
            }
            previewSelectedShape(self.shape(shape, movingHandle: index, to: target))
        } else if isMovingSurface {
            let delta = fromStage(ndc(from: point)) - fromStage(ndc(from: lastDragPoint))
            lastDragPoint = point
            // 吸着の補正はカーソルに追従する「吸着前の形」に対して毎回かけ直す (複数選択なら全部の角で吸着先を探す)
            for index in movingSurfaces.indices {
                movingSurfaces[index].unsnapped = movingSurfaces[index].unsnapped.translated(by: delta)
            }
            var correction = SIMD2<Double>(0, 0)
            if snapping {
                let points = movingSurfaces.flatMap { handles(of: $0.unsnapped) }
                let snapped = snapTranslation(ofPoints: points, targets: snapTargets(excluding: Set(movingSurfaces.map(\.start.id))))
                correction = snapped.delta
                snapGuides = snapped.guides
            }
            for entry in movingSurfaces {
                guard var surface = state.surface(id: entry.start.id) else { continue }
                surface.shape = entry.unsnapped.translated(by: correction)
                state.previewSurface(surface)
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isPanning {
            isPanning = false
            updateCursor(at: convert(event.locationInWindow, from: nil))
            return
        }
        if isEditingMask {
            maskMouseUp()
            return
        }
        if let drag = gizmoDrag {
            endGizmoDrag(drag)
            updateCursor(at: convert(event.locationInWindow, from: nil))
            needsDisplay = true
            return
        }
        if draggingMaskRef != nil {
            if let start = dragStartSurface, let current = state.selectedSurface, current.id == start.id {
                state.updateSurface(current, undoingFrom: start, actionName: L("Move Mask Point"))
            }
            draggingMaskRef = nil
            dragStartSurface = nil
            needsDisplay = true
            return
        }
        if let start = marqueeStart {
            marqueeStart = nil
            let shift = event.modifierFlags.contains(.shift)
            if let rect = marqueeRect, rect.width > 3 || rect.height > 3 {
                // 角のどれかが枠に入っている面を選ぶ
                let hits = visibleSurfaces.filter { surface in
                    handles(of: surface.shape).contains { rect.contains(viewPoint(from: toStage($0))) }
                }
                var ids = Set(hits.map(\.id))
                if shift { ids.formUnion(state.selectedSurfaceIDs) }
                state.select(ids: ids, primary: hits.last?.id ?? state.selectedSurfaceID)
            } else if !shift {
                state.select(nil)
            }
            marqueeRect = nil
            _ = start
            needsDisplay = true
            return
        }
        if dragStartSurface != nil || isMovingSurface {
            showsGuide = false
        }
        if isMovingSurface {
            let moved = movingSurfaces
            state.performGrouped(actionName: L("Move Surface")) {
                for entry in moved {
                    guard let current = state.surface(id: entry.start.id) else { continue }
                    state.updateSurface(current, undoingFrom: entry.start, actionName: L("Move Surface"))
                }
            }
        } else if let start = dragStartSurface, let current = state.selectedSurface, current.id == start.id {
            let actionName: String
            if case .mesh = current.shape {
                actionName = L("Move Mesh Point")
            } else {
                actionName = L("Move Corner")
            }
            state.updateSurface(current, undoingFrom: start, actionName: actionName)
        }
        dragStartSurface = nil
        draggingHandle = nil
        isMovingSurface = false
        movingSurfaces = []
        snapGuides = []
        updateCursor(at: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        cursorPoint = point
        updateStatus()
        if isEditingMask {
            let index = maskPointIndex(near: point)
            if index != hoveredMaskPoint {
                hoveredMaskPoint = index
                needsDisplay = true
            }
            if !CanvasEdge.isNearSide(point, in: bounds) {
                NSCursor.crosshair.set()
            }
            return
        }
        let locked = state.selectedSurface?.isLocked == true
        let index = locked ? nil : selectedShape.flatMap { handleIndex(of: $0, near: point) }
        if index != hoveredHandle {
            hoveredHandle = index
            needsDisplay = true
        }
        let maskRef = (locked || index != nil) ? nil : maskPointRef(near: point)
        if maskRef?.mask != hoveredMaskRef?.mask || maskRef?.point != hoveredMaskRef?.point {
            hoveredMaskRef = maskRef
            needsDisplay = true
        }
        let knob = (index != nil || maskRef != nil) ? nil : gizmoKnob(near: point)
        if knob != hoveredKnob {
            hoveredKnob = knob
            needsDisplay = true
        }
        transientStatus = knob.map { $0 == .rotate ? L("Drag to rotate (Shift: 15° steps)") : L("Drag to scale (Shift: 5% steps)") }
        updateCursor(at: point)
    }

    override func mouseExited(with event: NSEvent) {
        cursorPoint = nil
        if gizmoDrag == nil {
            transientStatus = nil
        }
        updateStatus()
        if hoveredHandle != nil || hoveredMaskRef != nil || hoveredKnob != nil {
            hoveredHandle = nil
            hoveredMaskRef = nil
            hoveredKnob = nil
            needsDisplay = true
        }
        // 左右へ出たときは区切り線のカーソルに任せる
        if !CanvasEdge.isNearSide(convert(event.locationInWindow, from: nil), in: bounds) {
            NSCursor.arrow.set()
        }
    }

    /// ハンドルの上では十字、面の内側では手のひら、それ以外は矢印。
    private func updateCursor(at point: CGPoint) {
        guard !CanvasEdge.isNearSide(point, in: bounds) else { return }
        if hoveredHandle != nil || hoveredMaskRef != nil || hoveredKnob != nil {
            NSCursor.crosshair.set()
        } else if let surface = state.selectedSurface, !surface.isLocked, shapeContains(surface, fromStage(ndc(from: point))) {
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
        case 0x31...0x39 where event.modifierFlags.intersection([.command, .option, .control]).isEmpty: // 1〜9: シーンを呼び出す
            let index = Int(key.value - 0x31)
            if state.scenes.indices.contains(index) {
                state.applyScene(id: state.scenes[index].id)
            }
            return
        case 0x7F, 0x08, UInt32(NSDeleteFunctionKey): // Delete: カーソル下のマスクの点、それが無ければ選択中のサーフェスを削除
            if let ref = hoveredMaskRef {
                deleteMaskPoint(mask: ref.mask, point: ref.point, minimum: 3)
                return
            }
            NSApp.sendAction(#selector(KasaneDocument.deleteSurface(_:)), to: nil, from: self)
            return
        default:
            break
        }

        guard let shape = selectedShape, state.selectedSurface?.isLocked != true else {
            super.keyDown(with: event)
            return
        }

        // Tab / Shift+Tab でハンドルのフォーカスを巡回する (最後まで行くと解除)
        if key.value == 0x09 || key.value == 0x19 {
            let count = handles(of: shape).count
            let current = state.validFocusedHandleIndex
            if key.value == 0x19 || event.modifierFlags.contains(.shift) {
                state.focusedHandleIndex = current.map { $0 == 0 ? nil : $0 - 1 } ?? (count - 1)
            } else {
                state.focusedHandleIndex = current.map { $0 + 1 < count ? $0 + 1 : nil } ?? 0
            }
            needsDisplay = true
            return
        }

        // 矢印キーで 1px (Shift で 10px) 微調整。ドラッグ中かカーソル下のハンドル、次にフォーカス中のハンドル、それも無ければ面全体。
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

        let points = handles(of: shape)
        if let index = draggingHandle ?? hoveredHandle ?? state.validFocusedHandleIndex, points.indices.contains(index) {
            let current = viewPoint(from: toStage(points[index]))
            let moved = fromStage(ndc(from: CGPoint(x: current.x + delta.x, y: current.y + delta.y)))
            let nudged = self.shape(shape, movingHandle: index, to: moved)
            let name = { if case .mesh = shape { return L("Nudge Mesh Point") } else { return L("Nudge Corner") } }()
            state.updateSelectedSurface(actionName: name) { $0.shape = nudged }
        } else if let origin = points.first {
            // 選んでいる面を全部 (ロック中は除く) 同じだけ動かす
            let current = viewPoint(from: toStage(origin))
            let moved = fromStage(ndc(from: CGPoint(x: current.x + delta.x, y: current.y + delta.y)))
            let ndcDelta = moved - origin
            let targets = state.selectedSurfaces.filter { !$0.isLocked }
            state.performGrouped(actionName: L("Nudge Surface")) {
                for surface in targets {
                    var updated = surface
                    updated.shape = surface.shape.translated(by: ndcDelta)
                    state.updateSurface(updated, undoingFrom: surface, actionName: L("Nudge Surface"))
                }
            }
        }
    }

    // MARK: - Drag & Drop

    /// カーソルの下の面 (手前を優先)。
    private func surface(at info: NSDraggingInfo) -> Surface? {
        let point = fromStage(ndc(from: convert(info.draggingLocation, from: nil)))
        return visibleSurfaces.reversed().first { shapeContains($0, point) }
    }

    /// サイドバーの素材はカーソルの下の面に貼る (面の外では受けない)。
    /// ファイルはカーソルの下の面に、面の外なら選択中の面に読み込む。
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let target = surface(at: sender)
        if CanvasDrop.sourceID(from: sender, in: state) != nil {
            dropTargetSurfaceID = target?.id
            return target == nil ? [] : .copy
        }
        guard !CanvasDrop.mediaURLs(from: sender).isEmpty else {
            dropTargetSurfaceID = nil
            return []
        }
        dropTargetSurfaceID = target?.id ?? state.selectedSurfaceID
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropTargetSurfaceID = nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { dropTargetSurfaceID = nil }
        let target = surface(at: sender)
        if let id = CanvasDrop.sourceID(from: sender, in: state) {
            guard var surface = target else { return false }
            let original = surface
            surface.sourceID = id
            state.updateSurface(surface, undoingFrom: original, actionName: L("Change Source"))
            state.select(surface.id)
            return true
        }
        let urls = CanvasDrop.mediaURLs(from: sender)
        guard !urls.isEmpty else { return false }
        if let target {
            state.select(target.id)
        }
        for url in urls {
            onOpenMedia?(url)
        }
        return true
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

    /// `shape` は出力 NDC。枠の変換を通してビュー座標で当たり判定する。
    private func handleIndex(of shape: SurfaceShape, near point: CGPoint) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (index, handle) in handles(of: shape).enumerated() {
            let p = viewPoint(from: toStage(handle))
            let d = hypot(p.x - point.x, p.y - point.y)
            if d <= hitRadius, best.map({ d < $0.distance }) ?? true {
                best = (index, d)
            }
        }
        return best?.index
    }
}
