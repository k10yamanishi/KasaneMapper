import Foundation

/// 頂点で形を決める面 (三角形、六角形)。頂点を 1 つずつ動かすと、素材もそれに沿って伸び縮みする。
///
/// 頂点 (`points`) は出力 NDC に持ち、それぞれが面のパラメータ空間 (0...1、左上原点) の決まった位置 (`params`) に当たる。
/// 内側は、頂点に最もよく合う射影変換をかけ、合わない分 (頂点ごとのずれ) を平均値座標で内側へなめらかに配って決める。
/// - 三角形はアフィン (3 点で決まる)。
/// - 頂点が `params` の多角形を透視で見た形に並んでいれば、射影変換そのものになり遠近が正しい。
/// - 辺はいつも頂点を結ぶ直線になる。
public struct PolygonWarp: Codable, Sendable, Equatable {
    /// 頂点 (出力 NDC)。
    public var points: [SIMD2<Double>]
    /// 各頂点に当たる面のパラメータ座標。凸多角形であること。
    public var params: [SIMD2<Double>]

    public init(points: [SIMD2<Double>], params: [SIMD2<Double>]) {
        precondition(points.count >= 3 && points.count == params.count, "PolygonWarp needs 3 or more points, one per param")
        self.points = points
        self.params = params
    }

    /// パラメータ空間の多角形 `params` を、四隅の面 `quad` に置いたときと同じ位置に頂点を置く。
    public init(params: [SIMD2<Double>], placedIn quad: Quad) {
        let homography = Homography.squareToQuad(quad)
        self.init(points: params.map(homography.apply), params: params)
    }

    private enum CodingKeys: String, CodingKey {
        case points, params
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let points = try container.decode([SIMD2<Double>].self, forKey: .points)
        let params = try container.decode([SIMD2<Double>].self, forKey: .params)
        guard points.count >= 3, points.count == params.count else {
            throw DecodingError.dataCorruptedError(forKey: .points, in: container, debugDescription: "polygon size mismatch")
        }
        self.points = points
        self.params = params
    }

    public func translated(by delta: SIMD2<Double>) -> PolygonWarp {
        var copy = self
        copy.points = points.map { $0 + delta }
        return copy
    }

    // MARK: - Evaluation

    /// パラメータ (u, v) の位置 (出力 NDC)。
    public func evaluate(_ param: SIMD2<Double>) -> SIMD2<Double> {
        Mapping(self).apply(param).position
    }

    /// 出力 NDC の点に対応するパラメータ (u, v) を数値的に求める (ニュートン法)。面の外の点でも最も近い対応を返す。
    public func parameter(for target: SIMD2<Double>) -> SIMD2<Double> {
        let mapping = Mapping(self)
        // ずれを配る前の射影変換の逆で初期値を作り、数値ヤコビアンで詰める
        var uv = mapping.homography.inverse.apply(target)
        let h = 1e-4
        for _ in 0..<16 {
            let residual = mapping.apply(uv).position - target
            if length(residual) < 1e-10 { break }
            let du = (mapping.apply(uv + SIMD2(h, 0)).position - mapping.apply(uv - SIMD2(h, 0)).position) / (2 * h)
            let dv = (mapping.apply(uv + SIMD2(0, h)).position - mapping.apply(uv - SIMD2(0, h)).position) / (2 * h)
            let det = du.x * dv.y - du.y * dv.x
            guard abs(det) > 1e-12 else { break }
            uv -= SIMD2(
                (residual.x * dv.y - residual.y * dv.x) / det,
                (du.x * residual.y - du.y * residual.x) / det
            )
            uv.x = min(max(uv.x, -0.5), 1.5)
            uv.y = min(max(uv.y, -0.5), 1.5)
        }
        return uv
    }

    // MARK: - Tessellation

    public struct Tessellation: Sendable, Equatable {
        /// 出力 NDC
        public var positions: [SIMD2<Double>]
        /// パラメータ (u, v)
        public var params: [SIMD2<Double>]
        /// 透視補正の重み (射影変換の w の逆数)。パラメータとテクスチャ座標に掛けてから三角形の中で線形補間し、
        /// 最後に重みで割ると、射影変換の部分が三角形の中でも正しくなる。
        public var weights: [Double]
        public var indices: [UInt32]
    }

