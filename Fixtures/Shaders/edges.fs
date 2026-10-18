/*{
    "DESCRIPTION": "Finds the outlines in the input and makes them glow, like neon tubes.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Stylize"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "strength", "LABEL": "Strength", "TYPE": "float", "DEFAULT": 2.0, "MIN": 0.5, "MAX": 8.0 },
        { "NAME": "colorMode", "LABEL": "Color", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1], "LABELS": ["Original Colors", "Single Color"] },
        { "NAME": "edgeColor", "LABEL": "Edge Color", "TYPE": "color", "DEFAULT": [0.2, 1.0, 0.9, 1.0] },
        { "NAME": "original", "LABEL": "Original Picture", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 1.0 }
    ]
}*/

float luma(vec2 uv) {
    return dot(IMG_NORM_PIXEL(inputImage, uv).rgb, vec3(0.299, 0.587, 0.114));
}

void main() {
    vec2 uv = isf_FragNormCoord;
    vec2 px = 1.0 / RENDERSIZE;
    // ソーベルフィルター
    float tl = luma(uv + px * vec2(-1.0, 1.0));
    float t = luma(uv + px * vec2(0.0, 1.0));
    float tr = luma(uv + px * vec2(1.0, 1.0));
    float l = luma(uv + px * vec2(-1.0, 0.0));
    float r = luma(uv + px * vec2(1.0, 0.0));
    float bl = luma(uv + px * vec2(-1.0, -1.0));
    float b = luma(uv + px * vec2(0.0, -1.0));
    float br = luma(uv + px * vec2(1.0, -1.0));
    float gx = (tr + 2.0 * r + br) - (tl + 2.0 * l + bl);
    float gy = (tl + 2.0 * t + tr) - (bl + 2.0 * b + br);
    float edge = clamp(length(vec2(gx, gy)) * strength, 0.0, 1.0);
    vec4 src = IMG_THIS_NORM_PIXEL(inputImage);
    vec3 c = colorMode == 1 ? edgeColor.rgb : src.rgb * 1.5;
    gl_FragColor = vec4(min(c * edge + src.rgb * original, vec3(1.0)), src.a);
}
