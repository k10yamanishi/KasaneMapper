/*{
    "DESCRIPTION": "Flames rising from the bottom of the surface.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.0, "MAX": 4.0 },
        { "NAME": "height", "LABEL": "Height", "TYPE": "float", "DEFAULT": 0.9, "MIN": 0.1, "MAX": 1.5 },
        { "NAME": "scale", "LABEL": "Scale", "TYPE": "float", "DEFAULT": 4.0, "MIN": 1.0, "MAX": 12.0 },
        { "NAME": "intensity", "LABEL": "Intensity", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.2, "MAX": 2.0 },
        { "NAME": "blue", "LABEL": "Blue Flame", "TYPE": "bool", "DEFAULT": false }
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
    for (int i = 0; i < 5; i++) {
        v += amplitude * valueNoise(p);
        p = p * 2.1 + vec2(3.1, 1.7);
        amplitude *= 0.5;
    }
    return v;
}

void main() {
    vec2 uv = isf_FragNormCoord;
    vec2 p = vec2(uv.x * RENDERSIZE.x / RENDERSIZE.y, uv.y) * scale;
    float t = TIME * speed;
    // 上へ流れるノイズ。下ほど強く、上に行くほど細る
    float n = fbm(p - vec2(0.0, t * 1.5));
    n = fbm(p + vec2(n * 1.5, 0.0) - vec2(0.0, t * 2.0));
    float flame = n * (1.3 - uv.y / height) * 1.6 - 0.35;
    flame = clamp(flame * intensity, 0.0, 1.0);
    vec3 col = blue
        ? vec3(flame * flame * 0.6, flame * flame * 0.9, flame * 1.5)
        : vec3(flame * 1.5, flame * flame * 1.1, flame * flame * flame * flame * 0.8);
    gl_FragColor = vec4(min(col, vec3(1.0)), 1.0);
}
