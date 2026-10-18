/*{
    "DESCRIPTION": "A grid of dots that grow and shrink in waves, like a halftone print or an LED panel.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "columns", "LABEL": "Columns", "TYPE": "float", "DEFAULT": 24.0, "MIN": 4.0, "MAX": 100.0 },
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.0, "MAX": 4.0 },
        { "NAME": "pattern", "LABEL": "Pattern", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1, 2], "LABELS": ["Ripple", "Wave", "Random"] },
        { "NAME": "dotColor", "LABEL": "Dot Color", "TYPE": "color", "DEFAULT": [1.0, 1.0, 1.0, 1.0] },
        { "NAME": "background", "LABEL": "Background", "TYPE": "color", "DEFAULT": [0.0, 0.0, 0.0, 1.0] }
    ]
}*/

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void main() {
    float aspect = RENDERSIZE.x / RENDERSIZE.y;
    vec2 q = isf_FragNormCoord * vec2(columns, columns / aspect);
    vec2 id = floor(q);
    vec2 f = fract(q) - 0.5;
    vec2 center = (id + 0.5) / vec2(columns, columns / aspect) - 0.5;
    center.x *= aspect;
    float t = TIME * speed;
    float level;
    if (pattern == 1) {
        level = 0.5 + 0.5 * sin(center.x * 6.0 + center.y * 3.0 - t * 2.0);
    } else if (pattern == 2) {
        float r = hash21(id);
        level = 0.5 + 0.5 * sin(t * (1.0 + r) + r * 30.0);
    } else {
        level = 0.5 + 0.5 * sin(length(center) * 14.0 - t * 3.0);
    }
    float radius = 0.48 * level;
    float d = length(f);
    float aa = abs(dFdx(q.x)) * 1.5;
    float m = 1.0 - smoothstep(radius - aa, radius + aa, d);
    gl_FragColor = vec4(mix(background.rgb, dotColor.rgb, m), 1.0);
}
