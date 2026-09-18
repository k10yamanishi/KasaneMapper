import AVFoundation
import HapInAVFoundation
import Metal
import QuartzCore

/// HAP コーデックの動画。
///
/// AVFoundation は HAP をデコードできないので、AVPlayer を時計として使い、`AVPlayerItemHapDXTOutput` から
/// DXT (BC) の圧縮データをそのまま Metal テクスチャに載せる。HapQ (YCoCg) は小さな変換パスで RGBA にする。
@MainActor
final class HapVideoSource: NSObject, FileBackedSource, AudioAdjustableSource {
    let url: URL
    var displayName: String { url.lastPathComponent }
    let isLive = true
    private(set) var isPaused = false

    private let device: MTLDevice
    private let player: AVPlayer
    private let item: AVPlayerItem
    private let output: AVPlayerItemHapDXTOutput
    private var planeTextures: [MTLTexture] = []
    private var convertedTexture: MTLTexture?
    private var lastTexture: MTLTexture?
    private var lastPresentationTime: CMTime = .invalid
    /// 1 フレームの長さ。トラック情報が読めるまでは 60fps とみなす。
    private var frameDuration = CMTime(value: 1, timescale: 60)
    private let converter: HapYCoCgConverter

    /// HAP のトラックを持つファイルか。
    static func isHap(url: URL) -> Bool {
        AVURLAsset(url: url).containsHapVideoTrack()
    }

