/*{
    "DESCRIPTION": "A checkerboard that can scroll and swap its colors in time.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "columns", "LABEL": "Columns", "TYPE": "float", "STEP": 1.0, "DEFAULT": 8.0, "MIN": 1.0, "MAX": 64.0 },
        { "NAME": "rows", "LABEL": "Rows", "TYPE": "float", "STEP": 1.0, "DEFAULT": 6.0, "MIN": 1.0, "MAX": 64.0 },
        { "NAME": "scroll", "LABEL": "Scroll", "TYPE": "point2D", "DEFAULT": [0.0, 0.0], "MIN": [-2.0, -2.0], "MAX": [2.0, 2.0] },
        { "NAME": "flashRate", "LABEL": "Flashes per Second", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 10.0 },
        { "NAME": "colorA", "LABEL": "Color 1", "TYPE": "color", "DEFAULT": [1.0, 1.0, 1.0, 1.0] },
        { "NAME": "colorB", "LABEL": "Color 2", "TYPE": "color", "DEFAULT": [0.0, 0.0, 0.0, 1.0] }
    ]
}*/

void main() {
    vec2 q = isf_FragNormCoord * vec2(columns, rows) - scroll * TIME;
    vec2 cell = floor(q);
    float c = mod(cell.x + cell.y, 2.0);
    if (flashRate > 0.0 && mod(floor(TIME * flashRate), 2.0) > 0.5) c = 1.0 - c;
    gl_FragColor = vec4(mix(colorB.rgb, colorA.rgb, c), 1.0);
}
