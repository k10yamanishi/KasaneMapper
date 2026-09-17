import Metal
import MetalKit
import simd
import KasaneCore

/// シェーダー側 `QuadVertex` と同じレイアウト (float2 + float3 + float3 = 48 bytes)。
struct QuadVertex {
    var position: SIMD2<Float>
    var texcoord: SIMD3<Float>
    var paramcoord: SIMD3<Float>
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

/// 描画する 1 枚分の情報。
struct SurfaceDrawItem {
    var outputQuad: Quad
    var inputCrop: Quad
    var texture: MTLTexture
    var flippedVertically: Bool
    var opacity: Float
    /// 面のパラメータ空間のカバレッジ (R8)。nil なら全面を描く。
    var maskTexture: MTLTexture?
}

/// エディタ用のオーバーレイ。
struct OverlaySpec {
    /// 出力の範囲を示す枠。エディタのプレビューで使う。
    var stage: Quad?
    /// アウトラインを描く Quad と、選択中かどうか。
    var outlines: [(quad: Quad, isSelected: Bool)] = []
    /// ハンドルを描く Quad (選択中のもの)。
    var handlesQuad: Quad?
    var highlightedCorner: Int?
    /// マスクの多角形 (閉じて描く)。
    var maskPolygons: [[SIMD2<Double>]] = []
    /// 編集中のマスクの点。
    var maskHandles: [SIMD2<Double>] = []
    var highlightedMaskPoint: Int?
}

/// サーフェス群をテクスチャ付きで透視ワープ描画し、必要ならアウトラインとハンドルを重ねる。
@MainActor
final class QuadRenderer {
    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let quadPipeline: MTLRenderPipelineState
    private let overlayPipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    /// マスクが無い面に束ねる 1×1 の白。
    private let whiteTexture: MTLTexture

    private static let maskColor = SIMD4<Float>(0.35, 0.9, 1.0, 1.0)
    private static let selectedColor = SIMD4<Float>(1.0, 0.62, 0.12, 1.0)
    private static let unselectedColor = SIMD4<Float>(0.75, 0.55, 0.25, 0.7)
    private static let highlightColor = SIMD4<Float>(1.0, 1.0, 1.0, 1.0)
    private static let stageColor = SIMD4<Float>(0.5, 0.5, 0.55, 0.6)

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

        func enableAlphaBlending(_ attachment: MTLRenderPipelineColorAttachmentDescriptor) {
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = .sourceAlpha
            attachment.sourceAlphaBlendFactor = .sourceAlpha
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }

        let quadDescriptor = MTLRenderPipelineDescriptor()
        quadDescriptor.label = "Surface"
        quadDescriptor.vertexFunction = try function("quad_vertex")
        quadDescriptor.fragmentFunction = try function("quad_fragment")
        quadDescriptor.colorAttachments[0].pixelFormat = pixelFormat
        enableAlphaBlending(quadDescriptor.colorAttachments[0])
        quadPipeline = try device.makeRenderPipelineState(descriptor: quadDescriptor)

        let overlayDescriptor = MTLRenderPipelineDescriptor()
        overlayDescriptor.label = "Overlay"
        overlayDescriptor.vertexFunction = try function("overlay_vertex")
        overlayDescriptor.fragmentFunction = try function("overlay_fragment")
        overlayDescriptor.colorAttachments[0].pixelFormat = pixelFormat
        enableAlphaBlending(overlayDescriptor.colorAttachments[0])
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

