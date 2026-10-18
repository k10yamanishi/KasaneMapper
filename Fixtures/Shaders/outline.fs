/*{
    "DESCRIPTION": "A glowing line along the edges of the surface. Good for tracing boxes, panels and windows. If the line looks thicker on the sides than on the top and bottom, set Surface Aspect to the surface's width ÷ height.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "lineColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [0.2, 0.85, 1.0, 1.0] },
        { "NAME": "width", "LABEL": "Width", "TYPE": "float", "DEFAULT": 0.03, "MIN": 0.002, "MAX": 0.25 },
        { "NAME": "glow", "LABEL": "Glow", "TYPE": "float", "DEFAULT": 0.05, "MIN": 0.0, "MAX": 0.3 },
        { "NAME": "pulse", "LABEL": "Pulses per Second", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 4.0 },
        { "NAME": "fillAmount", "LABEL": "Fill", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "aspect", "LABEL": "Surface Aspect", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.25, "MAX": 4.0 }
    ]
}*/

void main() {
    vec2 uv = isf_FragNormCoord;
    // 一番近い辺までの距離。高さを 1 として測る
    float d = min(min(uv.x, 1.0 - uv.x) * aspect, min(uv.y, 1.0 - uv.y));
    float aa = abs(dFdx(d)) + abs(dFdy(d));
    float core = 1.0 - smoothstep(width - aa, width + aa, d);
    float halo = glow > 0.0 ? exp(-max(d - width, 0.0) / glow) * 0.6 : 0.0;
    float beat = pulse > 0.0 ? 0.65 + 0.35 * cos(TIME * pulse * 6.2831853) : 1.0;
    float v = max(core, halo) * beat + fillAmount * 0.5;
    gl_FragColor = vec4(lineColor.rgb * min(v, 1.0), 1.0);
}
