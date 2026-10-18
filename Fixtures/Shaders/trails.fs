/*{
    "DESCRIPTION": "Leaves fading trails behind anything that moves in the input. The first pass draws into a persistent buffer that keeps the previous frame. A Kasane Mapper sample effect: choose its input in the inspector.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Stylize"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "decay", "LABEL": "Trail Length", "TYPE": "float", "DEFAULT": 0.92, "MIN": 0.0, "MAX": 0.99 },
        { "NAME": "drift", "LABEL": "Drift", "TYPE": "point2D", "DEFAULT": [0.0, 0.002], "MIN": [-0.01, -0.01], "MAX": [0.01, 0.01] },
        { "NAME": "tint", "LABEL": "Trail Tint", "TYPE": "color", "DEFAULT": [1.0, 0.45, 0.85, 1.0] }
    ],
    "PASSES": [
        { "TARGET": "trail", "PERSISTENT": true, "FLOAT": true },
        { }
    ]
}*/

void main() {
    if (PASSINDEX == 0) {
        vec4 current = IMG_THIS_NORM_PIXEL(inputImage);
        // 前のフレームを少しずらして色を付け、暗くしながら重ねる
        vec4 previous = IMG_NORM_PIXEL(trail, isf_FragNormCoord - drift);
        previous.rgb *= mix(vec3(1.0), tint.rgb, 0.25);
        gl_FragColor = max(current, previous * decay);
    } else {
        gl_FragColor = IMG_THIS_NORM_PIXEL(trail);
    }
}
