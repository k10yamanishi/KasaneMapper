/*{
    "DESCRIPTION": "A honeycomb of hexagons that light up in ripples or at random.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "cells", "LABEL": "Size", "TYPE": "float", "DEFAULT": 10.0, "MIN": 2.0, "MAX": 40.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.0, "MAX": 4.0 },
        { "NAME": "lineWidth", "LABEL": "Line Width", "TYPE": "float", "DEFAULT": 0.06, "MIN": 0.0, "MAX": 0.4 },
        { "NAME": "pattern", "LABEL": "Pattern", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1], "LABELS": ["Ripple", "Random"] },
        { "NAME": "lineColor", "LABEL": "Line Color", "TYPE": "color", "DEFAULT": [0.2, 0.9, 1.0, 1.0] },
        { "NAME": "fillColor", "LABEL": "Fill Color", "TYPE": "color", "DEFAULT": [0.1, 0.25, 0.8, 1.0] }
    ]
}*/

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void main() {
    vec2 uv = (isf_FragNormCoord - 0.5) * vec2(RENDERSIZE.x / RENDERSIZE.y, 1.0) * cells;
    // 2 つのずれた格子のうち近い方の中心を取る
    vec2 r = vec2(1.0, 1.7320508);
    vec2 h = r * 0.5;
    vec2 a = mod(uv, r) - h;
    vec2 b = mod(uv - h, r) - h;
    vec2 gv = dot(a, a) < dot(b, b) ? a : b;
    vec2 id = uv - gv;
    // 中心で 0、辺で 0.5
    vec2 g = abs(gv);
    float edge = max(dot(g, normalize(r)), g.x);
    float level;
    if (pattern == 1) {
        float t = TIME * speed * 0.7 + hash21(id) * 10.0;
        level = pow(0.5 + 0.5 * sin(t * 2.0), 4.0);
    } else {
        level = 0.5 + 0.5 * sin(length(id) * 0.6 - TIME * speed * 3.0);
        level = pow(level, 3.0);
    }
    float aa = abs(dFdx(edge)) + abs(dFdy(edge));
    float line = smoothstep(0.5 - lineWidth * 0.5 - aa, 0.5 - lineWidth * 0.5, edge);
    vec3 col = fillColor.rgb * level * (1.0 - edge);
    col = mix(col, lineColor.rgb * (0.4 + 0.6 * level), line);
    gl_FragColor = vec4(col, 1.0);
}
