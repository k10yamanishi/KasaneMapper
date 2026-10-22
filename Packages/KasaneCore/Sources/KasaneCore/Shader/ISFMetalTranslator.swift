import Foundation

/// ISF の GLSL を、そのまま Metal (MSL) のソースとして実行時にコンパイルできる形に包む。
///
/// GLSL の文を書き換えるのではなく、型名や関数名の違いをマクロと補助関数で埋め、
/// シェーダー全体を 1 つの struct の中に入れる。ISF の大域変数 (TIME、RENDERSIZE、入力など) は struct のメンバーになり、
/// 関数はメンバー関数になるので、GLSL と同じように大域変数を参照できる。
///
/// 画像 (画像と音声の入力、`IMPORTED`、パスの描き先) は `ISFImage` (テクスチャと大きさ) のメンバーになり、`IMG_NORM_PIXEL` などのマクロで読む。
/// テクスチャの番号は `ISFShader.imageNames` の順。ISF の座標は左下原点、テクスチャは左上原点なので、読むときに上下を反転する。
/// 複数パスは同じ関数を `PASSINDEX` を変えて描く。
///
/// 頂点シェーダー (.vs) があれば、同じように別の struct (`ISFVertexShader`) に包む。`varying` の変数は両方の struct のメンバーになるので、
/// 頂点関数で .vs の値を `ISFVaryings` に写し、フラグメント関数で .fs のメンバーへ戻す。配列の `varying` は要素ごとに写す。
public enum ISFMetalTranslator {
    /// 生成するフラグメント関数とバーテックス関数の名前。
    public static let vertexFunctionName = "isf_vertex"
    public static let fragmentFunctionName = "isf_fragment"

    /// Metal 側のフレーム情報 (`ISFFrame`) と同じ並び。Swift から渡すときに使う。頂点関数にもフラグメント関数にも、
    /// バッファ 0 にフレーム情報、1 に入力の値、テクスチャ 0 から `imageNames` の順に画像を渡す。
    public static let frameLayoutDescription = "float time, float timeDelta, float2 size, int frameIndex, int passIndex, float4 date"

    /// `varying` の宣言 1 つ分。`count` は配列の要素数 (配列でなければ nil)。
    struct Varying: Equatable {
        var type: String
        var name: String
        var count: Int?
    }

