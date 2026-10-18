/*{
    "DESCRIPTION": "Flashes on and off. Random skips some flashes for a less regular look. Use with care: fast flashing can be unpleasant to watch.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "flashColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [1.0, 1.0, 1.0, 1.0] },
        { "NAME": "rate", "LABEL": "Flashes per Second", "TYPE": "float", "DEFAULT": 4.0, "MIN": 0.5, "MAX": 20.0 },
        { "NAME": "duty", "LABEL": "On Time", "TYPE": "float", "DEFAULT": 0.3, "MIN": 0.05, "MAX": 0.95 },
        { "NAME": "random", "LABEL": "Random", "TYPE": "bool", "DEFAULT": false }
    ]
}*/

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

void main() {
    float beat = floor(TIME * rate);
    bool on = fract(TIME * rate) < duty;
    if (random && hash11(beat) < 0.5) on = false;
    gl_FragColor = vec4(on ? flashColor.rgb : vec3(0.0), 1.0);
}
