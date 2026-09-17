import Testing
import simd
@testable import KasaneCore

@Suite("Homography")
struct HomographyTests {
    private let samplePoints: [SIMD2<Double>] = [
        [0, 0], [1, 0], [1, 1], [0, 1], [0.5, 0.5], [0.25, 0.75], [0.9, 0.1],
    ]

    @Test("単位正方形から単位正方形は恒等写像")
    func unitSquareIsIdentity() {
        let h = Homography.squareToQuad(.unitSquare)
        for p in samplePoints {
            #expect(distance(h.apply(p), p) < 1e-12)
        }
    }

    @Test("長方形 (アフィン) は線形にスケールする")
    func rectangleIsAffine() {
        let rect = Quad(p0: [-1, 1], p1: [1, 1], p2: [1, -1], p3: [-1, -1])
        let h = Homography.squareToQuad(rect)
        #expect(distance(h.apply([0.5, 0.5]), [0, 0]) < 1e-12)
        #expect(distance(h.apply([0.25, 0.5]), [-0.5, 0]) < 1e-12)
        #expect(h.matrix[0, 2] == 0)
        #expect(h.matrix[1, 2] == 0)
    }

    @Test("透視四角形でも 4 隅は正確に写る")
    func cornersMapExactly() {
        let quad = Quad(p0: [-0.8, 0.6], p1: [0.7, 0.9], p2: [0.5, -0.7], p3: [-0.6, -0.4])
        let h = Homography.squareToQuad(quad)
        for (uv, corner) in zip(Quad.unitUVs, quad.corners) {
            #expect(distance(h.apply(uv), corner) < 1e-12)
        }
    }

    @Test("正方形の中心は対角線の交点に写る")
    func centerMapsToDiagonalIntersection() throws {
        let quad = Quad(p0: [-0.8, 0.6], p1: [0.7, 0.9], p2: [0.5, -0.7], p3: [-0.6, -0.4])
        let h = Homography.squareToQuad(quad)
        let intersection = try #require(quad.diagonalIntersection)
        #expect(distance(h.apply([0.5, 0.5]), intersection) < 1e-12)
    }

    @Test("逆行列で往復すると元に戻る")
    func inverseRoundTrip() {
        let quad = Quad(p0: [-0.8, 0.6], p1: [0.7, 0.9], p2: [0.5, -0.7], p3: [-0.6, -0.4])
        let h = Homography.squareToQuad(quad)
        let inv = h.inverse
        for p in samplePoints {
            #expect(distance(inv.apply(h.apply(p)), p) < 1e-10)
        }
    }

    @Test("同次座標の w は正に揃えられ、割ると apply と一致する")
    func homogeneousMatchesApply() {
        let quad = Quad(p0: [-0.8, 0.6], p1: [0.7, 0.9], p2: [0.5, -0.7], p3: [-0.6, -0.4])
        let inv = Homography.squareToQuad(quad).inverse
        for corner in quad.corners {
            let t = inv.applyHomogeneous(corner)
            #expect(t.z > 0)
            let uv = SIMD2(t.x / t.z, t.y / t.z)
            #expect(distance(uv, inv.apply(corner)) < 1e-10)
        }
    }

    @Test("quadToQuad は from の各頂点を to の各頂点に写す")
    func quadToQuad() {
        let from = Quad(p0: [0.1, 0.2], p1: [0.9, 0.1], p2: [0.8, 0.9], p3: [0.2, 0.8])
        let to = Quad(p0: [-0.8, 0.6], p1: [0.7, 0.9], p2: [0.5, -0.7], p3: [-0.6, -0.4])
        let h = Homography.quadToQuad(from: from, to: to)
        for (a, b) in zip(from.corners, to.corners) {
            #expect(distance(h.apply(a), b) < 1e-10)
        }
    }
}

@Suite("Quad")
struct QuadTests {
    @Test("凸判定")
    func convexity() {
        #expect(Quad.unitSquare.isConvex)
        let bowtie = Quad(p0: [0, 0], p1: [1, 1], p2: [1, 0], p3: [0, 1])
        #expect(!bowtie.isConvex)
    }

    @Test("添字アクセスと corners が一致する")
    func subscriptAccess() {
        var q = Quad.unitSquare
        q[2] = [2, 2]
        #expect(q.p2 == [2, 2])
        #expect(q.corners[2] == [2, 2])
    }
}
