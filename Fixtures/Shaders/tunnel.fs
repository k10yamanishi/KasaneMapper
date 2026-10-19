/*{
    "DESCRIPTION": "Flying through an endless tunnel of tiles.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.6, "MIN": -3.0, "MAX": 3.0 },
        { "NAME": "spin", "LABEL": "Spin", "TYPE": "float", "DEFAULT": 0.05, "MIN": -1.0, "MAX": 1.0 },
        { "NAME": "segments", "LABEL": "Segments", "TYPE": "float", "STEP": 1.0, "DEFAULT": 8.0, "MIN": 2.0, "MAX": 32.0 },
        { "NAME": "shape", "LABEL": "Shape", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1], "LABELS": ["Circle", "Square"] },
        { "NAME": "colorA", "LABEL": "Color 1", "TYPE": "color", "DEFAULT": [0.2, 0.6, 1.0, 1.0] },
        { "NAME": "colorB", "LABEL": "Color 2", "TYPE": "color", "DEFAULT": [0.9, 0.2, 0.8, 1.0] }
    ]
}*/

void main() {
    vec2 p = isf_FragNormCoord - 0.5;
    p.x *= RENDERSIZE.x / RENDERSIZE.y;
    float r = shape == 1 ? max(abs(p.x), abs(p.y)) : length(p);
    r = max(r, 0.001);
    float depth = 0.6 / r + TIME * speed;
    float around = atan(p.y, p.x) / 6.2831853 + TIME * spin;
    vec2 tile = vec2(fract(depth), fract(around * floor(segments)));
    float checker = mod(floor(depth) + floor(around * floor(segments)), 2.0);
    // 継ぎ目に細い線を入れる
    float seam = smoothstep(0.0, 0.06, min(min(tile.x, 1.0 - tile.x), min(tile.y, 1.0 - tile.y)));
    vec3 col = mix(colorA.rgb, colorB.rgb, checker) * mix(0.35, 1.0, seam);
    // 奥ほど暗く
    col *= smoothstep(0.02, 0.5, r);
    gl_FragColor = vec4(col, 1.0);
}
