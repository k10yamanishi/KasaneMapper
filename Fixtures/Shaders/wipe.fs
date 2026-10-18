/*{
    "DESCRIPTION": "A color fills the surface from one side and then empties again. Turn off Return to fill over and over from the same side.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "direction", "LABEL": "Direction", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1, 2, 3, 4, 5], "LABELS": ["Left to Right", "Right to Left", "Bottom to Top", "Top to Bottom", "From the Center", "Clockwise"] },
        { "NAME": "period", "LABEL": "Seconds", "TYPE": "float", "DEFAULT": 2.0, "MIN": 0.2, "MAX": 10.0 },
        { "NAME": "returning", "LABEL": "Return", "TYPE": "bool", "DEFAULT": true },
        { "NAME": "softness", "LABEL": "Softness", "TYPE": "float", "DEFAULT": 0.02, "MIN": 0.0, "MAX": 0.3 },
        { "NAME": "colorA", "LABEL": "Fill Color", "TYPE": "color", "DEFAULT": [1.0, 1.0, 1.0, 1.0] },
        { "NAME": "colorB", "LABEL": "Background", "TYPE": "color", "DEFAULT": [0.0, 0.0, 0.0, 1.0] }
    ]
}*/

void main() {
    vec2 uv = isf_FragNormCoord;
    float x;
    if (direction == 1) {
        x = 1.0 - uv.x;
    } else if (direction == 2) {
        x = uv.y;
    } else if (direction == 3) {
        x = 1.0 - uv.y;
    } else if (direction == 4) {
        x = max(abs(uv.x - 0.5), abs(uv.y - 0.5)) * 2.0;
    } else if (direction == 5) {
        vec2 p = uv - 0.5;
        x = fract(0.25 - atan(p.y, p.x) / 6.2831853);
    } else {
        x = uv.x;
    }
    float t = fract(TIME / period);
    float progress = returning ? 1.0 - abs(1.0 - 2.0 * t) : t;
    // ぼかしの幅の分だけ外まで動かして、端まで塗り切る
    float edge = progress * (1.0 + 2.0 * softness) - softness;
    float aa = abs(dFdx(x)) + abs(dFdy(x));
    float s = max(softness, aa);
    float m = 1.0 - smoothstep(edge - s, edge + s, x);
    gl_FragColor = vec4(mix(colorB.rgb, colorA.rgb, m), 1.0);
}
