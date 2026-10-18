/*{
    "DESCRIPTION": "Soft clouds or smoke drifting by. Choose two colors for the dark and light parts.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "scale", "LABEL": "Scale", "TYPE": "float", "DEFAULT": 3.0, "MIN": 0.5, "MAX": 12.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.15, "MIN": 0.0, "MAX": 2.0 },
        { "NAME": "contrast", "LABEL": "Contrast", "TYPE": "float", "DEFAULT": 1.4, "MIN": 0.5, "MAX": 4.0 },
        { "NAME": "colorA", "LABEL": "Dark Color", "TYPE": "color", "DEFAULT": [0.05, 0.08, 0.2, 1.0] },
        { "NAME": "colorB", "LABEL": "Light Color", "TYPE": "color", "DEFAULT": [0.85, 0.9, 1.0, 1.0] }
    ]
}*/

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
    float v = 0.0;
    float amplitude = 0.5;
    for (int i = 0; i < 6; i++) {
        v += amplitude * valueNoise(p);
        p = p * 2.03 + vec2(1.7, 9.2);
        amplitude *= 0.5;
    }
    return v;
}

void main() {
    vec2 p = isf_FragNormCoord * vec2(RENDERSIZE.x / RENDERSIZE.y, 1.0) * scale;
    float t = TIME * speed;
    // 座標をノイズでゆがめてから、もう一度ノイズを取る (渦を巻いたような形になる)
    vec2 warp = vec2(fbm(p + vec2(t, 0.0)), fbm(p + vec2(5.2, 1.3) - vec2(0.0, t * 0.7)));
    float v = fbm(p + 2.0 * warp + vec2(t * 0.5, 0.0));
    v = clamp((v - 0.5) * contrast + 0.5, 0.0, 1.0);
    gl_FragColor = vec4(mix(colorA.rgb, colorB.rgb, v), 1.0);
}
