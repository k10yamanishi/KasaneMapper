import Foundation

/// サーフェスの一部を隠す多角形。
///
/// 座標はサーフェスのパラメータ空間 (0...1 の正方形を出力の四隅に写す前の座標) で持つ。
/// 四隅を動かしてもマスクは面に追従する。
public struct SurfaceMask: Codable, Sendable, Equatable {
    public var points: [SIMD2<Double>]
    /// false なら多角形の内側だけを残す。true なら内側を消す (穴)。
    public var isInverted: Bool
    /// 縁のぼかし幅。パラメータ空間の比率 (0.02 で面の 2%)。0 でくっきり。
    public var feather: Double

    public init(points: [SIMD2<Double>] = [], isInverted: Bool = false, feather: Double = 0) {
        self.points = points
        self.isInverted = isInverted
        self.feather = feather
    }

    /// 3 点以上あれば面積を持つ。
    public var isUsable: Bool {
        points.count >= 3
    }
}
