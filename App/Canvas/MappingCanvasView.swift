import AppKit
import MetalKit
import UniformTypeIdentifiers
import KasaneCore

/// Phase 0 のマッピングキャンバス。
///
/// テストパターンを 1 枚の Quad に貼り、4 隅をドラッグして透視ワープする。
/// 座標は出力 NDC (-1...1、y 上向き) で `MappingState` に持ち、出力ウィンドウと共有する。
@MainActor
final class MappingCanvasView: MTKView, MappingStateObserver {
    private let state: MappingState
    private let renderer: QuadRenderer
    private var draggingCorner: Int?
    private var hoveredCorner: Int?
    /// ドラッグ開始時の Quad。確定時に Undo を登録するために持つ。
    private var dragStartQuad: Quad?

    /// 動画ファイルがドロップされたときに呼ばれる。
    var onOpenVideo: (@MainActor (URL) -> Void)?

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

    private var quad: Quad {
        get { state.quad }
        set { state.previewQuad(newValue) }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        renderer.draw(
            quad: quad,
            texture: state.source.currentTexture(),
            flipped: state.flipVertically,
            highlightedCorner: draggingCorner ?? hoveredCorner,
            showOverlay: true,
            in: self
        )
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    func mappingStateDidChange(_ state: MappingState) {
        applyRenderMode()
        needsDisplay = true
    }

    /// 静止画なら必要なときだけ、動画なら連続的に描く。
    private func applyRenderMode() {
        let live = state.source.isLive
        isPaused = !live
        enableSetNeedsDisplay = !live
    }

    // MARK: - Actions

    @objc func resetQuad(_ sender: Any?) {
        state.resetQuad()
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        draggingCorner = cornerIndex(near: point)
        dragStartQuad = draggingCorner != nil ? state.quad : nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let index = draggingCorner else { return }
        let point = convert(event.locationInWindow, from: nil)
        quad[index] = ndc(from: point)
    }

    override func mouseUp(with event: NSEvent) {
        if let start = dragStartQuad {
            state.applyQuad(state.quad, undoingFrom: start)
        }
        dragStartQuad = nil
        draggingCorner = nil
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = cornerIndex(near: point)
        if index != hoveredCorner {
            hoveredCorner = index
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredCorner != nil {
            hoveredCorner = nil
            needsDisplay = true
        }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        guard let key = event.charactersIgnoringModifiers?.unicodeScalars.first else {
            super.keyDown(with: event)
            return
        }

        // Esc で全ての出力ウィンドウを閉じる。
        if key.value == 0x1B {
            NSApp.sendAction(#selector(KasaneDocument.closeAllOutputs(_:)), to: nil, from: self)
            return
        }

        // Space で再生 / 一時停止。
        if key.value == 0x20 {
            NSApp.sendAction(#selector(KasaneDocument.togglePlayback(_:)), to: nil, from: self)
            return
        }

        guard let index = draggingCorner ?? hoveredCorner else {
            super.keyDown(with: event)
            return
        }

        // 矢印キーで 1px (Shift で 10px) 微調整。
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

        let current = viewPoint(from: quad[index])
        var nudged = state.quad
        nudged[index] = ndc(from: CGPoint(x: current.x + delta.x, y: current.y + delta.y))
        state.applyQuad(nudged, undoingFrom: state.quad, actionName: "Nudge Corner")
    }

    // MARK: - Drag & Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        movieURL(from: sender) != nil ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = movieURL(from: sender) else { return false }
        onOpenVideo?(url)
        return true
    }

    private func movieURL(from info: NSDraggingInfo) -> URL? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.movie.identifier],
        ]
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]
        return urls?.first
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

    private func cornerIndex(near point: CGPoint) -> Int? {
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
}
