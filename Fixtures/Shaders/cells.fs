/*{
    "DESCRIPTION": "Cells that slowly drift and change shape, like a mosaic or living tissue.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "scale", "LABEL": "Cells", "TYPE": "float", "DEFAULT": 6.0, "MIN": 1.0, "MAX": 30.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.5, "MIN": 0.0, "MAX": 3.0 },
        { "NAME": "lineWidth", "LABEL": "Line Width", "TYPE": "float", "DEFAULT": 0.03, "MIN": 0.0, "MAX": 0.3 },
        { "NAME": "colorA", "LABEL": "Color 1", "TYPE": "color", "DEFAULT": [0.95, 0.4, 0.3, 1.0] },
        { "NAME": "colorB", "LABEL": "Color 2", "TYPE": "color", "DEFAULT": [0.2, 0.3, 0.7, 1.0] },
        { "NAME": "lineColor", "LABEL": "Line Color", "TYPE": "color", "DEFAULT": [1.0, 1.0, 1.0, 1.0] }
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
    vec2 uv = isf_FragNormCoord * vec2(RENDERSIZE.x / RENDERSIZE.y, 1.0) * scale;
    vec2 cell = floor(uv);
    vec2 f = fract(uv);
    float first = 8.0;
    float second = 8.0;
    vec2 nearest = vec2(0.0);
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 n = vec2(float(x), float(y));
            vec2 point = 0.5 + 0.4 * sin(TIME * speed + 6.2831853 * hash22(cell + n));
            float d = length(n + point - f);
            if (d < first) {
                second = first;
                first = d;
                nearest = cell + n;
            } else if (d < second) {
                second = d;
            }
        }
    }
    float shade = hash21(nearest);
    vec3 col = mix(colorB.rgb, colorA.rgb, shade) * (1.0 - 0.5 * first);
    float border = second - first;
    float aa = abs(dFdx(border)) + abs(dFdy(border));
    float line = 1.0 - smoothstep(lineWidth, lineWidth + aa, border);
    if (lineWidth <= 0.0) line = 0.0;
    gl_FragColor = vec4(mix(col, lineColor.rgb, line), 1.0);
}
