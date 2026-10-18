import Metal
import MetalPerformanceShaders
import KasaneCore

/// マスク群のカバレッジ (R8、0 = 消す、1 = 残す) を GPU で描く。
///
/// 1 つのマスクごとに、多角形をステンシルの反転で偶奇塗りして 1 枚のレイヤーにし、
/// ぼかしが指定されていれば MPS のガウスぼかしを掛け、累積のカバレッジに乗算 (反転なら 1 - レイヤーを乗算) する。
/// コマンドは描画と同じキューに積むので、次のフレームの描画より前に必ず終わる。
@MainActor
final class MaskRenderer {
    let device: MTLDevice
    let size: Int
    private let commandQueue: MTLCommandQueue

    private let polygonPipeline: MTLRenderPipelineState
    private let fillPipeline: MTLRenderPipelineState
    private let keepPipeline: MTLRenderPipelineState
    private let cutPipeline: MTLRenderPipelineState
    private let stencilInvert: MTLDepthStencilState
    private let stencilInside: MTLDepthStencilState
    private let sampler: MTLSamplerState

    private let stencilTexture: MTLTexture
    private let layerTexture: MTLTexture
    private let blurredTexture: MTLTexture

    /// 1024² あれば、出力いっぱいの面でも「多角形」「曲線」の輪郭がほぼくっきり出る。
    init(device: MTLDevice, commandQueue: MTLCommandQueue, size: Int = 1024) throws {
        self.device = device
        self.commandQueue = commandQueue
        self.size = size

        guard let library = device.makeDefaultLibrary() else {
            throw RendererError.defaultLibraryMissing
        }
        func function(_ name: String) throws -> MTLFunction {
            guard let f = library.makeFunction(name: name) else { throw RendererError.functionMissing(name) }
            return f
        }

        // 多角形をステンシルにだけ書く
        let polygon = MTLRenderPipelineDescriptor()
        polygon.label = "Mask polygon (stencil)"
        polygon.vertexFunction = try function("mask_polygon_vertex")
        polygon.fragmentFunction = try function("mask_fill_fragment")
        polygon.colorAttachments[0].pixelFormat = .r8Unorm
        polygon.colorAttachments[0].writeMask = []
        polygon.stencilAttachmentPixelFormat = .stencil8
        polygonPipeline = try device.makeRenderPipelineState(descriptor: polygon)

        // ステンシルが立っているところを 1 で塗る
        let fill = MTLRenderPipelineDescriptor()
        fill.label = "Mask fill"
        fill.vertexFunction = try function("mask_quad_vertex")
        fill.fragmentFunction = try function("mask_fill_fragment")
        fill.colorAttachments[0].pixelFormat = .r8Unorm
        fill.stencilAttachmentPixelFormat = .stencil8
        fillPipeline = try device.makeRenderPipelineState(descriptor: fill)

        // レイヤーを累積に乗算する (残す: dst × src、消す: dst × (1 - src))
        func compositePipeline(invert: Bool) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = invert ? "Mask cut" : "Mask keep"
            descriptor.vertexFunction = try function("mask_quad_vertex")
            descriptor.fragmentFunction = try function("mask_composite_fragment")
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .r8Unorm
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = .zero
            attachment.sourceAlphaBlendFactor = .zero
            attachment.destinationRGBBlendFactor = invert ? .oneMinusSourceColor : .sourceColor
            attachment.destinationAlphaBlendFactor = invert ? .oneMinusSourceAlpha : .sourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        keepPipeline = try compositePipeline(invert: false)
        cutPipeline = try compositePipeline(invert: true)

        let invert = MTLDepthStencilDescriptor()
        let invertFace = MTLStencilDescriptor()
        invertFace.stencilCompareFunction = .always
        invertFace.depthStencilPassOperation = .invert
        invertFace.writeMask = 0xFF
        invert.frontFaceStencil = invertFace
        invert.backFaceStencil = invertFace
        guard let stencilInvert = device.makeDepthStencilState(descriptor: invert) else {
            throw RendererError.defaultLibraryMissing
        }
        self.stencilInvert = stencilInvert

        let inside = MTLDepthStencilDescriptor()
        let insideFace = MTLStencilDescriptor()
        insideFace.stencilCompareFunction = .notEqual
        insideFace.readMask = 0xFF
        insideFace.writeMask = 0
        inside.frontFaceStencil = insideFace
        inside.backFaceStencil = insideFace
        guard let stencilInside = device.makeDepthStencilState(descriptor: inside) else {
            throw RendererError.defaultLibraryMissing
        }
        self.stencilInside = stencilInside

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else {
            throw RendererError.defaultLibraryMissing
        }
        self.sampler = sampler

        let stencilDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .stencil8, width: size, height: size, mipmapped: false)
        stencilDescriptor.usage = [.renderTarget]
        stencilDescriptor.storageMode = .private
        let layerDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: size, height: size, mipmapped: false)
        layerDescriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
        layerDescriptor.storageMode = .private
        guard let stencil = device.makeTexture(descriptor: stencilDescriptor),
              let layer = device.makeTexture(descriptor: layerDescriptor),
              let blurred = device.makeTexture(descriptor: layerDescriptor)
        else {
            throw RendererError.defaultLibraryMissing
        }
        stencil.label = "Mask stencil"
        layer.label = "Mask layer"
        blurred.label = "Mask layer (blurred)"
        stencilTexture = stencil
        layerTexture = layer
        blurredTexture = blurred
    }

    /// カバレッジ用のテクスチャを作る。
    func makeCoverageTexture(label: String) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: size, height: size, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        let texture = device.makeTexture(descriptor: descriptor)
        texture?.label = label
        return texture
    }

    /// `coverage` にマスク群を描く。
    func render(masks: [SurfaceMask], into coverage: MTLTexture) {
        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        commandBuffer.label = "Mask coverage"

        // 全面を 1 (残す) で初期化
        let clear = MTLRenderPassDescriptor()
        clear.colorAttachments[0].texture = coverage
        clear.colorAttachments[0].loadAction = .clear
        clear.colorAttachments[0].storeAction = .store
        clear.colorAttachments[0].clearColor = MTLClearColor(red: 1, green: 1, blue: 1, alpha: 1)
        commandBuffer.makeRenderCommandEncoder(descriptor: clear)?.endEncoding()

        for mask in masks where mask.isUsable {
            encodeLayer(for: mask, commandBuffer: commandBuffer)
            let source = encodeBlurIfNeeded(for: mask, commandBuffer: commandBuffer)
            encodeComposite(layer: source, invert: mask.isInverted, into: coverage, commandBuffer: commandBuffer)
        }

        commandBuffer.commit()
    }

    // MARK: - Passes

    /// 多角形を偶奇ルールでレイヤー (0 / 1) に描く。
    private func encodeLayer(for mask: SurfaceMask, commandBuffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = layerTexture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.stencilAttachment.texture = stencilTexture
        pass.stencilAttachment.loadAction = .clear
        pass.stencilAttachment.storeAction = .dontCare
        pass.stencilAttachment.clearStencil = 0

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "Mask layer"

        // 三角形ファン。ステンシルを反転させるので凹多角形でも偶奇ルールになる。曲線のマスクは細かく分けた輪郭を塗る
        let points = mask.outline.map { SIMD2<Float>(Float($0.x * 2 - 1), Float(1 - $0.y * 2)) }
        var fan: [SIMD2<Float>] = []
        fan.reserveCapacity((points.count - 2) * 3)
        for i in 1..<(points.count - 1) {
            fan.append(points[0])
            fan.append(points[i])
            fan.append(points[i + 1])
        }
        encoder.setRenderPipelineState(polygonPipeline)
        encoder.setDepthStencilState(stencilInvert)
        encoder.setCullMode(.none)
        encoder.setVertexArray(fan, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: fan.count)

        encoder.setRenderPipelineState(fillPipeline)
        encoder.setDepthStencilState(stencilInside)
        encoder.setStencilReferenceValue(0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    /// ぼかしがあればレイヤーをぼかしたテクスチャを返す。無ければそのまま。
    private func encodeBlurIfNeeded(for mask: SurfaceMask, commandBuffer: MTLCommandBuffer) -> MTLTexture {
        let sigma = Float(mask.feather * Double(size))
        guard sigma >= 0.5 else { return layerTexture }
        let blur = MPSImageGaussianBlur(device: device, sigma: sigma)
        blur.edgeMode = .clamp
        blur.encode(commandBuffer: commandBuffer, sourceTexture: layerTexture, destinationTexture: blurredTexture)
        return blurredTexture
    }

    private func encodeComposite(layer: MTLTexture, invert: Bool, into coverage: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = coverage
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = invert ? "Mask cut" : "Mask keep"
        encoder.setRenderPipelineState(invert ? cutPipeline : keepPipeline)
        encoder.setFragmentTexture(layer, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }
}
