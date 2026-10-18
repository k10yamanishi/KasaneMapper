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

/// フレーム情報。シェーダー側 `ISFFrame` と同じ並び (float, float, float2, int, int)。
private struct ISFFrame {
    var time: Float
    var timeDelta: Float
    var size: SIMD2<Float>
    var frameIndex: Int32
    var passIndex: Int32
}

/// パスの描き先のバッファ。読む側 (front) と描く側 (back) の 2 枚を持ち、描くたびに入れ替える。
/// 同じパスの中で自分の前の内容 (PERSISTENT のフィードバックなど) を読めるようにするため。
@MainActor
private final class PassTarget {
    private(set) var front: MTLTexture
    private(set) var back: MTLTexture

    init?(device: MTLDevice, width: Int, height: Int, pixelFormat: MTLPixelFormat, label: String) {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .private
        guard let front = device.makeTexture(descriptor: descriptor), let back = device.makeTexture(descriptor: descriptor) else { return nil }
        front.label = label
        back.label = label
        self.front = front
        self.back = back
    }

    func matches(width: Int, height: Int, pixelFormat: MTLPixelFormat) -> Bool {
        front.width == width && front.height == height && front.pixelFormat == pixelFormat
    }

    func contains(_ texture: MTLTexture) -> Bool {
        texture === front || texture === back
    }

    func swap() {
        (front, back) = (back, front)
    }
}

/// ISF のシェーダー (.fs) を毎フレーム描く素材。GLSL を Metal に包み直して実行時にコンパイルする (KasaneCore.ISFMetalTranslator)。
///
/// 画像の入力 (エフェクト) には、インスペクタで選んだ素材の今のテクスチャを渡す。`PASSES` があれば描き先のバッファを持ち、
/// `PASSINDEX` を変えて順に描く。最後のパスの結果が素材の絵になる。
@MainActor
final class ShaderSource: FileBackedSource {
    /// 書類に保存するときに `builtin:` で記録する、アプリ同梱の例のフォルダ。
    static var builtinFolder: URL? { Bundle.main.resourceURL?.appendingPathComponent("Shaders", isDirectory: true) }
    static let fileExtensions = ["fs", "isf"]

    /// アプリ同梱のプリセットか。
    static func isBuiltin(_ url: URL) -> Bool {
        guard let folder = builtinFolder?.standardizedFileURL else { return false }
        return url.standardizedFileURL.deletingLastPathComponent() == folder
    }

    /// 素材の名前。同梱のプリセットは Shaders.xcstrings の `preset:ファイル名` (日本語では訳した名前)、自分のシェーダーはファイル名。
    static func title(for url: URL) -> String {
        let stem = url.deletingPathExtension().lastPathComponent
        guard isBuiltin(url) else { return stem }
        return Bundle.main.localizedString(forKey: "preset:" + stem, value: stem, table: "Shaders")
    }

    /// シェーダーの説明や入力のラベル。同梱のプリセットの文字列は Shaders.xcstrings に訳があり、無ければそのまま。
    static func localized(_ text: String) -> String {
        Bundle.main.localizedString(forKey: text, value: text, table: "Shaders")
    }

    let url: URL
    let shader: ISFShader
    let displayName: String
    let isLive = true
    private(set) var isPaused = false

    /// 画像の入力に選んだ素材 (入力の名前 → 素材の ID)。
    private(set) var imageInputs: [String: UUID] = [:]
    /// 素材の ID から、その素材の今のテクスチャを引く。`MappingState` が入れる。
    var textureProvider: (@MainActor (UUID) -> MTLTexture?)?

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    /// 描き先の画素形式ごとのパイプライン。出力と通常のバッファは 8 ビット、`FLOAT` のバッファは 16 ビット浮動小数。
    private let pipelines: [MTLPixelFormat: MTLRenderPipelineState]
    private var output: MTLTexture
    private var targets: [String: PassTarget] = [:]
    /// 画像の入力が空のとき、まだ描いていないバッファを読むときに渡す、透明な 1×1。
    private let emptyTexture: MTLTexture
    /// 最後に描いた結果。最後のパスに描き先があればそのバッファ。
    private var result: MTLTexture?
    private var inputValues: [String: [Double]] = [:]
    private var values: [Float]
    private var time: Double = 0
    private var lastTick = CACurrentMediaTime()
    private var lastDelta: Double = 0
    private var frameIndex: Int32 = 0

