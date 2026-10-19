/*{
    "DESCRIPTION": "Turns the input into a kaleidoscope: one slice of the picture is mirrored around the center.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Distortion"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "segments", "LABEL": "Segments", "TYPE": "float", "STEP": 1.0, "DEFAULT": 6.0, "MIN": 2.0, "MAX": 24.0 },
        { "NAME": "rotation", "LABEL": "Turns per Second", "TYPE": "float", "DEFAULT": 0.05, "MIN": -1.0, "MAX": 1.0 },
        { "NAME": "zoom", "LABEL": "Zoom", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.2, "MAX": 4.0 },
        { "NAME": "center", "LABEL": "Center", "TYPE": "point2D", "DEFAULT": [0.5, 0.5], "MIN": [0.0, 0.0], "MAX": [1.0, 1.0] }
    ]
}*/

void main() {
    float aspect = RENDERSIZE.x / RENDERSIZE.y;
    vec2 p = (isf_FragNormCoord - 0.5) * vec2(aspect, 1.0);
    float r = length(p) / zoom;
    float sector = 6.2831853 / floor(segments);
    float a = mod(atan(p.y, p.x) + TIME * rotation * 6.2831853, sector);
    a = abs(a - sector * 0.5);
    vec2 q = vec2(cos(a), sin(a)) * r;
    vec2 uv = center + q / vec2(aspect, 1.0);
    // 外にはみ出したら折り返す
    uv = 1.0 - abs(1.0 - mod(uv, 2.0));
    gl_FragColor = IMG_NORM_PIXEL(inputImage, uv);
}
