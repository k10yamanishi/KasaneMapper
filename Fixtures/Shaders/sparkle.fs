/*{
    "DESCRIPTION": "Points of light that twinkle at random, like glitter or a night sky.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "cells", "LABEL": "Amount", "TYPE": "float", "DEFAULT": 18.0, "MIN": 4.0, "MAX": 80.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.1, "MAX": 5.0 },
        { "NAME": "sparkleSize", "LABEL": "Size", "TYPE": "float", "DEFAULT": 0.8, "MIN": 0.1, "MAX": 1.5 },
        { "NAME": "sparkleColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [1.0, 0.9, 0.6, 1.0] },
        { "NAME": "background", "LABEL": "Background", "TYPE": "color", "DEFAULT": [0.0, 0.0, 0.05, 1.0] }
    ]
}*/

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

void main() {
    vec2 q = isf_FragNormCoord * vec2(RENDERSIZE.x / RENDERSIZE.y, 1.0) * cells;
    vec3 col = background.rgb;
    // 隣のセルの光も足す (十字の光がセルの外まで伸びるので)
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 id = floor(q) + vec2(float(x), float(y));
            vec2 center = id + 0.2 + 0.6 * hash22(id);
            vec2 d = q - center;
            float r = hash21(id);
            float twinkle = pow(max(sin(TIME * speed * (1.0 + 2.0 * r) + r * 40.0), 0.0), 12.0);
            float s = sparkleSize * 0.15;
            float core = s * s / max(dot(d, d), 0.0001);
            float cross = exp(-abs(d.x) * 30.0 / sparkleSize) * exp(-abs(d.y) * 3.0 / sparkleSize)
                        + exp(-abs(d.y) * 30.0 / sparkleSize) * exp(-abs(d.x) * 3.0 / sparkleSize);
            col += sparkleColor.rgb * twinkle * (min(core, 1.5) + cross * 0.6);
        }
    }
    gl_FragColor = vec4(min(col, vec3(1.0)), 1.0);
}
