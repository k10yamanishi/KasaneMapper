/*{
    "DESCRIPTION": "Recolors the input with two colors: one for the dark parts and one for the bright parts.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Color Adjustment"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "shadowColor", "LABEL": "Dark Color", "TYPE": "color", "DEFAULT": [0.15, 0.05, 0.4, 1.0] },
        { "NAME": "highlightColor", "LABEL": "Bright Color", "TYPE": "color", "DEFAULT": [1.0, 0.6, 0.3, 1.0] },
        { "NAME": "contrast", "LABEL": "Contrast", "TYPE": "float", "DEFAULT": 1.2, "MIN": 0.2, "MAX": 3.0 }
    ]
}*/

void main() {
    vec4 src = IMG_THIS_NORM_PIXEL(inputImage);
    float y = dot(src.rgb, vec3(0.299, 0.587, 0.114));
    y = clamp((y - 0.5) * contrast + 0.5, 0.0, 1.0);
    gl_FragColor = vec4(mix(shadowColor.rgb, highlightColor.rgb, y), src.a);
}
