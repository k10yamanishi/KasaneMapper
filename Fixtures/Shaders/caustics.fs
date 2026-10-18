/*{
    "DESCRIPTION": "Rippling light like sunlight at the bottom of a pool.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "scale", "LABEL": "Scale", "TYPE": "float", "DEFAULT": 4.0, "MIN": 1.0, "MAX": 16.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.6, "MIN": 0.0, "MAX": 3.0 },
        { "NAME": "sharpness", "LABEL": "Sharpness", "TYPE": "float", "DEFAULT": 3.0, "MIN": 1.0, "MAX": 8.0 },
        { "NAME": "waterColor", "LABEL": "Water Color", "TYPE": "color", "DEFAULT": [0.0, 0.25, 0.45, 1.0] },
        { "NAME": "lightColor", "LABEL": "Light Color", "TYPE": "color", "DEFAULT": [0.75, 1.0, 1.0, 1.0] }
    ]
}*/

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

// 動く点までの距離の、一番近いものと 2 番目の差 (セルの境目で 0)
float border(vec2 p, float t) {
    vec2 cell = floor(p);
    vec2 f = fract(p);
    float first = 8.0;
    float second = 8.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 n = vec2(float(x), float(y));
            vec2 point = 0.5 + 0.45 * sin(t + 6.2831853 * hash22(cell + n));
            float d = length(n + point - f);
            if (d < first) {
                second = first;
                first = d;
            } else if (d < second) {
                second = d;
            }
        }
    }
    return second - first;
}

void main() {
    vec2 p = isf_FragNormCoord * vec2(RENDERSIZE.x / RENDERSIZE.y, 1.0) * scale;
    float t = TIME * speed;
    p += 0.15 * vec2(sin(p.y * 1.3 + t), cos(p.x * 1.1 - t * 0.8));
    float a = border(p, t);
    float b = border(p * 1.7 + vec2(3.1, 7.4), t * 1.3);
    float light = pow(1.0 - smoothstep(0.0, 0.35, a), sharpness) + 0.6 * pow(1.0 - smoothstep(0.0, 0.3, b), sharpness);
    vec3 col = waterColor.rgb + lightColor.rgb * light;
    gl_FragColor = vec4(min(col, vec3(1.0)), 1.0);
}
