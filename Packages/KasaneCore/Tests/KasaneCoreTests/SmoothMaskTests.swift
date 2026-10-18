import Foundation
import Testing
@testable import KasaneCore

@Suite struct SmoothMaskTests {
    private func distance(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let d = a - b
        return (d.x * d.x + d.y * d.y).squareRoot()
    }

    @Test func curvePassesThroughEveryPoint() {
        let mask = SurfaceMask.regularPolygon(sides: 5, isSmooth: true)
        let segments = mask.segmentPolylines()
        #expect(segments.count == 5)
        for (i, segment) in segments.enumerated() {
            #expect(segment.count == SurfaceMask.samplesPerSegment + 1)
            #expect(distance(segment.first!, mask.points[i]) < 1e-9)
            #expect(distance(segment.last!, mask.points[(i + 1) % 5]) < 1e-9)
        }
        #expect(mask.outline.count == 5 * SurfaceMask.samplesPerSegment)
    }

    @Test func straightMaskKeepsItsPoints() {
        let mask = SurfaceMask.regularPolygon(sides: 4)
        #expect(mask.outline == mask.points)
        #expect(mask.segmentPolylines().allSatisfy { $0.count == 2 })
    }

    @Test func smoothSquareBulgesOutward() {
        // 四角を曲線にすると、辺の中点は直線より外へふくらむ (円に近づく)
        let square = SurfaceMask(points: [[0.2, 0.2], [0.8, 0.2], [0.8, 0.8], [0.2, 0.8]], isSmooth: true)
        let top = square.segmentPolylines()[0]
        let middle = top[top.count / 2]
        #expect(middle.y < 0.2)
        #expect(abs(middle.x - 0.5) < 1e-6)
        let data = MaskRasterizer.coverage(masks: [square], size: 100)
        #expect(data[15 * 100 + 50] == 255) // 直線なら外になる (0.5, 0.15) が内側
        #expect(data[5 * 100 + 50] == 0)    // ふくらみより外は外
    }

    @Test func isSmoothDefaultsToFalseForOldDocuments() throws {
        let json = #"{"points":[[0,0],[1,0],[1,1]],"isInverted":false,"feather":0}"#
        let mask = try JSONDecoder().decode(SurfaceMask.self, from: Data(json.utf8))
        #expect(mask.isSmooth == false)
        var smooth = mask
        smooth.isSmooth = true
        let decoded = try JSONDecoder().decode(SurfaceMask.self, from: try JSONEncoder().encode(smooth))
        #expect(decoded == smooth)
    }
}
