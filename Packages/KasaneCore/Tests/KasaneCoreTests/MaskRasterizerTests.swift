import Testing
@testable import KasaneCore

@Suite("MaskRasterizer")
struct MaskRasterizerTests {
    private func value(_ data: [UInt8], size: Int, x: Double, y: Double) -> UInt8 {
        data[Int(y * Double(size)) * size + Int(x * Double(size))]
    }

    @Test("マスクが無ければ全面が残る")
    func noMasks() {
        let data = MaskRasterizer.coverage(masks: [], size: 8)
        #expect(data.allSatisfy { $0 == 255 })
    }

    @Test("多角形の内側だけ残す")
    func keepInside() {
        let mask = SurfaceMask(points: [[0.25, 0.25], [0.75, 0.25], [0.75, 0.75], [0.25, 0.75]])
        let data = MaskRasterizer.coverage(masks: [mask], size: 64)
        #expect(value(data, size: 64, x: 0.5, y: 0.5) == 255)
        #expect(value(data, size: 64, x: 0.1, y: 0.1) == 0)
        #expect(value(data, size: 64, x: 0.9, y: 0.5) == 0)
    }

    @Test("反転なら内側が消える")
    func inverted() {
        let mask = SurfaceMask(points: [[0.25, 0.25], [0.75, 0.25], [0.75, 0.75], [0.25, 0.75]], isInverted: true)
        let data = MaskRasterizer.coverage(masks: [mask], size: 64)
        #expect(value(data, size: 64, x: 0.5, y: 0.5) == 0)
        #expect(value(data, size: 64, x: 0.1, y: 0.1) == 255)
    }

    @Test("凹多角形も偶奇ルールで塗れる")
    func concave() {
        // 上向きの矢印のような形。切れ込み部分 (0.5, 0.8) は外側
        let mask = SurfaceMask(points: [[0.1, 0.9], [0.5, 0.1], [0.9, 0.9], [0.5, 0.6]])
        let data = MaskRasterizer.coverage(masks: [mask], size: 100)
        #expect(value(data, size: 100, x: 0.5, y: 0.4) == 255)
        #expect(value(data, size: 100, x: 0.5, y: 0.85) == 0)
    }

    @Test("ぼかしで縁が中間値になり、内側は残る")
    func feather() {
        let mask = SurfaceMask(points: [[0.2, 0.2], [0.8, 0.2], [0.8, 0.8], [0.2, 0.8]], feather: 0.05)
        let data = MaskRasterizer.coverage(masks: [mask], size: 100)
        let edge = value(data, size: 100, x: 0.2, y: 0.5)
        #expect(edge > 30 && edge < 225)
        #expect(value(data, size: 100, x: 0.5, y: 0.5) == 255)
    }

    @Test("3 点未満のマスクは無視される")
    func tooFewPoints() {
        let mask = SurfaceMask(points: [[0, 0], [1, 1]])
        let data = MaskRasterizer.coverage(masks: [mask], size: 8)
        #expect(data.allSatisfy { $0 == 255 })
    }
}
