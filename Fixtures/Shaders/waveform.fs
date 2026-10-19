/*{
    "DESCRIPTION": "Glowing wavy lines, like an oscilloscope or sound waves.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "lines", "LABEL": "Lines", "TYPE": "float", "STEP": 1.0, "DEFAULT": 3.0, "MIN": 1.0, "MAX": 8.0 },
        { "NAME": "amplitude", "LABEL": "Height", "TYPE": "float", "DEFAULT": 0.25, "MIN": 0.0, "MAX": 0.5 },
        { "NAME": "frequency", "LABEL": "Waves", "TYPE": "float", "DEFAULT": 2.0, "MIN": 0.5, "MAX": 10.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 1.0, "MIN": -4.0, "MAX": 4.0 },
        { "NAME": "thickness", "LABEL": "Thickness", "TYPE": "float", "DEFAULT": 0.006, "MIN": 0.001, "MAX": 0.05 },
        { "NAME": "lineColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [0.3, 1.0, 0.7, 1.0] },
        { "NAME": "rainbow", "LABEL": "Rainbow", "TYPE": "bool", "DEFAULT": false }
    ]
}*/

vec3 hue(float h) {
    return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
}

void main() {
    vec2 uv = isf_FragNormCoord;
    vec3 col = vec3(0.0);
    int count = int(lines);
    for (int i = 0; i < 8; i++) {
        if (i >= count) break;
        float fi = float(i);
        float phase = fi * 1.7;
        float x = uv.x * frequency * 6.2831853;
        // 2 つの波を重ねて、少しずつ形が変わるようにする
        float y = 0.5 + amplitude * (0.7 * sin(x + TIME * speed + phase) + 0.3 * sin(x * 2.3 - TIME * speed * 1.3 + phase * 2.0));
        float d = abs(uv.y - y);
        float glow = thickness / max(d, 0.0005);
        glow = min(glow * glow, 4.0) * 0.35 + smoothstep(thickness, 0.0, d);
        vec3 c = rainbow ? hue(fi / max(lines, 1.0) + TIME * 0.05) : lineColor.rgb;
        col += c * glow;
    }
    gl_FragColor = vec4(min(col, vec3(1.0)), 1.0);
}
