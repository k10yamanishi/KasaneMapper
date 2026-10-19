/*{
    "DESCRIPTION": "Turns the input into large pixels, or into round dots like an LED screen.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Stylize"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "columns", "LABEL": "Columns", "TYPE": "float", "STEP": 1.0, "DEFAULT": 48.0, "MIN": 4.0, "MAX": 300.0 },
        { "NAME": "shape", "LABEL": "Shape", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1], "LABELS": ["Square", "Round (LED)"] },
        { "NAME": "gap", "LABEL": "Gap", "TYPE": "float", "DEFAULT": 0.1, "MIN": 0.0, "MAX": 0.8 }
    ]
}*/

void main() {
    vec2 grid = vec2(floor(columns), floor(columns * RENDERSIZE.y / RENDERSIZE.x + 0.5));
    vec2 q = isf_FragNormCoord * grid;
    vec2 cellCenter = (floor(q) + 0.5) / grid;
    vec4 c = IMG_NORM_PIXEL(inputImage, cellCenter);
    vec2 f = fract(q) - 0.5;
    float d = shape == 1 ? length(f) * 2.0 : max(abs(f.x), abs(f.y)) * 2.0;
    float aa = abs(dFdx(q.x)) * 2.0;
    float m = 1.0 - smoothstep(1.0 - gap - aa, 1.0 - gap + aa, d);
    gl_FragColor = vec4(c.rgb * m, c.a);
}
