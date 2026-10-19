/*{
    "DESCRIPTION": "Bouncing bars like a music equalizer. It does not listen to sound; the bars move on their own.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "bands", "LABEL": "Bars", "TYPE": "float", "STEP": 1.0, "DEFAULT": 16.0, "MIN": 2.0, "MAX": 64.0 },
        { "NAME": "steps", "LABEL": "Blocks", "TYPE": "float", "STEP": 1.0, "DEFAULT": 14.0, "MIN": 0.0, "MAX": 40.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.1, "MAX": 4.0 },
        { "NAME": "gap", "LABEL": "Gap", "TYPE": "float", "DEFAULT": 0.2, "MIN": 0.0, "MAX": 0.8 },
        { "NAME": "lowColor", "LABEL": "Low Color", "TYPE": "color", "DEFAULT": [0.2, 1.0, 0.3, 1.0] },
        { "NAME": "highColor", "LABEL": "High Color", "TYPE": "color", "DEFAULT": [1.0, 0.2, 0.1, 1.0] }
    ]
}*/

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float smoothNoise(float x) {
    float i = floor(x);
    float f = fract(x);
    return mix(hash11(i), hash11(i + 1.0), f * f * (3.0 - 2.0 * f));
}

void main() {
    vec2 uv = isf_FragNormCoord;
    float x = uv.x * floor(bands);
    float band = floor(x);
    float t = TIME * speed * 4.0;
    // 低い帯ほど大きく動く、それらしい揺れ
    float n = 0.6 * smoothNoise(t + band * 7.3) + 0.4 * smoothNoise(t * 2.3 + band * 3.1);
    float level = (0.1 + 0.9 * smoothstep(0.1, 0.9, n)) * (1.0 - 0.3 * band / max(bands, 1.0));
    float y = uv.y;
    // ブロックごとに色を決める (LED の段のように)
    float colorY = steps >= 1.0 ? (floor(y * floor(steps)) + 0.5) / floor(steps) : y;
    float lit = colorY < level ? 1.0 : 0.0;
    // 横の隙間とブロックの隙間
    float column = step(gap * 0.5, fract(x)) * step(fract(x), 1.0 - gap * 0.5);
    float block = 1.0;
    if (steps >= 1.0) {
        float b = fract(y * floor(steps));
        block = step(gap * 0.5, b) * step(b, 1.0 - gap * 0.5);
    }
    vec3 c = mix(lowColor.rgb, highColor.rgb, smoothstep(0.35, 0.9, colorY));
    vec3 col = c * lit * column * block + c * 0.06 * column * block;
    gl_FragColor = vec4(col, 1.0);
}
