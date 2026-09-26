import Foundation

/// 制御点の格子で面を曲げるワープ。
///
/// 制御点は行優先 (`rows × columns`) で出力 NDC に持つ。パラメータ (u, v) は格子の左上が (0, 0)、右下が (1, 1)。
/// `interpolation` が `.smooth` なら Catmull-Rom で制御点の間を滑らかにつなぎ、`.linear` なら各セルを双一次で埋める。
public struct MeshWarp: Codable, Sendable, Equatable {
    public enum Interpolation: String, Codable, Sendable {
        case linear
        case smooth
    }

    public var columns: Int
    public var rows: Int
    public var points: [SIMD2<Double>]
    public var interpolation: Interpolation
    /// 「辺を曲げる」モード。外周の制御点だけを動かし、内側は外周から自動で決める (Coons 補間)。
    /// 柱やアーチのように辺だけ曲げたいときに、内側の点を触らずに済む。
    public var boundaryOnly: Bool

    public static let minimumDivisions = 2
    public static let maximumDivisions = 12

    public init(columns: Int, rows: Int, points: [SIMD2<Double>], interpolation: Interpolation = .smooth, boundaryOnly: Bool = false) {
        precondition(columns >= 2 && rows >= 2, "MeshWarp needs at least 2×2 control points")
        precondition(points.count == columns * rows, "MeshWarp needs columns × rows points")
        self.columns = columns
        self.rows = rows
        self.points = points
        self.interpolation = interpolation
        self.boundaryOnly = boundaryOnly
    }

    private enum CodingKeys: String, CodingKey {
        case columns, rows, points, interpolation, boundaryOnly
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let columns = try container.decode(Int.self, forKey: .columns)
        let rows = try container.decode(Int.self, forKey: .rows)
        let points = try container.decode([SIMD2<Double>].self, forKey: .points)
        guard columns >= 2, rows >= 2, points.count == columns * rows else {
            throw DecodingError.dataCorruptedError(forKey: .points, in: container, debugDescription: "mesh size mismatch")
        }
        self.columns = columns
        self.rows = rows
        self.points = points
        interpolation = try container.decodeIfPresent(Interpolation.self, forKey: .interpolation) ?? .smooth
        boundaryOnly = try container.decodeIfPresent(Bool.self, forKey: .boundaryOnly) ?? false
    }

    /// 外周の制御点の添字 (行優先の順)。「辺を曲げる」モードのハンドルに使う。
    public var boundaryIndices: [Int] {
        (0..<(columns * rows)).filter { index in
            let r = index / columns, c = index % columns
            return r == 0 || r == rows - 1 || c == 0 || c == columns - 1
        }
    }

    /// 内側の制御点を外周から決める (制御点の格子に対する Coons 補間)。
    public mutating func fillInteriorFromBoundary() {
        guard columns > 2, rows > 2 else { return }
        let p00 = point(row: 0, column: 0)
        let p10 = point(row: 0, column: columns - 1)
        let p01 = point(row: rows - 1, column: 0)
        let p11 = point(row: rows - 1, column: columns - 1)
        for r in 1..<(rows - 1) {
            let v = Double(r) / Double(rows - 1)
            for c in 1..<(columns - 1) {
                let u = Double(c) / Double(columns - 1)
                let top = point(row: 0, column: c)
                let bottom = point(row: rows - 1, column: c)
                let left = point(row: r, column: 0)
                let right = point(row: r, column: columns - 1)
                let ruled = (1 - v) * top + v * bottom + (1 - u) * left + u * right
                let bilinear = (1 - u) * (1 - v) * p00 + u * (1 - v) * p10 + (1 - u) * v * p01 + u * v * p11
                setPoint(ruled - bilinear, row: r, column: c)
            }
        }
    }

    /// 四隅の面と同じ形になるように、射影で格子を配置する。
    public static func fromQuad(_ quad: Quad, columns: Int, rows: Int, interpolation: Interpolation = .smooth) -> MeshWarp {
        let homography = Homography.squareToQuad(quad)
        var points: [SIMD2<Double>] = []
        points.reserveCapacity(columns * rows)
        for r in 0..<rows {
            for c in 0..<columns {
                let u = Double(c) / Double(columns - 1)
                let v = Double(r) / Double(rows - 1)
                points.append(homography.apply(SIMD2(u, v)))
            }
        }
        return MeshWarp(columns: columns, rows: rows, points: points, interpolation: interpolation)
    }

