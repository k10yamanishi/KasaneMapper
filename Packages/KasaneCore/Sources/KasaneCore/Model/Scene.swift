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
}

/// 名前付きのスナップショット。数字キーやサイドバーから呼び出して、面の表示 / 不透明度 / 形を一度に切り替える。
public struct Scene: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    /// 面の ID (uuidString) → その面の状態。無い面はそのまま。
    public var surfaces: [String: SceneSurfaceState]

    public init(id: UUID = UUID(), name: String, surfaces: [String: SceneSurfaceState]) {
        self.id = id
        self.name = name
        self.surfaces = surfaces
    }

    /// いまの面の状態から作る。
    public init(name: String, capturing surfaces: [Surface]) {
        self.init(name: name, surfaces: Dictionary(uniqueKeysWithValues: surfaces.map { ($0.id.uuidString, SceneSurfaceState($0)) }))
    }

    public func state(for surface: Surface) -> SceneSurfaceState? {
        surfaces[surface.id.uuidString]
    }
}
