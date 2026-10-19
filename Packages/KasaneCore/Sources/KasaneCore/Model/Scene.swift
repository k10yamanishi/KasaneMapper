import Foundation

/// シーンに保存する面ごとの状態。位置 (形) と見え方だけを持ち、素材の割り当てや色は面のまま。
public struct SceneSurfaceState: Codable, Sendable, Equatable {
    public var isVisible: Bool
    public var opacity: Double
    public var shape: SurfaceShape

    public init(isVisible: Bool, opacity: Double, shape: SurfaceShape) {
        self.isVisible = isVisible
        self.opacity = opacity
        self.shape = shape
    }

    public init(_ surface: Surface) {
        self.init(isVisible: surface.isVisible, opacity: surface.opacity, shape: surface.shape)
    }

    /// フェードの途中の状態。`t` は 0 (いま) 〜 1 (シーンの状態)。
    ///
    /// - 表示 → 表示: 不透明度と形をなめらかに変える。
    /// - 表示 → 非表示: 不透明度を 0 へ落とし、最後に非表示にして不透明度はシーンの値に戻す (次に出すときのため)。
    /// - 非表示 → 表示: シーンの形で 0 から不透明度を上げる。
    /// - 形は四隅同士、または同じ分割数のメッシュ同士なら点ごとに補間する。そうでなければ途中で切り替える。
    public func interpolated(to target: SceneSurfaceState, t: Double) -> SceneSurfaceState {
        let t = min(max(t, 0), 1)
        if t >= 1 { return target }
        switch (isVisible, target.isVisible) {
        case (true, true):
            return SceneSurfaceState(
                isVisible: true,
                opacity: opacity + (target.opacity - opacity) * t,
                shape: shape.interpolated(to: target.shape, t: t) ?? (t < 0.5 ? shape : target.shape)
            )
        case (true, false):
            return SceneSurfaceState(isVisible: true, opacity: opacity * (1 - t), shape: shape)
        case (false, true):
            return SceneSurfaceState(isVisible: t > 0, opacity: target.opacity * t, shape: target.shape)
        case (false, false):
            return SceneSurfaceState(isVisible: false, opacity: opacity, shape: t < 0.5 ? shape : target.shape)
        }
    }
}

extension SurfaceShape {
    /// 点ごとの線形補間。四隅同士、行と列が同じメッシュ同士、または頂点の並びが同じ面同士でだけ求まる (それ以外は nil)。
    public func interpolated(to target: SurfaceShape, t: Double) -> SurfaceShape? {
        switch (self, target) {
        case (.quad(let a), .quad(let b)):
            var quad = a
            quad.corners = zip(a.corners, b.corners).map { $0 + ($1 - $0) * t }
            return .quad(quad)
        case (.mesh(let a), .mesh(let b)) where a.columns == b.columns && a.rows == b.rows:
            var mesh = b
            mesh.points = zip(a.points, b.points).map { $0 + ($1 - $0) * t }
            return .mesh(mesh)
        case (.polygon(let a), .polygon(let b)) where a.params == b.params:
            var polygon = b
            polygon.points = zip(a.points, b.points).map { $0 + ($1 - $0) * t }
            return .polygon(polygon)
        default:
            return nil
        }
    }
}

/// 名前付きのスナップショット。数字キーやサイドバーから呼び出して、面の表示 / 不透明度 / 形を一度に切り替える。
public struct Scene: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    /// 面の ID (uuidString) → その面の状態。無い面はそのまま。
    public var surfaces: [String: SceneSurfaceState]
    /// 呼び出したときに、いまの状態からこの秒数をかけてなめらかに移る。0 なら即座に切り替える。
    public var fadeDuration: Double

    public init(id: UUID = UUID(), name: String, surfaces: [String: SceneSurfaceState], fadeDuration: Double = 0) {
        self.id = id
        self.name = name
        self.surfaces = surfaces
        self.fadeDuration = fadeDuration
    }

    /// いまの面の状態から作る。
    public init(name: String, capturing surfaces: [Surface], fadeDuration: Double = 0) {
        self.init(
            name: name,
            surfaces: Dictionary(uniqueKeysWithValues: surfaces.map { ($0.id.uuidString, SceneSurfaceState($0)) }),
            fadeDuration: fadeDuration
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, surfaces, fadeDuration
    }

    /// 後から増えた項目は既定値で補い、古い書類も開けるようにする。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        surfaces = try container.decodeIfPresent([String: SceneSurfaceState].self, forKey: .surfaces) ?? [:]
        fadeDuration = max(try container.decodeIfPresent(Double.self, forKey: .fadeDuration) ?? 0, 0)
    }

    public func state(for surface: Surface) -> SceneSurfaceState? {
        surfaces[surface.id.uuidString]
    }
}
