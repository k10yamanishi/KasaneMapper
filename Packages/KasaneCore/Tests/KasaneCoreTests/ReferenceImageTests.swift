import Foundation
import Testing
@testable import KasaneCore

@Suite struct ReferenceImageTests {
    @Test func referenceImageIsOptionalAndRoundTrips() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        var project = MappingProject(name: "P")
        #expect(try decoder.decode(MappingProject.self, from: try encoder.encode(project)).referenceImage == nil)
        project.referenceImage = ReferenceImage(path: "photo.jpg", opacity: 0.3, isVisible: false)
        let decoded = try decoder.decode(MappingProject.self, from: try encoder.encode(project))
        #expect(decoded.referenceImage == ReferenceImage(path: "photo.jpg", opacity: 0.3, isVisible: false))
    }
}
