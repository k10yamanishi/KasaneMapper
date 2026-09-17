import AppKit
import MetalKit
import KasaneCore

/// 出力先ディスプレイを覆うウィンドウ。
///
/// キーにもメインにもならないので、エディタ側のキーボード操作を奪わない。
final class OutputWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 出力ウィンドウにワープ済みの Quad だけを描くビュー。ハンドルやアウトラインは描かない。
@MainActor
final class OutputView: MTKView, MappingStateObserver {
    private let state: MappingState
    private let renderer: QuadRenderer

    init(frame: CGRect, state: MappingState, renderer: QuadRenderer) {
        self.state = state
        self.renderer = renderer
        super.init(frame: frame, device: renderer.device)

        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        preferredFramesPerSecond = 60
        state.addObserver(self)
        applyRenderMode()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draw(_ dirtyRect: NSRect) {
        renderer.draw(
            quad: state.quad,
            texture: state.source.currentTexture(),
            flipped: state.flipVertically,
            highlightedCorner: nil,
            showOverlay: false,
            in: self
        )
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
}

/// 1 台のディスプレイに対する全画面出力。
@MainActor
final class OutputWindowController: NSWindowController {
    let display: DisplayInfo

    init(display: DisplayInfo, screen: NSScreen, state: MappingState, renderer: QuadRenderer) {
        self.display = display

        let window = OutputWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.title = "Output – \(display.name)"
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.isMovable = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.isExcludedFromWindowsMenu = true

        super.init(window: window)

        let view = OutputView(
            frame: NSRect(origin: .zero, size: screen.frame.size),
            state: state,
            renderer: renderer
        )
        view.autoresizingMask = [.width, .height]
        window.contentView = view
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// フォーカスを奪わずに最前面へ出す。
    func present() {
        window?.orderFrontRegardless()
    }

    /// 解像度や配置が変わったときにディスプレイへ追従させる。
    func fit(to screen: NSScreen) {
        window?.setFrame(screen.frame, display: true)
    }
}
