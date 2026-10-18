import Foundation
import Testing
@testable import KasaneCore

@Suite struct ISFShaderTests {
    private let rings = """
    /*{
        "DESCRIPTION": "Rings",
        "INPUTS": [
            { "NAME": "center", "TYPE": "point2D", "DEFAULT": [0.5, 0.5] },
            { "NAME": "count", "LABEL": "Rings", "TYPE": "float", "DEFAULT": 12, "MIN": 2.0, "MAX": 40.0 },
            { "NAME": "invert", "TYPE": "bool", "DEFAULT": false },
            { "NAME": "shape", "TYPE": "long", "DEFAULT": 1, "VALUES": [0, 1], "LABELS": ["Circle", "Square"] },
            { "NAME": "tint", "TYPE": "color" }
        ]
    }*/
    precision mediump float;
    void main() { gl_FragColor = vec4(mod(TIME, 1.0)); }
    """

    @Test func readsHeaderAndInputs() throws {
        let shader = try ISFShader(source: rings)
        #expect(shader.description == "Rings")
        #expect(shader.inputs.map(\.name) == ["center", "count", "invert", "shape", "tint"])
        #expect(shader.inputs[1].label == "Rings")
        #expect(shader.inputs[1].defaultValue == [12])
        #expect(shader.inputs[1].maximum == [40])
        #expect(shader.inputs[3].choices.map(\.label) == ["Circle", "Square"])
        #expect(shader.inputs[4].defaultValue == [1, 1, 1, 1])
        #expect(shader.body.contains("void main()"))
    }

    @Test func packsValuesInInputOrder() throws {
        let shader = try ISFShader(source: rings)
        let packed = shader.packedValues(["count": [20], "tint": [1, 0, 0, 1], "center": [0.1]])
        // center は個数が合わないので既定値
        #expect(packed == [0.5, 0.5, 20, 0, 1, 1, 0, 0, 1])
    }

    @Test func rejectsWhatItCannotRun() {
        #expect(throws: ISFShader.ParseError.missingHeader) { try ISFShader(source: "void main() {}") }
        let image = #"/*{ "INPUTS": [ { "NAME": "inputImage", "TYPE": "image" } ] }*/ void main() {}"#
        #expect(throws: ISFShader.ParseError.unsupportedInput(name: "inputImage", type: "image")) { try ISFShader(source: image) }
        let passes = #"/*{ "PASSES": [ { "TARGET": "a" }, {} ] }*/ void main() {}"#
        #expect(throws: ISFShader.ParseError.multiplePasses) { try ISFShader(source: passes) }
        let sampler = "/*{ }*/ void main() { gl_FragColor = IMG_NORM_PIXEL(x, isf_FragNormCoord); }"
        #expect(throws: ISFShader.ParseError.usesImages) { try ISFShader(source: sampler) }
        // コメントの中の texture2D は気にしない
        #expect(throws: Never.self) { try ISFShader(source: "/*{ }*/ // texture2D(a, b)\nvoid main() {}") }
    }

    @Test func wrapsTheBodyInAMetalStruct() throws {
        let metal = ISFMetalTranslator.metalSource(for: try ISFShader(source: rings))
        #expect(metal.contains("struct ISFShader {"))
        #expect(metal.contains("float count = 12.0;"))
        #expect(metal.contains("int shape = 1;"))
        #expect(metal.contains("s.tint = float4(values[5], values[6], values[7], values[8]);"))
        #expect(metal.contains("// precision mediump float;"))
        #expect(metal.contains("fragment float4 isf_fragment"))
    }

    @Test func bundledSamplesParse() throws {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Shaders")
        let files = try FileManager.default.contentsOfDirectory(at: fixtures, includingPropertiesForKeys: nil).filter { $0.pathExtension == "fs" }
        #expect(files.count >= 3)
        for file in files {
            let shader = try ISFShader(source: try String(contentsOf: file, encoding: .utf8))
            #expect(!shader.inputs.isEmpty)
        }
    }
}

@Suite struct ShaderSourceKindTests {
    @Test func shaderSourcesRoundTripWithTheirValues() throws {
        let media = MediaSource(name: "Plasma", kind: .shader(path: "Shaders/plasma.fs"), shaderValues: ["speed": [2], "tint": [1, 0, 0, 1]])
        let decoded = try JSONDecoder().decode(MediaSource.self, from: try JSONEncoder().encode(media))
        #expect(decoded == media)
        var json = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(media)) as! [String: Any]
        json.removeValue(forKey: "shaderValues")
        let old = try JSONDecoder().decode(MediaSource.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(old.shaderValues.isEmpty)
    }
}
