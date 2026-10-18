/*{
    "DESCRIPTION": "Darkens or fades the input toward its edges. Round follows a circle, Rectangle follows the four sides of the surface.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Stylize"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "shape", "LABEL": "Shape", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1], "LABELS": ["Round", "Rectangle"] },
        { "NAME": "size", "LABEL": "Size", "TYPE": "float", "DEFAULT": 1.1, "MIN": 0.1, "MAX": 1.5 },
        { "NAME": "softness", "LABEL": "Softness", "TYPE": "float", "DEFAULT": 0.6, "MIN": 0.01, "MAX": 1.0 },
        { "NAME": "edgeColor", "LABEL": "Edge Color", "TYPE": "color", "DEFAULT": [0.0, 0.0, 0.0, 1.0] },
        { "NAME": "transparent", "LABEL": "Fade to Transparent", "TYPE": "bool", "DEFAULT": false }
    ]
}*/

void main() {
    vec2 p = (isf_FragNormCoord - 0.5) * 2.0;
    float d = shape == 1 ? max(abs(p.x), abs(p.y)) : length(p);
    float m = 1.0 - smoothstep(size - softness, size, d);
    vec4 src = IMG_THIS_NORM_PIXEL(inputImage);
    if (transparent) {
        gl_FragColor = vec4(src.rgb, src.a * m);
    } else {
        gl_FragColor = vec4(mix(edgeColor.rgb, src.rgb, m), src.a);
    }
}
