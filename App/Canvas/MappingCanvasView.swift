import AppKit
import MetalKit
import KasaneCore

/// Phase 0 のマッピングキャンバス。
///
/// テストパターンを 1 枚の Quad に貼り、4 隅をドラッグして透視ワープする。
/// 座標は出力 NDC (-1...1、y 上向き) で保持し、ビューのサイズが変わっても相対位置を保つ。
@MainActor
final class MappingCanvasView: MTKView {
    private static let defaultQuad = Quad(
        p0: [-0.6, 0.6],
        p1: [0.6, 0.6],
        p2: [0.6, -0.6],
        p3: [-0.6, -0.6]
    )

    private let renderer: QuadRenderer
    private var quad = MappingCanvasView.defaultQuad
    private var draggingCorner: Int?
    private var hoveredCorner: Int?

    /// ハンドルの当たり判定半径 (ポイント)。
    private let hitRadius: CGFloat = 14

    init(frame: CGRect) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is not supported on this machine")
        }
        do {
            renderer = try QuadRenderer(device: device, pixelFormat: .bgra8Unorm)
        } catch {
            fatalError("Failed to create renderer: \(error)")
        }

        super.init(frame: frame, device: device)

        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0.09, green: 0.09, blue: 0.10, alpha: 1)

        // エディタなので必要なときだけ描く。動画再生を入れる段階で連続描画に切り替える。
        isPaused = true
        enableSetNeedsDisplay = true

        let tracking = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var acceptsFirstResponder: Bool { true }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        renderer.draw(
            quad: quad,
            highlightedCorner: draggingCorner ?? hoveredCorner,
            in: self
        )
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    // MARK: - Actions

    @objc func resetQuad(_ sender: Any?) {
        quad = Self.defaultQuad
        needsDisplay = true
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        draggingCorner = cornerIndex(near: point)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let index = draggingCorner else { return }
        let point = convert(event.locationInWindow, from: nil)
        quad[index] = ndc(from: point)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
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
        guard let index = draggingCorner ?? hoveredCorner,
              let key = event.charactersIgnoringModifiers?.unicodeScalars.first
        else {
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
        quad[index] = ndc(from: CGPoint(x: current.x + delta.x, y: current.y + delta.y))
        needsDisplay = true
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
