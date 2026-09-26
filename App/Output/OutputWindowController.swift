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
    /// 出力全体の明るさ。
    var brightness: Double = 1 {
        didSet { if oldValue != brightness { needsDisplay = true } }
    }
    /// 位置合わせパターン中に出す出力名と解像度。
    private let infoLabel = NSTextField(labelWithString: "")
    var infoText: String = "" {
        didSet { infoLabel.stringValue = infoText }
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

        isPaused = true
        enableSetNeedsDisplay = true
        infoLabel.font = .monospacedSystemFont(ofSize: 36, weight: .bold)
        infoLabel.textColor = .white
        infoLabel.backgroundColor = NSColor.black.withAlphaComponent(0.6)
        infoLabel.drawsBackground = true
        infoLabel.isHidden = true
        infoLabel.autoresizingMask = [.minYMargin, .maxXMargin]
        addSubview(infoLabel)
        state.addObserver(self)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        infoLabel.sizeToFit()
        infoLabel.frame.origin = NSPoint(x: 40, y: bounds.height - infoLabel.frame.height - 40)
    }

    override func draw(_ dirtyRect: NSRect) {
        let server = syphonServer
        // ブラックアウト中は何も描かない (Syphon にも黒が流れる)
        let blackedOut = state.isBlackedOut
        var overlay = controlsOverlay()
        if !blackedOut, state.showsAlignmentPattern {
            // 左から右へ 4 秒で流れる縦線。止まっていれば映像が更新されていない
            let t = (state.alignmentPhase / 4).truncatingRemainder(dividingBy: 1)
            let x = -1 + 2 * t
            var spec = overlay ?? OverlaySpec()
            spec.snapGuides.append([SIMD2(x, -1), SIMD2(x, 1)])
            overlay = spec
        }
        renderer.draw(
            items: blackedOut ? [] : state.drawItems(for: outputID),
            overlay: blackedOut ? nil : overlay,
            edgeBlend: blackedOut ? nil : edgeBlend,
            brightness: blackedOut ? 1 : brightness,
            in: self,
            beforeCommit: server.map { server in { commandBuffer, texture in server.publish(texture, on: commandBuffer) } }
        )
    }

    /// 「出力にコントロールを表示」が有効なら、この出力に載る選択中の面の輪郭とハンドルを描く。
    private func controlsOverlay() -> OverlaySpec? {
        guard state.showsControlsInOutput, let surface = state.selectedSurface, surface.isVisible,
              state.surface(surface, appearsOn: outputID)
        else { return nil }
        var overlay = OverlaySpec()
        overlay.outlines = [(SurfaceOutline.outline(of: surface.shape), true)]
        if case .mesh(let mesh) = surface.shape {
            overlay.gridLines = SurfaceOutline.gridLines(of: mesh)
        }
        if !surface.isLocked {
            overlay.handles = SurfaceOutline.handles(of: surface.shape)
        }
        return overlay
    }

    func mappingStateDidChange(_ state: MappingState) {
        infoLabel.isHidden = !state.showsAlignmentPattern || state.isBlackedOut
        needsLayout = true
        needsDisplay = true
    }

    func mappingStateDidAdvanceFrame(_ state: MappingState) {
        guard state.hasAdvancedFrame(on: outputID) || state.showsAlignmentPattern else { return }
        needsDisplay = true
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

    func apply(edgeBlend: EdgeBlend, brightness: Double) {
        guard let view = window?.contentView as? OutputView else { return }
        view.edgeBlend = edgeBlend
        view.brightness = brightness
    }

    private var calibrationImageView: NSImageView?

    /// カメラ校正のパターンを出力全面に出す。nil で消す。
    func showCalibrationImage(_ image: NSImage?) {
        guard let contentView = window?.contentView else { return }
        if let image {
            if calibrationImageView == nil {
                let view = NSImageView(frame: contentView.bounds)
                view.imageScaling = .scaleAxesIndependently
                view.autoresizingMask = [.width, .height]
                contentView.addSubview(view)
                calibrationImageView = view
            }
            calibrationImageView?.image = image
        } else {
            calibrationImageView?.removeFromSuperview()
            calibrationImageView = nil
        }
    }

    /// 位置合わせパターン中に出す名前と解像度。
    func apply(name: String) {
        (window?.contentView as? OutputView)?.infoText = "\(name)  \(display.pixelWidth)×\(display.pixelHeight)"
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
