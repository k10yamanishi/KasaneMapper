#include <metal_stdlib>
using namespace metal;

// MARK: - Surface (透視ワープ)

struct QuadVertex {
    float2 position;    // NDC
    float3 texcoord;    // 同次テクスチャ座標 (u*w, v*w, w)
    float3 paramcoord;  // 面のパラメータ座標 (同次)。マスクの参照に使う
};

struct QuadVaryings {
    float4 position [[position]];
    float3 texcoord;
    float3 paramcoord;
};

/// 出力 NDC をビューに置く変換。エディタではプレビュー枠への縮小とズーム / パン、出力ウィンドウでは恒等。Swift 側の StageTransform と同じレイアウト。
struct StageTransform {
    float2 scale;
    float2 offset;
};

vertex QuadVaryings quad_vertex(uint vid [[vertex_id]],
                                constant QuadVertex *vertices [[buffer(0)]],
                                constant StageTransform &stage [[buffer(1)]]) {
    QuadVertex v = vertices[vid];
    QuadVaryings out;
    out.position = float4(v.position * stage.scale + stage.offset, 0.0, 1.0);
    out.texcoord = v.texcoord;
    out.paramcoord = v.paramcoord;
    return out;
}

/// 面ごとの見た目。Swift 側の SurfaceParams と同じレイアウト (float × 10 + int = 44 bytes)。
struct SurfaceParams {
    float opacity;
    float brightness;   // -1...1
    float contrast;     // 0...2
    float saturation;   // 0...2
    float gamma;        // 0.2...5
    float hue;          // 回転 (ラジアン)
    float fadeLeft;     // 縁のフェード幅 (パラメータ座標の比率)。0 なら無し
    float fadeRight;
    float fadeTop;
    float fadeBottom;
    int clipShape;      // 0 = 四角のまま, 1 = 三角, 2 = 楕円, 3 = 六角形
};

/// 四隅の枠の内側を図形で切り抜く係数 (縁はアンチエイリアス)。パラメータ座標は左上原点。
static float clip_coverage(float2 pv, int kind) {
    if (kind == 0) return 1.0;
    float f;
    if (kind == 1) {
        f = pv.y - abs(pv.x * 2.0 - 1.0);              // 上の中央が頂点、下辺が底
    } else if (kind == 2) {
        f = 1.0 - length((pv - 0.5) * 2.0);            // 枠に内接する楕円
    } else {
        float x = abs(pv.x * 2.0 - 1.0);
        f = (0.5 - 0.25 * x) - abs(pv.y - 0.5);        // 上下が尖った六角形
    }
    float aa = fwidth(f) * 0.8;
    return smoothstep(-aa, aa, f);
}

/// 面の縁をなだらかに透明にする係数。パラメータ座標 (0...1) で左上が原点。
static float edge_fade(float2 pv, constant SurfaceParams &params) {
    float f = 1.0;
    if (params.fadeLeft > 0.0)   f *= smoothstep(0.0, params.fadeLeft, pv.x);
    if (params.fadeRight > 0.0)  f *= smoothstep(0.0, params.fadeRight, 1.0 - pv.x);
    if (params.fadeTop > 0.0)    f *= smoothstep(0.0, params.fadeTop, pv.y);
    if (params.fadeBottom > 0.0) f *= smoothstep(0.0, params.fadeBottom, 1.0 - pv.y);
    return f;
}

static float3 adjust_color(float3 rgb, constant SurfaceParams &params) {
    rgb = (rgb - 0.5) * params.contrast + 0.5 + params.brightness;

    float luma = dot(rgb, float3(0.299, 0.587, 0.114));
    rgb = mix(float3(luma), rgb, params.saturation);

    if (params.hue != 0.0) {
        // YIQ 空間で色相を回す
        float3x3 toYIQ = float3x3(float3(0.299, 0.596, 0.211),
                                  float3(0.587, -0.274, -0.523),
                                  float3(0.114, -0.322, 0.312));
        float3x3 fromYIQ = float3x3(float3(1.0, 1.0, 1.0),
                                    float3(0.956, -0.272, -1.106),
                                    float3(0.621, -0.647, 1.703));
        float3 yiq = toYIQ * rgb;
        float c = cos(params.hue), s = sin(params.hue);
        float2 iq = float2(yiq.y * c - yiq.z * s, yiq.y * s + yiq.z * c);
        rgb = fromYIQ * float3(yiq.x, iq);
    }

    rgb = pow(max(rgb, 0.0), float3(1.0 / params.gamma));
    return clamp(rgb, 0.0, 1.0);
}