    /// パラメータ空間の重心から頂点へ扇形に三角形を張り、それぞれを `subdivisions` 段に細かく分ける。
    public func tessellate(subdivisions: Int) -> Tessellation {
        let sub = max(1, subdivisions)
        let mapping = Mapping(self)
        let center = params.reduce(SIMD2<Double>(0, 0), +) / Double(params.count)
        var result = Tessellation(positions: [], params: [], weights: [], indices: [])
        let perFan = (sub + 1) * (sub + 2) / 2
        result.positions.reserveCapacity(perFan * params.count)
        result.params.reserveCapacity(perFan * params.count)
        result.weights.reserveCapacity(perFan * params.count)
        result.indices.reserveCapacity(sub * sub * 3 * params.count)

        for i in params.indices {
            let a = params[i]
            let b = params[(i + 1) % params.count]
            let base = UInt32(result.positions.count)
            // 行 r は重心から r 段目。行 r には r + 1 個の点 (a から b へ)
            for r in 0...sub {
                for c in 0...r {
                    let param: SIMD2<Double>
                    if r == 0 {
                        param = center
                    } else {
                        let edge = Double(c) / Double(r)
                        let point = a + (b - a) * edge
                        param = center + (point - center) * (Double(r) / Double(sub))
                    }
                    let mapped = mapping.apply(param)
                    result.positions.append(mapped.position)
                    result.params.append(param)
                    result.weights.append(1 / mapped.w)
                }
            }
            func index(_ r: Int, _ c: Int) -> UInt32 {
                base + UInt32(r * (r + 1) / 2 + c)
            }
            for r in 0..<sub {
                for c in 0...r {
                    result.indices += [index(r, c), index(r + 1, c), index(r + 1, c + 1)]
                    if c < r {
                        result.indices += [index(r, c), index(r + 1, c + 1), index(r, c + 1)]
                    }
                }
            }
        }
        return result
    }

    // MARK: - Mapping

    /// 頂点から決めた写像。評価のたびに作り直さないよう、まとめて評価するときは 1 つを使い回す。
    struct Mapping {
        /// 頂点に最もよく合う射影変換 (三角形ならアフィン)。
        let homography: Homography
        /// 射影変換の手前で頂点が来るべき位置 (`homography` で写すと `points` になる)。ずれが無ければ `params` と同じ。
        let corrected: [SIMD2<Double>]
        let params: [SIMD2<Double>]

        init(_ warp: PolygonWarp) {
            params = warp.params
            let fitted = Self.fit(from: warp.params, to: warp.points)
            homography = fitted.homography
            corrected = fitted.corrected
        }

        /// パラメータの位置と、射影変換の w (> 0)。
        func apply(_ param: SIMD2<Double>) -> (position: SIMD2<Double>, w: Double) {
            let weights = PolygonWarp.meanValueCoordinates(of: param, in: params)
            var q = SIMD2<Double>(0, 0)
            for (weight, point) in zip(weights, corrected) {
                q += point * weight
            }
            let v = homography.matrix * SIMD3(q.x, q.y, 1)
            // 頂点の内側では w > 0 になるように選んである。外へ大きくはみ出したときだけ守る
            let w = max(v.z, 1e-6)
            return (SIMD2(v.x / w, v.y / w), w)
        }

        /// 射影変換を最小二乗で当てはめ、頂点のずれを射影変換の手前の空間で持つ。
        /// 4 点以上で当てはまらない (頂点が射影変換の地平線を越える) ときはアフィン、それも無理なら恒等変換にする。
        private static func fit(from params: [SIMD2<Double>], to points: [SIMD2<Double>]) -> (homography: Homography, corrected: [SIMD2<Double>]) {
            var candidates: [Homography] = []
            if params.count >= 4, let projective = leastSquaresHomography(from: params, to: points) {
                candidates.append(projective)
            }
            if let affine = leastSquaresAffine(from: params, to: points) {
                candidates.append(affine)
            }
            for homography in candidates {
                let inverse = homography.inverse
                let corrected = points.map(inverse.apply)
                let isInFront = corrected.allSatisfy { q in
                    let w = (homography.matrix * SIMD3(q.x, q.y, 1)).z
                    return w > 1e-3 && q.x.isFinite && q.y.isFinite
                }
                if isInFront {
                    return (homography, corrected)
                }
            }
            return (.identity, points)
        }

