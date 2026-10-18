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

/// シェーダー側 `SurfaceParams` と同じレイアウト (float × 6)。
struct SurfaceParams {
    var opacity: Float
    var brightness: Float
    var contrast: Float
    var saturation: Float
    var gamma: Float
    var hue: Float
    /// 縁のフェード幅 (パラメータ座標の比率)。0 なら無し。
    var fadeLeft: Float
    var fadeRight: Float
    var fadeTop: Float
    var fadeBottom: Float
    /// 切り抜く図形 (ClipShape.shaderIndex)。
    var clipShape: Int32

    init(opacity: Double, color: ColorAdjustment, edgeFade: EdgeFade = .none, clipShape: ClipShape = .none) {
        self.opacity = Float(opacity)
        brightness = Float(color.brightness)
        contrast = Float(color.contrast)
        saturation = Float(color.saturation)
        gamma = Float(max(color.gamma, 0.01))
        hue = Float(color.hue * .pi / 180)
        fadeLeft = Float(edgeFade.left)
        fadeRight = Float(edgeFade.right)
        fadeTop = Float(edgeFade.top)
        fadeBottom = Float(edgeFade.bottom)
        self.clipShape = clipShape.shaderIndex
    }
}

/// 出力 NDC をビューに置く変換。シェーダー側 `StageTransform` と同じレイアウト (float2 × 2 = 16 bytes)。
/// エディタではプレビュー枠への縮小とズーム / パン、出力ウィンドウでは恒等。
struct StageTransform {
    var scale: SIMD2<Float>
    var offset: SIMD2<Float>

    static let identity = StageTransform(scale: SIMD2(1, 1), offset: SIMD2(0, 0))
}

/// シェーダー側 `EdgeBlendParams` と同じレイアウト (float × 6 + float2 × 2 + float = 48 bytes)。
struct EdgeBlendParams {
    var left: Float
    var right: Float
    var top: Float
    var bottom: Float
    var gamma: Float
    var power: Float
    var scale: SIMD2<Float>
    var offset: SIMD2<Float>
    /// 出力全体の明るさ (0...1)。
    var brightness: Float

    init(_ blend: EdgeBlend, stage: StageTransform, brightness: Double = 1) {
        left = Float(blend.left)
        right = Float(blend.right)
        top = Float(blend.top)
        bottom = Float(blend.bottom)
        gamma = Float(max(blend.gamma, 0.1))
        power = Float(max(blend.power, 0.1))
        scale = stage.scale
        offset = stage.offset
        self.brightness = Float(min(max(brightness, 0), 1))
    }
}

/// 描画する 1 枚分の情報。
struct SurfaceDrawItem {
    var geometry: SurfaceGeometry
    var texture: MTLTexture
    /// 面のパラメータ空間のカバレッジ (R8)。nil なら全面を描く。
    var maskTexture: MTLTexture?
    var params: SurfaceParams
    var blendMode: BlendMode
}

/// オーバーレイの折れ線 (回転 / 拡縮のつまみなど)。
struct OverlayPath {
    var points: [SIMD2<Double>]
    var isClosed: Bool
    /// カーソルが乗っている / ドラッグ中なら白で描く。
    var isHighlighted: Bool
}

/// エディタ用のオーバーレイ。座標はビューの NDC。
struct OverlaySpec {
    /// 出力の範囲を示す枠。エディタのプレビューで使う。
    var stage: Quad?
    /// 面の外周 (閉じて描く) と、選択中かどうか。
    var outlines: [(points: [SIMD2<Double>], isSelected: Bool)] = []
    /// メッシュの格子線 (開いた折れ線、控えめな色)。
    var gridLines: [[SIMD2<Double>]] = []
    /// 選択中の面のハンドル。
    var handles: [SIMD2<Double>] = []
    var highlightedHandle: Int?
    /// マスクの多角形 (閉じて描く)。
    var maskPolygons: [[SIMD2<Double>]] = []
    /// 編集中のマスクの点。
    var maskHandles: [SIMD2<Double>] = []
    var highlightedMaskPoint: Int?
    /// スナップで吸着したときのガイド (開いた折れ線、白)。
    var snapGuides: [[SIMD2<Double>]] = []
    /// 矩形選択の枠 (閉じて描く)。
    var selectionRect: [SIMD2<Double>]?
    /// 選択中の面を回す / 拡縮するつまみ。
    var gizmo: [OverlayPath] = []
    /// ドラッグしている素材の落とし先 (閉じて白で描く)。
    var dropTarget: [SIMD2<Double>]?
}

/// サーフェス群をテクスチャ付きで透視ワープ描画し、必要ならアウトラインとハンドルを重ねる。
@MainActor
final class QuadRenderer {
    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    /// ブレンドモードごとのパイプライン。フラグメントは α を掛けた色を返す前提。
    private let surfacePipelines: [BlendMode: MTLRenderPipelineState]
    private let overlayPipeline: MTLRenderPipelineState
    /// 出力全体に乗算する縁の減光。
    private let edgeBlendPipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    /// マスクが無い面に束ねる 1×1 の白。
    private let whiteTexture: MTLTexture

