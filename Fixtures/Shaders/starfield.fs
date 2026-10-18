/*{
    "DESCRIPTION": "Stars rushing toward you, like flying through space.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.15, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "density", "LABEL": "Density", "TYPE": "float", "DEFAULT": 0.5, "MIN": 0.05, "MAX": 1.0 },
        { "NAME": "starSize", "LABEL": "Star Size", "TYPE": "float", "DEFAULT": 0.06, "MIN": 0.01, "MAX": 0.2 },
        { "NAME": "starColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [0.85, 0.92, 1.0, 1.0] },
        { "NAME": "center", "LABEL": "Center", "TYPE": "point2D", "DEFAULT": [0.5, 0.5], "MIN": [0.0, 0.0], "MAX": [1.0, 1.0] }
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
    vec2 p = isf_FragNormCoord - center;
    p.x *= RENDERSIZE.x / RENDERSIZE.y;
    vec3 col = vec3(0.0);
    // 奥行きの違う 6 枚の層を手前へ流す。手前に来た層は奥へ戻る
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float depth = fract(fi / 6.0 + TIME * speed);
        float scale = mix(24.0, 0.8, depth);
        float fade = smoothstep(0.0, 0.3, depth) * smoothstep(1.0, 0.85, depth);
        vec2 q = p * scale + vec2(fi * 17.3, fi * 31.7);
        vec2 id = floor(q);
        vec2 f = fract(q) - 0.5;
        vec2 offset = (hash22(id) - 0.5) * 0.6;
        float r = hash21(id + 7.1);
        float d = length(f - offset);
        float star = smoothstep(starSize * (0.6 + r), 0.0, d);
        star += 0.15 * smoothstep(starSize * 4.0, 0.0, d);
        col += starColor.rgb * star * fade * step(1.0 - density, r);
    }
    gl_FragColor = vec4(col, 1.0);
}
