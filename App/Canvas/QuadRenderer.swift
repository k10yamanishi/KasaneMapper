import Metal
import MetalKit
import simd
import KasaneCore

/// シェーダー側 `QuadVertex` と同じレイアウト (float2 + float3 = 32 bytes)。
struct QuadVertex {
    var position: SIMD2<Float>
    var texcoord: SIMD3<Float>
}

/// シェーダー側 `OverlayVertex` と同じレイアウト (float2 + float4 = 32 bytes)。
struct OverlayVertex {
    var position: SIMD2<Float>
    var color: SIMD4<Float>
}

enum RendererError: Error {
    case defaultLibraryMissing
    case functionMissing(String)
}

/// 1 枚の Quad にテクスチャを透視ワープ描画し、その上にアウトラインとハンドルを重ねる。
@MainActor
final class QuadRenderer {
    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let quadPipeline: MTLRenderPipelineState
    private let overlayPipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState

    private static let outlineColor = SIMD4<Float>(1.0, 0.62, 0.12, 1.0)
    private static let highlightColor = SIMD4<Float>(1.0, 1.0, 1.0, 1.0)

    init(device: MTLDevice, pixelFormat: MTLPixelFormat) throws {
        self.device = device

        guard let queue = device.makeCommandQueue() else {
            throw RendererError.defaultLibraryMissing
        }
        commandQueue = queue

        guard let library = device.makeDefaultLibrary() else {
            throw RendererError.defaultLibraryMissing
        }

        func function(_ name: String) throws -> MTLFunction {
            guard let f = library.makeFunction(name: name) else {
                throw RendererError.functionMissing(name)
            }
            return f
        }

        let quadDescriptor = MTLRenderPipelineDescriptor()
        quadDescriptor.label = "Quad"
        quadDescriptor.vertexFunction = try function("quad_vertex")
        quadDescriptor.fragmentFunction = try function("quad_fragment")
        quadDescriptor.colorAttachments[0].pixelFormat = pixelFormat
        quadPipeline = try device.makeRenderPipelineState(descriptor: quadDescriptor)

        let overlayDescriptor = MTLRenderPipelineDescriptor()
        overlayDescriptor.label = "Overlay"
        overlayDescriptor.vertexFunction = try function("overlay_vertex")
        overlayDescriptor.fragmentFunction = try function("overlay_fragment")
        overlayDescriptor.colorAttachments[0].pixelFormat = pixelFormat
        overlayPipeline = try device.makeRenderPipelineState(descriptor: overlayDescriptor)

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else {
            throw RendererError.defaultLibraryMissing
        }
        self.sampler = sampler
    }

    /// - Parameters:
    ///   - texture: Quad に貼るテクスチャ。nil なら Quad 本体は描かない。
    ///   - flipped: テクスチャを上下反転して貼るか。
    ///   - highlightedCorner: 強調表示するハンドルの添字。
    ///   - showOverlay: アウトラインとハンドルを描くか。出力ウィンドウでは false。
    func draw(
        quad: Quad,
        texture: MTLTexture?,
        flipped: Bool,
        highlightedCorner: Int?,
        showOverlay: Bool,
        in view: MTKView
    ) {
        guard let drawable = view.currentDrawable,
              let passDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor)
        else { return }

        commandBuffer.label = "Canvas frame"
        encoder.label = "Canvas"

        if let texture {
            encodeQuad(quad, texture: texture, flipped: flipped, with: encoder)
        }
        if showOverlay {
            let scale = Float(view.window?.backingScaleFactor ?? 2)
            encodeOverlay(quad, highlightedCorner: highlightedCorner, scale: scale, with: encoder)
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: - Encoding

    private func encodeQuad(_ quad: Quad, texture: MTLTexture, flipped: Bool, with encoder: MTLRenderCommandEncoder) {
        // 単位正方形 (uv) → NDC の射影変換。その逆で各頂点の同次テクスチャ座標を求める。
        let inverse = Homography.squareToQuad(quad).inverse

        func vertex(_ p: SIMD2<Double>) -> QuadVertex {
            var t = inverse.applyHomogeneous(p)
            if flipped {
                // v' = 1 - v を同次座標のまま行う: v'·w = w - v·w
                t.y = t.z - t.y
            }
            return QuadVertex(
                position: SIMD2(Float(p.x), Float(p.y)),
                texcoord: SIMD3(Float(t.x), Float(t.y), Float(t.z))
            )
        }

        // triangleStrip 用の順序: p0, p1, p3, p2
        var vertices = [vertex(quad.p0), vertex(quad.p1), vertex(quad.p3), vertex(quad.p2)]

        encoder.setRenderPipelineState(quadPipeline)
        encoder.setVertexBytes(&vertices, length: MemoryLayout<QuadVertex>.stride * vertices.count, index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: vertices.count)
    }

    private func encodeOverlay(_ quad: Quad, highlightedCorner: Int?, scale: Float, with encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(overlayPipeline)

        // アウトライン
        var outline = [quad.p0, quad.p1, quad.p2, quad.p3, quad.p0].map {
            OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: Self.outlineColor)
        }
        var pointSize: Float = 1
        encoder.setVertexBytes(&outline, length: MemoryLayout<OverlayVertex>.stride * outline.count, index: 0)
        encoder.setVertexBytes(&pointSize, length: MemoryLayout<Float>.size, index: 1)
        encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: outline.count)

        // ハンドル
        var handles = quad.corners.enumerated().map { index, p in
            OverlayVertex(
                position: SIMD2(Float(p.x), Float(p.y)),
                color: index == highlightedCorner ? Self.highlightColor : Self.outlineColor
            )
        }
        pointSize = 10 * scale
        encoder.setVertexBytes(&handles, length: MemoryLayout<OverlayVertex>.stride * handles.count, index: 0)
        encoder.setVertexBytes(&pointSize, length: MemoryLayout<Float>.size, index: 1)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: handles.count)
    }
}
