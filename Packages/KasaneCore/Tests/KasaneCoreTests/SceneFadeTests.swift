import Foundation
import Testing
@testable import KasaneCore

@Suite struct SceneFadeTests {
    private let left = Quad(p0: [-1, 1], p1: [0, 1], p2: [0, -1], p3: [-1, -1])
    private let right = Quad(p0: [0, 1], p1: [1, 1], p2: [1, -1], p3: [0, -1])

    @Test func visibleToVisibleBlendsOpacityAndCorners() {
        let from = SceneSurfaceState(isVisible: true, opacity: 1, shape: .quad(left))
        let to = SceneSurfaceState(isVisible: true, opacity: 0.5, shape: .quad(right))
        let mid = from.interpolated(to: to, t: 0.5)
        #expect(mid.isVisible)
        #expect(abs(mid.opacity - 0.75) < 1e-12)
        #expect(mid.shape.cornerQuad.p0 == SIMD2(-0.5, 1))
        #expect(from.interpolated(to: to, t: 1) == to)
        #expect(from.interpolated(to: to, t: 0) == from)
    }

    @Test func fadingOutEndsHiddenWithTheScenesOpacity() {
        let from = SceneSurfaceState(isVisible: true, opacity: 0.8, shape: .quad(left))
        let to = SceneSurfaceState(isVisible: false, opacity: 0.6, shape: .quad(right))
        let mid = from.interpolated(to: to, t: 0.5)
        #expect(mid.isVisible)
        #expect(abs(mid.opacity - 0.4) < 1e-12)
        #expect(mid.shape == .quad(left)) // 消えていく間は動かさない
        let end = from.interpolated(to: to, t: 1)
        #expect(end.isVisible == false)
        #expect(end.opacity == 0.6)
    }

    @Test func fadingInUsesTheScenesShapeFromTheStart() {
        let from = SceneSurfaceState(isVisible: false, opacity: 1, shape: .quad(left))
        let to = SceneSurfaceState(isVisible: true, opacity: 1, shape: .quad(right))
        let start = from.interpolated(to: to, t: 0)
        #expect(start.isVisible == false)
        let early = from.interpolated(to: to, t: 0.25)
        #expect(early.isVisible)
        #expect(early.opacity == 0.25)
        #expect(early.shape == .quad(right))
    }

    @Test func meshesOfDifferentSizeSwitchHalfway() {
        let small = SurfaceShape.mesh(MeshWarp.fromQuad(left, columns: 3, rows: 3))
        let large = SurfaceShape.mesh(MeshWarp.fromQuad(right, columns: 4, rows: 4))
        #expect(small.interpolated(to: large, t: 0.5) == nil)
        let from = SceneSurfaceState(isVisible: true, opacity: 1, shape: small)
        let to = SceneSurfaceState(isVisible: true, opacity: 1, shape: large)
        #expect(from.interpolated(to: to, t: 0.4).shape == small)
        #expect(from.interpolated(to: to, t: 0.6).shape == large)
        let sameSize = SurfaceShape.mesh(MeshWarp.fromQuad(right, columns: 3, rows: 3))
        #expect(small.interpolated(to: sameSize, t: 0.5) != nil)
    }

    @Test func fadeDurationRoundTripsAndDefaultsToCut() throws {
        let surface = Surface(name: "A", shape: .quad(left))
        let scene = Scene(name: "S", capturing: [surface], fadeDuration: 1.5)
        let decoded = try JSONDecoder().decode(Scene.self, from: try JSONEncoder().encode(scene))
        #expect(decoded.fadeDuration == 1.5)
        var json = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(scene)) as! [String: Any]
        json.removeValue(forKey: "fadeDuration")
        let old = try JSONDecoder().decode(Scene.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(old.fadeDuration == 0)
    }
}
