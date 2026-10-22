varying vec3 cornerColor;
varying vec2 rings[2];

vec3 hue(float h) {
    return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
}

void main() {
    isf_vertShaderInit();
    // 四隅ごとに色相をずらし、時間で回す
    vec2 corner = isf_FragNormCoord;
    cornerColor = hue(fract(corner.x * 0.25 + corner.y * 0.5 + TIME * speed));
    // 2 つの中心からの位置 (間は線形に補間される)
    vec2 aspect = vec2(RENDERSIZE.x / RENDERSIZE.y, 1.0);
    rings[0] = (corner - vec2(0.3, 0.5)) * aspect;
    rings[1] = (corner - vec2(0.7, 0.5)) * aspect;
}
