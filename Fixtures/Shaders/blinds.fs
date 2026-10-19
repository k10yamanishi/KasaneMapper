/*{
    "DESCRIPTION": "Slats that open and close like window blinds. Delay makes them open one after another.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "count", "LABEL": "Slats", "TYPE": "float", "STEP": 1.0, "DEFAULT": 10.0, "MIN": 1.0, "MAX": 40.0 },
        { "NAME": "speed", "LABEL": "Cycles per Second", "TYPE": "float", "DEFAULT": 0.3, "MIN": 0.05, "MAX": 3.0 },
        { "NAME": "delay", "LABEL": "Delay", "TYPE": "float", "DEFAULT": 0.3, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "vertical", "LABEL": "Vertical", "TYPE": "bool", "DEFAULT": false },
        { "NAME": "colorA", "LABEL": "Slat Color", "TYPE": "color", "DEFAULT": [1.0, 1.0, 1.0, 1.0] },
        { "NAME": "colorB", "LABEL": "Background", "TYPE": "color", "DEFAULT": [0.0, 0.0, 0.0, 1.0] }
    ]
}*/

void main() {
    vec2 uv = isf_FragNormCoord;
    float x = vertical ? uv.x : 1.0 - uv.y;
    float n = floor(count);
    float slat = floor(x * n);
    float local = abs(fract(x * n) - 0.5) * 2.0;
    float phase = TIME * speed - slat / max(n, 1.0) * delay;
    float open = 0.5 - 0.5 * cos(phase * 6.2831853);
    float aa = (abs(dFdx(x)) + abs(dFdy(x))) * n * 2.0;
    float m = 1.0 - smoothstep(open - aa, open + aa, local);
    gl_FragColor = vec4(mix(colorB.rgb, colorA.rgb, m), 1.0);
}
