/*{
    "DESCRIPTION": "Repeats the input in a grid of tiles that can scroll. Mirror flips every other tile so the seams match.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Distortion"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "columns", "LABEL": "Columns", "TYPE": "float", "STEP": 1.0, "DEFAULT": 3.0, "MIN": 1.0, "MAX": 16.0 },
        { "NAME": "rows", "LABEL": "Rows", "TYPE": "float", "STEP": 1.0, "DEFAULT": 3.0, "MIN": 1.0, "MAX": 16.0 },
        { "NAME": "scroll", "LABEL": "Scroll", "TYPE": "point2D", "DEFAULT": [0.1, 0.0], "MIN": [-1.0, -1.0], "MAX": [1.0, 1.0] },
        { "NAME": "mirrored", "LABEL": "Mirror", "TYPE": "bool", "DEFAULT": false }
    ]
}*/

void main() {
    vec2 q = isf_FragNormCoord * vec2(floor(columns), floor(rows)) - scroll * TIME;
    vec2 f = fract(q);
    if (mirrored) {
        vec2 cell = floor(q);
        if (mod(cell.x, 2.0) > 0.5) f.x = 1.0 - f.x;
        if (mod(cell.y, 2.0) > 0.5) f.y = 1.0 - f.y;
    }
    gl_FragColor = IMG_NORM_PIXEL(inputImage, f);
}
