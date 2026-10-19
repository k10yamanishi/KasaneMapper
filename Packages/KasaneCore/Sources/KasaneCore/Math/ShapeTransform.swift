import Foundation

/// 面の形をまとめて回す / 拡縮する。座標は出力 NDC (-1...1、y 上向き)。
///
/// NDC は横と縦で 1 の長さが違う (16:9 の出力なら横の 1 は縦の 1 の 16/9 倍) ので、
/// 回転は `aspect` (出力の幅 / 高さ) で縦横をそろえた空間で行い、NDC に戻す。
public enum ShapeTransform {
    /// 点群の外接矩形の中心。空なら原点。
    public static func center(of points: [SIMD2<Double>]) -> SIMD2<Double> {
        guard let first = points.first else { return .zero }
        var lower = first, upper = first
        for p in points.dropFirst() {
            lower = pointwiseMin(lower, p)
            upper = pointwiseMax(upper, p)
        }
        return (lower + upper) / 2
    }

    /// `center` のまわりに `radians` だけ回す (正で反時計回り)。
    public static func rotate(_ p: SIMD2<Double>, around center: SIMD2<Double>, radians: Double, aspect: Double) -> SIMD2<Double> {
        let a = aspect > 0 ? aspect : 1
        let d = SIMD2((p.x - center.x) * a, p.y - center.y)
        let c = cos(radians), s = sin(radians)
        let r = SIMD2(d.x * c - d.y * s, d.x * s + d.y * c)
        return SIMD2(center.x + r.x / a, center.y + r.y)
    }

    /// `center` を固定して `factor` 倍にする (x と y を別々に指定できる)。
    public static func scale(_ p: SIMD2<Double>, around center: SIMD2<Double>, factor: SIMD2<Double>) -> SIMD2<Double> {
        center + (p - center) * factor
    }
}

extension SurfaceShape {
    /// 形を決める全ての点 (四隅、メッシュの全制御点、または頂点)。
    public var allPoints: [SIMD2<Double>] {
        switch self {
        case .quad(let quad): return quad.corners
        case .mesh(let mesh): return mesh.points
        case .polygon(let polygon): return polygon.points
        }
    }

    /// 全ての点に同じ変換をかけた形。マスクやクロップは面のパラメータ空間にあるので一緒に付いてくる。
    public func mapPoints(_ transform: (SIMD2<Double>) -> SIMD2<Double>) -> SurfaceShape {
        switch self {
        case .quad(var quad):
            quad.corners = quad.corners.map(transform)
            return .quad(quad)
        case .mesh(var mesh):
            mesh.points = mesh.points.map(transform)
            return .mesh(mesh)
        case .polygon(var polygon):
            polygon.points = polygon.points.map(transform)
            return .polygon(polygon)
        }
    }

    public func rotated(by radians: Double, around center: SIMD2<Double>, aspect: Double) -> SurfaceShape {
        mapPoints { ShapeTransform.rotate($0, around: center, radians: radians, aspect: aspect) }
    }

    public func scaled(by factor: SIMD2<Double>, around center: SIMD2<Double>) -> SurfaceShape {
        mapPoints { ShapeTransform.scale($0, around: center, factor: factor) }
    }
}
