/*{
    "DESCRIPTION": "Sample of IMPORTED. Shows picture.png from the same folder as this file, with a gentle wave.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "amount", "LABEL": "Wave", "TYPE": "float", "DEFAULT": 0.02, "MIN": 0.0, "MAX": 0.1 }
    ],
    "IMPORTED": {
        "picture": { "PATH": "picture.png" }
    }
}*/

void main() {
    vec2 uv = isf_FragNormCoord;
    uv.x += sin(uv.y * 12.0 + TIME * 2.0) * amount;
    // 画像の入力と同じく IMG_NORM_PIXEL で読む (左下が原点)
    gl_FragColor = IMG_NORM_PIXEL(picture, uv);
}