fragment float4 quad_fragment(QuadVaryings in [[stage_in]],
                              texture2d<float> source [[texture(0)]],
                              texture2d<float> mask [[texture(1)]],
                              sampler smp [[sampler(0)]],
                              constant SurfaceParams &params [[buffer(0)]]) {
    // w で割ることで射影的に正しい UV になる。
    float2 uv = in.texcoord.xy / in.texcoord.z;
    float2 pv = in.paramcoord.xy / in.paramcoord.z;
    float4 color = source.sample(smp, uv);
    float alpha = color.a * params.opacity * mask.sample(smp, pv).r * edge_fade(pv, params) * clip_coverage(pv, params.clipShape);
    float3 rgb = adjust_color(color.rgb, params);
    // ブレンドモードのために α を掛けた色 (premultiplied) で返す
    return float4(rgb * alpha, alpha);
}

// MARK: - Overlay (アウトラインとハンドル)

struct OverlayVertex {
    float2 position;
    float4 color;
};

struct OverlayVaryings {
    float4 position [[position]];
    float4 color;
    float pointSize [[point_size]];
};

vertex OverlayVaryings overlay_vertex(uint vid [[vertex_id]],
                                      constant OverlayVertex *vertices [[buffer(0)]],
                                      constant float &pointSize [[buffer(1)]]) {
    OverlayVertex v = vertices[vid];
    OverlayVaryings out;
    out.position = float4(v.position, 0.0, 1.0);
    out.color = v.color;
    out.pointSize = pointSize;
    return out;
}

fragment float4 overlay_fragment(OverlayVaryings in [[stage_in]]) {
    return in.color;
}

// MARK: - Mask (パラメータ空間のカバレッジを GPU で塗る)

// 多角形の頂点。パラメータ空間 (0...1、v は下向き) を NDC に直したもの
vertex float4 mask_polygon_vertex(uint vid [[vertex_id]],
                                  constant float2 *vertices [[buffer(0)]]) {
    return float4(vertices[vid], 0.0, 1.0);
}

fragment float4 mask_fill_fragment() {
    return float4(1.0);
}

struct MaskQuadVaryings {
    float4 position [[position]];
    float2 uv;
};

// MARK: - Generator (内蔵の生成素材)

/// Swift 側の GeneratorParams と同じレイアウト。
struct GeneratorParams {
    float time;
    int kind;
    float2 size;
};

