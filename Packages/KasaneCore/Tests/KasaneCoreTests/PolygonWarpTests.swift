import Foundation
import Testing
@testable import KasaneCore

@Suite struct PolygonWarpTests {
    private func close(_ a: SIMD2<Double>, _ b: SIMD2<Double>, tolerance: Double = 1e-9) -> Bool {
        abs(a.x - b.x) < tolerance && abs(a.y - b.y) < tolerance
    }

    /// 少し透視のかかった四隅。
    private let perspectiveQuad = Quad(p0: [-0.6, 0.5], p1: [0.4, 0.7], p2: [0.5, -0.6], p3: [-0.5, -0.4])

    @Test("置いた直後は四隅の面の射影と同じ (六角形は遠近も正しい)")
    func placedHexagonMatchesQuadHomography() {
        let hexagon = PolygonWarp(params: ClipShape.hexagon.outline, placedIn: perspectiveQuad)
        let homography = Homography.squareToQuad(perspectiveQuad)
        for p in [SIMD2(0.5, 0.5), SIMD2(0.3, 0.2), SIMD2(0.8, 0.6), SIMD2(0.5, 0.95)] {
            #expect(close(hexagon.evaluate(p), homography.apply(p), tolerance: 1e-7))
        }
    }

    @Test("三角形はアフィン: 頂点を動かすと素材が沿って伸び、辺の中点は中点に行く")
    func triangleIsAffine() {
        var triangle = PolygonWarp(params: ClipShape.triangle.outline, placedIn: perspectiveQuad)
        triangle.points[0] = [0.1, 0.9]
        for (param, point) in zip(triangle.params, triangle.points) {
            #expect(close(triangle.evaluate(param), point))
        }
        let midParam = (triangle.params[0] + triangle.params[1]) / 2
        #expect(close(triangle.evaluate(midParam), (triangle.points[0] + triangle.points[1]) / 2))
        let centroid = triangle.params.reduce(SIMD2(0, 0), +) / 3
        #expect(close(triangle.evaluate(centroid), triangle.points.reduce(SIMD2(0, 0), +) / 3))
    }

    @Test("六角形の頂点を 1 つ動かしても、頂点は全部その位置に来て辺は直線のまま")
    func movedHexagonVertexKeepsOthersAndStraightEdges() {
        var hexagon = PolygonWarp(params: ClipShape.hexagon.outline, placedIn: perspectiveQuad)
        let untouched = hexagon.points
        hexagon.points[1] += SIMD2(0.25, 0.1)
        for i in hexagon.points.indices {
            #expect(close(hexagon.evaluate(hexagon.params[i]), hexagon.points[i], tolerance: 1e-7))
            if i != 1 {
                #expect(hexagon.points[i] == untouched[i])
            }
        }
        for i in hexagon.points.indices {
            let j = (i + 1) % hexagon.points.count
            let a = hexagon.points[i], b = hexagon.points[j]
            for t in [0.25, 0.5, 0.75] {
                let p = hexagon.evaluate(hexagon.params[i] + (hexagon.params[j] - hexagon.params[i]) * t)
                // a-b の直線からの距離
                let d = b - a
                let offLine = abs(d.x * (p.y - a.y) - d.y * (p.x - a.x)) / length(d)
                #expect(offLine < 1e-7)
            }
        }
    }

    @Test("出力の点からパラメータへ戻せる")
    func parameterInvertsEvaluate() {
        var hexagon = PolygonWarp(params: ClipShape.hexagon.outline, placedIn: perspectiveQuad)
        hexagon.points[3] += SIMD2(-0.1, -0.2)
        for p in [SIMD2(0.5, 0.5), SIMD2(0.2, 0.4), SIMD2(0.7, 0.8)] {
            #expect(close(hexagon.parameter(for: hexagon.evaluate(p)), p, tolerance: 1e-6))
        }
    }

