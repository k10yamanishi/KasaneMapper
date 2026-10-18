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
        let audio = #"/*{ "INPUTS": [ { "NAME": "sound", "TYPE": "audioFFT" } ] }*/ void main() {}"#
        #expect(throws: ISFShader.ParseError.unsupportedInput(name: "sound", type: "audioFFT")) { try ISFShader(source: audio) }
        let imported = #"/*{ "IMPORTED": { "logo": { "PATH": "logo.png" } } }*/ void main() {}"#
        #expect(throws: ISFShader.ParseError.importedImages) { try ISFShader(source: imported) }
    }

    private let trails = """
    /*{
        "CATEGORIES": ["Stylize"],
        "INPUTS": [
            { "NAME": "inputImage", "TYPE": "image" },
            { "NAME": "amount", "TYPE": "float", "DEFAULT": 0.8 },
            { "NAME": "scale", "TYPE": "float", "DEFAULT": 0.25 }
        ],
        "PASSES": [
            { "TARGET": "small", "WIDTH": "floor($WIDTH * $scale)", "HEIGHT": "$HEIGHT / 4.0" },
            { "TARGET": "trail", "PERSISTENT": true, "FLOAT": true },
            { }
        ]
    }*/
    void main() {
        if (PASSINDEX == 0) gl_FragColor = IMG_THIS_PIXEL(inputImage);
        else if (PASSINDEX == 1) gl_FragColor = mix(IMG_NORM_PIXEL(small, isf_FragNormCoord), IMG_THIS_PIXEL(trail), amount);
        else gl_FragColor = IMG_PIXEL(trail, gl_FragCoord.xy) / IMG_SIZE(inputImage).x;
    }
    """

    @Test func readsImageInputsAndPasses() throws {
        let shader = try ISFShader(source: trails)
        #expect(shader.isEffect)
        #expect(shader.inputs[0].kind == .image)
        #expect(shader.inputs[0].componentCount == 0)
        #expect(shader.inputs[0].defaultValue.isEmpty)
        #expect(shader.passes.count == 3)
        #expect(shader.passes[0] == ISFShader.Pass(target: "small", width: "floor($WIDTH * $scale)", height: "$HEIGHT / 4.0"))
        #expect(shader.passes[1] == ISFShader.Pass(target: "trail", isPersistent: true, isFloat: true))
        #expect(shader.passes[2].target == nil)
        #expect(shader.targetNames == ["small", "trail"])
        #expect(shader.imageNames == ["inputImage", "small", "trail"])
        // 画像は値を持たないので、並べた値には数値の入力だけが入る
        #expect(shader.packedValues(["amount": [0.5]]) == [0.5, 0.25])
    }

    @Test func evaluatesPassSizes() throws {
        let shader = try ISFShader(source: trails)
        #expect(shader.size(of: shader.passes[0], renderWidth: 1920, renderHeight: 1080) == (480, 270))
        #expect(shader.size(of: shader.passes[0], renderWidth: 1920, renderHeight: 1080, values: ["scale": [0.5]]) == (960, 270))
        // 大きさを書いていないパスは出力と同じ
        #expect(shader.size(of: shader.passes[1], renderWidth: 1280, renderHeight: 720) == (1280, 720))
        // 読めない式も出力と同じ、0 以下は 1
        #expect(shader.size(of: ISFShader.Pass(width: "$NOPE", height: "$HEIGHT - 2000"), renderWidth: 640, renderHeight: 480) == (640, 1))
    }

    @Test func readsLegacyPersistentBuffers() throws {
        let list = try ISFShader(source: #"/*{ "PERSISTENT_BUFFERS": ["feedback"], "PASSES": [ { "TARGET": "feedback" }, { } ] }*/ void main() {}"#)
        #expect(list.passes[0].isPersistent)
        #expect(!list.passes[1].isPersistent)
        let sized = try ISFShader(source: #"/*{ "PERSISTENT_BUFFERS": { "acc": { "WIDTH": 64, "FLOAT": true } }, "PASSES": [ { "TARGET": "acc" } ] }*/ void main() {}"#)
        #expect(sized.passes[0].isPersistent && sized.passes[0].isFloat)
        #expect(sized.size(of: sized.passes[0], renderWidth: 100, renderHeight: 50) == (64, 50))
    }

    @Test func evaluatesExpressions() {
        let variables = ["WIDTH": 1920.0, "HEIGHT": 1080.0, "blur": 4.0]
        #expect(ISFExpression.evaluate("$WIDTH/2.0", variables: variables) == 960)
        #expect(ISFExpression.evaluate(" floor( $WIDTH / $blur / 3 ) ", variables: variables) == 160)
        #expect(ISFExpression.evaluate("max(1.0, $HEIGHT * 0.5 - 600)", variables: variables) == 1)
        #expect(ISFExpression.evaluate("-(2 + 3) * 2 ^ 2", variables: variables) == -20)
        #expect(ISFExpression.evaluate("($blur > 2.0) * 100 + 1e1", variables: variables) == 110)
        #expect(ISFExpression.evaluate("clamp($WIDTH, 0, 512)", variables: variables) == 512)
        #expect(ISFExpression.evaluate("$WIDTH +", variables: variables) == nil)
        #expect(ISFExpression.evaluate("unknown(1)", variables: variables) == nil)
        #expect(ISFExpression.evaluate("2 3", variables: variables) == nil)
    }

    @Test func translatesImagesAndPasses() throws {
        let metal = ISFMetalTranslator.metalSource(for: try ISFShader(source: trails))
        #expect(metal.contains("ISFImage inputImage;"))
        #expect(metal.contains("ISFImage small;"))
        #expect(metal.contains("texture2d<float> isf_tex0 [[texture(0)]]"))
        #expect(metal.contains("texture2d<float> isf_tex2 [[texture(2)]]"))
        #expect(metal.contains("s.trail = isf_image(isf_tex2);"))
        #expect(metal.contains("s.PASSINDEX = frame.passIndex;"))
        #expect(metal.contains("#define IMG_THIS_PIXEL(image) isf_norm_pixel(image, isf_FragNormCoord)"))
        // 左下原点の座標を、左上原点のテクスチャで読む
        #expect(metal.contains("float2(coord.x, 1.0 - coord.y)"))
        // 値は数値の入力だけ (amount, scale)
        #expect(metal.contains("s.amount = values[0];"))
        #expect(metal.contains("s.scale = values[1];"))
        // 生成シェーダーにはテクスチャの引数が無い
        let generator = ISFMetalTranslator.metalSource(for: try ISFShader(source: rings))
        #expect(!generator.contains("[[texture("))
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
        #expect(files.count >= 5)
        var effects = 0
        for file in files {
            let shader = try ISFShader(source: try String(contentsOf: file, encoding: .utf8))
            #expect(!shader.inputs.isEmpty)
            effects += shader.isEffect ? 1 : 0
        }
        #expect(effects >= 2)
    }
}

@Suite struct ShaderSourceKindTests {
    @Test func shaderSourcesRoundTripWithTheirValues() throws {
        let media = MediaSource(
            name: "Plasma", kind: .shader(path: "Shaders/plasma.fs"),
            shaderValues: ["speed": [2], "tint": [1, 0, 0, 1]], shaderImageInputs: ["inputImage": UUID()]
        )
        let decoded = try JSONDecoder().decode(MediaSource.self, from: try JSONEncoder().encode(media))
        #expect(decoded == media)
        var json = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(media)) as! [String: Any]
        json.removeValue(forKey: "shaderValues")
        json.removeValue(forKey: "shaderImageInputs")
        let old = try JSONDecoder().decode(MediaSource.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(old.shaderValues.isEmpty)
        #expect(old.shaderImageInputs.isEmpty)
    }
}
