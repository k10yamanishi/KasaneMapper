/*{
    "DESCRIPTION": "Makes one color of the input transparent, such as a green screen, so surfaces behind it show through.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Keying"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "keyColor", "LABEL": "Key Color", "TYPE": "color", "DEFAULT": [0.0, 1.0, 0.0, 1.0] },
        { "NAME": "threshold", "LABEL": "Threshold", "TYPE": "float", "DEFAULT": 0.25, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "softness", "LABEL": "Softness", "TYPE": "float", "DEFAULT": 0.1, "MIN": 0.0, "MAX": 0.5 },
        { "NAME": "spill", "LABEL": "Remove Spill", "TYPE": "bool", "DEFAULT": true }
    ]
}*/

// 明るさを除いた色の成分 (YCbCr の Cb と Cr)
vec2 chroma(vec3 c) {
    return vec2(dot(c, vec3(-0.169, -0.331, 0.5)), dot(c, vec3(0.5, -0.419, -0.081)));
}

void main() {
    vec4 src = IMG_THIS_NORM_PIXEL(inputImage);
    float d = distance(chroma(src.rgb), chroma(keyColor.rgb));
    float alpha = smoothstep(threshold * 0.5, threshold * 0.5 + softness * 0.5 + 0.001, d);
    vec3 c = src.rgb;
    if (spill) {
        // キーの色に寄った成分を灰色の方へ戻す
        float y = dot(c, vec3(0.299, 0.587, 0.114));
        c = mix(vec3(y), c, alpha);
    }
    gl_FragColor = vec4(c, src.a * alpha);
}
