import Metal

/// 毎フレームのテクスチャ供給元。画像、動画、Syphon、NDI などがこれを実装する。
@MainActor
protocol TextureSource: AnyObject {
    /// ウィンドウタイトルやメニューに出す名前。
    var displayName: String { get }
    /// フレームが連続的に更新されるなら true。ビューはこの値で描画ループを回すか決める。
    var isLive: Bool { get }
    /// 現在のフレーム。まだ用意できていなければ nil。
    func currentTexture() -> MTLTexture?

    var isPaused: Bool { get }
    func setPaused(_ paused: Bool)
    /// 差し替えられる前に呼ばれる。再生停止やリソース解放を行う。
    func stop()
}

extension TextureSource {
    var isPaused: Bool { false }
    func setPaused(_ paused: Bool) {}
    func stop() {}
}

/// 内蔵テストパターン。位置合わせ用。
@MainActor
final class TestPatternSource: TextureSource {
    let displayName = "Test Pattern"
    let isLive = false
    private let texture: MTLTexture

    init(device: MTLDevice) throws {
        texture = try TestPattern.makeTexture(device: device, size: 1024)
    }

    func currentTexture() -> MTLTexture? {
        texture
    }
}

/// ファイルから読む素材。保存時に書類からの相対パスにする。
@MainActor
protocol FileBackedSource: TextureSource {
    var url: URL { get }
}

/// 音声を持つ素材。
@MainActor
protocol AudioAdjustableSource: TextureSource {
    func applyAudio(isMuted: Bool, volume: Double, outputDeviceUID: String?)
}