    public func point(row: Int, column: Int) -> SIMD2<Double> {
        points[row * columns + column]
    }

    public mutating func setPoint(_ point: SIMD2<Double>, row: Int, column: Int) {
        points[row * columns + column] = point
    }

    /// 四隅の制御点だけを取り出す (四隅の面へ戻すときに使う)。
    public var cornerQuad: Quad {
        Quad(
            p0: point(row: 0, column: 0),
            p1: point(row: 0, column: columns - 1),
            p2: point(row: rows - 1, column: columns - 1),
            p3: point(row: rows - 1, column: 0)
        )
    }

    /// 制御点を通る外周 (左上から時計回り)。当たり判定に使う。
    public var boundary: [SIMD2<Double>] {
        var result: [SIMD2<Double>] = []
        for c in 0..<columns { result.append(point(row: 0, column: c)) }
        for r in 1..<rows { result.append(point(row: r, column: columns - 1)) }
        for c in stride(from: columns - 2, through: 0, by: -1) { result.append(point(row: rows - 1, column: c)) }
        for r in stride(from: rows - 2, through: 1, by: -1) { result.append(point(row: r, column: 0)) }
        return result
    }

    public func translated(by delta: SIMD2<Double>) -> MeshWarp {
        var copy = self
        copy.points = points.map { $0 + delta }
        return copy
    }

    // MARK: - Evaluation

    /// パラメータ (u, v) ∈ [0, 1]² の位置。
    public func evaluate(u: Double, v: Double) -> SIMD2<Double> {
        let x = min(max(u, 0), 1) * Double(columns - 1)
        let y = min(max(v, 0), 1) * Double(rows - 1)
        let c0 = min(Int(x.rounded(.down)), columns - 2)
        let r0 = min(Int(y.rounded(.down)), rows - 2)
        let tx = x - Double(c0)
        let ty = y - Double(r0)

        switch interpolation {
        case .linear:
            let top = mix(point(row: r0, column: c0), point(row: r0, column: c0 + 1), t: tx)
            let bottom = mix(point(row: r0 + 1, column: c0), point(row: r0 + 1, column: c0 + 1), t: tx)
            return mix(top, bottom, t: ty)

        case .smooth:
            // 4 行それぞれで横方向に補間し、その結果を縦方向に補間する。
            // 格子の外側は端の点を線形に延長した仮の点を使う (端が直線なら直線のまま)
            var rowsValues = [SIMD2<Double>](repeating: .zero, count: 4)
            for i in 0..<4 {
                let r = r0 - 1 + i
                rowsValues[i] = catmullRom(
                    extendedPoint(row: r, column: c0 - 1),
                    extendedPoint(row: r, column: c0),
                    extendedPoint(row: r, column: c0 + 1),
                    extendedPoint(row: r, column: c0 + 2),
                    t: tx
                )
            }
            return catmullRom(rowsValues[0], rowsValues[1], rowsValues[2], rowsValues[3], t: ty)
        }
    }

    /// 格子の外 (-1 や rows) を指すときは端の 2 点から線形に延長した点を返す。
    private func extendedPoint(row: Int, column: Int) -> SIMD2<Double> {
        func rowPoint(_ r: Int, _ c: Int) -> SIMD2<Double> {
            if r < 0 {
                return point(row: 0, column: c) * 2 - point(row: 1, column: c)
            }
            if r >= rows {
                return point(row: rows - 1, column: c) * 2 - point(row: rows - 2, column: c)
            }
            return point(row: r, column: c)
        }
        if column < 0 {
            return rowPoint(row, 0) * 2 - rowPoint(row, 1)
        }
        if column >= columns {
            return rowPoint(row, columns - 1) * 2 - rowPoint(row, columns - 2)
        }
        return rowPoint(row, column)
    }