    private static let maskColor = SIMD4<Float>(0.35, 0.9, 1.0, 1.0)
    private static let gridColor = SIMD4<Float>(0.8, 0.6, 0.3, 0.45)
    private static let selectedColor = SIMD4<Float>(1.0, 0.62, 0.12, 1.0)
    private static let unselectedColor = SIMD4<Float>(0.75, 0.55, 0.25, 0.7)
    private static let highlightColor = SIMD4<Float>(1.0, 1.0, 1.0, 1.0)
    private static let stageColor = SIMD4<Float>(0.5, 0.5, 0.55, 0.6)
    private static let snapColor = SIMD4<Float>(1.0, 1.0, 1.0, 0.85)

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

        var pipelines: [BlendMode: MTLRenderPipelineState] = [:]
        for mode in BlendMode.allCases {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = "Surface (\(mode.rawValue))"
            descriptor.vertexFunction = try function("quad_vertex")
            descriptor.fragmentFunction = try function("quad_fragment")
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = pixelFormat
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            // src は premultiplied (rgb × a)
            switch mode {
            case .normal:
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            case .add:
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = .one
            case .multiply:
                attachment.sourceRGBBlendFactor = .destinationColor
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            case .screen:
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = .oneMinusSourceColor
            }
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipelines[mode] = try device.makeRenderPipelineState(descriptor: descriptor)
        }
        surfacePipelines = pipelines

        let edgeDescriptor = MTLRenderPipelineDescriptor()
        edgeDescriptor.label = "Edge blend"
        edgeDescriptor.vertexFunction = try function("edge_blend_vertex")
        edgeDescriptor.fragmentFunction = try function("edge_blend_fragment")
        edgeDescriptor.colorAttachments[0].pixelFormat = pixelFormat
        edgeDescriptor.colorAttachments[0].isBlendingEnabled = true
        edgeDescriptor.colorAttachments[0].rgbBlendOperation = .add
        edgeDescriptor.colorAttachments[0].sourceRGBBlendFactor = .zero
        edgeDescriptor.colorAttachments[0].destinationRGBBlendFactor = .sourceColor
        edgeDescriptor.colorAttachments[0].sourceAlphaBlendFactor = .zero
        edgeDescriptor.colorAttachments[0].destinationAlphaBlendFactor = .one
        edgeBlendPipeline = try device.makeRenderPipelineState(descriptor: edgeDescriptor)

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
    ///   - stage: 出力 NDC をビューに置く変換 (プレビュー枠への縮小とズーム / パン)。出力ウィンドウでは恒等。
    ///   - edgeBlend: 出力の縁の減光。nil なら掛けない。
    ///   - brightness: 出力全体の明るさ (0...1)。1 なら掛けない。
    ///   - beforeCommit: 描画コマンドを積み終えたあと、commit の前に呼ばれる (Syphon 配信など)。
    func draw(
        items: [SurfaceDrawItem],
        overlay: OverlaySpec?,
        stage: StageTransform = .identity,
        edgeBlend: EdgeBlend? = nil,
        brightness: Double = 1,
        in view: MTKView,
        beforeCommit: ((MTLCommandBuffer, MTLTexture) -> Void)? = nil
    ) {
        guard let drawable = view.currentDrawable,
              let passDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor)
        else { return }

        commandBuffer.label = "Canvas frame"
        encoder.label = "Canvas"

        for item in items {
            encodeSurface(item, stage: stage, with: encoder)
        }
        if (edgeBlend?.isActive ?? false) || brightness < 1 {
            var params = EdgeBlendParams(edgeBlend ?? .none, stage: stage, brightness: brightness)
            encoder.setRenderPipelineState(edgeBlendPipeline)
            encoder.setVertexBytes(&params, length: MemoryLayout<EdgeBlendParams>.stride, index: 0)
            encoder.setFragmentBytes(&params, length: MemoryLayout<EdgeBlendParams>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        if let overlay {
            let scale = Float(view.window?.backingScaleFactor ?? 2)
            encodeOverlay(overlay, scale: scale, with: encoder)
        }

        encoder.endEncoding()
        beforeCommit?(commandBuffer, drawable.texture)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: - Encoding

    private func encodeSurface(_ item: SurfaceDrawItem, stage: StageTransform, with encoder: MTLRenderCommandEncoder) {
        var transform = stage
        var params = item.params
        guard let pipeline = surfacePipelines[item.blendMode] else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(item.geometry.vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&transform, length: MemoryLayout<StageTransform>.stride, index: 1)
        encoder.setFragmentTexture(item.texture, index: 0)
        encoder.setFragmentTexture(item.maskTexture ?? whiteTexture, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.setFragmentBytes(&params, length: MemoryLayout<SurfaceParams>.stride, index: 0)
        if let indexBuffer = item.geometry.indexBuffer {
            encoder.drawIndexedPrimitives(
                type: .triangle,
                indexCount: item.geometry.indexCount,
                indexType: .uint32,
                indexBuffer: indexBuffer,
                indexBufferOffset: 0
            )
        } else {
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: item.geometry.vertexCount)
        }
    }

    private func encodeOverlay(_ overlay: OverlaySpec, scale: Float, with encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(overlayPipeline)
        var pointSize: Float = 1
        encoder.setVertexBytes(&pointSize, length: MemoryLayout<Float>.size, index: 1)

        // 出力範囲の枠
        if let stage = overlay.stage {
            let frame = [stage.p0, stage.p1, stage.p2, stage.p3, stage.p0].map {
                OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: Self.stageColor)
            }
            encoder.setVertexArray(frame, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: frame.count)
        }

        // 格子線
        for line in overlay.gridLines where line.count >= 2 {
            let strip = line.map { OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: Self.gridColor) }
            encoder.setVertexArray(strip, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: strip.count)
        }

        // アウトライン。選択中のものは最後に描いて手前に出す。
        for (points, isSelected) in overlay.outlines.sorted(by: { !$0.isSelected && $1.isSelected }) where points.count >= 2 {
            let color = isSelected ? Self.selectedColor : Self.unselectedColor
            let outline = (points + [points[0]]).map {
                OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: color)
            }
            encoder.setVertexArray(outline, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: outline.count)
        }