    public static func metalSource(for shader: ISFShader) -> String {
        var members: [String] = []
        var assignments: [String] = []
        var offset = 0
        for input in shader.inputs {
            let name = input.name
            switch input.kind {
            case .image, .audio, .audioFFT:
                // テクスチャは下でまとめて渡す
                break
            case .float:
                members.append("float \(name) = \(literal(input.defaultValue[0]));")
                assignments.append("s.\(name) = values[\(offset)];")
            case .bool, .event:
                members.append("bool \(name) = \(input.defaultValue[0] > 0.5 ? "true" : "false");")
                assignments.append("s.\(name) = values[\(offset)] > 0.5;")
            case .long:
                members.append("int \(name) = \(Int(input.defaultValue[0]));")
                assignments.append("s.\(name) = int(round(values[\(offset)]));")
            case .color:
                let v = input.defaultValue.prefix(4).map(literal).joined(separator: ", ")
                members.append("float4 \(name) = float4(\(v));")
                assignments.append("s.\(name) = float4(values[\(offset)], values[\(offset + 1)], values[\(offset + 2)], values[\(offset + 3)]);")
            case .point2D:
                let v = input.defaultValue.prefix(2).map(literal).joined(separator: ", ")
                members.append("float2 \(name) = float2(\(v));")
                assignments.append("s.\(name) = float2(values[\(offset)], values[\(offset + 1)]);")
            }
            offset += input.componentCount
        }

        var textureArguments: [String] = []
        for (index, name) in shader.imageNames.enumerated() {
            members.append("ISFImage \(name);")
            textureArguments.append("texture2d<float> isf_tex\(index) [[texture(\(index))]]")
            assignments.append("s.\(name) = isf_image(isf_tex\(index));")
        }
        let frameAssignments = [
            "s.TIME = frame.time;",
            "s.TIMEDELTA = frame.timeDelta;",
            "s.RENDERSIZE = frame.size;",
            "s.FRAMEINDEX = frame.frameIndex;",
            "s.PASSINDEX = frame.passIndex;",
            "s.DATE = frame.date;",
        ]
        let arguments = ["constant ISFFrame &frame [[buffer(0)]]", "constant float *values [[buffer(1)]]"] + textureArguments
        let uniformMembers = members.map { "    " + $0 }.joined(separator: "\n")
        let setup = (frameAssignments + assignments).map { "    " + $0 }.joined(separator: "\n")

        // .vs が書いて .fs が読む varying。.vs にしか無いものは写すだけで使わない
        let vertexVaryings = shader.vertexBody.map(varyings(in:)) ?? []
        let fragmentVaryingNames = Set(varyings(in: shader.body).map(\.name))
        let varyingMembers = vertexVaryings.flatMap { varying in
            elements(of: varying).map { "    \(varying.type) \($0.member);" }
        }
        let vertexCopies = vertexVaryings.flatMap { varying in
            elements(of: varying).map { "    out.\($0.member) = s.\($0.expression);" }
        }
        let fragmentCopies = vertexVaryings.filter { fragmentVaryingNames.contains($0.name) }.flatMap { varying in
            elements(of: varying).map { "    s.\($0.expression) = vin.\($0.member);" }
        }

        return """
        #include <metal_stdlib>
        using namespace metal;
        #pragma clang diagnostic ignored "-Wunused-function"
        #pragma clang diagnostic ignored "-Wunused-variable"

        // MARK: GLSL との違いを埋める補助関数 (マクロより先に定義する)
        static inline float isf_mod(float x, float y) { return x - y * floor(x / y); }
        static inline float2 isf_mod(float2 x, float y) { return x - y * floor(x / y); }
        static inline float3 isf_mod(float3 x, float y) { return x - y * floor(x / y); }
        static inline float4 isf_mod(float4 x, float y) { return x - y * floor(x / y); }
        static inline float2 isf_mod(float2 x, float2 y) { return x - y * floor(x / y); }
        static inline float3 isf_mod(float3 x, float3 y) { return x - y * floor(x / y); }
        static inline float4 isf_mod(float4 x, float4 y) { return x - y * floor(x / y); }
        static inline float isf_atan(float y, float x) { return atan2(y, x); }
        static inline float2 isf_atan(float2 y, float2 x) { return atan2(y, x); }
        static inline float3 isf_atan(float3 y, float3 x) { return atan2(y, x); }
        static inline float isf_atan(float x) { return atan(x); }
        static inline float2 isf_atan(float2 x) { return atan(x); }
        static inline float3 isf_atan(float3 x) { return atan(x); }
        template <typename T> static inline T isf_radians(T x) { return x * (M_PI_F / 180.0); }
        template <typename T> static inline T isf_degrees(T x) { return x * (180.0 / M_PI_F); }

        // MARK: 画像 (入力の素材とパスの描き先)
        constexpr sampler isf_sampler(filter::linear, address::clamp_to_edge);
        struct ISFImage {
            texture2d<float> tex;
            float2 size;
        };
        static inline ISFImage isf_image(texture2d<float> tex) {
            ISFImage image;
            image.tex = tex;
            image.size = float2(tex.get_width(), tex.get_height());
            return image;
        }
        // ISF の座標は左下原点、テクスチャは左上原点。頂点シェーダーからも読めるよう LOD は 0 に決める (ミップマップは作らない)
        static inline float4 isf_norm_pixel(ISFImage image, float2 coord) { return image.tex.sample(isf_sampler, float2(coord.x, 1.0 - coord.y), level(0)); }
        static inline float4 isf_pixel(ISFImage image, float2 coord) { return isf_norm_pixel(image, coord / image.size); }
        static inline float4 texture2D(ISFImage image, float2 coord) { return isf_norm_pixel(image, coord); }
        static inline float4 texture2D(ISFImage image, float2 coord, float bias) { return isf_norm_pixel(image, coord); }
        static inline float4 texture2DRect(ISFImage image, float2 coord) { return isf_pixel(image, coord); }
        #define IMG_NORM_PIXEL(image, coord) isf_norm_pixel(image, coord)
        #define IMG_PIXEL(image, coord) isf_pixel(image, coord)
        // 素材の大きさが出力と違っても全体に引き伸ばす (ISF の参照実装と同じ)
        #define IMG_THIS_NORM_PIXEL(image) isf_norm_pixel(image, isf_FragNormCoord)
        #define IMG_THIS_PIXEL(image) isf_norm_pixel(image, isf_FragNormCoord)
        #define IMG_SIZE(image) (image.size)
        #define sampler2D ISFImage
        #define sampler2DRect ISFImage
        #define vv_FragNormCoord isf_FragNormCoord

        #define vec2 float2
        #define vec3 float3
        #define vec4 float4
        #define ivec2 int2
        #define ivec3 int3
        #define ivec4 int4
        #define bvec2 bool2
        #define bvec3 bool3
        #define bvec4 bool4
        #define mat2 float2x2
        #define mat3 float3x3
        #define mat4 float4x4
        #define mod isf_mod
        #define atan isf_atan
        #define radians isf_radians
        #define degrees isf_degrees
        #define inversesqrt rsqrt
        #define dFdx dfdx
        #define dFdy dfdy
        #define lowp
        #define mediump
        #define highp
        #define precision
        #define uniform
        #define varying
        #define main isf_main
        // GLSL の引数の修飾子 `in` (値渡し) は C++ に無いので消す
        #define in

        struct ISFFrame {
            float time;
            float timeDelta;
            float2 size;
            int frameIndex;
            int passIndex;
            float4 date;
        };

        struct ISFVaryings {
            float4 position [[position]];
            // ISF の isf_FragNormCoord (左下原点の 0...1)
            float2 isf_normCoord;
        \(varyingMembers.joined(separator: "\n"))
        };

        struct ISFShader {
        \(commonMembers)
        \(uniformMembers)

        // MARK: ISF の本体
        \(cleanedBody(shader.body))
        };

        \(shader.vertexBody.map { vertexStage(body: $0, uniformMembers: uniformMembers, arguments: arguments, setup: setup, copies: vertexCopies) } ?? defaultVertexStage)

        fragment float4 \(fragmentFunctionName)(\((["ISFVaryings vin [[stage_in]]"] + arguments).joined(separator: ",\n                             "))) {
            ISFShader s;
        \(setup)
            s.isf_FragNormCoord = vin.isf_normCoord;
            // ISF は左下原点
            s.gl_FragCoord = float4(vin.position.x, frame.size.y - vin.position.y, 0.0, 1.0);
        \(fragmentCopies.joined(separator: "\n"))
            s.isf_main();
            // 8 ビットの描き先は書き込むときに 0...1 に収まる。浮動小数のバッファ (FLOAT) には範囲の外の値も残す
            return s.gl_FragColor;
        }
        """
    }