    /// 画像の入力が無いときの大きさ。多くの出力が 16:9 なので、それに合わせる (シェーダーは RENDERSIZE で縦横比を補正する)。
    /// 画像の入力があれば、ISF のエフェクトと同じく最初の入力の素材と同じ大きさで描く。
    static let defaultRenderSize = (width: 1920, height: 1080)
    private static let floatFormat = MTLPixelFormat.rgba16Float

    init(url: URL, device: MTLDevice, commandQueue: MTLCommandQueue) throws {
        self.url = url
        self.device = device
        self.commandQueue = commandQueue
        let name = url.lastPathComponent
        do {
            shader = try ISFShader(source: try String(contentsOf: url, encoding: .utf8))
        } catch {
            throw ShaderSourceError.unreadable(name, error.localizedDescription)
        }
        displayName = Self.title(for: url)

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: ISFMetalTranslator.metalSource(for: shader), options: nil)
        } catch {
            throw ShaderSourceError.compile(name, Self.shortened(error.localizedDescription))
        }
        guard let vertex = library.makeFunction(name: ISFMetalTranslator.vertexFunctionName),
              let fragment = library.makeFunction(name: ISFMetalTranslator.fragmentFunctionName)
        else { throw ShaderSourceError.compile(name, "isf_fragment") }
        var formats: [MTLPixelFormat] = [.bgra8Unorm]
        if shader.passes.contains(where: \.isFloat) {
            formats.append(Self.floatFormat)
        }
        var pipelines: [MTLPixelFormat: MTLRenderPipelineState] = [:]
        for format in formats {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = "Shader \(name)"
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.colorAttachments[0].pixelFormat = format
            pipelines[format] = try device.makeRenderPipelineState(descriptor: descriptor)
        }
        self.pipelines = pipelines

        guard let output = Self.makeOutput(device: device, width: Self.defaultRenderSize.width, height: Self.defaultRenderSize.height, label: name),
              let empty = Self.makeEmptyTexture(device: device)
        else { throw ShaderSourceError.compile(name, "texture") }
        self.output = output
        emptyTexture = empty
        values = shader.packedValues([:])
        render()
    }

    private static func makeOutput(device: MTLDevice, width: Int, height: Int, label: String) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .private
        let texture = device.makeTexture(descriptor: descriptor)
        texture?.label = "Shader \(label)"
        return texture
    }

    private static func makeEmptyTexture(device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var clear: UInt32 = 0
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &clear, bytesPerRow: 4)
        texture.label = "Shader empty input"
        return texture
    }

    /// コンパイラーのメッセージは長いので、エラーの行だけを残す。
    private static func shortened(_ message: String) -> String {
        let lines = message.split(separator: "\n").filter { $0.contains("error") }
        return (lines.isEmpty ? [Substring(message)] : lines.prefix(5)).joined(separator: "\n")
    }

    /// インスペクタで変えた入力の値。止まっていても見た目に反映する。
    func setValues(_ newValues: [String: [Double]]) {
        let packed = shader.packedValues(newValues)
        inputValues = newValues
        guard packed != values else { return }
        values = packed
        if isPaused {
            render()
        }
    }

    /// インスペクタで選んだ画像の入力。すぐに描き直して、描く大きさも入力の素材に合わせる (止まっていても見た目に反映する)。
    func setImageInputs(_ inputs: [String: UUID]) {
        guard inputs != imageInputs else { return }
        imageInputs = inputs
        render()
    }

    /// 画像の入力に選んでいる素材。`MappingState` がこのシェーダーより先にフレームを進める。
    var inputSourceIDs: [UUID] {
        shader.inputs.filter { $0.kind == .image }.compactMap { imageInputs[$0.name] }
    }

    func advanceFrame() -> Bool {
        advanceFrame(inputsAdvanced: false)
    }

    /// `inputsAdvanced`: 画像の入力の素材がこの tick で新しいフレームを出したか。止まっていても入力が動けば描き直す。
    func advanceFrame(inputsAdvanced: Bool) -> Bool {
        let now = CACurrentMediaTime()
        defer { lastTick = now }
        guard !isPaused else {
            guard inputsAdvanced else { return false }
            lastDelta = 0
            render()
            return true
        }
        lastDelta = min(now - lastTick, 0.25)
        time += lastDelta
        frameIndex &+= 1
        render()
        return true
    }

    func currentTexture() -> MTLTexture? { result }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        lastTick = CACurrentMediaTime()
    }

    private func ownsTexture(_ texture: MTLTexture) -> Bool {
        texture === output || targets.values.contains { $0.contains(texture) }
    }

    private func render() {
        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        commandBuffer.label = "Shader \(displayName)"
        // 自分の絵を自分の入力にはしない (読みながら描くことになる)
        let inputTextures = shader.inputs.filter { $0.kind == .image }.map { input -> MTLTexture? in
            guard let id = imageInputs[input.name], let texture = textureProvider?(id), !ownsTexture(texture) else { return nil }
            return texture
        }
        let size = inputTextures.compactMap { $0 }.first.map { (width: min($0.width, 8192), height: min($0.height, 8192)) } ?? Self.defaultRenderSize
        if output.width != size.width || output.height != size.height {
            guard let resized = Self.makeOutput(device: device, width: size.width, height: size.height, label: displayName) else { return }
            output = resized
        }

        let passes = shader.passes.isEmpty ? [ISFShader.Pass()] : shader.passes
        for (index, pass) in passes.enumerated() {
            var destination = output
            var target: PassTarget?
            if let name = pass.target {
                let targetSize = shader.size(of: pass, renderWidth: size.width, renderHeight: size.height, values: inputValues)
                guard let prepared = prepareTarget(name, width: targetSize.width, height: targetSize.height,
                                                   pixelFormat: pass.isFloat ? Self.floatFormat : .bgra8Unorm, commandBuffer: commandBuffer)
                else { continue }
                target = prepared
                destination = prepared.back
            }
            let textures = inputTextures.map { $0 ?? emptyTexture } + shader.targetNames.map { targets[$0]?.front ?? emptyTexture }
            encodePass(index, into: destination, reading: textures, commandBuffer: commandBuffer)
            target?.swap()
        }
        result = passes.last?.target.flatMap { targets[$0]?.front } ?? output
        commandBuffer.commit()
    }

    /// パスの描き先を用意する。大きさか形式が変わったら作り直し、透明で塗っておく (PERSISTENT の最初のフレーム用)。
    private func prepareTarget(_ name: String, width: Int, height: Int, pixelFormat: MTLPixelFormat, commandBuffer: MTLCommandBuffer) -> PassTarget? {
        if let existing = targets[name], existing.matches(width: width, height: height, pixelFormat: pixelFormat) {
            return existing
        }
        guard let created = PassTarget(device: device, width: width, height: height, pixelFormat: pixelFormat, label: "Shader \(displayName) \(name)") else {
            return nil
        }
        for texture in [created.front, created.back] {
            let clear = MTLRenderPassDescriptor()
            clear.colorAttachments[0].texture = texture
            clear.colorAttachments[0].loadAction = .clear
            clear.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            clear.colorAttachments[0].storeAction = .store
            commandBuffer.makeRenderCommandEncoder(descriptor: clear)?.endEncoding()
        }
        targets[name] = created
        return created
    }

    private func encodePass(_ index: Int, into destination: MTLTexture, reading textures: [MTLTexture], commandBuffer: MTLCommandBuffer) {
        guard let pipeline = pipelines[destination.pixelFormat] else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = destination
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var frame = ISFFrame(
            time: Float(time),
            timeDelta: Float(lastDelta),
            size: SIMD2(Float(destination.width), Float(destination.height)),
            frameIndex: frameIndex,
            passIndex: Int32(index)
        )
        // 入力が無いシェーダーでも 0 長のバッファは渡せないので 1 個は入れる
        let buffer = values.isEmpty ? [Float(0)] : values
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<ISFFrame>.stride, index: 0)
        buffer.withUnsafeBytes { bytes in
            encoder.setFragmentBytes(bytes.baseAddress!, length: bytes.count, index: 1)
        }
        if !textures.isEmpty {
            encoder.setFragmentTextures(textures, range: 0..<textures.count)
        }
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }
}
