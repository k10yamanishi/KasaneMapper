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
        isFlippedVertically: Bool = false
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
    }
}

public enum SurfaceShape: Codable, Sendable, Equatable {
    /// 4 隅で透視補正する面。座標は出力の NDC (-1...1)。
    case quad(Quad)
    // Phase 2 で追加予定: mesh, circle, triangle
}
