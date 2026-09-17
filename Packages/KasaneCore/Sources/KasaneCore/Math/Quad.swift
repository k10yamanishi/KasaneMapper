import Foundation

/// 4 点で表す四角形。
///
/// 頂点の順序は画像空間の意味で固定する:
/// - `p0`: 左上 (uv 0,0)
/// - `p1`: 右上 (uv 1,0)
/// - `p2`: 右下 (uv 1,1)
/// - `p3`: 左下 (uv 0,1)
///
/// 座標系そのものは持たない。出力側 NDC でも、入力側 UV でも同じ型を使う。
public struct Quad: Sendable, Equatable, Codable {
    public var p0: SIMD2<Double>
    public var p1: SIMD2<Double>
    public var p2: SIMD2<Double>
    public var p3: SIMD2<Double>

    public init(p0: SIMD2<Double>, p1: SIMD2<Double>, p2: SIMD2<Double>, p3: SIMD2<Double>) {
        self.p0 = p0
        self.p1 = p1
        self.p2 = p2
        self.p3 = p3
    }

    /// 単位正方形。`Homography.squareToQuad` の定義域。
    public static let unitSquare = Quad(p0: [0, 0], p1: [1, 0], p2: [1, 1], p3: [0, 1])

    /// 各頂点に対応する UV。`corners` と同じ順序。
    public static let unitUVs: [SIMD2<Double>] = [[0, 0], [1, 0], [1, 1], [0, 1]]

    public var corners: [SIMD2<Double>] {
        get { [p0, p1, p2, p3] }
        set {
            precondition(newValue.count == 4, "Quad needs exactly 4 corners")
            p0 = newValue[0]
            p1 = newValue[1]
            p2 = newValue[2]
            p3 = newValue[3]
        }
    }

    public subscript(index: Int) -> SIMD2<Double> {
        get {
            switch index {
            case 0: return p0
            case 1: return p1
            case 2: return p2
            case 3: return p3
            default: preconditionFailure("Quad index out of range: \(index)")
            }
        }
        set {
            switch index {
            case 0: p0 = newValue
            case 1: p1 = newValue
            case 2: p2 = newValue
            case 3: p3 = newValue
            default: preconditionFailure("Quad index out of range: \(index)")
            }
        }
    }

    /// 対角線 p0-p2 と p1-p3 の交点。凸四角形なら内部の 1 点。平行なら nil。
    public var diagonalIntersection: SIMD2<Double>? {
        let r = p2 - p0
        let s = p3 - p1
        let denom = r.x * s.y - r.y * s.x
        guard abs(denom) > 1e-12 else { return nil }
        let qp = p1 - p0
        let t = (qp.x * s.y - qp.y * s.x) / denom
        return p0 + r * t
    }

    /// 全ての頂点を平行移動した四角形。
    public func translated(by delta: SIMD2<Double>) -> Quad {
        Quad(p0: p0 + delta, p1: p1 + delta, p2: p2 + delta, p3: p3 + delta)
    }

    /// 各軸の最小値と最大値。
    public var boundingBox: (min: SIMD2<Double>, max: SIMD2<Double>) {
        let c = corners
        return (
            SIMD2(c.map(\.x).min()!, c.map(\.y).min()!),
            SIMD2(c.map(\.x).max()!, c.map(\.y).max()!)
        )
    }

    /// 点が四角形の内側 (辺上を含む) にあるか。凸四角形を前提とする。
    public func contains(_ point: SIMD2<Double>) -> Bool {
        let c = corners
        var positive = false
        var negative = false
        for i in 0..<4 {
            let a = c[i]
            let b = c[(i + 1) % 4]
            let cross = (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
            if cross > 1e-12 { positive = true }
            if cross < -1e-12 { negative = true }
            if positive && negative { return false }
        }
        return true
    }

    /// 全ての内角が同じ向きに回っていれば凸。
    public var isConvex: Bool {
        let c = corners
        var sign = 0.0
        for i in 0..<4 {
            let a = c[i]
            let b = c[(i + 1) % 4]
            let d = c[(i + 2) % 4]
            let cross = (b.x - a.x) * (d.y - b.y) - (b.y - a.y) * (d.x - b.x)
            if cross == 0 { continue }
            if sign == 0 {
                sign = cross > 0 ? 1 : -1
            } else if (cross > 0 ? 1.0 : -1.0) != sign {
                return false
            }
        }
        return sign != 0
    }
}
