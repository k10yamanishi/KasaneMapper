/*{
    "DESCRIPTION": "Waving curtains of light, like the northern lights.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.3, "MIN": 0.0, "MAX": 2.0 },
        { "NAME": "brightness", "LABEL": "Brightness", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.2, "MAX": 2.0 },
        { "NAME": "colorA", "LABEL": "Lower Color", "TYPE": "color", "DEFAULT": [0.1, 1.0, 0.5, 1.0] },
        { "NAME": "colorB", "LABEL": "Upper Color", "TYPE": "color", "DEFAULT": [0.6, 0.2, 1.0, 1.0] },
        { "NAME": "sky", "LABEL": "Sky Color", "TYPE": "color", "DEFAULT": [0.0, 0.02, 0.08, 1.0] }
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
    float x = uv.x * RENDERSIZE.x / RENDERSIZE.y;
    float t = TIME * speed;
    vec3 col = sky.rgb;
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        // カーテンの下の縁。ゆっくりうねる
        float base = 0.35 + 0.1 * fi + 0.12 * sin(x * (1.2 + fi * 0.4) + t + fi * 2.0) + 0.06 * sin(x * 3.1 - t * 1.3 + fi);
        float above = uv.y - base;
        float curtain = above > 0.0 ? exp(-above * (4.0 + fi * 2.0)) : exp(above * 60.0);
        // 縦の筋
        float rays = 0.5 + 0.5 * smoothNoise(x * 40.0 + t * 3.0 + fi * 13.0);
        rays = mix(0.4, 1.0, rays);
        vec3 c = mix(colorA.rgb, colorB.rgb, clamp(above * 2.5 + fi * 0.2, 0.0, 1.0));
        col += c * curtain * rays * (0.6 - fi * 0.12) * brightness;
    }
    gl_FragColor = vec4(min(col, vec3(1.0)), 1.0);
}
