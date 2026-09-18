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
    }
}
