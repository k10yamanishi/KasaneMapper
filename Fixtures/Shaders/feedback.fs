/*{
    "DESCRIPTION": "Echoes the input into itself, zooming and turning a little each frame for an endless tunnel of copies. Move the input to see it best.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Stylize"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "zoom", "LABEL": "Zoom", "TYPE": "float", "DEFAULT": 1.04, "MIN": 0.8, "MAX": 1.2 },
        { "NAME": "rotation", "LABEL": "Rotation", "TYPE": "float", "DEFAULT": 0.02, "MIN": -0.2, "MAX": 0.2 },
        { "NAME": "decay", "LABEL": "Echo Length", "TYPE": "float", "DEFAULT": 0.9, "MIN": 0.0, "MAX": 0.99 },
        { "NAME": "hueShift", "LABEL": "Color Shift", "TYPE": "float", "DEFAULT": 0.05, "MIN": 0.0, "MAX": 0.5 },
        { "NAME": "inputAmount", "LABEL": "Input Size", "TYPE": "float", "DEFAULT": 0.6, "MIN": 0.1, "MAX": 1.0 }
    ],
    "PASSES": [
        { "TARGET": "echo", "PERSISTENT": true, "FLOAT": true },
        { }
    ]
}*/

vec3 rotateHue(vec3 c, float amount) {
    // 灰色の軸のまわりに色を回す
    float a = amount * 6.2831853;
    vec3 k = vec3(0.57735);
    return c * cos(a) + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - cos(a));
}

void main() {
    vec2 uv = isf_FragNormCoord;
    if (PASSINDEX == 0) {
        float aspect = RENDERSIZE.x / RENDERSIZE.y;
        // 前のフレームを少し縮めて回して読む
        vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
        float c = cos(rotation);
        float s = sin(rotation);
        p = vec2(c * p.x - s * p.y, s * p.x + c * p.y) / zoom;
        vec2 q = p / vec2(aspect, 1.0) + 0.5;
        vec4 previous = IMG_NORM_PIXEL(echo, q);
        float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
        previous.rgb = rotateHue(previous.rgb, hueShift) * decay * inside;
        // 入力は真ん中に小さく置く
        vec2 inputUV = (uv - 0.5) / inputAmount + 0.5;
        vec4 current = IMG_NORM_PIXEL(inputImage, inputUV);
        float inInput = step(0.0, inputUV.x) * step(inputUV.x, 1.0) * step(0.0, inputUV.y) * step(inputUV.y, 1.0);
        gl_FragColor = vec4(mix(previous.rgb, current.rgb, inInput * current.a), 1.0);
    } else {
        gl_FragColor = IMG_THIS_NORM_PIXEL(echo);
    }
}