    /// 両方の struct に置く ISF の大域変数。
    private static let commonMembers = """
            float TIME = 0;
            float TIMEDELTA = 0;
            float2 RENDERSIZE = float2(1, 1);
            int FRAMEINDEX = 0;
            int PASSINDEX = 0;
            float4 DATE = float4(0);
            float2 isf_FragNormCoord = float2(0);
            float4 gl_FragCoord = float4(0);
            float4 gl_FragColor = float4(0);
        """

    /// .vs が無いときの頂点関数。出力全面の四角形 (三角形の帯) を描く。
    private static let defaultVertexStage = """
        vertex ISFVaryings \(vertexFunctionName)(uint vid [[vertex_id]]) {
            const float2 positions[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
            float2 p = positions[vid];
            ISFVaryings out;
            out.position = float4(p, 0.0, 1.0);
            out.isf_normCoord = (p + 1.0) * 0.5;
            return out;
        }
        """

    /// .vs を包んだ struct と頂点関数。`isf_vertShaderInit()` が位置と `isf_FragNormCoord` を決め、.vs が varying を書く。
    private static func vertexStage(body: String, uniformMembers: String, arguments: [String], setup: String, copies: [String]) -> String {
        """
        struct ISFVertexShader {
        \(commonMembers)
            float4 gl_Position = float4(0);
            // 四角形の頂点 (-1...1)。isf_vertShaderInit() が gl_Position に入れる
            float4 isf_VertPos = float4(0);
        \(uniformMembers)

            void isf_vertShaderInit() {
                gl_Position = isf_VertPos;
                isf_FragNormCoord = (gl_Position.xy + 1.0) * 0.5;
            }
            // ISF 1 の名前
            void vv_vertShaderInit() { isf_vertShaderInit(); }

        // MARK: 頂点シェーダー (.vs) の本体
        \(cleanedBody(body))
        };

        vertex ISFVaryings \(vertexFunctionName)(\((["uint vid [[vertex_id]]"] + arguments).joined(separator: ",\n                             "))) {
            const float2 positions[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
            ISFVertexShader s;
        \(setup)
            s.isf_VertPos = float4(positions[vid], 0.0, 1.0);
            s.isf_main();
            ISFVaryings out;
            out.position = s.gl_Position;
            out.isf_normCoord = s.isf_FragNormCoord;
        \(copies.joined(separator: "\n"))
            return out;
        }
        """
    }