        let whiteDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false)
        whiteDescriptor.usage = [.shaderRead]
        whiteDescriptor.storageMode = .shared
        guard let white = device.makeTexture(descriptor: whiteDescriptor) else {
            throw RendererError.defaultLibraryMissing
        }
        var pixel: UInt8 = 255
        white.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 1)
        white.label = "White"
        whiteTexture = white
    }

    /// - Parameters:
    ///   - items: 奥から手前の順。
    ///   - overlay: エディタのアウトラインとハンドル。出力ウィンドウでは nil。
    func draw(items: [SurfaceDrawItem], overlay: OverlaySpec?, in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let passDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor)
        else { return }

        commandBuffer.label = "Canvas frame"
        encoder.label = "Canvas"

        for item in items {
            encodeSurface(item, with: encoder)
        }
        if let overlay {
            let scale = Float(view.window?.backingScaleFactor ?? 2)
            encodeOverlay(overlay, scale: scale, with: encoder)
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: - Encoding

    private func encodeSurface(_ item: SurfaceDrawItem, with encoder: MTLRenderCommandEncoder) {
        let texcoords = Homography.homogeneousTextureCoordinates(
            outputQuad: item.outputQuad,
            inputCrop: item.inputCrop,
            flippedVertically: item.flippedVertically
        )
        let paramcoords = Homography.homogeneousTextureCoordinates(
            outputQuad: item.outputQuad,
            inputCrop: .unitSquare
        )
        let corners = item.outputQuad.corners
        func vertex(_ index: Int) -> QuadVertex {
            let p = corners[index]
            let t = texcoords[index]
            let m = paramcoords[index]
            return QuadVertex(
                position: SIMD2(Float(p.x), Float(p.y)),
                texcoord: SIMD3(Float(t.x), Float(t.y), Float(t.z)),
                paramcoord: SIMD3(Float(m.x), Float(m.y), Float(m.z))
            )
        }

        // triangleStrip 用の順序: p0, p1, p3, p2
        var vertices = [vertex(0), vertex(1), vertex(3), vertex(2)]
        var opacity = item.opacity

        encoder.setRenderPipelineState(quadPipeline)
        encoder.setVertexBytes(&vertices, length: MemoryLayout<QuadVertex>.stride * vertices.count, index: 0)
        encoder.setFragmentTexture(item.texture, index: 0)
        encoder.setFragmentTexture(item.maskTexture ?? whiteTexture, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.setFragmentBytes(&opacity, length: MemoryLayout<Float>.size, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: vertices.count)
    }

    private func encodeOverlay(_ overlay: OverlaySpec, scale: Float, with encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(overlayPipeline)
        var pointSize: Float = 1
        encoder.setVertexBytes(&pointSize, length: MemoryLayout<Float>.size, index: 1)

        // 出力範囲の枠
        if let stage = overlay.stage {
            var frame = [stage.p0, stage.p1, stage.p2, stage.p3, stage.p0].map {
                OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: Self.stageColor)
            }
            encoder.setVertexBytes(&frame, length: MemoryLayout<OverlayVertex>.stride * frame.count, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: frame.count)
        }

        // アウトライン。選択中のものは最後に描いて手前に出す。
        for (quad, isSelected) in overlay.outlines.sorted(by: { !$0.isSelected && $1.isSelected }) {
            let color = isSelected ? Self.selectedColor : Self.unselectedColor
            var outline = [quad.p0, quad.p1, quad.p2, quad.p3, quad.p0].map {
                OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: color)
            }
            encoder.setVertexBytes(&outline, length: MemoryLayout<OverlayVertex>.stride * outline.count, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: outline.count)
        }

        // マスクの多角形
        for polygon in overlay.maskPolygons where polygon.count >= 2 {
            var line = (polygon + [polygon[0]]).map {
                OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: Self.maskColor)
            }
            encoder.setVertexBytes(&line, length: MemoryLayout<OverlayVertex>.stride * line.count, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: line.count)
        }
        if !overlay.maskHandles.isEmpty {
            var handles = overlay.maskHandles.enumerated().map { index, p in
                OverlayVertex(
                    position: SIMD2(Float(p.x), Float(p.y)),
                    color: index == overlay.highlightedMaskPoint ? Self.highlightColor : Self.maskColor
                )
            }
            pointSize = 8 * scale
            encoder.setVertexBytes(&handles, length: MemoryLayout<OverlayVertex>.stride * handles.count, index: 0)
            encoder.setVertexBytes(&pointSize, length: MemoryLayout<Float>.size, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: handles.count)
        }

        // ハンドル
        if let quad = overlay.handlesQuad {
            var handles = quad.corners.enumerated().map { index, p in
                OverlayVertex(
                    position: SIMD2(Float(p.x), Float(p.y)),
                    color: index == overlay.highlightedCorner ? Self.highlightColor : Self.selectedColor
                )
            }
            pointSize = 10 * scale
            encoder.setVertexBytes(&handles, length: MemoryLayout<OverlayVertex>.stride * handles.count, index: 0)
            encoder.setVertexBytes(&pointSize, length: MemoryLayout<Float>.size, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: handles.count)
        }
    }
}

extension MappingState {
    /// 指定した出力に描くサーフェスを描画用に並べる (奥から手前)。`outputID` が nil なら全サーフェス。
    /// - Parameter transform: 出力 NDC を描画先の座標に写す (エディタのプレビュー枠用)。
    func drawItems(for outputID: UUID?, transform: (SIMD2<Double>) -> SIMD2<Double> = { $0 }) -> [SurfaceDrawItem] {
        surfaces.compactMap { surface in
            guard surface.isVisible, self.surface(surface, appearsOn: outputID),
                  case .quad(let quad) = surface.shape,
                  let texture = texture(for: surface)
            else { return nil }
            return SurfaceDrawItem(
                outputQuad: quad.mapped(transform),
                inputCrop: surface.inputCrop,
                texture: texture,
                flippedVertically: surface.isFlippedVertically,
                opacity: Float(surface.opacity),
                maskTexture: maskTexture(for: surface)
            )
        }
    }
}

extension Quad {
    func mapped(_ transform: (SIMD2<Double>) -> SIMD2<Double>) -> Quad {
        Quad(p0: transform(p0), p1: transform(p1), p2: transform(p2), p3: transform(p3))
    }
}
