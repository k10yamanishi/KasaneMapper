import Foundation
import Testing
@testable import KasaneCore

@Suite struct GeneratorKindTests {
    @Test func generatorSourceRoundTrips() throws {
        let media = MediaSource(name: "Stripes", kind: .generator(.stripes))
        let data = try JSONEncoder().encode(media)
        let decoded = try JSONDecoder().decode(MediaSource.self, from: data)
        #expect(decoded.kind == .generator(.stripes))
        #expect(decoded.hasAudio == false)
    }
}
