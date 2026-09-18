import AVFoundation
import CoreVideo
import Metal
import QuartzCore
import UniformTypeIdentifiers

enum VideoSourceError: LocalizedError {
    case fileNotFound(URL)
    case unsupportedType(URL)
    case textureCacheCreationFailed

    var errorDescription: String? {
        switch self {
        case .fileNotFound(let url):
            return String(localized: "File not found: \(url.path)")
        case .unsupportedType(let url):
            return String(localized: "Cannot open as a movie: \(url.lastPathComponent)")
        case .textureCacheCreationFailed:
            return L("Cannot create the Metal texture cache")
        }
    }
}

/// 動画ファイルをループ再生し、各フレームを Metal テクスチャとして供給する。
///
/// AVFoundation にハードウェアデコードさせ、`CVMetalTextureCache` でピクセルバッファを
/// コピーなしで `MTLTexture` に包む。ループは `AVPlayerLooper` に任せる。
@MainActor
final class VideoSource: FileBackedSource, AudioAdjustableSource {
    let url: URL
    var displayName: String { url.lastPathComponent }
    let isLive = true
    private(set) var isPaused = false

    private let player: AVQueuePlayer
    private let looper: AVPlayerLooper
    private let textureCache: CVMetalTextureCache

    /// 直近に取り出したフレーム。`MTLTexture` はピクセルバッファを参照しているので `CVMetalTexture` も保持する。
    private var lastTexture: MTLTexture?
    private var lastCVTexture: CVMetalTexture?

    private static let pixelBufferAttributes: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferMetalCompatibilityKey as String: true,
    ]

    init(url: URL, device: MTLDevice) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw VideoSourceError.fileNotFound(url)
        }
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .movie) else {
            throw VideoSourceError.unsupportedType(url)
        }

        var cache: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        guard status == kCVReturnSuccess, let cache else {
            throw VideoSourceError.textureCacheCreationFailed
        }
        textureCache = cache

        self.url = url
        let template = AVPlayerItem(url: url)
        player = AVQueuePlayer()
        player.isMuted = true // 素材の設定が適用されるまでは鳴らさない
        looper = AVPlayerLooper(player: player, templateItem: template)

        // ループ用に複製されたアイテムには出力が引き継がれないので、ここで付ける。
        for item in looper.loopingPlayerItems {
            Self.attachVideoOutput(to: item)
        }
        player.play()
    }

    /// アイテムごとの出力。`item.outputs` を毎 tick 走査しないために持つ。
    private var cachedOutput: (item: AVPlayerItem, output: AVPlayerItemVideoOutput)?

    func advanceFrame() -> Bool {
        guard let item = player.currentItem else { return false }
        let output: AVPlayerItemVideoOutput
        if let cached = cachedOutput, cached.item === item {
            output = cached.output
        } else {
            output = Self.videoOutput(of: item) ?? Self.attachVideoOutput(to: item)
            cachedOutput = (item, output)
        }

        let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: itemTime),
              let pixelBuffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil)
        else { return false }

        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            CVPixelBufferGetWidth(pixelBuffer),
            CVPixelBufferGetHeight(pixelBuffer),
            0,
            &cvTexture
        )
        guard status == kCVReturnSuccess, let cvTexture, let texture = CVMetalTextureGetTexture(cvTexture) else { return false }
        lastCVTexture = cvTexture
        lastTexture = texture
        return true
    }

    func currentTexture() -> MTLTexture? {
        lastTexture
    }

    /// 素材の音声設定を反映する。
    func applyAudio(isMuted: Bool, volume: Double, outputDeviceUID: String?) {
        player.isMuted = isMuted
        player.volume = Float(min(max(volume, 0), 1))
        player.audioOutputDeviceUniqueID = outputDeviceUID
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        if paused {
            player.pause()
        } else {
            player.play()
        }
    }

    func stop() {
        player.pause()
        player.removeAllItems()
        lastTexture = nil
        lastCVTexture = nil
        CVMetalTextureCacheFlush(textureCache, 0)
    }

    // MARK: - Helpers

    private static func videoOutput(of item: AVPlayerItem) -> AVPlayerItemVideoOutput? {
        item.outputs.lazy.compactMap { $0 as? AVPlayerItemVideoOutput }.first
    }

    @discardableResult
    private static func attachVideoOutput(to item: AVPlayerItem) -> AVPlayerItemVideoOutput {
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: pixelBufferAttributes)
        item.add(output)
        return output
    }
}
