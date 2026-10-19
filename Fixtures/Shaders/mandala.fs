/*{
    "DESCRIPTION": "A slowly turning, symmetric pattern in shifting colors, like looking into a kaleidoscope.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "segments", "LABEL": "Segments", "TYPE": "float", "STEP": 1.0, "DEFAULT": 8.0, "MIN": 2.0, "MAX": 24.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.3, "MIN": 0.0, "MAX": 2.0 },
        { "NAME": "zoom", "LABEL": "Zoom", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.3, "MAX": 4.0 },
        { "NAME": "hueSpeed", "LABEL": "Color Speed", "TYPE": "float", "DEFAULT": 0.05, "MIN": 0.0, "MAX": 0.5 },
        { "NAME": "saturation", "LABEL": "Saturation", "TYPE": "float", "DEFAULT": 0.8, "MIN": 0.0, "MAX": 1.0 }
    ]
}*/

vec3 hue(float h) {
    return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
}

void main() {
    vec2 p = isf_FragNormCoord - 0.5;
    p.x *= RENDERSIZE.x / RENDERSIZE.y;
    p /= zoom;
    float t = TIME * speed;
    float r = length(p);
    float sector = 6.2831853 / floor(segments);
    // 角度を 1 つの扇に折りたたみ、さらに左右反転して鏡にする
    float a = mod(atan(p.y, p.x) + t * 0.2, sector);
    a = abs(a - sector * 0.5);
    vec2 q = vec2(cos(a), sin(a)) * r;
    float v = sin(q.x * 18.0 - t * 2.0) + sin(q.y * 22.0 + t) + sin((q.x + q.y) * 12.0 + t * 1.5) + sin(r * 30.0 - t * 3.0);
    v = v * 0.25;
    float bright = smoothstep(-0.6, 0.8, v) * smoothstep(1.3, 0.2, r);
    vec3 col = mix(vec3(1.0), hue(v * 0.5 + r + TIME * hueSpeed), saturation) * bright;
    gl_FragColor = vec4(col, 1.0);
}