        // マスクの多角形
        for polygon in overlay.maskPolygons where polygon.count >= 2 {
            let line = (polygon + [polygon[0]]).map {
                OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: Self.maskColor)
            }
            encoder.setVertexArray(line, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: line.count)
        }
        if !overlay.maskHandles.isEmpty {
            let handles = overlay.maskHandles.enumerated().map { index, p in
                OverlayVertex(
                    position: SIMD2(Float(p.x), Float(p.y)),
                    color: index == overlay.highlightedMaskPoint ? Self.highlightColor : Self.maskColor
                )
            }
            pointSize = 8 * scale
            encoder.setVertexArray(handles, index: 0)
            encoder.setVertexBytes(&pointSize, length: MemoryLayout<Float>.size, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: handles.count)
        }

        // 矩形選択の枠
        if let rect = overlay.selectionRect, rect.count >= 2 {
            let strip = (rect + [rect[0]]).map { OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: Self.snapColor) }
            encoder.setVertexArray(strip, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: strip.count)
        }

        // スナップのガイド
        for guide in overlay.snapGuides where guide.count >= 2 {
            let strip = guide.map { OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: Self.snapColor) }
            encoder.setVertexArray(strip, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: strip.count)
        }

        // 素材の落とし先
        if let target = overlay.dropTarget, target.count >= 2 {
            let strip = (target + [target[0]]).map { OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: Self.highlightColor) }
            encoder.setVertexArray(strip, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: strip.count)
        }

        // 回転 / 拡縮のつまみ
        for path in overlay.gizmo where path.points.count >= 2 {
            let color = path.isHighlighted ? Self.highlightColor : Self.selectedColor
            let strip = (path.isClosed ? path.points + [path.points[0]] : path.points).map {
                OverlayVertex(position: SIMD2(Float($0.x), Float($0.y)), color: color)
            }
            encoder.setVertexArray(strip, index: 0)
            encoder.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: strip.count)
        }

        // ハンドル
        if !overlay.handles.isEmpty {
            let handles = overlay.handles.enumerated().map { index, p in
                OverlayVertex(
                    position: SIMD2(Float(p.x), Float(p.y)),
                    color: index == overlay.highlightedHandle ? Self.highlightColor : Self.selectedColor
                )
            }
            pointSize = 10 * scale
            encoder.setVertexArray(handles, index: 0)
            encoder.setVertexBytes(&pointSize, length: MemoryLayout<Float>.size, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: handles.count)
        }
    }
}

extension MTLRenderCommandEncoder {
    /// 頂点の配列を渡す。setVertexBytes は 4 KB までなので、それを超える (細かい曲線や大きなメッシュの輪郭) ときは使い捨てのバッファにする。
    func setVertexArray<T>(_ array: [T], index: Int) {
        let length = MemoryLayout<T>.stride * array.count
        guard length > 0 else { return }
        array.withUnsafeBytes { bytes in
            if length <= 4096 {
                setVertexBytes(bytes.baseAddress!, length: length, index: index)
            } else if let buffer = device.makeBuffer(bytes: bytes.baseAddress!, length: length, options: [.storageModeShared]) {
                setVertexBuffer(buffer, offset: 0, index: index)
            }
        }
    }
}

extension MappingState {
    /// 指定した出力に描くサーフェスを描画用に並べる (奥から手前)。`outputID` が nil なら全サーフェス。
    func drawItems(for outputID: UUID?) -> [SurfaceDrawItem] {
        surfaces.compactMap { surface in
            guard surface.isVisible, self.surface(surface, appearsOn: outputID),
                  let texture = texture(for: surface),
                  let geometry = geometry(for: surface)
            else { return nil }
            return SurfaceDrawItem(
                geometry: geometry,
                texture: texture,
                maskTexture: maskTexture(for: surface),
                params: SurfaceParams(opacity: surface.opacity, color: surface.color, edgeFade: surface.edgeFade, clipShape: surface.clipShape),
                blendMode: surface.blendMode
            )
        }
    }
}
