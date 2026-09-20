import Foundation
import Testing
@testable import KasaneCore

@Suite struct SceneTests {
    @Test func scenesRoundTripAndDefaultToEmpty() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        let surface = Surface(name: "A", shape: .quad(.unitSquare), opacity: 0.4, isVisible: false)
        var project = MappingProject(name: "P", surfaces: [surface])
        project.scenes = [Scene(name: "Intro", capturing: [surface])]
        let decoded = try decoder.decode(MappingProject.self, from: try encoder.encode(project))
        #expect(decoded.scenes.count == 1)
        #expect(decoded.scenes[0].state(for: surface)?.opacity == 0.4)
        #expect(decoded.scenes[0].state(for: surface)?.isVisible == false)

        var json = try JSONSerialization.jsonObject(with: try encoder.encode(project)) as! [String: Any]
        json.removeValue(forKey: "scenes")
        let old = try decoder.decode(MappingProject.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(old.scenes.isEmpty)
    }
}
