/*{
    "DESCRIPTION": "Stripes that slide across the surface. Change the angle for diagonal stripes, or set Speed to 0 to stop them.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "count", "LABEL": "Stripes", "TYPE": "float", "STEP": 1.0, "DEFAULT": 8.0, "MIN": 1.0, "MAX": 40.0 },
        { "NAME": "angle", "LABEL": "Angle", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 3.1416 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.5, "MIN": -3.0, "MAX": 3.0 },
        { "NAME": "fill", "LABEL": "Stripe Width", "TYPE": "float", "DEFAULT": 0.5, "MIN": 0.05, "MAX": 0.95 },
        { "NAME": "softness", "LABEL": "Softness", "TYPE": "float", "DEFAULT": 0.02, "MIN": 0.0, "MAX": 0.5 },
        { "NAME": "colorA", "LABEL": "Stripe Color", "TYPE": "color", "DEFAULT": [1.0, 1.0, 1.0, 1.0] },
        { "NAME": "colorB", "LABEL": "Background", "TYPE": "color", "DEFAULT": [0.0, 0.0, 0.0, 1.0] }
    ]
}*/

void main() {
    // 縦横比は補正しない (面の幅にちょうど Stripes 本並ぶ)
    vec2 p = isf_FragNormCoord - 0.5;
    float x = dot(p, vec2(cos(angle), sin(angle))) * count - TIME * speed;
    float v = fract(x);
    float s = max(softness, abs(dFdx(x)) + abs(dFdy(x)));
    float m = smoothstep(0.0, s, v) * (1.0 - smoothstep(fill, fill + s, v));
    gl_FragColor = vec4(mix(colorB.rgb, colorA.rgb, m), 1.0);
}
