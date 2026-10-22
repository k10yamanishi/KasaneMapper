/*{
    "DESCRIPTION": "Bars that move with the sound from a microphone or audio input. Low sounds are on the left. Choose the input and sensitivity under Audio Input in the inspector.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator", "Audio Reactive"],
    "INPUTS": [
        { "NAME": "spectrum", "LABEL": "Sound", "TYPE": "audioFFT" },
        { "NAME": "bands", "LABEL": "Bars", "TYPE": "float", "STEP": 1.0, "DEFAULT": 32.0, "MIN": 4.0, "MAX": 128.0 },
        { "NAME": "gap", "LABEL": "Gap", "TYPE": "float", "DEFAULT": 0.2, "MIN": 0.0, "MAX": 0.8 },
        { "NAME": "fromCenter", "LABEL": "From Center", "TYPE": "bool", "DEFAULT": false },
        { "NAME": "lowColor", "LABEL": "Low Color", "TYPE": "color", "DEFAULT": [0.1, 0.6, 1.0, 1.0] },
        { "NAME": "highColor", "LABEL": "High Color", "TYPE": "color", "DEFAULT": [1.0, 0.3, 0.6, 1.0] }
    ]
}*/

// 音の強さ。横は周波数を対数で並べる (30 Hz 〜 12 kHz)。画像の横幅 1 がサンプリング周波数の半分 (48 kHz で 24 kHz)
float level(float x) {
    float u = 0.00125 * pow(400.0, clamp(x, 0.0, 1.0));
    return IMG_NORM_PIXEL(spectrum, vec2(u, 0.5)).r;
}

void main() {
    vec2 uv = isf_FragNormCoord;
    float y = fromCenter ? abs(uv.y - 0.5) * 2.0 : uv.y;
    float band = floor(uv.x * bands);
    // 1 本の幅の中の何か所かを見て、いちばん強いところの高さにする
    float h = 0.0;
    for (int i = 0; i < 4; i++) {
        h = max(h, level((band + (float(i) + 0.5) / 4.0) / bands));
    }
    float local = fract(uv.x * bands);
    float inBar = step(gap * 0.5, local) * step(local, 1.0 - gap * 0.5);
    float lit = inBar * step(y, h);
    vec3 col = mix(lowColor.rgb, highColor.rgb, y);
    gl_FragColor = vec4(col * lit, 1.0);
}
