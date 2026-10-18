/*{
    "DESCRIPTION": "Adjusts the brightness, contrast, saturation and hue of the input. Tint multiplies the colors, for example to warm up a cold video.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Color Adjustment"],
    "INPUTS": [
        { "NAME": "inputImage", "LABEL": "Input", "TYPE": "image" },
        { "NAME": "brightness", "LABEL": "Brightness", "TYPE": "float", "DEFAULT": 0.0, "MIN": -1.0, "MAX": 1.0 },
        { "NAME": "contrast", "LABEL": "Contrast", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.0, "MAX": 3.0 },
        { "NAME": "saturation", "LABEL": "Saturation", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.0, "MAX": 3.0 },
        { "NAME": "hueShift", "LABEL": "Hue", "TYPE": "float", "DEFAULT": 0.0, "MIN": 0.0, "MAX": 1.0 },
        { "NAME": "gamma", "LABEL": "Gamma", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.2, "MAX": 3.0 },
        { "NAME": "tint", "LABEL": "Tint", "TYPE": "color", "DEFAULT": [1.0, 1.0, 1.0, 1.0] },
        { "NAME": "invert", "LABEL": "Invert", "TYPE": "bool", "DEFAULT": false }
    ]
}*/

void main() {
    vec4 src = IMG_THIS_NORM_PIXEL(inputImage);
    vec3 c = src.rgb;
    // 色相は YIQ の色の面で回す
    float y = dot(c, vec3(0.299, 0.587, 0.114));
    float i = dot(c, vec3(0.596, -0.274, -0.322));
    float q = dot(c, vec3(0.211, -0.523, 0.312));
    float a = hueShift * 6.2831853;
    float i2 = i * cos(a) - q * sin(a);
    float q2 = i * sin(a) + q * cos(a);
    c = vec3(y + 0.956 * i2 + 0.621 * q2, y - 0.272 * i2 - 0.647 * q2, y - 1.106 * i2 + 1.703 * q2);
    c = mix(vec3(dot(c, vec3(0.299, 0.587, 0.114))), c, saturation);
    c = (c - 0.5) * contrast + 0.5 + brightness;
    c = pow(clamp(c, 0.0, 1.0), vec3(1.0 / gamma));
    c *= tint.rgb;
    if (invert) c = 1.0 - c;
    gl_FragColor = vec4(c, src.a);
}
