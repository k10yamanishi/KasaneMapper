/*{
    "DESCRIPTION": "Lights that run around the edges of the surface, like a marquee sign. Set Speed below 0 to reverse. Set Surface Aspect to the surface's width ÷ height to keep the lights evenly spaced.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "lineColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [1.0, 0.75, 0.2, 1.0] },
        { "NAME": "count", "LABEL": "Lights", "TYPE": "float", "STEP": 1.0, "DEFAULT": 4.0, "MIN": 1.0, "MAX": 24.0 },
        { "NAME": "tail", "LABEL": "Tail Length", "TYPE": "float", "DEFAULT": 0.5, "MIN": 0.02, "MAX": 1.0 },
        { "NAME": "speed", "LABEL": "Laps per Second", "TYPE": "float", "DEFAULT": 0.15, "MIN": -2.0, "MAX": 2.0 },
        { "NAME": "width", "LABEL": "Width", "TYPE": "float", "DEFAULT": 0.04, "MIN": 0.005, "MAX": 0.25 },
        { "NAME": "base", "LABEL": "Base Line", "TYPE": "float", "DEFAULT": 0.1, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "aspect", "LABEL": "Surface Aspect", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.25, "MAX": 4.0 }
    ]
}*/

void main() {
    vec2 p = vec2(isf_FragNormCoord.x * aspect, isf_FragNormCoord.y);
    float a = aspect;
    float left = p.x;
    float right = a - p.x;
    float bottom = p.y;
    float top = 1.0 - p.y;
    float d = min(min(left, right), min(bottom, top));
    // 左下から反時計回りに測った、周の上の位置 (0...1)
    float s;
    if (d == bottom) {
        s = p.x;
    } else if (d == right) {
        s = a + p.y;
    } else if (d == top) {
        s = a + 1.0 + (a - p.x);
    } else {
        s = 2.0 * a + 1.0 + (1.0 - p.y);
    }
    float t = s / (2.0 * a + 2.0);
    float v = fract((t - TIME * speed) * floor(count));
    // 進む向きの先頭が一番明るく、後ろに尾を引く
    float tailLength = max(tail, 0.001);
    float lit = speed >= 0.0 ? v / tailLength : (1.0 - v) / tailLength;
    float light = lit <= 1.0 ? lit * lit : 0.0;
    float aa = abs(dFdx(d)) + abs(dFdy(d));
    float band = 1.0 - smoothstep(width - aa, width + aa, d);
    float level = max(light, base) * band;
    gl_FragColor = vec4(lineColor.rgb * level, 1.0);
}
