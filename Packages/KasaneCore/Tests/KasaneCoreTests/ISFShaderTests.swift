import Foundation
import Testing
#if canImport(Metal)
import Metal
#endif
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
        let unknown = #"/*{ "INPUTS": [ { "NAME": "pic", "TYPE": "cube" } ] }*/ void main() {}"#
        #expect(throws: ISFShader.ParseError.unsupportedInput(name: "pic", type: "cube")) { try ISFShader(source: unknown) }
        let cube = #"/*{ "IMPORTED": { "sky": { "TYPE": "cube", "PATH": ["a.png", "b.png"] } } }*/ void main() {}"#
        #expect(throws: ISFShader.ParseError.unsupportedImport(name: "sky")) { try ISFShader(source: cube) }
    }

    private let spectrum = """
    /*{
        "INPUTS": [
            { "NAME": "level", "TYPE": "float", "DEFAULT": 1 },
            { "NAME": "fft", "TYPE": "audioFFT", "MAX": 64 },
            { "NAME": "wave", "TYPE": "audio" }
        ],
        "IMPORTED": { "logo": { "PATH": "images/logo.png" }, "back": { "PATH": "../back.jpg" } }
    }*/
    void main() {
        float v = IMG_NORM_PIXEL(fft, vec2(isf_FragNormCoord.x, 0.5)).r;
        float w = IMG_NORM_PIXEL(wave, vec2(isf_FragNormCoord.x, 0.5)).r;
        gl_FragColor = IMG_THIS_PIXEL(logo) * v * level + IMG_THIS_PIXEL(back) * w + DATE.w * 0.0;
    }
    """

    @Test func readsAudioInputsAndImportedImages() throws {
        let shader = try ISFShader(source: spectrum)
        #expect(shader.usesAudio)
        #expect(!shader.isEffect)
        #expect(shader.inputs.map(\.kind) == [.float, .audioFFT, .audio])
        #expect(shader.inputs[1].componentCount == 0)
        #expect(shader.inputs[1].defaultValue.isEmpty)
        #expect(ISFAudio.width(of: shader.inputs[1]) == 64)
        #expect(ISFAudio.width(of: shader.inputs[2]) == ISFAudio.waveformLength)
        // 名前の順に並べる (辞書の並びは決まらないので)
        #expect(shader.importedImages == [.init(name: "back", path: "../back.jpg"), .init(name: "logo", path: "images/logo.png")])
        // テクスチャの番号: 画像と音声の入力 → IMPORTED → パスの描き先
        #expect(shader.imageNames == ["fft", "wave", "back", "logo"])
        // 値を渡すのは数値の入力だけ
        #expect(shader.packedValues([:]) == [1])
        #expect(!(try ISFShader(source: rings)).usesAudio)
    }

    @Test func readsLegacyImportedArrays() throws {
        let shader = try ISFShader(source: #"/*{ "IMPORTED": [ { "NAME": "noise", "PATH": "noise.png" } ] }*/ void main() {}"#)
        #expect(shader.importedImages == [.init(name: "noise", path: "noise.png")])
    }

    private let blur = """
    /*{ "INPUTS": [ { "NAME": "inputImage", "TYPE": "image" }, { "NAME": "radius", "TYPE": "float", "DEFAULT": 2 } ] }*/
    varying vec2 left_coord;
    varying highp vec2 right_coord, taps[3];
    void main() {
        vec4 sum = IMG_NORM_PIXEL(inputImage, left_coord) + IMG_NORM_PIXEL(inputImage, right_coord);
        for (int i = 0; i < 3; i++) sum += IMG_NORM_PIXEL(inputImage, taps[i]);
        gl_FragColor = sum / 5.0;
    }
    """

    private let blurVertex = """
    varying vec2 left_coord;
    varying highp vec2 right_coord, taps[3];
    // varying vec2 commented_out;
    /* varying vec2 also_commented; */
    varying float vertex_only;
    void main() {
        isf_vertShaderInit();
        vec2 d = radius / IMG_SIZE(inputImage);
        left_coord = isf_FragNormCoord - vec2(d.x, 0.0);
        right_coord = isf_FragNormCoord + vec2(d.x, 0.0);
        for (int i = 0; i < 3; i++) taps[i] = isf_FragNormCoord + vec2(0.0, d.y * float(i - 1));
        vertex_only = IMG_NORM_PIXEL(inputImage, isf_FragNormCoord).r + TIME;
    }
    """

    @Test func findsVaryings() {
        let varyings = ISFMetalTranslator.varyings(in: blurVertex)
        #expect(varyings.map(\.name) == ["left_coord", "right_coord", "taps", "vertex_only"])
        #expect(varyings[2] == .init(type: "vec2", name: "taps", count: 3))
        #expect(varyings[3].type == "float")
    }

    @Test func translatesVertexShaders() throws {
        let metal = ISFMetalTranslator.metalSource(for: try ISFShader(source: blur, vertexSource: blurVertex))
        #expect(metal.contains("struct ISFVertexShader {"))
        #expect(metal.contains("void isf_vertShaderInit()"))
        // varying は要素ごとに写し、.fs に無いもの (vertex_only) は頂点関数で写すだけ
        #expect(metal.contains("vec2 isf_v_taps_2;"))
        #expect(metal.contains("out.isf_v_taps_2 = s.taps[2];"))
        #expect(metal.contains("s.taps[2] = vin.isf_v_taps_2;"))
        #expect(metal.contains("out.isf_v_vertex_only = s.vertex_only;"))
        #expect(!metal.contains("s.vertex_only = vin"))
        #expect(!metal.contains("isf_v_commented_out"))
        #expect(!metal.contains("isf_v_also_commented"))
        // 頂点関数にもテクスチャと入力の値を渡す
        #expect(metal.contains("vertex ISFVaryings isf_vertex(uint vid [[vertex_id]],\n                             constant ISFFrame &frame [[buffer(0)]]"))
        // .vs が無ければ全面の四角形
        let plain = ISFMetalTranslator.metalSource(for: try ISFShader(source: blur))
        #expect(!plain.contains("ISFVertexShader"))
        #expect(plain.contains("vertex ISFVaryings isf_vertex(uint vid [[vertex_id]])"))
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

    /// リポジトリの根 (Fixtures/Shaders と App/Shaders.xcstrings を読む)。
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private static func bundledPresets() throws -> [(name: String, shader: ISFShader)] {
        let folder = repositoryRoot.appendingPathComponent("Fixtures/Shaders")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "fs" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try files.map { ($0.deletingPathExtension().lastPathComponent, try ISFShader(source: try String(contentsOf: $0, encoding: .utf8))) }
    }

    @Test func bundledSamplesParse() throws {
        let presets = try Self.bundledPresets()
        #expect(presets.count >= 40)
        for (name, shader) in presets {
            #expect(!shader.inputs.isEmpty, "\(name)")
            #expect(!shader.description.isEmpty, "\(name)")
            #expect(!shader.categories.isEmpty, "\(name)")
        }
        let groups = presets.map(\.shader.presetGroup)
        #expect(groups.filter { $0 == .generator }.count >= 20)
        #expect(groups.filter { $0 == .testPattern }.count >= 4)
        #expect(groups.filter { $0 == .effect }.count >= 10)
    }

    @Test func readsTheStepExtension() throws {
        let shader = try ISFShader(source: """
        /*{ "INPUTS": [
            { "NAME": "count", "TYPE": "float", "DEFAULT": 8, "MIN": 1, "MAX": 40, "STEP": 1 },
            { "NAME": "speed", "TYPE": "float", "DEFAULT": 0.5 }
        ] }*/
        void main() { gl_FragColor = vec4(1.0); }
        """)
        #expect(shader.inputs[0].step == 1)
        #expect(shader.inputs[1].step == nil)
    }

    @Test func groupsPresetsByCategory() throws {
        let pattern = try ISFShader(source: """
        /*{ "CATEGORIES": ["Test Pattern"], "INPUTS": [] }*/
        void main() { gl_FragColor = vec4(1.0); }
        """)
        #expect(pattern.categories == ["Test Pattern"])
        #expect(pattern.presetGroup == .testPattern)
        #expect(try ISFShader(source: rings).presetGroup == .generator)
        #expect(try ISFShader(source: trails).presetGroup == .effect)
    }

    /// 同梱のプリセットごとに見本の絵 (Fixtures/Shaders/Thumbnails/<名前>.jpg) があるか。足したら scripts/render-preset-thumbnails.sh で描く。
    @Test func bundledPresetsHaveThumbnails() throws {
        let folder = Self.repositoryRoot.appendingPathComponent("Fixtures/Shaders/Thumbnails")
        for (name, _) in try Self.bundledPresets() {
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent(name + ".jpg").path), "\(name)")
        }
    }

    /// 同梱のプリセットの名前、説明、入力のラベルと選択肢に、App/Shaders.xcstrings の日本語訳があるか。
    @Test func bundledPresetsAreTranslated() throws {
        let catalogURL = Self.repositoryRoot.appendingPathComponent("App/Shaders.xcstrings")
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any]
        let strings = catalog?["strings"] as? [String: Any] ?? [:]
        func japanese(_ key: String) -> String? {
            let entry = strings[key] as? [String: Any]
            let localizations = entry?["localizations"] as? [String: Any]
            let unit = (localizations?["ja"] as? [String: Any])?["stringUnit"] as? [String: Any]
            return unit?["value"] as? String
        }
        for (name, shader) in try Self.bundledPresets() {
            #expect(japanese("preset:" + name) != nil, "name of \(name)")
            #expect(japanese(shader.description) != nil, "description of \(name)")
            for input in shader.inputs {
                #expect(japanese(input.label) != nil, "\(name): \(input.label)")
                for choice in input.choices {
                    #expect(japanese(choice.label) != nil, "\(name): \(choice.label)")
                }
            }
        }
    }

    #if canImport(Metal)
    /// 音声、IMPORTED、頂点シェーダーを使う ISF が Metal でコンパイルできるか。
    @Test func extendedShadersCompileWithMetal() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        for shader in [try ISFShader(source: spectrum), try ISFShader(source: blur, vertexSource: blurVertex)] {
            let library = try device.makeLibrary(source: ISFMetalTranslator.metalSource(for: shader), options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: ISFMetalTranslator.vertexFunctionName)
            descriptor.fragmentFunction = library.makeFunction(name: ISFMetalTranslator.fragmentFunctionName)
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            // 頂点関数の出力とフラグメント関数の入力が合わないと、ここで失敗する
            _ = try device.makeRenderPipelineState(descriptor: descriptor)
        }
    }

    /// 手で試すための見本 (Fixtures/ShaderSamples。.vs と IMPORTED を使う) が Metal でコンパイルできるか。
    @Test func shaderSamplesCompileWithMetal() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let folder = Self.repositoryRoot.appendingPathComponent("Fixtures/ShaderSamples")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "fs" }
        #expect(files.count >= 2)
        for file in files {
            let vertexFile = file.deletingPathExtension().appendingPathExtension("vs")
            let vertexSource = FileManager.default.fileExists(atPath: vertexFile.path) ? try String(contentsOf: vertexFile, encoding: .utf8) : nil
            let shader = try ISFShader(source: try String(contentsOf: file, encoding: .utf8), vertexSource: vertexSource)
            for image in shader.importedImages {
                #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent(image.path).path), "\(image.path)")
            }
            let library = try device.makeLibrary(source: ISFMetalTranslator.metalSource(for: shader), options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: ISFMetalTranslator.vertexFunctionName)
            descriptor.fragmentFunction = library.makeFunction(name: ISFMetalTranslator.fragmentFunctionName)
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            _ = try device.makeRenderPipelineState(descriptor: descriptor)
        }
    }

    /// 同梱のプリセットがすべて Metal でコンパイルできるか (GPU の無い環境では何もしない)。
    @Test func bundledPresetsCompileWithMetal() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        for (name, shader) in try Self.bundledPresets() {
            do {
                let library = try device.makeLibrary(source: ISFMetalTranslator.metalSource(for: shader), options: nil)
                #expect(library.makeFunction(name: ISFMetalTranslator.fragmentFunctionName) != nil, "\(name)")
            } catch {
                Issue.record("\(name): \(error.localizedDescription)")
            }
        }
    }
    #endif
}

