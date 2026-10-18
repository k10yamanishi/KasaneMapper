/*{
    "DESCRIPTION": "Soft moving plasma. A Kasane Mapper sample generator.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.5, "MIN": 0.0, "MAX": 3.0 },
        { "NAME": "scale", "LABEL": "Scale", "TYPE": "float", "DEFAULT": 4.0, "MIN": 1.0, "MAX": 16.0 },
        { "NAME": "tint", "LABEL": "Tint", "TYPE": "color", "DEFAULT": [1.0, 0.55, 0.2, 1.0] }
    ]
}*/

// 3 つの波を重ねたプラズマ。tint の色に寄せる
float wave(vec2 p, float t) {
    return sin(p.x + t) + sin(p.y * 1.3 - t * 0.7) + sin((p.x + p.y) * 0.7 + t * 1.3);
}

void main() {
    vec2 uv = isf_FragNormCoord;
    uv.x *= RENDERSIZE.x / RENDERSIZE.y;
    float t = TIME * speed;
    float v = wave(uv * scale, t) / 3.0;
    vec3 col = 0.5 + 0.5 * cos(6.2831 * (v + vec3(0.0, 0.33, 0.67)));
    gl_FragColor = vec4(mix(col, tint.rgb * col, 0.6), 1.0);
}
