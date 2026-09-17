import Foundation
import Testing
@testable import KasaneCore

@Suite("MappingProject")
struct MappingProjectTests {
    @Test("JSON に往復しても等しい")
    func codableRoundTrip() throws {
        let source = MediaSource(name: "Test", kind: .testPattern)
        let output = OutputDisplay(name: "Projector 1", pixelWidth: 1920, pixelHeight: 1080)
        let surface = Surface(
            name: "Wall",
            sourceID: source.id,
            outputID: output.id,
            shape: .quad(Quad(p0: [-0.5, 0.5], p1: [0.5, 0.6], p2: [0.4, -0.5], p3: [-0.6, -0.4])),
            opacity: 0.8,
            zIndex: 2,
            isFlippedVertically: true
        )
        let project = MappingProject(name: "Demo", sources: [source], surfaces: [surface], outputs: [output])

        let data = try project.encodedJSON()
        let decoded = try MappingProject.decode(json: data)
        #expect(decoded == project)
        #expect(decoded.formatVersion == MappingProject.currentFormatVersion)
    }
}
