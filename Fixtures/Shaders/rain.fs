/*{
    "DESCRIPTION": "Streaks of light falling down the surface, like rain or digital code. Turn on Upward to make them rise.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "columns", "LABEL": "Columns", "TYPE": "float", "DEFAULT": 48.0, "MIN": 4.0, "MAX": 200.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.6, "MIN": 0.05, "MAX": 3.0 },
        { "NAME": "tail", "LABEL": "Tail Length", "TYPE": "float", "DEFAULT": 0.3, "MIN": 0.02, "MAX": 1.0 },
        { "NAME": "lineColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [0.3, 1.0, 0.5, 1.0] },
        { "NAME": "upward", "LABEL": "Upward", "TYPE": "bool", "DEFAULT": false }
    ]
}*/

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

void main() {
    vec2 uv = isf_FragNormCoord;
    if (upward) uv.y = 1.0 - uv.y;
    float x = uv.x * columns;
    float id = floor(x);
    float r1 = hash11(id + 0.5);
    float r2 = hash11(id * 3.7 + 11.0);
    float columnSpeed = speed * (0.5 + r1);
    // 先頭 (一番下) が v = 0。上に向かって尾を引く
    float v = fract(uv.y * (0.6 + r2 * 0.4) + TIME * columnSpeed + r2);
    float trail = v < tail ? 1.0 - v / tail : 0.0;
    trail *= trail;
    float head = smoothstep(0.02, 0.0, v);
    float across = 1.0 - smoothstep(0.15, 0.45, abs(fract(x) - 0.5));
    vec3 col = (lineColor.rgb * trail + vec3(head) * 0.8) * across;
    gl_FragColor = vec4(col, 1.0);
}