    /// 出力 NDC の点に対応するパラメータ (u, v) を数値的に求める (ニュートン法)。
    /// 面の外の点でも最も近い対応を返すが、[0, 1] には収めない。
    public func parameter(for target: SIMD2<Double>) -> SIMD2<Double> {
        // 四隅の射影で初期値を作り、数値ヤコビアンで詰める
        var uv = Homography.squareToQuad(cornerQuad).inverse.apply(target)
        let h = 1e-4
        for _ in 0..<12 {
            let p = evaluate(u: uv.x, v: uv.y)
            let residual = p - target
            if length(residual) < 1e-9 { break }
            let du = (evaluate(u: uv.x + h, v: uv.y) - evaluate(u: uv.x - h, v: uv.y)) / (2 * h)
            let dv = (evaluate(u: uv.x, v: uv.y + h) - evaluate(u: uv.x, v: uv.y - h)) / (2 * h)
            let det = du.x * dv.y - du.y * dv.x
            guard abs(det) > 1e-12 else { break }
            let step = SIMD2(
                (residual.x * dv.y - residual.y * dv.x) / det,
                (du.x * residual.y - du.y * residual.x) / det
            )
            uv -= step
            uv.x = min(max(uv.x, -0.5), 1.5)
            uv.y = min(max(uv.y, -0.5), 1.5)
        }
        return uv
    }

    /// 分割数を変える。いまの形を評価し直して制御点を置く。
    public func resampled(columns newColumns: Int, rows newRows: Int) -> MeshWarp {
        var points: [SIMD2<Double>] = []
        points.reserveCapacity(newColumns * newRows)
        for r in 0..<newRows {
            for c in 0..<newColumns {
                points.append(evaluate(u: Double(c) / Double(newColumns - 1), v: Double(r) / Double(newRows - 1)))
            }
        }
        var result = MeshWarp(columns: newColumns, rows: newRows, points: points, interpolation: interpolation, boundaryOnly: boundaryOnly)
        if boundaryOnly {
            result.fillInteriorFromBoundary()
        }
        return result
    }

    // MARK: - Tessellation

    public struct Tessellation: Sendable, Equatable {
        /// 出力 NDC
        public var positions: [SIMD2<Double>]
        /// パラメータ (u, v)
        public var params: [SIMD2<Double>]
        public var indices: [UInt32]
    }

    /// 各セルを `subdivisions × subdivisions` の四角形に分けて三角形にする。
    public func tessellate(subdivisions: Int) -> Tessellation {
        let sub = max(1, subdivisions)
        let width = (columns - 1) * sub + 1
        let height = (rows - 1) * sub + 1

        var positions: [SIMD2<Double>] = []
        var params: [SIMD2<Double>] = []
        positions.reserveCapacity(width * height)
        params.reserveCapacity(width * height)
        for y in 0..<height {
            let v = Double(y) / Double(height - 1)
            for x in 0..<width {
                let u = Double(x) / Double(width - 1)
                positions.append(evaluate(u: u, v: v))
                params.append(SIMD2(u, v))
            }
        }

        var indices: [UInt32] = []
        indices.reserveCapacity((width - 1) * (height - 1) * 6)
        for y in 0..<(height - 1) {
            for x in 0..<(width - 1) {
                let i = UInt32(y * width + x)
                let right = i + 1
                let below = i + UInt32(width)
                indices += [i, right, below, right, below + 1, below]
            }
        }
        return Tessellation(positions: positions, params: params, indices: indices)
    }

    // MARK: - Helpers

    private func mix(_ a: SIMD2<Double>, _ b: SIMD2<Double>, t: Double) -> SIMD2<Double> {
        a + (b - a) * t
    }

    private func catmullRom(_ p0: SIMD2<Double>, _ p1: SIMD2<Double>, _ p2: SIMD2<Double>, _ p3: SIMD2<Double>, t: Double) -> SIMD2<Double> {
        let t2 = t * t
        let t3 = t2 * t
        let a: SIMD2<Double> = p1 * 2
        let b: SIMD2<Double> = (p2 - p0) * t
        let c1: SIMD2<Double> = p0 * 2 - p1 * 5
        let c2: SIMD2<Double> = p2 * 4 - p3
        let c: SIMD2<Double> = (c1 + c2) * t2
        let d1: SIMD2<Double> = p1 * 3 - p0
        let d2: SIMD2<Double> = p3 - p2 * 3
        let d: SIMD2<Double> = (d1 + d2) * t3
        return (a + b + c + d) * 0.5
    }
}

extension Quad {
    /// 任意の多角形 (偶奇ルール) に点が入っているか。
    public static func polygon(_ polygon: [SIMD2<Double>], contains point: SIMD2<Double>) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let a = polygon[i]
            let b = polygon[j]
            if (a.y > point.y) != (b.y > point.y) {
                let x = a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y)
                if point.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}