static float3 hsv_to_rgb(float3 c) {
    float3 p = abs(fract(c.xxx + float3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
    return c.z * mix(float3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

static float hash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

fragment float4 generator_fragment(MaskQuadVaryings in [[stage_in]],
                                   constant GeneratorParams &p [[buffer(0)]]) {
    float2 uv = in.uv;
    switch (p.kind) {
    case 0: return float4(1.0, 1.0, 1.0, 1.0);
    case 1: return float4(1.0, 0.1, 0.1, 1.0);
    case 2: return float4(0.1, 1.0, 0.2, 1.0);
    case 3: return float4(0.15, 0.3, 1.0, 1.0);
    case 4: {
        float h = fract(uv.x * 0.8 + uv.y * 0.2 + p.time * 0.04);
        return float4(hsv_to_rgb(float3(h, 0.85, 1.0)), 1.0);
    }
    case 5: {
        float v = fract((uv.x + uv.y) * 6.0 - p.time * 0.6);
        float c = v < 0.5 ? 1.0 : 0.12;
        return float4(c, c, c, 1.0);
    }
    case 8: return float4(0.0, 0.0, 0.0, 1.0);
    case 6: {
        float2 cell = floor(uv * p.size / 6.0);
        float n = hash21(cell + floor(p.time * 12.0) * 17.0);
        return float4(n, n, n, 1.0);
    }
    default: {
        float2 g = abs(fract(uv * 16.0) - 0.5);
        float line = step(0.47, max(g.x, g.y)) * 0.75;
        float2 c = abs(uv - 0.5);
        float cross = step(min(c.x, c.y), 0.004);
        float v = max(line, cross);
        return float4(v, v, v, 1.0);
    }
    }
}

// 全面を覆う三角形ストリップ
vertex MaskQuadVaryings mask_quad_vertex(uint vid [[vertex_id]]) {
    const float2 positions[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    float2 p = positions[vid];
    MaskQuadVaryings out;
    out.position = float4(p, 0.0, 1.0);
    out.uv = float2((p.x + 1.0) * 0.5, 1.0 - (p.y + 1.0) * 0.5);
    return out;
}

fragment float4 mask_composite_fragment(MaskQuadVaryings in [[stage_in]],
                                        texture2d<float> layer [[texture(0)]],
                                        sampler smp [[sampler(0)]]) {
    return float4(layer.sample(smp, in.uv).r);
}

// MARK: - Edge blend (出力の縁をなだらかに暗くする)

struct EdgeBlendParams {
    float left, right, top, bottom;  // 幅の比率 (0 なら無し)
    float gamma;
    float power;
    float2 scale;                    // エディタのプレビュー枠に縮めるための係数 (StageTransform と同じ)
    float2 offset;
    float brightness;                // 出力全体の明るさ (0...1)
};

struct EdgeBlendVaryings {
    float4 position [[position]];
    float2 uv;                       // 出力の左上が (0, 0)
};

vertex EdgeBlendVaryings edge_blend_vertex(uint vid [[vertex_id]],
                                           constant EdgeBlendParams &params [[buffer(0)]]) {
    const float2 positions[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    float2 p = positions[vid];
    EdgeBlendVaryings out;
    out.position = float4(p * params.scale + params.offset, 0.0, 1.0);
    out.uv = float2((p.x + 1.0) * 0.5, 1.0 - (p.y + 1.0) * 0.5);
    return out;
}

// Bourke のカーブ: 0.5 を境にした S 字をガンマで持ち上げる
static float edge_ramp(float t, float power, float gamma) {
    t = clamp(t, 0.0, 1.0);
    float f = t < 0.5 ? 0.5 * pow(2.0 * t, power) : 1.0 - 0.5 * pow(2.0 * (1.0 - t), power);
    return pow(f, 1.0 / gamma);
}

fragment float4 edge_blend_fragment(EdgeBlendVaryings in [[stage_in]],
                                    constant EdgeBlendParams &params [[buffer(0)]]) {
    float factor = 1.0;
    if (params.left > 0.0)   factor *= edge_ramp(in.uv.x / params.left, params.power, params.gamma);
    if (params.right > 0.0)  factor *= edge_ramp((1.0 - in.uv.x) / params.right, params.power, params.gamma);
    if (params.top > 0.0)    factor *= edge_ramp(in.uv.y / params.top, params.power, params.gamma);
    if (params.bottom > 0.0) factor *= edge_ramp((1.0 - in.uv.y) / params.bottom, params.power, params.gamma);
    factor *= params.brightness;
    return float4(factor, factor, factor, 1.0);
}

// MARK: - HAP Q (YCoCg DXT5 → RGBA)

fragment float4 hap_ycocg_fragment(MaskQuadVaryings in [[stage_in]],
                                   texture2d<float> ycocg [[texture(0)]],
                                   texture2d<float> alphaPlane [[texture(1)]],
                                   sampler smp [[sampler(0)]],
                                   constant float &hasAlpha [[buffer(0)]]) {
    float4 t = ycocg.sample(smp, in.uv);
    const float offset = 0.50196078431373; // 128 / 255
    float scale = (t.b * (255.0 / 8.0)) + 1.0;
    float co = (t.r - offset) / scale;
    float cg = (t.g - offset) / scale;
    float y = t.a;
    float3 rgb = float3(y + co - cg, y + cg, y - co - cg);
    float a = hasAlpha > 0.5 ? alphaPlane.sample(smp, in.uv).r : 1.0;
    return float4(clamp(rgb, 0.0, 1.0), a);
}
