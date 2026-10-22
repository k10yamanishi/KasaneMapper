/*{
    "DESCRIPTION": "A line that draws the shape of the sound from a microphone or audio input, like an oscilloscope. Choose the input and sensitivity under Audio Input in the inspector.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator", "Audio Reactive"],
    "INPUTS": [
        { "NAME": "wave", "LABEL": "Sound", "TYPE": "audio" },
        { "NAME": "amplitude", "LABEL": "Height", "TYPE": "float", "DEFAULT": 0.8, "MIN": 0.1, "MAX": 2.0 },
        { "NAME": "thickness", "LABEL": "Thickness", "TYPE": "float", "DEFAULT": 0.006, "MIN": 0.001, "MAX": 0.05 },
        { "NAME": "glow", "LABEL": "Glow", "TYPE": "float", "DEFAULT": 0.4, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "lineColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [0.3, 1.0, 0.7, 1.0] }
    ]
}*/

// 波形の高さ (0〜1)。音の画像は 0.5 が無音
float waveY(float x) {
    float s = IMG_NORM_PIXEL(wave, vec2(x, 0.5)).r;
    return 0.5 + (s - 0.5) * amplitude;
}

void main() {
    vec2 uv = isf_FragNormCoord;
    float y = waveY(uv.x);
    // 傾きの分だけ距離を縮め、急な所でも線が細くならないようにする (ピクセルで測る)
    float slope = (waveY(uv.x + 1.0 / RENDERSIZE.x) - y) * RENDERSIZE.y;
    float d = abs(uv.y - y) * RENDERSIZE.y / sqrt(1.0 + slope * slope);
    float width = thickness * RENDERSIZE.y;
    float line = smoothstep(width, width * 0.5, d) + glow * smoothstep(width * 10.0, 0.0, d) * 0.5;
    gl_FragColor = vec4(lineColor.rgb * line, 1.0);
}
