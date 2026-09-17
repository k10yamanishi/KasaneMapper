import Foundation

/// 面ごとの色補正。すべて既定値なら何もしない。
public struct ColorAdjustment: Codable, Sendable, Equatable {
    /// -1...1。0 で変化なし。
    public var brightness: Double
    /// 0...2。1 で変化なし。
    public var contrast: Double
    /// 0...2。1 で変化なし、0 でモノクロ。
    public var saturation: Double
    /// 0.2...5。1 で変化なし。
    public var gamma: Double
    /// 色相の回転 (度)。0 で変化なし。
    public var hue: Double

    public init(brightness: Double = 0, contrast: Double = 1, saturation: Double = 1, gamma: Double = 1, hue: Double = 0) {
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
        self.gamma = gamma
        self.hue = hue
    }

    public static let identity = ColorAdjustment()

    public var isIdentity: Bool {
        self == .identity
    }
}

/// 奥の面との重ね方。
public enum BlendMode: String, Codable, Sendable, CaseIterable {
    case normal
    case add
    case multiply
    case screen
}
