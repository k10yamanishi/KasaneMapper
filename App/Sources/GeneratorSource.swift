import Metal
import QuartzCore
import KasaneCore

/// シェーダー側 GeneratorParams と同じレイアウト。
private struct GeneratorParams {
    var time: Float
    var kind: Int32
    var size: SIMD2<Float>
}

/// 内蔵の生成素材をテクスチャに描く。全書類で共有する。
@MainActor
final class GeneratorRenderer {
    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    init(device: MTLDevice, commandQueue: MTLCommandQueue) throws {
        self.device = device
        self.commandQueue = commandQueue
        guard let library = device.makeDefaultLibrary() else { throw RendererError.defaultLibraryMissing }
        guard let vertex = library.makeFunction(name: "mask_quad_vertex") else { throw RendererError.functionMissing("mask_quad_vertex") }
        guard let fragment = library.makeFunction(name: "generator_fragment") else { throw RendererError.functionMissing("generator_fragment") }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "Generator"
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    func makeTexture(width: Int, height: Int, label: String) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .private
        let texture = device.makeTexture(descriptor: descriptor)
        texture?.label = label
        return texture
    }

    func render(kind: GeneratorKind, time: Double, into texture: MTLTexture) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        var params = GeneratorParams(time: Float(time), kind: kind.shaderIndex, size: SIMD2(Float(texture.width), Float(texture.height)))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&params, length: MemoryLayout<GeneratorParams>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        commandBuffer.commit()
    }
}

/// 内蔵の生成素材。素材ファイルが無くても「まず映る」ようにするためのもの。
@MainActor
final class GeneratorSource: TextureSource {
    let kind: GeneratorKind
    let displayName: String
    var isLive: Bool { kind.isAnimated }
    private(set) var isPaused = false

    private let renderer: GeneratorRenderer
    private let texture: MTLTexture
    private let startTime = CACurrentMediaTime()
    private var pausedAt: Double?

    init(kind: GeneratorKind, renderer: GeneratorRenderer) throws {
        self.kind = kind
        self.renderer = renderer
        displayName = GeneratorSource.name(for: kind)
        guard let texture = renderer.makeTexture(width: 1024, height: 1024, label: "Generator \(kind.rawValue)") else {
            throw RendererError.functionMissing("generator texture")
        }
        self.texture = texture
        renderer.render(kind: kind, time: 0, into: texture)
    }

    static func name(for kind: GeneratorKind) -> String {
        switch kind {
        case .white: return L("White")
        case .red: return L("Red")
        case .green: return L("Green")
        case .blue: return L("Blue")
        case .gradient: return L("Color Gradient")
        case .stripes: return L("Moving Stripes")
        case .noise: return L("Noise")
        case .grid: return L("Grid")
        case .black: return L("Black")
        }
    }

    func advanceFrame() -> Bool {
        guard kind.isAnimated, !isPaused else { return false }
        renderer.render(kind: kind, time: CACurrentMediaTime() - startTime, into: texture)
        return true
    }

    func currentTexture() -> MTLTexture? { texture }

    func setPaused(_ paused: Bool) {
        isPaused = paused
    }
}
