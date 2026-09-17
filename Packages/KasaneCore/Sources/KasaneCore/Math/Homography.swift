import simd

/// 2D 射影変換 (3x3 行列)。
///
/// 透視ワープの中核。単位正方形から任意の 4 点への写像を Heckbert の閉形式で求める。
/// 同次座標 `(x, y, 1)` に左から掛け、`w` で割ると変換後の点になる。
public struct Homography: Sendable, Equatable {
    public var matrix: simd_double3x3

    public init(matrix: simd_double3x3) {
        self.matrix = matrix
    }

    public static let identity = Homography(matrix: matrix_identity_double3x3)

    /// 単位正方形 (0,0),(1,0),(1,1),(0,1) を `quad.p0...p3` に写す変換。
    ///
    /// Heckbert, "Fundamentals of Texture Mapping and Image Warping" (1989) の square-to-quad。
    public static func squareToQuad(_ quad: Quad) -> Homography {
        let (x0, y0) = (quad.p0.x, quad.p0.y)
        let (x1, y1) = (quad.p1.x, quad.p1.y)
        let (x2, y2) = (quad.p2.x, quad.p2.y)
        let (x3, y3) = (quad.p3.x, quad.p3.y)

        let dx1 = x1 - x2
        let dx2 = x3 - x2
        let sx = x0 - x1 + x2 - x3
        let dy1 = y1 - y2
        let dy2 = y3 - y2
        let sy = y0 - y1 + y2 - y3

        let a, b, c, d, e, f, g, h: Double

        if abs(sx) < 1e-12 && abs(sy) < 1e-12 {
            // アフィン (平行四辺形)
            a = x1 - x0
            b = x2 - x1
            c = x0
            d = y1 - y0
            e = y2 - y1
            f = y0
            g = 0
            h = 0
        } else {
            let det = dx1 * dy2 - dx2 * dy1
            precondition(abs(det) > 1e-15, "Degenerate quad: cannot build homography")
            g = (sx * dy2 - dx2 * sy) / det
            h = (dx1 * sy - sx * dy1) / det
            a = x1 - x0 + g * x1
            b = x3 - x0 + h * x3
            c = x0
            d = y1 - y0 + g * y1
            e = y3 - y0 + h * y3
            f = y0
        }

        let m = simd_double3x3(rows: [
            SIMD3(a, b, c),
            SIMD3(d, e, f),
            SIMD3(g, h, 1),
        ])
        return Homography(matrix: m)
    }

    /// `from` の 4 点を `to` の 4 点に写す変換。
    public static func quadToQuad(from: Quad, to: Quad) -> Homography {
        let s2f = squareToQuad(from)
        let s2t = squareToQuad(to)
        return Homography(matrix: s2t.matrix * s2f.matrix.inverse)
    }

    public var inverse: Homography {
        Homography(matrix: matrix.inverse)
    }

    /// 点を変換し、w で割って返す。
    public func apply(_ point: SIMD2<Double>) -> SIMD2<Double> {
        let v = matrix * SIMD3(point.x, point.y, 1)
        return SIMD2(v.x / v.z, v.y / v.z)
    }

    /// 点を変換し、w で割らずに同次座標のまま返す。
    ///
    /// GPU 側で `uv = xy / z` とするための値。`z` が負なら全体の符号を反転して正に揃える。
    public func applyHomogeneous(_ point: SIMD2<Double>) -> SIMD3<Double> {
        let v = matrix * SIMD3(point.x, point.y, 1)
        return v.z < 0 ? -v : v
    }

    public static func * (lhs: Homography, rhs: Homography) -> Homography {
        Homography(matrix: lhs.matrix * rhs.matrix)
    }
}

extension Homography {
    /// 出力 Quad の各頂点に与える同次テクスチャ座標 `(u·w, v·w, w)`。
    ///
    /// 単位正方形 → `inputCrop` (素材 UV) と 単位正方形 → `outputQuad` (出力 NDC) の 2 つの射影を合成する。
    /// 合成も射影変換なので、頂点ごとの同次座標を線形補間して `uv = xy / z` とすれば画面全体で正しい。
    /// - Parameter flippedVertically: true なら v を 1 - v にする (同次座標のまま `v'·w = w - v·w`)。
    public static func homogeneousTextureCoordinates(
        outputQuad: Quad,
        inputCrop: Quad,
        flippedVertically: Bool = false
    ) -> [SIMD3<Double>] {
        let toCrop = squareToQuad(inputCrop)
        let fromOutput = squareToQuad(outputQuad).inverse
        let combined = Homography(matrix: toCrop.matrix * fromOutput.matrix)
        return outputQuad.corners.map { corner in
            var t = combined.applyHomogeneous(corner)
            if flippedVertically {
                t.y = t.z - t.y
            }
            return t
        }
    }
}
