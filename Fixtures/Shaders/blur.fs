/*{
    "DESCRIPTION": "A soft blur of the input, drawn in two passes (horizontal, then vertical) at half resolution. Raise Glow to add the blur on top of the original. A Kasane Mapper sample effect: choose its input in the inspector.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Blur"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "radius", "LABEL": "Radius", "TYPE": "float", "DEFAULT": 12.0, "MIN": 0.0, "MAX": 60.0 },
        { "NAME": "glow", "LABEL": "Glow", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 1.0 }
    ],
    "PASSES": [
        { "TARGET": "horizontal", "WIDTH": "floor($WIDTH / 2.0)", "HEIGHT": "floor($HEIGHT / 2.0)" },
        { "TARGET": "vertical", "WIDTH": "floor($WIDTH / 2.0)", "HEIGHT": "floor($HEIGHT / 2.0)" },
        { }
    ]
}*/

void main() {
    vec2 uv = isf_FragNormCoord;
    if (PASSINDEX == 2) {
        vec4 original = IMG_THIS_NORM_PIXEL(inputImage);
        vec4 blurred = IMG_NORM_PIXEL(vertical, uv);
        gl_FragColor = mix(blurred, original + blurred, glow);
        return;
    }
    // 1 パス目は横、2 パス目は縦に 9 点のガウスぼかし。RENDERSIZE はこのパスの描き先 (半分の大きさ)
    vec2 direction = PASSINDEX == 0 ? vec2(1.0 / RENDERSIZE.x, 0.0) : vec2(0.0, 1.0 / RENDERSIZE.y);
    float step = max(radius * 0.5, 0.001) / 4.0;
    vec4 sum = vec4(0.0);
    float total = 0.0;
    for (int i = -4; i <= 4; i++) {
        float x = float(i);
        float weight = exp(-x * x / 8.0);
        vec2 p = uv + direction * x * step;
        sum += weight * (PASSINDEX == 0 ? IMG_NORM_PIXEL(inputImage, p) : IMG_NORM_PIXEL(horizontal, p));
        total += weight;
    }
    gl_FragColor = sum / total;
}
