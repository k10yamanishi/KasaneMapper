import Foundation
import Metal
import QuartzCore
import KasaneCore

enum ShaderSourceError: LocalizedError {
    case unreadable(String, String)
    case compile(String, String)

    var errorDescription: String? {
        switch self {
        case .unreadable(let name, let reason):
            return String(format: L("The shader \"%@\" could not be loaded."), name) + "\n" + reason
        case .compile(let name, let message):
            return String(format: L("The shader \"%@\" could not be compiled."), name) + "\n" + message
        }
    }
}

/// フレーム情報。シェーダー側 `ISFFrame` と同じ並び (float, float, float2, int)。
private struct ISFFrame {
    var time: Float
    var timeDelta: Float
    var size: SIMD2<Float>
    var frameIndex: Int32
}

/// ISF のシェーダー (.fs) を毎フレーム描く素材。GLSL を Metal に包み直して実行時にコンパイルする (KasaneCore.ISFMetalTranslator)。
@MainActor
final class ShaderSource: FileBackedSource {
    /// 書類に保存するときに `builtin:` で記録する、アプリ同梱の例のフォルダ。
    static var builtinFolder: URL? { Bundle.main.resourceURL?.appendingPathComponent("Shaders", isDirectory: true) }
    static let fileExtensions = ["fs", "isf"]

    let url: URL
    let shader: ISFShader
    let displayName: String
    let isLive = true
    private(set) var isPaused = false

    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let texture: MTLTexture
    private var values: [Float]
    private var time: Double = 0
    private var lastTick = CACurrentMediaTime()
    private var lastDelta: Double = 0
    private var frameIndex: Int32 = 0

    /// 描く大きさ。多くの出力が 16:9 なので、それに合わせる (シェーダーは RENDERSIZE で縦横比を補正する)。
    static let renderSize = (width: 1920, height: 1080)

    init(url: URL, device: MTLDevice, commandQueue: MTLCommandQueue) throws {
        self.url = url
        self.commandQueue = commandQueue
        let name = url.lastPathComponent
        do {
            shader = try ISFShader(source: try String(contentsOf: url, encoding: .utf8))
        } catch {
            throw ShaderSourceError.unreadable(name, error.localizedDescription)
        }
        displayName = url.deletingPathExtension().lastPathComponent

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: ISFMetalTranslator.metalSource(for: shader), options: nil)
        } catch {
            throw ShaderSourceError.compile(name, Self.shortened(error.localizedDescription))
        }
        guard let vertex = library.makeFunction(name: ISFMetalTranslator.vertexFunctionName),
              let fragment = library.makeFunction(name: ISFMetalTranslator.fragmentFunctionName)
        else { throw ShaderSourceError.compile(name, "isf_fragment") }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "Shader \(name)"
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: Self.renderSize.width, height: Self.renderSize.height, mipmapped: false
        )
        textureDescriptor.usage = [.shaderRead, .renderTarget]
        textureDescriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: textureDescriptor) else {
            throw ShaderSourceError.compile(name, "texture")
        }
        texture.label = "Shader \(name)"
        self.texture = texture
        values = shader.packedValues([:])
        render()
    }

    /// コンパイラーのメッセージは長いので、エラーの行だけを残す。
    private static func shortened(_ message: String) -> String {
        let lines = message.split(separator: "\n").filter { $0.contains("error") }
        return (lines.isEmpty ? [Substring(message)] : lines.prefix(5)).joined(separator: "\n")
    }

    /// インスペクタで変えた入力の値。止まっていても見た目に反映する。
    func setValues(_ newValues: [String: [Double]]) {
        let packed = shader.packedValues(newValues)
        guard packed != values else { return }
        values = packed
        if isPaused {
            render()
        }
    }

    func advanceFrame() -> Bool {
        let now = CACurrentMediaTime()
        defer { lastTick = now }
        guard !isPaused else { return false }
        lastDelta = min(now - lastTick, 0.25)
        time += lastDelta
        frameIndex &+= 1
        render()
        return true
    }

    func currentTexture() -> MTLTexture? { texture }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        lastTick = CACurrentMediaTime()
    }

    private func render() {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        var frame = ISFFrame(
            time: Float(time),
            timeDelta: Float(lastDelta),
            size: SIMD2(Float(texture.width), Float(texture.height)),
            frameIndex: frameIndex
        )
        // 入力が無いシェーダーでも 0 長のバッファは渡せないので 1 個は入れる
        let buffer = values.isEmpty ? [Float(0)] : values
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<ISFFrame>.stride, index: 0)
        buffer.withUnsafeBytes { bytes in
            encoder.setFragmentBytes(bytes.baseAddress!, length: bytes.count, index: 1)
        }
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        commandBuffer.commit()
    }
}
