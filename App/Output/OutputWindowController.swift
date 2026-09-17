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
    /// この出力の `OutputDisplay.id`。サーフェスの割り当てと照合する。
    let outputID: UUID
    /// 現在のエッジブレンド。OutputManager が更新する。
    var edgeBlend: EdgeBlend = .none {
        didSet { if oldValue != edgeBlend { needsDisplay = true } }
    }
    /// Syphon 配信。nil なら配信しない。配信中は drawable を読める設定にする。
    var syphonServer: SyphonOutputServer? {
        didSet {
            oldValue?.stop()
            framebufferOnly = syphonServer == nil
            needsDisplay = true
        }
    }

    init(frame: CGRect, state: MappingState, renderer: QuadRenderer, outputID: UUID) {
        self.state = state
        self.renderer = renderer
        self.outputID = outputID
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
        let server = syphonServer
        renderer.draw(
            items: state.drawItems(for: outputID),
            overlay: nil,
            positionScale: SIMD2(1, 1),
            edgeBlend: edgeBlend,
            in: self,
            beforeCommit: server.map { server in { commandBuffer, texture in server.publish(texture, on: commandBuffer) } }
        )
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
}

/// 1 台のディスプレイに対する全画面出力。
@MainActor
final class OutputWindowController: NSWindowController {
    let display: DisplayInfo
    let outputID: UUID

    init(display: DisplayInfo, outputID: UUID, screen: NSScreen, state: MappingState, renderer: QuadRenderer) {
        self.display = display
        self.outputID = outputID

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
            renderer: renderer,
            outputID: outputID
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

    func apply(edgeBlend: EdgeBlend) {
        (window?.contentView as? OutputView)?.edgeBlend = edgeBlend
    }

    /// Syphon 配信のオン / オフ。`name` はサーバー名。
    func setSyphonPublishing(_ enabled: Bool, name: String, device: MTLDevice) {
        guard let view = window?.contentView as? OutputView else { return }
        if enabled {
            if view.syphonServer == nil {
                view.syphonServer = SyphonOutputServer(name: name, device: device)
            }
        } else {
            view.syphonServer = nil
        }
    }
}
