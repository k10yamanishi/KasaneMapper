/*{
    "DESCRIPTION": "Randomly slices and shifts the input with color fringes, like a broken digital signal.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Glitch"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "amount", "LABEL": "Amount", "TYPE": "float", "DEFAULT": 0.5, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "slices", "LABEL": "Slices", "TYPE": "float", "STEP": 1.0, "DEFAULT": 24.0, "MIN": 2.0, "MAX": 100.0 },
        { "NAME": "rate", "LABEL": "Changes per Second", "TYPE": "float", "DEFAULT": 8.0, "MIN": 0.5, "MAX": 30.0 },
        { "NAME": "colorSplit", "LABEL": "Color Split", "TYPE": "bool", "DEFAULT": true }
    ]
}*/

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void main() {
    vec2 uv = isf_FragNormCoord;
    float tick = floor(TIME * rate);
    float slice = floor(uv.y * slices);
    float r = hash21(vec2(slice, tick));
    // 選ばれた帯だけ横にずらす。amount が大きいほど多くの帯がずれる
    float hit = step(1.0 - amount * 0.6, r);
    float shift = (hash21(vec2(slice + 3.1, tick + 7.7)) - 0.5) * 0.2 * amount * hit;
    vec2 p = vec2(fract(uv.x + shift), uv.y);
    vec4 c = IMG_NORM_PIXEL(inputImage, p);
    if (colorSplit) {
        float split = 0.01 * amount * (0.3 + hit);
        c.r = IMG_NORM_PIXEL(inputImage, vec2(fract(p.x + split), p.y)).r;
        c.b = IMG_NORM_PIXEL(inputImage, vec2(fract(p.x - split), p.y)).b;
    }
    // ときどき色を反転した帯を混ぜる
    if (hit > 0.5 && hash21(vec2(slice, tick + 1.3)) > 0.85) c.rgb = 1.0 - c.rgb;
    gl_FragColor = c;
}
