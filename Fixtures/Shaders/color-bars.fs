/*{
    "DESCRIPTION": "Color bars like a TV test signal, for checking colors and brightness. The bottom row has near-black steps for setting the black level.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Test Pattern"],
    "INPUTS": [
        { "NAME": "level", "LABEL": "Level", "TYPE": "long", "DEFAULT": 0, "VALUES": [0, 1], "LABELS": ["75%", "100%"] }
    ]
}*/

vec3 bar(int i, float v) {
    // 白、黄、シアン、緑、マゼンタ、赤、青
    if (i == 0) return vec3(v, v, v);
    if (i == 1) return vec3(v, v, 0.0);
    if (i == 2) return vec3(0.0, v, v);
    if (i == 3) return vec3(0.0, v, 0.0);
    if (i == 4) return vec3(v, 0.0, v);
    if (i == 5) return vec3(v, 0.0, 0.0);
    return vec3(0.0, 0.0, v);
}

void main() {
    vec2 uv = isf_FragNormCoord;
    float v = level == 1 ? 1.0 : 0.75;
    int column = int(min(floor(uv.x * 7.0), 6.0));
    vec3 col;
    if (uv.y > 1.0 / 3.0) {
        col = bar(column, v);
    } else if (uv.y > 0.25) {
        // 上の段の逆順 (青、黒、マゼンタ、黒、シアン、黒、白)
        col = (column % 2 == 1) ? vec3(0.0) : bar(6 - column, v);
    } else {
        float x = uv.x;
        if (x < 5.0 / 28.0) {
            col = vec3(0.0, 0.13, 0.3);
        } else if (x < 10.0 / 28.0) {
            col = vec3(1.0);
        } else if (x < 15.0 / 28.0) {
            col = vec3(0.2, 0.0, 0.42);
        } else if (x < 20.0 / 28.0) {
            col = vec3(0.0);
        } else if (x < 20.0 / 28.0 + 1.0 / 21.0) {
            col = vec3(0.0);
        } else if (x < 20.0 / 28.0 + 2.0 / 21.0) {
            col = vec3(0.04);
        } else if (x < 20.0 / 28.0 + 3.0 / 21.0) {
            col = vec3(0.08);
        } else {
            col = vec3(0.0);
        }
    }
    gl_FragColor = vec4(col, 1.0);
}
