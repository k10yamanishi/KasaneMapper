/*{
    "DESCRIPTION": "Shifts the red and blue channels of the input apart, like a misaligned projector. A Kasane Mapper sample effect: choose its input in the inspector.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Stylize"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "amount", "LABEL": "Amount", "TYPE": "float", "DEFAULT": 0.012, "MIN": 0.0, "MAX": 0.05 },
        { "NAME": "angle", "LABEL": "Angle", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 6.2832 },
        { "NAME": "wobble", "LABEL": "Wobble", "TYPE": "bool", "DEFAULT": true }
    ]
}*/

void main() {
    float a = angle + (wobble ? TIME * 1.5 : 0.0);
    float d = amount * (wobble ? 0.6 + 0.4 * sin(TIME * 3.0) : 1.0);
    // 縦横比を補正して、どの向きでも同じ距離だけずらす
    vec2 offset = d * vec2(cos(a), sin(a) * RENDERSIZE.x / RENDERSIZE.y);
    vec4 center = IMG_THIS_NORM_PIXEL(inputImage);
    float r = IMG_NORM_PIXEL(inputImage, isf_FragNormCoord + offset).r;
    float b = IMG_NORM_PIXEL(inputImage, isf_FragNormCoord - offset).b;
    gl_FragColor = vec4(r, center.g, b, center.a);
}