        /// h33 = 1 とした 8 未知数の正規方程式。
        private static func leastSquaresHomography(from params: [SIMD2<Double>], to points: [SIMD2<Double>]) -> Homography? {
            var rows: [([Double], Double)] = []
            for (p, q) in zip(params, points) {
                rows.append(([p.x, p.y, 1, 0, 0, 0, -q.x * p.x, -q.x * p.y], q.x))
                rows.append(([0, 0, 0, p.x, p.y, 1, -q.y * p.x, -q.y * p.y], q.y))
            }
            guard let h = solveLeastSquares(rows, unknowns: 8) else { return nil }
            let homography = Homography(matrix: Matrix3x3(elements: [h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], 1]))
            return abs(homography.matrix.determinant) > 1e-12 ? homography : nil
        }

        private static func leastSquaresAffine(from params: [SIMD2<Double>], to points: [SIMD2<Double>]) -> Homography? {
            var rows: [([Double], Double)] = []
            for (p, q) in zip(params, points) {
                rows.append(([p.x, p.y, 1, 0, 0, 0], q.x))
                rows.append(([0, 0, 0, p.x, p.y, 1], q.y))
            }
            guard let h = solveLeastSquares(rows, unknowns: 6) else { return nil }
            let homography = Homography(matrix: Matrix3x3(elements: [h[0], h[1], h[2], h[3], h[4], h[5], 0, 0, 1]))
            return abs(homography.matrix.determinant) > 1e-12 ? homography : nil
        }

        /// 正規方程式 AᵀA x = Aᵀb をガウスの消去法 (部分ピボット) で解く。特異なら nil。
        private static func solveLeastSquares(_ rows: [([Double], Double)], unknowns n: Int) -> [Double]? {
            var matrix = [[Double]](repeating: [Double](repeating: 0, count: n + 1), count: n)
            for (a, b) in rows {
                for i in 0..<n {
                    for j in 0..<n {
                        matrix[i][j] += a[i] * a[j]
                    }
                    matrix[i][n] += a[i] * b
                }
            }
            for column in 0..<n {
                guard let pivot = (column..<n).max(by: { abs(matrix[$0][column]) < abs(matrix[$1][column]) }),
                      abs(matrix[pivot][column]) > 1e-12
                else { return nil }
                matrix.swapAt(column, pivot)
                for row in 0..<n where row != column {
                    let factor = matrix[row][column] / matrix[column][column]
                    guard factor != 0 else { continue }
                    for k in column...n {
                        matrix[row][k] -= factor * matrix[column][k]
                    }
                }
            }
            return (0..<n).map { matrix[$0][n] / matrix[$0][$0] }
        }
    }

    /// 平均値座標 (Floater 2003、Hormann & Floater 2006 の式)。多角形の内側で非負、辺の上では両端の点の線形補間、
    /// 頂点の上ではその頂点だけが 1 になる。和は 1 で、点の位置をそのまま再現する (Σ λᵢ vᵢ = p)。
    static func meanValueCoordinates(of point: SIMD2<Double>, in polygon: [SIMD2<Double>]) -> [Double] {
        let n = polygon.count
        let s = polygon.map { $0 - point }
        let r = s.map(length)
        if let vertex = r.firstIndex(where: { $0 < 1e-12 }) {
            var weights = [Double](repeating: 0, count: n)
            weights[vertex] = 1
            return weights
        }
        // tan(αᵢ/2) を辺ごとに。αᵢ は点から頂点 i と i+1 を見込む角
        var halfTangents = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let j = (i + 1) % n
            let area = s[i].x * s[j].y - s[i].y * s[j].x
            let dot = s[i].x * s[j].x + s[i].y * s[j].y
            if abs(area) <= 1e-12 * r[i] * r[j] {
                if dot < 0 {
                    // 辺の上: 両端の点の線形補間
                    var weights = [Double](repeating: 0, count: n)
                    weights[i] = r[j] / (r[i] + r[j])
                    weights[j] = r[i] / (r[i] + r[j])
                    return weights
                }
                halfTangents[i] = 0
            } else {
                halfTangents[i] = (r[i] * r[j] - dot) / area
            }
        }
        // 型を書いて式を分ける (CI の Swift 6.1 は 1 つの式のままだと型を決めきれずに止まる)
        var weights = (0..<n).map { i -> Double in
            let previous: Double = halfTangents[(i - 1 + n) % n]
            let current: Double = halfTangents[i]
            return (previous + current) / r[i]
        }
        let sum = weights.reduce(0, +)
        guard abs(sum) > 1e-300 else { return [Double](repeating: 1 / Double(n), count: n) }
        for i in 0..<n {
            weights[i] /= sum
        }
        return weights
    }
}
