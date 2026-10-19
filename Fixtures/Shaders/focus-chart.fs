/*{
    "DESCRIPTION": "Star-shaped focus targets in the center and corners. Adjust the projector's focus until the spokes are sharp as close to the middle as possible.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Test Pattern"],
    "INPUTS": [
        { "NAME": "spokes", "LABEL": "Spokes", "TYPE": "float", "STEP": 1.0, "DEFAULT": 36.0, "MIN": 8.0, "MAX": 96.0 },
        { "NAME": "starSize", "LABEL": "Size", "TYPE": "float", "DEFAULT": 0.3, "MIN": 0.1, "MAX": 0.5 }
    ]
}*/

float star(vec2 p, float radius) {
    float r = length(p);
    if (r > radius) return -1.0;
    float a = atan(p.y, p.x) / 6.2831853 * floor(spokes);
    float s = sin(a * 6.2831853);
    float aa = length(vec2(dFdx(s), dFdy(s)));
    float v = smoothstep(-aa, aa, s);
    // 外周の円
    float ring = abs(r - radius);
    float ringAA = length(vec2(dFdx(r), dFdy(r)));
    return ring < ringAA * 2.0 ? 1.0 : v;
}

void main() {
    float aspect = RENDERSIZE.x / RENDERSIZE.y;
    vec2 p = (isf_FragNormCoord - 0.5) * vec2(aspect, 1.0);
    float small = starSize * 0.45;
    float v = -1.0;
    v = max(v, star(p, starSize));
    v = max(v, star(p - vec2(-aspect * 0.5 + small + 0.03, 0.5 - small - 0.03), small));
    v = max(v, star(p - vec2(aspect * 0.5 - small - 0.03, 0.5 - small - 0.03), small));
    v = max(v, star(p - vec2(-aspect * 0.5 + small + 0.03, -0.5 + small + 0.03), small));
    v = max(v, star(p - vec2(aspect * 0.5 - small - 0.03, -0.5 + small + 0.03), small));
    vec3 col = v < 0.0 ? vec3(0.5) : vec3(v);
    gl_FragColor = vec4(col, 1.0);
}
