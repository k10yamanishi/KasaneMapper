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
    /// 点を直線ではなく、点を通るなめらかな曲線 (閉じた Catmull-Rom) でつなぐ。丸い物や有機的な輪郭に。
    public var isSmooth: Bool

    /// 曲線を描くときの、点と点の間の分割数。
    public static let samplesPerSegment = 16

    public init(points: [SIMD2<Double>] = [], isInverted: Bool = false, feather: Double = 0, isSmooth: Bool = false) {
        self.points = points
        self.isInverted = isInverted
        self.feather = feather
        self.isSmooth = isSmooth
    }

    private enum CodingKeys: String, CodingKey {
        case points, isInverted, feather, isSmooth
    }

    /// 後から増えた項目は既定値で補い、古い書類も開けるようにする。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        points = try container.decodeIfPresent([SIMD2<Double>].self, forKey: .points) ?? []
        isInverted = try container.decodeIfPresent(Bool.self, forKey: .isInverted) ?? false
        feather = try container.decodeIfPresent(Double.self, forKey: .feather) ?? 0
        isSmooth = try container.decodeIfPresent(Bool.self, forKey: .isSmooth) ?? false
    }

    /// 3 点以上あれば面積を持つ。
    public var isUsable: Bool {
        points.count >= 3
    }

    /// 点 i から点 i+1 (最後は先頭へ戻る) までの輪郭を折れ線で返す。各折れ線は両端の点を含む。
    /// 直線なら 2 点、曲線なら `samplesPerSegment + 1` 点。点が 2 個以下なら直線のまま。
    public func segmentPolylines(samples: Int = SurfaceMask.samplesPerSegment) -> [[SIMD2<Double>]] {
        let count = points.count
        guard count >= 2 else { return [] }
        let segmentCount = count == 2 ? 1 : count
        guard isSmooth, count >= 3 else {
            return (0..<segmentCount).map { [points[$0], points[($0 + 1) % count]] }
        }
        let steps = max(1, samples)
        return (0..<count).map { i in
            let p0 = points[(i - 1 + count) % count]
            let p1 = points[i]
            let p2 = points[(i + 1) % count]
            let p3 = points[(i + 2) % count]
            return (0...steps).map { step in
                Self.centripetalCatmullRom(p0, p1, p2, p3, t: Double(step) / Double(steps))
            }
        }
    }

    /// 塗りと表示に使う閉じた輪郭 (最後の点から先頭へ戻る辺は省く)。直線なら `points` そのもの。
    public var outline: [SIMD2<Double>] {
        guard isSmooth, points.count >= 3 else { return points }
        return segmentPolylines().flatMap { $0.dropLast() }
    }

    /// 求心型の Catmull-Rom (alpha = 0.5)。点の間隔がばらばらでも輪がほどけたり尖ったりしにくい。
    /// `t` は 0 で p1、1 で p2。
    static func centripetalCatmullRom(
        _ p0: SIMD2<Double>, _ p1: SIMD2<Double>, _ p2: SIMD2<Double>, _ p3: SIMD2<Double>, t: Double
    ) -> SIMD2<Double> {
        func knot(_ ti: Double, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
            let d = b - a
            return ti + max(pow((d.x * d.x + d.y * d.y).squareRoot(), 0.5), 1e-6)
        }
        let t0 = 0.0
        let t1 = knot(t0, p0, p1)
        let t2 = knot(t1, p1, p2)
        let t3 = knot(t2, p2, p3)
        let u = t1 + (t2 - t1) * t
        let a1 = p0 * ((t1 - u) / (t1 - t0)) + p1 * ((u - t0) / (t1 - t0))
        let a2 = p1 * ((t2 - u) / (t2 - t1)) + p2 * ((u - t1) / (t2 - t1))
        let a3 = p2 * ((t3 - u) / (t3 - t2)) + p3 * ((u - t2) / (t3 - t2))
        let b1 = a1 * ((t2 - u) / (t2 - t0)) + a2 * ((u - t0) / (t2 - t0))
        let b2 = a2 * ((t3 - u) / (t3 - t1)) + a3 * ((u - t1) / (t3 - t1))
        return b1 * ((t2 - u) / (t2 - t1)) + b2 * ((u - t1) / (t2 - t1))
    }

    /// 面の中心に置いた正多角形 (上の頂点から時計回り)。「多角形」「曲線」の面の初期形に使う。
    public static func regularPolygon(sides: Int, radius: Double = 0.45, isSmooth: Bool = false) -> SurfaceMask {
        let n = max(3, sides)
        let points = (0..<n).map { i -> SIMD2<Double> in
            let angle = -Double.pi / 2 + Double(i) / Double(n) * 2 * .pi
            // パラメータ空間は y 下向き
            return SIMD2(0.5 + radius * cos(angle), 0.5 + radius * sin(angle))
        }
        return SurfaceMask(points: points, isSmooth: isSmooth)
    }
}
