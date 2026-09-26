import Foundation
import Testing
@testable import KasaneCore

@Suite struct SurfaceLockTests {
    @Test func lockRoundTripsAndDefaultsToFalse() throws {
        var surface = Surface(name: "A", shape: .quad(.unitSquare))
        surface.isLocked = true
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let decoded = try decoder.decode(Surface.self, from: try encoder.encode(surface))
        #expect(decoded.isLocked)

        // 古い書類には isLocked が無い
        var json = try JSONSerialization.jsonObject(with: try encoder.encode(surface)) as! [String: Any]
        json.removeValue(forKey: "isLocked")
        let old = try decoder.decode(Surface.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(old.isLocked == false)
        #expect(old.edgeFade == .none)
        #expect(old.clipShape == .none)
    }

    @Test func clipShapeRoundTripsAndHasOutlines() throws {
        var surface = Surface(name: "A", shape: .quad(.unitSquare))
        surface.clipShape = .hexagon
        let decoded = try JSONDecoder().decode(Surface.self, from: try JSONEncoder().encode(surface))
        #expect(decoded.clipShape == .hexagon)
        #expect(ClipShape.hexagon.outline.count == 6)
        #expect(ClipShape.ellipse.outline.count == 48)
        #expect(ClipShape.none.outline.isEmpty)
    }

    @Test func edgeFadeRoundTrips() throws {
        var surface = Surface(name: "A", shape: .quad(.unitSquare))
        surface.edgeFade = EdgeFade(left: 0.1, right: 0, top: 0.2, bottom: 0)
        let decoded = try JSONDecoder().decode(Surface.self, from: try JSONEncoder().encode(surface))
        #expect(decoded.edgeFade == surface.edgeFade)
        #expect(decoded.edgeFade.isActive)
    }
}