@Suite struct ISFAudioTests {
    /// `bin` 番目の周波数ちょうどの正弦波。
    private func sine(bin: Int, amplitude: Float = 1, count: Int = ISFAudio.fftSize) -> [Float] {
        (0..<count).map { amplitude * sin(2 * Float.pi * Float(bin) * Float($0) / Float(ISFAudio.fftSize)) }
    }

    @Test func silenceIsCenteredAndEmpty() {
        let silence = [Float](repeating: 0, count: 4096)
        #expect(ISFAudio.waveform(silence, width: 16) == [Float](repeating: 0.5, count: 16))
        #expect(ISFAudio.spectrum(silence, width: 16) == [Float](repeating: 0, count: 16))
        #expect(ISFAudio.level(silence) == 0)
        // サンプルが足りなくても、前を無音で埋めて決まった数を返す
        #expect(ISFAudio.waveform([], width: 8).count == 8)
        #expect(ISFAudio.spectrum([0.5], width: ISFAudio.spectrumLength).count == ISFAudio.spectrumLength)
    }

    @Test func waveformFollowsTheSamples() {
        let wave = ISFAudio.waveform([Float](repeating: 1, count: 512) + [Float](repeating: -1, count: 512), width: ISFAudio.waveformLength)
        #expect(wave.first == 1)
        #expect(wave.last == 0)
        // 感度を上げると振り切れる (0...1 に収める)
        #expect(ISFAudio.waveform([Float](repeating: 0.5, count: 1024), width: 4, gain: 20) == [1, 1, 1, 1])
    }

