import Foundation
import Testing
@testable import KasaneCore

@Suite struct ShapeTransformTests {
    private func close(_ a: SIMD2<Double>, _ b: SIMD2<Double>, tolerance: Double = 1e-9) -> Bool {
        abs(a.x - b.x) < tolerance && abs(a.y - b.y) < tolerance
    }

    @Test func centerIsMiddleOfBoundingBox() {
        #expect(ShapeTransform.center(of: [[-1, 0], [0.5, 1], [0, -0.5]]) == SIMD2(-0.25, 0.25))
        #expect(ShapeTransform.center(of: []) == .zero)
    }

    @Test func quarterTurnKeepsPixelLengthsOnWideOutput() {
        // 16:9 の出力で、中心から右へ横 0.5 (= 縦 0.5 × 16/9 相当) の点を 90° 回すと、真上の縦 0.5 × 16/9 に行く
        let aspect = 16.0 / 9.0
        let rotated = ShapeTransform.rotate([0.5, 0], around: .zero, radians: .pi / 2, aspect: aspect)
        #expect(close(rotated, [0, 0.5 * aspect]))
        // 4 回まわすと元に戻る
        var p = SIMD2<Double>(0.3, -0.2)
        for _ in 0..<4 {
            p = ShapeTransform.rotate(p, around: [0.1, 0.1], radians: .pi / 2, aspect: aspect)
        }
        #expect(close(p, [0.3, -0.2]))
    }

    @Test func rotatingAQuadKeepsCornerOrderAndCenter() {
        let quad = Quad(p0: [-0.5, 0.5], p1: [0.5, 0.5], p2: [0.5, -0.5], p3: [-0.5, -0.5])
        let shape = SurfaceShape.quad(quad).rotated(by: .pi, around: .zero, aspect: 1)
        guard case .quad(let rotated) = shape else {
            Issue.record("rotation changed the shape kind")
            return
        }
        // 180° 回すと左上の角は右下へ (素材の向きごと回る)
        #expect(close(rotated.p0, quad.p2))
        #expect(close(rotated.p1, quad.p3))
        #expect(close(ShapeTransform.center(of: rotated.corners), .zero))
    }

    @Test func scalingAMeshMovesEveryControlPoint() {
        let mesh = MeshWarp.fromQuad(Quad(p0: [0, 1], p1: [1, 1], p2: [1, 0], p3: [0, 0]), columns: 3, rows: 3)
        let shape = SurfaceShape.mesh(mesh).scaled(by: [2, 2], around: [0.5, 0.5])
        #expect(shape.allPoints.count == 9)
        #expect(close(shape.allPoints[0], [-0.5, 1.5]))
        #expect(close(shape.allPoints[4], [0.5, 0.5]))
        #expect(close(shape.allPoints[8], [1.5, -0.5]))
    }
}
