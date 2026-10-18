/*{
    "DESCRIPTION": "Mirrors one half of the input onto the other half, or one quarter into all four corners.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Distortion"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "mode", "LABEL": "Direction", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1, 2, 3, 4], "LABELS": ["Left onto Right", "Right onto Left", "Top onto Bottom", "Bottom onto Top", "Four Ways"] }
    ]
}*/

void main() {
    vec2 uv = isf_FragNormCoord;
    if (mode == 0 || mode == 4) uv.x = 0.5 - abs(uv.x - 0.5);
    if (mode == 1) uv.x = 0.5 + abs(uv.x - 0.5);
    if (mode == 2 || mode == 4) uv.y = 0.5 + abs(uv.y - 0.5);
    if (mode == 3) uv.y = 0.5 - abs(uv.y - 0.5);
    gl_FragColor = IMG_NORM_PIXEL(inputImage, uv);
}
