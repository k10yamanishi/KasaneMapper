import Foundation
import Testing
@testable import KasaneCore

@Suite struct MeshBoundaryTests {
    @Test func interiorFollowsBoundary() {
        var mesh = MeshWarp.fromQuad(Quad(p0: [-1, 1], p1: [1, 1], p2: [1, -1], p3: [-1, -1]), columns: 3, rows: 3)
        mesh.boundaryOnly = true
        let before = mesh.point(row: 1, column: 1)
        // 上辺の中点を上に 0.2 動かすと、Coons 補間で中心は 0.1 上がる
        mesh.setPoint(mesh.point(row: 0, column: 1) + SIMD2(0, 0.2), row: 0, column: 1)
        mesh.fillInteriorFromBoundary()
        let after = mesh.point(row: 1, column: 1)
        #expect(abs(after.y - before.y - 0.1) < 1e-9)
        #expect(abs(after.x - before.x) < 1e-9)
        #expect(mesh.boundaryIndices == [0, 1, 2, 3, 5, 6, 7, 8])
    }

    @Test func boundaryOnlyDefaultsToFalseAndRoundTrips() throws {
        var mesh = MeshWarp.fromQuad(.unitSquare, columns: 3, rows: 3)
        mesh.boundaryOnly = true
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        #expect(try decoder.decode(MeshWarp.self, from: try encoder.encode(mesh)).boundaryOnly)
        var json = try JSONSerialization.jsonObject(with: try encoder.encode(mesh)) as! [String: Any]
        json.removeValue(forKey: "boundaryOnly")
        let old = try decoder.decode(MeshWarp.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(old.boundaryOnly == false)
        #expect(mesh.resampled(columns: 5, rows: 3).boundaryOnly)
    }
}
