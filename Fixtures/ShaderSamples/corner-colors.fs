/*{
    "DESCRIPTION": "Sample of a vertex shader (.vs). The colors are set at the four corners in corner-colors.vs and blended across the picture.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "speed", "LABEL": "Speed", "TYPE": "float", "DEFAULT": 0.3, "MIN": 0.0, "MAX": 2.0 }
    ]
}*/

// corner-colors.vs が四隅で決めた色。間は GPU が混ぜる
varying vec3 cornerColor;
varying vec2 rings[2];

void main() {
    float a = 0.5 + 0.5 * sin(length(rings[0]) * 40.0 - TIME * 4.0);
    float b = 0.5 + 0.5 * sin(length(rings[1]) * 40.0 + TIME * 3.0);
    gl_FragColor = vec4(cornerColor * (0.6 + 0.4 * a * b), 1.0);
}
