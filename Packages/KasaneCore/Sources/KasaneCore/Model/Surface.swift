import Foundation

/// 出力上に置かれる 1 枚の面。
public struct Surface: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    /// 貼り付ける素材。nil なら何も描かない。
    public var sourceID: UUID?
    /// 描画先。nil ならどの出力にも属さない (編集中のみ)。
    public var outputID: UUID?
    public var shape: SurfaceShape
    /// 素材のどの範囲を使うか。素材の UV 空間 (0...1) で表す。
    public var inputCrop: Quad
    public var opacity: Double
    /// 大きいほど手前。
    public var zIndex: Int
    public var isVisible: Bool
    /// 素材を上下反転して貼るか (OpenGL 由来の Syphon など)。
    public var isFlippedVertically: Bool
    /// 面の一部を隠すマスク。順に適用する。
    public var masks: [SurfaceMask]
    /// 色補正。
    public var color: ColorAdjustment
    /// 奥の面との重ね方。
    public var blendMode: BlendMode
    /// 合わせ終えた面を誤って動かさないためのロック。出力ペインでの移動と微調整を受け付けない (表示はそのまま)。
    public var isLocked: Bool
    /// 縁のフェード (面の内側で透明に落とす)。
    public var edgeFade: EdgeFade
    /// 四隅の枠の内側を切り抜く図形 (三角 / 円 / 六角形)。`none` なら四角のまま。
    public var clipShape: ClipShape

    public init(
        id: UUID = UUID(),
        name: String,
        sourceID: UUID? = nil,
        outputID: UUID? = nil,
        shape: SurfaceShape,
        inputCrop: Quad = .unitSquare,
        opacity: Double = 1,
        zIndex: Int = 0,
        isVisible: Bool = true,
        isFlippedVertically: Bool = false,
        masks: [SurfaceMask] = [],
        color: ColorAdjustment = .identity,
        blendMode: BlendMode = .normal,
        isLocked: Bool = false,
        edgeFade: EdgeFade = .none,
        clipShape: ClipShape = .none
    ) {
        self.id = id
        self.name = name
        self.sourceID = sourceID
        self.outputID = outputID
        self.shape = shape
        self.inputCrop = inputCrop
        self.opacity = opacity
        self.zIndex = zIndex
        self.isVisible = isVisible
        self.isFlippedVertically = isFlippedVertically
        self.masks = masks
        self.color = color
        self.blendMode = blendMode
        self.isLocked = isLocked
        self.edgeFade = edgeFade
        self.clipShape = clipShape
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, sourceID, outputID, shape, inputCrop, opacity, zIndex, isVisible, isFlippedVertically, masks, color, blendMode, isLocked, edgeFade, clipShape
    }

    /// 後から増えた項目は既定値で補い、古い書類も開けるようにする。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        sourceID = try container.decodeIfPresent(UUID.self, forKey: .sourceID)
        outputID = try container.decodeIfPresent(UUID.self, forKey: .outputID)
        shape = try container.decode(SurfaceShape.self, forKey: .shape)
        inputCrop = try container.decodeIfPresent(Quad.self, forKey: .inputCrop) ?? .unitSquare
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        zIndex = try container.decodeIfPresent(Int.self, forKey: .zIndex) ?? 0
        isVisible = try container.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        isFlippedVertically = try container.decodeIfPresent(Bool.self, forKey: .isFlippedVertically) ?? false
        masks = try container.decodeIfPresent([SurfaceMask].self, forKey: .masks) ?? []
        color = try container.decodeIfPresent(ColorAdjustment.self, forKey: .color) ?? .identity
        blendMode = try container.decodeIfPresent(BlendMode.self, forKey: .blendMode) ?? .normal
        isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        edgeFade = try container.decodeIfPresent(EdgeFade.self, forKey: .edgeFade) ?? .none
        clipShape = try container.decodeIfPresent(ClipShape.self, forKey: .clipShape) ?? .none
    }
}

public enum SurfaceShape: Codable, Sendable, Equatable {
    /// 4 隅で透視補正する面。座標は出力の NDC (-1...1)。
    case quad(Quad)
    /// 制御点の格子で曲げる面。
    case mesh(MeshWarp)
    /// 頂点で形を決める面 (三角形、六角形)。
    case polygon(PolygonWarp)

    /// 頂点で形を決める面 (三角形、六角形) か。
    public var isPolygon: Bool {
        if case .polygon = self { return true }
        return false
    }

    /// 四隅相当の Quad。メッシュなら四隅の制御点、頂点の面なら頂点の外接矩形。
    public var cornerQuad: Quad {
        switch self {
        case .quad(let quad): return quad
        case .mesh(let mesh): return mesh.cornerQuad
        case .polygon(let polygon):
            let xs = polygon.points.map(\.x), ys = polygon.points.map(\.y)
            let (minX, maxX, minY, maxY) = (xs.min() ?? 0, xs.max() ?? 0, ys.min() ?? 0, ys.max() ?? 0)
            return Quad(p0: [minX, maxY], p1: [maxX, maxY], p2: [maxX, minY], p3: [minX, minY])
        }
    }

    /// 当たり判定用の外周。
    public var boundary: [SIMD2<Double>] {
        switch self {
        case .quad(let quad): return quad.corners
        case .mesh(let mesh): return mesh.boundary
        case .polygon(let polygon): return polygon.points
        }
    }

    public func translated(by delta: SIMD2<Double>) -> SurfaceShape {
        switch self {
        case .quad(let quad): return .quad(quad.translated(by: delta))
        case .mesh(let mesh): return .mesh(mesh.translated(by: delta))
        case .polygon(let polygon): return .polygon(polygon.translated(by: delta))
        }
    }
}