    @Test("分割した頂点は扇形ごとに (段+1)(段+2)/2 個、三角形は段² 個で、重みは正")
    func tessellationCounts() {
        let hexagon = PolygonWarp(params: ClipShape.hexagon.outline, placedIn: perspectiveQuad)
        let tessellation = hexagon.tessellate(subdivisions: 4)
        #expect(tessellation.positions.count == 6 * 15)
        #expect(tessellation.params.count == tessellation.positions.count)
        #expect(tessellation.indices.count == 6 * 16 * 3)
        #expect(tessellation.indices.allSatisfy { Int($0) < tessellation.positions.count })
        #expect(tessellation.weights.allSatisfy { $0 > 0 })
        // 頂点そのものも分割点に含まれる
        for point in hexagon.points {
            #expect(tessellation.positions.contains { close($0, point, tolerance: 1e-7) })
        }
    }

    @Test("平均値座標は点の位置を再現し、辺の上では両端の線形補間になる")
    func meanValueCoordinates() {
        let polygon = ClipShape.hexagon.outline
        let p = SIMD2(0.42, 0.61)
        let weights = PolygonWarp.meanValueCoordinates(of: p, in: polygon)
        #expect(abs(weights.reduce(0, +) - 1) < 1e-12)
        #expect(weights.allSatisfy { $0 >= 0 })
        #expect(close(zip(weights, polygon).reduce(SIMD2(0, 0)) { $0 + $1.1 * $1.0 }, p))

        let onEdge = polygon[1] + (polygon[2] - polygon[1]) * 0.25
        let edgeWeights = PolygonWarp.meanValueCoordinates(of: onEdge, in: polygon)
        #expect(abs(edgeWeights[1] - 0.75) < 1e-12)
        #expect(abs(edgeWeights[2] - 0.25) < 1e-12)
        #expect(PolygonWarp.meanValueCoordinates(of: polygon[4], in: polygon)[4] == 1)
    }

    @Test("頂点が一直線に並んでも値が壊れない")
    func degeneratePointsStayFinite() {
        let triangle = PolygonWarp(points: [[0, 0], [0.5, 0], [1, 0]], params: ClipShape.triangle.outline)
        let p = triangle.evaluate([0.5, 0.6])
        #expect(p.x.isFinite && p.y.isFinite)
        #expect(triangle.tessellate(subdivisions: 2).positions.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

    @Test("書類に保存して読み戻せ、点の数が合わないものは読まない")
    func codableRoundTrip() throws {
        let surface = Surface(name: "Hex", shape: .polygon(PolygonWarp(params: ClipShape.hexagon.outline, placedIn: perspectiveQuad)))
        let data = try JSONEncoder().encode(surface)
        #expect(try JSONDecoder().decode(Surface.self, from: data) == surface)

        let broken = #"{"points": [[0, 0], [1, 0], [1, 1]], "params": [[0, 0], [1, 0]]}"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(PolygonWarp.self, from: Data(broken.utf8))
        }
    }

    @Test("同じ並びの頂点の面同士はシーンのフェードで補間できる")
    func sceneInterpolation() {
        let a = PolygonWarp(params: ClipShape.triangle.outline, placedIn: perspectiveQuad)
        let b = a.translated(by: [0.2, -0.4])
        guard case .polygon(let mid) = SurfaceShape.polygon(a).interpolated(to: .polygon(b), t: 0.5) else {
            Issue.record("polygons did not interpolate")
            return
        }
        #expect(close(mid.points[0], a.points[0] + SIMD2(0.1, -0.2)))
        let hexagon = PolygonWarp(params: ClipShape.hexagon.outline, placedIn: perspectiveQuad)
        #expect(SurfaceShape.polygon(a).interpolated(to: .polygon(hexagon), t: 0.5) == nil)
    }

    @Test("回転と拡縮は頂点に掛かる")
    func transformsApplyToVertices() {
        let triangle = PolygonWarp(params: ClipShape.triangle.outline, placedIn: perspectiveQuad)
        let shape = SurfaceShape.polygon(triangle).scaled(by: [2, 2], around: .zero)
        #expect(shape.allPoints == triangle.points.map { $0 * 2 })
        #expect(shape.boundary == shape.allPoints)
    }
}
