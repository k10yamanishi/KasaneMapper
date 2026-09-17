import Foundation
import Testing
import simd
@testable import KasaneCore

@Suite("MeshWarp")
struct MeshWarpTests {
    let quad = Quad(p0: [-0.8, 0.6], p1: [0.7, 0.9], p2: [0.5, -0.7], p3: [-0.6, -0.4])

    @Test("四隅から作ったメッシュは四隅が一致し、中心も射影の中心に近い")
    func fromQuadMatches() throws {
        let mesh = MeshWarp.fromQuad(quad, columns: 4, rows: 3)
        #expect(mesh.points.count == 12)
        #expect(distance(mesh.cornerQuad.p0, quad.p0) < 1e-12)
        #expect(distance(mesh.cornerQuad.p2, quad.p2) < 1e-12)
        // 制御点の間は Catmull-Rom なので射影とは厳密には一致しないが、ずれは小さい
        let center = try #require(quad.diagonalIntersection)
        #expect(distance(mesh.evaluate(u: 0.5, v: 0.5), center) < 0.01)
    }

    @Test("長方形なら補間は射影と厳密に一致する")
    func affineIsExact() {
        let rect = Quad(p0: [-1, 0.5], p1: [1, 0.5], p2: [1, -0.5], p3: [-1, -0.5])
        for interpolation in [MeshWarp.Interpolation.linear, .smooth] {
            let mesh = MeshWarp.fromQuad(rect, columns: 4, rows: 3, interpolation: interpolation)
            let homography = Homography.squareToQuad(rect)
            for (u, v) in [(0.5, 0.5), (0.2, 0.7), (0.9, 0.1)] {
                #expect(distance(mesh.evaluate(u: u, v: v), homography.apply(SIMD2(u, v))) < 1e-9)
            }
        }
    }

    @Test("制御点の位置では評価値が制御点そのもの (線形 / なめらか)")
    func evaluateAtControlPoints() {
        for interpolation in [MeshWarp.Interpolation.linear, .smooth] {
            var mesh = MeshWarp.fromQuad(quad, columns: 3, rows: 3, interpolation: interpolation)
            mesh.setPoint([0.1, 0.2], row: 1, column: 1)
            for r in 0..<3 {
                for c in 0..<3 {
                    let p = mesh.evaluate(u: Double(c) / 2, v: Double(r) / 2)
                    #expect(distance(p, mesh.point(row: r, column: c)) < 1e-9)
                }
            }
        }
    }

    @Test("分割数を変えても四隅は保たれる")
    func resample() {
        var mesh = MeshWarp.fromQuad(quad, columns: 3, rows: 3)
        mesh.setPoint([0.0, 0.1], row: 1, column: 1)
        let bigger = mesh.resampled(columns: 5, rows: 4)
        #expect(bigger.points.count == 20)
        #expect(distance(bigger.cornerQuad.p1, quad.p1) < 1e-9)
        #expect(distance(bigger.cornerQuad.p3, quad.p3) < 1e-9)
    }

    @Test("分割すると頂点数と三角形数が合う")
    func tessellation() {
        let mesh = MeshWarp.fromQuad(.unitSquare, columns: 3, rows: 2)
        let t = mesh.tessellate(subdivisions: 4)
        // (2*4+1) × (1*4+1)
        #expect(t.positions.count == 9 * 5)
        #expect(t.indices.count == 8 * 4 * 6)
        #expect(t.params.first == SIMD2(0, 0))
        #expect(t.params.last == SIMD2(1, 1))
        #expect(t.indices.allSatisfy { Int($0) < t.positions.count })
    }

    @Test("外周の点数と多角形の内外判定")
    func boundary() {
        let mesh = MeshWarp.fromQuad(.unitSquare, columns: 4, rows: 3)
        #expect(mesh.boundary.count == 2 * 4 + 2 * 3 - 4)
        #expect(Quad.polygon(mesh.boundary, contains: [0.5, 0.5]))
        #expect(!Quad.polygon(mesh.boundary, contains: [1.5, 0.5]))
    }

    @Test("評価と逆変換が往復する")
    func inverse() {
        var mesh = MeshWarp.fromQuad(quad, columns: 4, rows: 4)
        mesh.setPoint([0.05, 0.15], row: 1, column: 2)
        for (u, v) in [(0.3, 0.6), (0.8, 0.2), (0.5, 0.5)] {
            let p = mesh.evaluate(u: u, v: v)
            let back = mesh.parameter(for: p)
            #expect(distance(back, SIMD2(u, v)) < 1e-6)
        }
    }

    @Test("Codable で往復する")
    func codable() throws {
        let shape = SurfaceShape.mesh(MeshWarp.fromQuad(quad, columns: 3, rows: 3, interpolation: .linear))
        let data = try JSONEncoder().encode(shape)
        let decoded = try JSONDecoder().decode(SurfaceShape.self, from: data)
        #expect(decoded == shape)
    }
}
