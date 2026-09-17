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
            isFlippedVertically: true,
            masks: [SurfaceMask(points: [[0.1, 0.1], [0.9, 0.2], [0.5, 0.9]], isInverted: true, feather: 0.02)],
            color: ColorAdjustment(brightness: 0.1, contrast: 1.2, saturation: 0.8, gamma: 1.1, hue: 30),
            blendMode: .screen
        )
        let project = MappingProject(name: "Demo", sources: [source], surfaces: [surface], outputs: [output])

        let data = try project.encodedJSON()
        let decoded = try MappingProject.decode(json: data)
        #expect(decoded == project)
        #expect(decoded.formatVersion == MappingProject.currentFormatVersion)
    }
}

@Suite("MediaSource")
struct MediaSourceTests {
    @Test("音声の項目が無い古い JSON は既定値で読める")
    func decodesWithoutAudioKeys() throws {
        let json = """
        {"id":"43218603-8435-4C07-8D90-D3240ED50D6D","name":"clip","kind":{"video":{"path":"clip.mp4"}}}
        """.data(using: .utf8)!
        let media = try JSONDecoder().decode(MediaSource.self, from: json)
        #expect(media.isMuted == true)
        #expect(media.volume == 1)
        #expect(media.audioOutputDeviceUID == nil)
        #expect(media.hasAudio)
    }

    @Test("音声の項目は往復する")
    func audioRoundTrip() throws {
        let media = MediaSource(name: "clip", kind: .video(path: "clip.mp4"), isMuted: false, volume: 0.4, audioOutputDeviceUID: "dev-1")
        let data = try JSONEncoder().encode(media)
        let decoded = try JSONDecoder().decode(MediaSource.self, from: data)
        #expect(decoded == media)
    }
}

@Suite("OutputDisplay")
struct OutputDisplayTests {
    @Test("isEnabled が無い古い JSON は表示中として読める")
    func decodesWithoutIsEnabled() throws {
        let json = """
        {"id":"526CFD57-8FFA-4B47-9CF5-B59A546A429A","name":"P1","displayUUID":"X","pixelWidth":1920,"pixelHeight":1080}
        """.data(using: .utf8)!
        let output = try JSONDecoder().decode(OutputDisplay.self, from: json)
        #expect(output.isEnabled)
    }
}

@Suite("Surface decoding")
struct SurfaceDecodingTests {
    @Test("色とブレンドが無い古い JSON は既定値で読める")
    func decodesWithoutColor() throws {
        let json = """
        {"id":"40FC554B-59BB-400B-B742-5E8634D75B5C","name":"S","shape":{"quad":{"_0":{"p0":[0,0],"p1":[1,0],"p2":[1,1],"p3":[0,1]}}}}
        """.data(using: .utf8)!
        let surface = try JSONDecoder().decode(Surface.self, from: json)
        #expect(surface.color.isIdentity)
        #expect(surface.blendMode == .normal)
        #expect(surface.masks.isEmpty)
        #expect(surface.opacity == 1)
    }
}
