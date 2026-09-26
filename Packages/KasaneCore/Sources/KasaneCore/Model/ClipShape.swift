import Foundation

/// 面の見た目の形。四隅 (またはメッシュ) で位置を決め、その内側を図形で切り抜く。透視補正はそのまま効く。
public enum ClipShape: String, Codable, Sendable, CaseIterable {
    case none, triangle, ellipse, hexagon

    /// シェーダーに渡す番号。
    public var shaderIndex: Int32 {
        switch self {
        case .none: return 0
        case .triangle: return 1
        case .ellipse: return 2
        case .hexagon: return 3
        }
    }

    /// 面のパラメータ座標 (0...1、左上原点) での輪郭。エディタの輪郭表示に使う。`none` は空。
    public var outline: [SIMD2<Double>] {
        switch self {
        case .none:
            return []
        case .triangle:
            return [[0.5, 0], [1, 1], [0, 1]]
        case .ellipse:
            return (0..<48).map { i in
                let angle = Double(i) / 48 * 2 * .pi
                return SIMD2(0.5 + 0.5 * cos(angle), 0.5 + 0.5 * sin(angle))
            }
        case .hexagon:
            return [[0.5, 0], [1, 0.25], [1, 0.75], [0.5, 1], [0, 0.75], [0, 0.25]]
        }
    }
}
