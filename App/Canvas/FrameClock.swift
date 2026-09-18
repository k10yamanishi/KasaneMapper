import AppKit
import QuartzCore

/// 画面のリフレッシュに合わせて `tick` を呼ぶ。ライブ素材が新しいフレームを出したかを調べるために使う。
///
/// 以前は各 MTKView を 60fps で回し続けていたが、描く必要がなくても毎フレーム drawable 待ちで
/// メインスレッドが止まり、操作が重くなっていた。今はビューは必要なときだけ描き、このクロックが
/// 新しいフレームのあるときだけ再描画を頼む。
@MainActor
final class FrameClock: NSObject {
    var tick: (@MainActor () -> Void)?
    private var link: CADisplayLink?
    /// 回していたいか。画面が一時的に無くて link を作れなかったときも、構成が戻ったら作り直す。
    private var wantsRunning = false

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    var isRunning: Bool { link != nil }

    func start() {
        wantsRunning = true
        guard link == nil, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let link = screen.displayLink(target: self, selector: #selector(fire(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        wantsRunning = false
        invalidate()
    }

    private func invalidate() {
        link?.invalidate()
        link = nil
    }

    @objc private func fire(_ link: CADisplayLink) {
        tick?()
    }

    @objc private func screensDidChange(_ notification: Notification) {
        // ディスプレイ構成が変わったらリフレッシュレートも変わりうるので作り直す
        guard wantsRunning else { return }
        invalidate()
        start()
    }
}
