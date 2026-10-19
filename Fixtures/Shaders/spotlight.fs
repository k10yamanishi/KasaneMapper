/*{
    "DESCRIPTION": "Soft spotlights wandering over the surface. Turn on Colorful to give each light its own color.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "count", "LABEL": "Lights", "TYPE": "float", "STEP": 1.0, "DEFAULT": 3.0, "MIN": 1.0, "MAX": 8.0 },
        { "NAME": "radius", "LABEL": "Size", "TYPE": "float", "DEFAULT": 0.25, "MIN": 0.05, "MAX": 0.8 },
        { "NAME": "softness", "LABEL": "Softness", "TYPE": "float", "DEFAULT": 0.5, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.3, "MIN": 0.0, "MAX": 2.0 },
        { "NAME": "lightColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [1.0, 0.95, 0.85, 1.0] },
        { "NAME": "colorful", "LABEL": "Colorful", "TYPE": "bool", "DEFAULT": false },
        { "NAME": "ambient", "LABEL": "Background Light", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 0.5 }
    ]
}*/

vec3 hue(float h) {
    return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
}

void main() {
    float aspect = RENDERSIZE.x / RENDERSIZE.y;
    vec2 p = (isf_FragNormCoord - 0.5) * vec2(aspect, 1.0);
    vec3 col = lightColor.rgb * ambient;
    int n = int(count);
    for (int i = 0; i < 8; i++) {
        if (i >= n) break;
        float fi = float(i);
        float t = TIME * speed + fi * 2.39;
        // 光ごとに違う周期で 8 の字を描くように動かす
        vec2 center = vec2(sin(t * (0.7 + fi * 0.13)) * (aspect * 0.5 - radius * 0.5),
                           sin(t * (1.1 + fi * 0.07) + fi) * (0.5 - radius * 0.5));
        float d = length(p - center);
        float light = 1.0 - smoothstep(radius * (1.0 - softness), radius, d);
        vec3 c = colorful ? hue(fi / max(count, 1.0)) * 0.6 + 0.4 * lightColor.rgb : lightColor.rgb;
        col += c * light;
    }
    gl_FragColor = vec4(min(col, vec3(1.0)), 1.0);
}
