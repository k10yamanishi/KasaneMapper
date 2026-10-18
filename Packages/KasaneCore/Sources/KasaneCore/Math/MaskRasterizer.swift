import Foundation

/// マスク群を 1 枚のカバレッジ (0...1) に描く。
///
/// 出力は `size × size` の R8 (0 = 消す、255 = 残す)。行ごとの偶奇ルールで塗り、ぼかしは分離型のボックスブラー。
/// パラメータ空間の (0,0) が左上、(1,1) が右下に対応する。
public enum MaskRasterizer {
    public static func coverage(masks: [SurfaceMask], size: Int) -> [UInt8] {
        precondition(size > 0)
        var result = [Float](repeating: 1, count: size * size)

        for mask in masks where mask.isUsable {
            var layer = fillPolygon(mask.outline, size: size)
            let radius = Int((mask.feather * Double(size)).rounded())
            if radius > 0 {
                layer = boxBlur(layer, size: size, radius: radius)
                layer = boxBlur(layer, size: size, radius: radius)
            }
            if mask.isInverted {
                for i in 0..<result.count { result[i] *= 1 - layer[i] }
            } else {
                for i in 0..<result.count { result[i] *= layer[i] }
            }
        }

        return result.map { UInt8(max(0, min(255, ($0 * 255).rounded()))) }
    }

    /// 偶奇ルールで多角形の内側を 1、外側を 0 にする。
    static func fillPolygon(_ points: [SIMD2<Double>], size: Int) -> [Float] {
        var layer = [Float](repeating: 0, count: size * size)
        let count = points.count
        guard count >= 3 else { return layer }

        var crossings: [Double] = []
        crossings.reserveCapacity(count)

        for row in 0..<size {
            let y = (Double(row) + 0.5) / Double(size)
            crossings.removeAll(keepingCapacity: true)
            for i in 0..<count {
                let a = points[i]
                let b = points[(i + 1) % count]
                guard (a.y <= y) != (b.y <= y) else { continue }
                let t = (y - a.y) / (b.y - a.y)
                crossings.append(a.x + t * (b.x - a.x))
            }
            guard crossings.count >= 2 else { continue }
            crossings.sort()

            var i = 0
            while i + 1 < crossings.count {
                let start = max(0, Int((crossings[i] * Double(size)).rounded()))
                let end = min(size, Int((crossings[i + 1] * Double(size)).rounded()))
                if start < end {
                    let base = row * size
                    for x in start..<end { layer[base + x] = 1 }
                }
                i += 2
            }
        }
        return layer
    }

    /// 分離型ボックスブラー。端は縁の値で埋める。
    static func boxBlur(_ input: [Float], size: Int, radius: Int) -> [Float] {
        guard radius > 0 else { return input }
        let window = Float(radius * 2 + 1)
        var horizontal = [Float](repeating: 0, count: size * size)

        for row in 0..<size {
            let base = row * size
            var sum: Float = 0
            for k in -radius...radius { sum += input[base + min(max(k, 0), size - 1)] }
            for x in 0..<size {
                horizontal[base + x] = sum / window
                let leaving = input[base + min(max(x - radius, 0), size - 1)]
                let entering = input[base + min(max(x + radius + 1, 0), size - 1)]
                sum += entering - leaving
            }
        }

        var output = [Float](repeating: 0, count: size * size)
        for col in 0..<size {
            var sum: Float = 0
            for k in -radius...radius { sum += horizontal[min(max(k, 0), size - 1) * size + col] }
            for y in 0..<size {
                output[y * size + col] = sum / window
                let leaving = horizontal[min(max(y - radius, 0), size - 1) * size + col]
                let entering = horizontal[min(max(y + radius + 1, 0), size - 1) * size + col]
                sum += entering - leaving
            }
        }
        return output
    }
}
