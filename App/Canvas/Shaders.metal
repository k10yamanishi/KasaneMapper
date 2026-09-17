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

vertex QuadVaryings quad_vertex(uint vid [[vertex_id]],
                                constant QuadVertex *vertices [[buffer(0)]],
                                constant float2 &scale [[buffer(1)]]) {
    QuadVertex v = vertices[vid];
    QuadVaryings out;
    // scale はエディタのプレビュー枠に縮めるための係数。出力ウィンドウでは (1, 1)
    out.position = float4(v.position * scale, 0.0, 1.0);
    out.texcoord = v.texcoord;
    out.paramcoord = v.paramcoord;
    return out;
}

fragment float4 quad_fragment(QuadVaryings in [[stage_in]],
                              texture2d<float> source [[texture(0)]],
                              texture2d<float> mask [[texture(1)]],
                              sampler smp [[sampler(0)]],
                              constant float &opacity [[buffer(0)]]) {
    // w で割ることで射影的に正しい UV になる。
    float2 uv = in.texcoord.xy / in.texcoord.z;
    float2 pv = in.paramcoord.xy / in.paramcoord.z;
    float4 color = source.sample(smp, uv);
    color.a *= opacity * mask.sample(smp, pv).r;
    return color;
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
