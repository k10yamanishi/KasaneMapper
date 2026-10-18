/*{
    "DESCRIPTION": "Makes the input sway in waves, or ripple outward from the center like a drop in water.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Distortion"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "mode", "LABEL": "Shape", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1], "LABELS": ["Sway", "Ripple"] },
        { "NAME": "amplitude", "LABEL": "Strength", "TYPE": "float", "DEFAULT": 0.02, "MIN": 0.0, "MAX": 0.1 },
        { "NAME": "frequency", "LABEL": "Waves", "TYPE": "float", "DEFAULT": 6.0, "MIN": 1.0, "MAX": 40.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 1.0, "MIN": -5.0, "MAX": 5.0 }
    ]
}*/

void main() {
    vec2 uv = isf_FragNormCoord;
    float t = TIME * speed * 3.0;
    vec2 offset;
    if (mode == 1) {
        vec2 p = (uv - 0.5) * vec2(RENDERSIZE.x / RENDERSIZE.y, 1.0);
        float r = length(p);
        offset = (p / max(r, 0.0001)) * sin(r * frequency * 6.2831853 - t) * amplitude / vec2(RENDERSIZE.x / RENDERSIZE.y, 1.0);
    } else {
        offset = vec2(sin(uv.y * frequency * 6.2831853 + t), sin(uv.x * frequency * 4.0 + t * 0.7) * 0.5) * amplitude;
    }
    vec2 p = uv + offset;
    p = 1.0 - abs(1.0 - mod(p, 2.0));
    gl_FragColor = IMG_NORM_PIXEL(inputImage, p);
}