    /// GLSL の `varying` の宣言を拾う (コメントの中は除く)。`varying vec2 a, b[3];` のような並びも読む。
    /// 要素数が数字でない配列は写せないので除く。
    static func varyings(in body: String) -> [Varying] {
        let code = withoutComments(body)
        guard let pattern = try? NSRegularExpression(
            pattern: #"\bvarying\s+(?:(?:highp|mediump|lowp|flat|smooth|noperspective)\s+)*(\w+)\s+([^;]+);"#
        ) else { return [] }
        var result: [Varying] = []
        for match in pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            guard let typeRange = Range(match.range(at: 1), in: code), let namesRange = Range(match.range(at: 2), in: code) else { continue }
            let type = String(code[typeRange])
            for declaration in code[namesRange].split(separator: ",") {
                let parts = declaration.split(separator: "[", maxSplits: 1)
                let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { continue }
                var count: Int?
                if parts.count == 2 {
                    guard let size = Int(parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "] \t\n"))), size > 0 else { continue }
                    count = size
                }
                if !result.contains(where: { $0.name == name }) {
                    result.append(Varying(type: type, name: name, count: count))
                }
            }
        }
        return result
    }

    /// varying を写すときの要素 (`ISFVaryings` のメンバー名と、struct の中での書き方)。
    private static func elements(of varying: Varying) -> [(member: String, expression: String)] {
        guard let count = varying.count else { return [("isf_v_\(varying.name)", varying.name)] }
        return (0..<count).map { ("isf_v_\(varying.name)_\($0)", "\(varying.name)[\($0)]") }
    }

    /// `//` と `/* */` のコメントを空白にする。
    private static func withoutComments(_ code: String) -> String {
        var result = ""
        var index = code.startIndex
        while index < code.endIndex {
            let rest = code[index...]
            if rest.hasPrefix("//") {
                index = code[index...].firstIndex(of: "\n") ?? code.endIndex
            } else if rest.hasPrefix("/*") {
                let end = code.range(of: "*/", range: code.index(index, offsetBy: 2)..<code.endIndex)?.upperBound ?? code.endIndex
                result.append(" ")
                index = end
            } else {
                result.append(code[index])
                index = code.index(after: index)
            }
        }
        return result
    }

    /// `#version` と `precision` の行を消す (struct の中では使えない)。
    static func cleanedBody(_ body: String) -> String {
        body.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#version") || trimmed.hasPrefix("precision ") {
                return "// " + line
            }
            return String(line)
        }.joined(separator: "\n")
    }

    private static func literal(_ value: Double) -> String {
        let text = String(value)
        return text.contains(".") || text.contains("e") ? text : text + ".0"
    }
}
