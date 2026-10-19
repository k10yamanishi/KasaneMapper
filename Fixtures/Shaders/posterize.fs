/*{
    "DESCRIPTION": "Reduces the input to a few flat levels of color, like a poster or comic.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Stylize"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "levels", "LABEL": "Levels", "TYPE": "float", "STEP": 1.0, "DEFAULT": 4.0, "MIN": 2.0, "MAX": 16.0 },
        { "NAME": "saturation", "LABEL": "Saturation", "TYPE": "float", "DEFAULT": 1.3, "MIN": 0.0, "MAX": 3.0 }
    ]
}*/

void main() {
    vec4 src = IMG_THIS_NORM_PIXEL(inputImage);
    vec3 c = mix(vec3(dot(src.rgb, vec3(0.299, 0.587, 0.114))), src.rgb, saturation);
    float n = floor(levels) - 1.0;
    c = floor(clamp(c, 0.0, 1.0) * n + 0.5) / n;
    gl_FragColor = vec4(c, src.a);
}
