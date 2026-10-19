/*{
    "DESCRIPTION": "Rings spreading from a point. A Kasane Mapper sample generator.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "center", "LABEL": "Center", "TYPE": "point2D", "DEFAULT": [0.5, 0.5], "MIN": [0.0, 0.0], "MAX": [1.0, 1.0] },
        { "NAME": "count", "LABEL": "Rings", "TYPE": "float", "STEP": 1.0, "DEFAULT": 12.0, "MIN": 2.0, "MAX": 40.0 },
        { "NAME": "invert", "LABEL": "Invert", "TYPE": "bool", "DEFAULT": false },
        { "NAME": "shape", "LABEL": "Shape", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1], "LABELS": ["Circle", "Square"] }
    ]
}*/

const float PI = 3.14159265;

void main() {
    vec2 p = isf_FragNormCoord - center;
    p.x *= RENDERSIZE.x / RENDERSIZE.y;
    float d = shape == 0 ? length(p) : max(abs(p.x), abs(p.y));
    float v = 0.5 + 0.5 * sin(d * count * 2.0 * PI - TIME * 3.0);
    v = smoothstep(0.35, 0.65, v);
    if (invert) v = 1.0 - v;
    gl_FragColor = vec4(vec3(v), 1.0);
}
