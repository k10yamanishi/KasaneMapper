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
                                constant QuadVertex *vertices [[buffer(0)]]) {
    QuadVertex v = vertices[vid];
    QuadVaryings out;
    out.position = float4(v.position, 0.0, 1.0);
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
