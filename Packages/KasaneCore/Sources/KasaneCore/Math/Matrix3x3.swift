import Foundation

/// 3×3 の実数行列。Apple 専用の simd モジュールに依存せず、Linux でもテストできるようにするための最小実装。
/// 行優先で持ち、列ベクトルに左から掛ける。
public struct Matrix3x3: Sendable, Equatable {
    public var m: [Double]  // 9 要素、行優先

    public init(rows: [SIMD3<Double>]) {
        precondition(rows.count == 3)
        m = rows.flatMap { [$0.x, $0.y, $0.z] }
    }

    public init(elements: [Double]) {
        precondition(elements.count == 9)
        m = elements
    }

    public static let identity = Matrix3x3(elements: [1, 0, 0, 0, 1, 0, 0, 0, 1])

    public subscript(row: Int, column: Int) -> Double {
        get { m[row * 3 + column] }
        set { m[row * 3 + column] = newValue }
    }

    public static func * (lhs: Matrix3x3, rhs: Matrix3x3) -> Matrix3x3 {
        var out = [Double](repeating: 0, count: 9)
        for r in 0..<3 {
            for c in 0..<3 {
                out[r * 3 + c] = lhs[r, 0] * rhs[0, c] + lhs[r, 1] * rhs[1, c] + lhs[r, 2] * rhs[2, c]
            }
        }
        return Matrix3x3(elements: out)
    }

    public static func * (lhs: Matrix3x3, v: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(
            lhs[0, 0] * v.x + lhs[0, 1] * v.y + lhs[0, 2] * v.z,
            lhs[1, 0] * v.x + lhs[1, 1] * v.y + lhs[1, 2] * v.z,
            lhs[2, 0] * v.x + lhs[2, 1] * v.y + lhs[2, 2] * v.z
        )
    }

    public var determinant: Double {
        self[0, 0] * (self[1, 1] * self[2, 2] - self[1, 2] * self[2, 1])
            - self[0, 1] * (self[1, 0] * self[2, 2] - self[1, 2] * self[2, 0])
            + self[0, 2] * (self[1, 0] * self[2, 1] - self[1, 1] * self[2, 0])
    }

    /// 余因子行列による逆行列。特異なら単位行列を返す。
    public var inverse: Matrix3x3 {
        let det = determinant
        guard abs(det) > 1e-300 else { return .identity }
        let inv = 1 / det
        let a = self
        return Matrix3x3(elements: [
            (a[1, 1] * a[2, 2] - a[1, 2] * a[2, 1]) * inv,
            (a[0, 2] * a[2, 1] - a[0, 1] * a[2, 2]) * inv,
            (a[0, 1] * a[1, 2] - a[0, 2] * a[1, 1]) * inv,
            (a[1, 2] * a[2, 0] - a[1, 0] * a[2, 2]) * inv,
            (a[0, 0] * a[2, 2] - a[0, 2] * a[2, 0]) * inv,
            (a[0, 2] * a[1, 0] - a[0, 0] * a[1, 2]) * inv,
            (a[1, 0] * a[2, 1] - a[1, 1] * a[2, 0]) * inv,
            (a[0, 1] * a[2, 0] - a[0, 0] * a[2, 1]) * inv,
            (a[0, 0] * a[1, 1] - a[0, 1] * a[1, 0]) * inv,
        ])
    }
}

/// 2 点間の距離。simd の distance の代わり。
public func distance(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
    let d = a - b
    return (d.x * d.x + d.y * d.y).squareRoot()
}

/// ベクトルの長さ。simd の simd_length の代わり。
public func length(_ v: SIMD2<Double>) -> Double {
    (v.x * v.x + v.y * v.y).squareRoot()
}