    init(url: URL, device: MTLDevice) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw VideoSourceError.fileNotFound(url)
        }
        let asset = AVURLAsset(url: url)
        guard asset.containsHapVideoTrack(), let track = asset.hapVideoTracks().first as? AVAssetTrack else {
            throw VideoSourceError.unsupportedType(url)
        }
        self.url = url
        self.device = device
        converter = try HapYCoCgConverter(device: device)

        item = AVPlayerItem(asset: asset)
        output = AVPlayerItemHapDXTOutput(hapAssetTrack: track)
        output.suppressesPlayerRendering = true
        item.add(output)

        player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .none
        super.init()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(playerItemDidReachEnd(_:)),
            name: .AVPlayerItemDidPlayToEndTime,
            object: item
        )
        player.play()

        Task { [weak self] in
            if let duration = try? await track.load(.minFrameDuration), duration.isNumeric, duration > .zero {
                self?.frameDuration = duration
            }
        }
    }

    /// 時計が 1 フレーム分進んでいれば新しいフレームがあるとみなす (デコードは描画時に行う)。
    var hasNewFrame: Bool {
        guard !isPaused else { return false }
        guard lastPresentationTime.isValid else { return true }
        let elapsed = player.currentTime() - lastPresentationTime
        // ループで先頭に戻った直後は負になる
        return elapsed < .zero || elapsed >= frameDuration
    }

    @objc private func playerItemDidReachEnd(_ notification: Notification) {
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        if !isPaused {
            player.play()
        }
    }

    func currentTexture() -> MTLTexture? {
        guard let frame = output.allocFrame(for: player.currentTime()) else { return lastTexture }
        guard frame.presentationTime != lastPresentationTime else { return lastTexture }
        lastPresentationTime = frame.presentationTime

        let planeCount = Int(frame.dxtPlaneCount)
        guard planeCount > 0, let datas = frame.dxtDatas, let sizes = frame.dxtDataSizes, let formats = frame.dxtTextureFormats else {
            return lastTexture
        }
        let width = Int(frame.dxtImgSize.width)
        let height = Int(frame.dxtImgSize.height)

        var uploaded: [(texture: MTLTexture, format: HapTextureFormat)] = []
        for plane in 0..<planeCount {
            let format = formats[plane]
            guard let pixelFormat = Self.metalFormat(for: format), let data = datas[plane] else { continue }
            let texture = planeTexture(at: plane, width: width, height: height, pixelFormat: pixelFormat)
            let blockBytes = Self.bytesPerBlock(pixelFormat)
            let bytesPerRow = ((width + 3) / 4) * blockBytes
            let expected = bytesPerRow * ((height + 3) / 4)
            guard sizes[plane] >= expected else { continue }
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: bytesPerRow)
            uploaded.append((texture, format))
        }
        guard let first = uploaded.first else { return lastTexture }

        if first.format == HapTextureFormat_YCoCg_DXT5 {
            let alpha = uploaded.dropFirst().first { $0.format == HapTextureFormat_A_RGTC1 }?.texture
            let target = convertedTexture(width: width, height: height)
            converter.convert(ycocg: first.texture, alpha: alpha, into: target)
            lastTexture = target
        } else {
            lastTexture = first.texture
        }
        return lastTexture
    }

    private func planeTexture(at index: Int, width: Int, height: Int, pixelFormat: MTLPixelFormat) -> MTLTexture {
        if planeTextures.indices.contains(index) {
            let existing = planeTextures[index]
            if existing.width == width, existing.height == height, existing.pixelFormat == pixelFormat {
                return existing
            }
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .managed
        let texture = device.makeTexture(descriptor: descriptor)!
        texture.label = "HAP plane \(index)"
        while planeTextures.count <= index { planeTextures.append(texture) }
        planeTextures[index] = texture
        return texture
    }

    private func convertedTexture(width: Int, height: Int) -> MTLTexture {
        if let existing = convertedTexture, existing.width == width, existing.height == height {
            return existing
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .private
        let texture = device.makeTexture(descriptor: descriptor)!
        texture.label = "HAP converted"
        convertedTexture = texture
        return texture
    }

    private static func metalFormat(for format: HapTextureFormat) -> MTLPixelFormat? {
        switch format {
        case HapTextureFormat_RGB_DXT1: return .bc1_rgba
        case HapTextureFormat_RGBA_DXT5, HapTextureFormat_YCoCg_DXT5: return .bc3_rgba
        case HapTextureFormat_A_RGTC1: return .bc4_rUnorm
        case HapTextureFormat_RGBA_BPTC_UNORM: return .bc7_rgbaUnorm
        default: return nil
        }
    }

    private static func bytesPerBlock(_ format: MTLPixelFormat) -> Int {
        switch format {
        case .bc1_rgba, .bc4_rUnorm: return 8
        default: return 16
        }
    }

    func applyAudio(isMuted: Bool, volume: Double, outputDeviceUID: String?) {
        player.isMuted = isMuted
        player.volume = Float(min(max(volume, 0), 1))
        player.audioOutputDeviceUniqueID = outputDeviceUID
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        if paused { player.pause() } else { player.play() }
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        lastTexture = nil
    }
}

/// HapQ の YCoCg DXT5 (+ RGTC1 の α) を RGBA に変換する小さな描画パス。
@MainActor
final class HapYCoCgConverter {
    private let pipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let commandQueue: MTLCommandQueue

    init(device: MTLDevice) throws {
        guard let library = device.makeDefaultLibrary(), let queue = AppServices.shared?.renderer.commandQueue else {
            throw RendererError.defaultLibraryMissing
        }
        commandQueue = queue
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "HAP YCoCg"
        guard let vertex = library.makeFunction(name: "mask_quad_vertex"), let fragment = library.makeFunction(name: "hap_ycocg_fragment") else {
            throw RendererError.functionMissing("hap_ycocg_fragment")
        }
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .nearest
        samplerDescriptor.magFilter = .nearest
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else {
            throw RendererError.defaultLibraryMissing
        }
        self.sampler = sampler
    }

    func convert(ycocg: MTLTexture, alpha: MTLTexture?, into target: MTLTexture) {
        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(ycocg, index: 0)
        encoder.setFragmentTexture(alpha ?? ycocg, index: 1)
        var hasAlpha: Float = alpha == nil ? 0 : 1
        encoder.setFragmentBytes(&hasAlpha, length: MemoryLayout<Float>.size, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        commandBuffer.commit()
    }
}
