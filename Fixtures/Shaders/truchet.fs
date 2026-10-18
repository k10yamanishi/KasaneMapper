/*{
    "DESCRIPTION": "A maze of curved lines made from randomly turned tiles, with colors flowing across it.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "tiles", "LABEL": "Tiles", "TYPE": "float", "DEFAULT": 8.0, "MIN": 2.0, "MAX": 40.0 },
        { "NAME": "lineWidth", "LABEL": "Line Width", "TYPE": "float", "DEFAULT": 0.12, "MIN": 0.02, "MAX": 0.4 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.5, "MIN": 0.0, "MAX": 3.0 },
        { "NAME": "colorA", "LABEL": "Color 1", "TYPE": "color", "DEFAULT": [1.0, 0.4, 0.2, 1.0] },
        { "NAME": "colorB", "LABEL": "Color 2", "TYPE": "color", "DEFAULT": [0.2, 0.6, 1.0, 1.0] },
        { "NAME": "background", "LABEL": "Background", "TYPE": "color", "DEFAULT": [0.03, 0.03, 0.06, 1.0] }
    ]
}*/

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void main() {
    vec2 q = isf_FragNormCoord * vec2(RENDERSIZE.x / RENDERSIZE.y, 1.0) * tiles;
    vec2 id = floor(q);
    vec2 f = fract(q) - 0.5;
    // タイルの半分は向きを変える
    if (hash21(id) < 0.5) f.x = -f.x;
    float d = min(abs(length(f - 0.5) - 0.5), abs(length(f + 0.5) - 0.5));
    float aa = abs(dFdx(d)) + abs(dFdy(d));
    float line = 1.0 - smoothstep(lineWidth * 0.5 - aa, lineWidth * 0.5 + aa, d);
    float flow = 0.5 + 0.5 * sin(dot(q, vec2(0.35, 0.25)) - TIME * speed * 3.0);
    vec3 c = mix(colorA.rgb, colorB.rgb, flow);
    gl_FragColor = vec4(mix(background.rgb, c, line), 1.0);
}