    @Test func spectrumPeaksAtTheSineFrequency() {
        // -40 dB なら上限に張り付かないので、ピークの位置を比べられる
        let values = ISFAudio.spectrum(sine(bin: 100, amplitude: 0.01), width: ISFAudio.spectrumLength)
        #expect(values.firstIndex(of: values.max()!) == 100)
        #expect(abs(values[100] - 40.0 / 70) < 0.02)
        // 離れた周波数はほぼ 0 (ハン窓の漏れは近くだけ)
        #expect(values[400] < 0.05)
        // 振幅 1 は 0 dB なので上限 (-10 dB) を超えて 1
        #expect(ISFAudio.spectrum(sine(bin: 100), width: ISFAudio.spectrumLength)[100] == 1)
        // 縮めるときは範囲の中の最大を取るので、ピークが消えない
        let narrow = ISFAudio.spectrum(sine(bin: 100), width: 64)
        #expect(narrow.count == 64)
        #expect(narrow[100 * 64 / ISFAudio.spectrumLength] == 1)
    }

    @Test func gainRaisesQuietSounds() {
        let quiet = sine(bin: 50, amplitude: 0.001)
        let plain = ISFAudio.spectrum(quiet, width: ISFAudio.spectrumLength)[50]
        let boosted = ISFAudio.spectrum(quiet, width: ISFAudio.spectrumLength, gain: 20)[50]
        // -60 dB → 20 / 70、+20 dB で -40 dB → 40 / 70
        #expect(abs(plain - 20.0 / 70) < 0.02)
        #expect(abs(boosted - 40.0 / 70) < 0.02)
        #expect(ISFAudio.level(quiet, gain: 20) > ISFAudio.level(quiet))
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

    @Test func audioInputSettingsRoundTrip() throws {
        let media = MediaSource(name: "Spectrum", kind: .shader(path: "spectrum.fs"), audioInputDeviceUID: "BlackHole2ch_UID", audioInputGain: 12)
        let decoded = try JSONDecoder().decode(MediaSource.self, from: try JSONEncoder().encode(media))
        #expect(decoded == media)
        // 項目の無い古い書類は既定の入力、感度そのまま
        var json = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(media)) as! [String: Any]
        json.removeValue(forKey: "audioInputDeviceUID")
        json.removeValue(forKey: "audioInputGain")
        let old = try JSONDecoder().decode(MediaSource.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(old.audioInputDeviceUID == nil)
        #expect(old.audioInputGain == 0)
    }
}
