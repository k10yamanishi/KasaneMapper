import Foundation

/// ISF の GLSL を、そのまま Metal (MSL) のソースとして実行時にコンパイルできる形に包む。
///
/// GLSL の文を書き換えるのではなく、型名や関数名の違いをマクロと補助関数で埋め、
/// シェーダー全体を 1 つの struct の中に入れる。ISF の大域変数 (TIME、RENDERSIZE、入力など) は struct のメンバーになり、
/// 関数はメンバー関数になるので、GLSL と同じように大域変数を参照できる。
///
/// 画像 (画像の入力とパスの描き先) は `ISFImage` (テクスチャと大きさ) のメンバーになり、`IMG_NORM_PIXEL` などのマクロで読む。
/// テクスチャの番号は `ISFShader.imageNames` の順。ISF の座標は左下原点、テクスチャは左上原点なので、読むときに上下を反転する。
/// 複数パスは同じ関数を `PASSINDEX` を変えて描く。
public enum ISFMetalTranslator {
    /// 生成するフラグメント関数とバーテックス関数の名前。
    public static let vertexFunctionName = "isf_vertex"
    public static let fragmentFunctionName = "isf_fragment"

    /// Metal 側のフレーム情報 (`ISFFrame`) と同じ並び。Swift から渡すときに使う。
    public static let frameLayoutDescription = "float time, float timeDelta, float2 size, int frameIndex, int passIndex"

    public static func metalSource(for shader: ISFShader) -> String {
        var members: [String] = []
        var assignments: [String] = []
        var offset = 0
        for input in shader.inputs {
            let name = input.name
            switch input.kind {
            case .image:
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
        // ISF の座標は左下原点、テクスチャは左上原点
        static inline float4 isf_norm_pixel(ISFImage image, float2 coord) { return image.tex.sample(isf_sampler, float2(coord.x, 1.0 - coord.y)); }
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
        };

        struct ISFVaryings {
            float4 position [[position]];
            float2 uv;
        };

        struct ISFShader {
            float TIME = 0;
            float TIMEDELTA = 0;
            float2 RENDERSIZE = float2(1, 1);
            int FRAMEINDEX = 0;
            int PASSINDEX = 0;
            float4 DATE = float4(0);
            float2 isf_FragNormCoord = float2(0);
            float4 gl_FragCoord = float4(0);
            float4 gl_FragColor = float4(0);
        \(members.map { "    " + $0 }.joined(separator: "\n"))

        // MARK: ISF の本体
        \(cleanedBody(shader.body))
        };

        vertex ISFVaryings \(vertexFunctionName)(uint vid [[vertex_id]]) {
            const float2 positions[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
            float2 p = positions[vid];
            ISFVaryings out;
            out.position = float4(p, 0.0, 1.0);
            out.uv = float2((p.x + 1.0) * 0.5, 1.0 - (p.y + 1.0) * 0.5);
            return out;
        }

        fragment float4 \(fragmentFunctionName)(\((["ISFVaryings vin [[stage_in]]", "constant ISFFrame &frame [[buffer(0)]]", "constant float *values [[buffer(1)]]"] + textureArguments).joined(separator: ",\n                             "))) {
            ISFShader s;
            s.TIME = frame.time;
            s.TIMEDELTA = frame.timeDelta;
            s.RENDERSIZE = frame.size;
            s.FRAMEINDEX = frame.frameIndex;
            s.PASSINDEX = frame.passIndex;
            // ISF は左下原点
            s.isf_FragNormCoord = float2(vin.uv.x, 1.0 - vin.uv.y);
            s.gl_FragCoord = float4(vin.position.x, frame.size.y - vin.position.y, 0.0, 1.0);
        \(assignments.map { "    " + $0 }.joined(separator: "\n"))
            s.isf_main();
            // 8 ビットの描き先は書き込むときに 0...1 に収まる。浮動小数のバッファ (FLOAT) には範囲の外の値も残す
            return s.gl_FragColor;
        }
        """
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
