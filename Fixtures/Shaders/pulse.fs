/*{
    "DESCRIPTION": "The surface breathes: its brightness rises and falls. Heartbeat gives a sharp double beat.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "pulseColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [1.0, 0.3, 0.4, 1.0] },
        { "NAME": "speed", "LABEL": "Pulses per Second", "TYPE": "float", "DEFAULT": 0.5, "MIN": 0.05, "MAX": 4.0 },
        { "NAME": "low", "LABEL": "Darkest", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "shape", "LABEL": "Shape", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1, 2], "LABELS": ["Smooth", "Heartbeat", "Sawtooth"] }
    ]
}*/

void main() {
    float t = fract(TIME * speed);
    float v;
    if (shape == 1) {
        // ドクン、ドクン (2 回打って休む)
        v = exp(-t * 18.0) + 0.7 * exp(-max(t - 0.22, 0.0) * 18.0) * step(0.22, t);
    } else if (shape == 2) {
        v = 1.0 - t;
    } else {
        v = 0.5 - 0.5 * cos(t * 6.2831853);
    }
    v = mix(low, 1.0, clamp(v, 0.0, 1.0));
    gl_FragColor = vec4(pulseColor.rgb * v, 1.0);
}
