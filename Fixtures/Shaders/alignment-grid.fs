/*{
    "DESCRIPTION": "A grid with an inscribed circle, diagonals and a center cross for lining up surfaces. Straight lines should look straight and the circle should touch all four sides.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Test Pattern"],
    "INPUTS": [
        { "NAME": "columns", "LABEL": "Columns", "TYPE": "float", "STEP": 1.0, "DEFAULT": 16.0, "MIN": 1.0, "MAX": 64.0 },
        { "NAME": "rows", "LABEL": "Rows", "TYPE": "float", "STEP": 1.0, "DEFAULT": 9.0, "MIN": 1.0, "MAX": 64.0 },
        { "NAME": "lineWidth", "LABEL": "Line Width (px)", "TYPE": "float", "DEFAULT": 2.0, "MIN": 1.0, "MAX": 10.0 },
        { "NAME": "showCircle", "LABEL": "Circle", "TYPE": "bool", "DEFAULT": true },
        { "NAME": "showDiagonals", "LABEL": "Diagonals", "TYPE": "bool", "DEFAULT": true },
        { "NAME": "cornerColors", "LABEL": "Corner Colors", "TYPE": "bool", "DEFAULT": true },
        { "NAME": "lineColor", "LABEL": "Line Color", "TYPE": "color", "DEFAULT": [1.0, 1.0, 1.0, 1.0] },
        { "NAME": "background", "LABEL": "Background", "TYPE": "color", "DEFAULT": [0.0, 0.0, 0.0, 1.0] }
    ]
}*/

// 値 v が 0 になる線の濃さ。g は v の 1 ピクセルあたりの変化 (線の太さをピクセルで揃える)
float lineAt(float v, float g, float widthPx) {
    float px = abs(v) / max(g, 1e-6);
    return 1.0 - smoothstep(widthPx * 0.5 - 0.5, widthPx * 0.5 + 0.5, px);
}

float lineAt(float v, float widthPx) {
    return lineAt(v, length(vec2(dFdx(v), dFdy(v))), widthPx);
}

void main() {
    vec2 uv = isf_FragNormCoord;
    vec3 col = background.rgb;
    if (cornerColors) {
        // 左上 赤、右上 緑、右下 青、左下 黄 (向きの確認用)
        float size = 0.12;
        vec3 corner = vec3(0.0);
        float inCorner = 0.0;
        if (uv.x + (1.0 - uv.y) < size * 2.0) { corner = vec3(0.8, 0.1, 0.1); inCorner = 1.0; }
        if ((1.0 - uv.x) + (1.0 - uv.y) < size * 2.0) { corner = vec3(0.1, 0.7, 0.1); inCorner = 1.0; }
        if ((1.0 - uv.x) + uv.y < size * 2.0) { corner = vec3(0.15, 0.3, 0.9); inCorner = 1.0; }
        if (uv.x + uv.y < size * 2.0) { corner = vec3(0.85, 0.75, 0.1); inCorner = 1.0; }
        col = mix(col, corner, inCorner * 0.6);
    }
    float m = 0.0;
    // 格子 (外枠も含む)
    vec2 cell = uv * vec2(columns, rows);
    // fract の継ぎ目で微分が跳ねないよう、変化の量は元の座標から取る
    m = max(m, lineAt(fract(cell.x + 0.5) - 0.5, length(vec2(dFdx(cell.x), dFdy(cell.x))), lineWidth));
    m = max(m, lineAt(fract(cell.y + 0.5) - 0.5, length(vec2(dFdx(cell.y), dFdy(cell.y))), lineWidth));
    m = max(m, lineAt(min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)), lineWidth * 2.0));
    // 中心の十字は太く
    m = max(m, lineAt(uv.x - 0.5, lineWidth * 2.0) * step(abs(uv.y - 0.5), 0.08));
    m = max(m, lineAt(uv.y - 0.5, lineWidth * 2.0) * step(abs(uv.x - 0.5), 0.08));
    if (showCircle) {
        m = max(m, lineAt(length(uv - 0.5) - 0.5, lineWidth));
    }
    if (showDiagonals) {
        m = max(m, lineAt(uv.x - uv.y, lineWidth));
        m = max(m, lineAt(uv.x + uv.y - 1.0, lineWidth));
    }
    gl_FragColor = vec4(mix(col, lineColor.rgb, m), 1.0);
}
