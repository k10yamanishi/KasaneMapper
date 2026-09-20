import Foundation
import Testing
@testable import KasaneCore

@Suite struct OutputBrightnessTests {
    @Test func brightnessDefaultsToOneForOldDocuments() throws {
        var output = OutputDisplay(name: "P", displayUUID: nil, pixelWidth: 1920, pixelHeight: 1080)
        output.brightness = 0.5
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        #expect(try decoder.decode(OutputDisplay.self, from: try encoder.encode(output)).brightness == 0.5)
        var json = try JSONSerialization.jsonObject(with: try encoder.encode(output)) as! [String: Any]
        json.removeValue(forKey: "brightness")
        let old = try decoder.decode(OutputDisplay.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(old.brightness == 1)
    }
}
