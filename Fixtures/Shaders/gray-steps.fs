/*{
    "DESCRIPTION": "Steps from black to full brightness, for matching the brightness of projectors and checking edge blends. Set Steps to 0 for a smooth ramp.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Test Pattern"],
    "INPUTS": [
        { "NAME": "steps", "LABEL": "Steps", "TYPE": "float", "STEP": 1.0, "DEFAULT": 11.0, "MIN": 0.0, "MAX": 32.0 },
        { "NAME": "channel", "LABEL": "Color", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1, 2, 3], "LABELS": ["Gray", "Red", "Green", "Blue"] },
        { "NAME": "vertical", "LABEL": "Vertical", "TYPE": "bool", "DEFAULT": false },
        { "NAME": "invert", "LABEL": "Reverse", "TYPE": "bool", "DEFAULT": false }
    ]
}*/

void main() {
    vec2 uv = isf_FragNormCoord;
    float x = vertical ? uv.y : uv.x;
    if (invert) x = 1.0 - x;
    float n = floor(steps);
    float v = n >= 2.0 ? min(floor(x * n), n - 1.0) / (n - 1.0) : x;
    vec3 tint = channel == 1 ? vec3(1.0, 0.0, 0.0) : channel == 2 ? vec3(0.0, 1.0, 0.0) : channel == 3 ? vec3(0.0, 0.0, 1.0) : vec3(1.0);
    gl_FragColor = vec4(tint * v, 1.0);
}
