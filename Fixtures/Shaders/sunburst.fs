/*{
    "DESCRIPTION": "Rays turning around a center point. Twist bends them into a spiral.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "count", "LABEL": "Rays", "TYPE": "float", "STEP": 1.0, "DEFAULT": 12.0, "MIN": 2.0, "MAX": 48.0 },
        { "NAME": "speed", "LABEL": "Turns per Second", "TYPE": "float", "DEFAULT": 0.05, "MIN": -1.0, "MAX": 1.0 },
        { "NAME": "twist", "LABEL": "Twist", "TYPE": "float", "DEFAULT": 0.0, "MIN": -10.0, "MAX": 10.0 },
        { "NAME": "softness", "LABEL": "Softness", "TYPE": "float", "DEFAULT": 0.1, "MIN": 0.0, "MAX": 0.5 },
        { "NAME": "center", "LABEL": "Center", "TYPE": "point2D", "DEFAULT": [0.5, 0.5], "MIN": [0.0, 0.0], "MAX": [1.0, 1.0] },
        { "NAME": "colorA", "LABEL": "Color 1", "TYPE": "color", "DEFAULT": [1.0, 0.8, 0.2, 1.0] },
        { "NAME": "colorB", "LABEL": "Color 2", "TYPE": "color", "DEFAULT": [0.9, 0.25, 0.1, 1.0] }
    ]
}*/

void main() {
    vec2 p = isf_FragNormCoord - center;
    p.x *= RENDERSIZE.x / RENDERSIZE.y;
    float a = atan(p.y, p.x) / 6.2831853 + TIME * speed + length(p) * twist * 0.2;
    float v = fract(a * floor(count));
    float s = max(softness * 0.5, 0.01);
    float m = smoothstep(0.25 - s, 0.25 + s, abs(v - 0.5));
    gl_FragColor = vec4(mix(colorB.rgb, colorA.rgb, m), 1.0);
}
