/*{
    "DESCRIPTION": "Fills the surface with one color. Pick any color, unlike the fixed colors in Built-in Visuals.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Generator"],
    "INPUTS": [
        { "NAME": "fillColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [1.0, 0.85, 0.6, 1.0] },
        { "NAME": "brightness", "LABEL": "Brightness", "TYPE": "float", "DEFAULT": 1.0, "MIN": 0.0, "MAX": 1.0 }
    ]
}*/

void main() {
    gl_FragColor = vec4(fillColor.rgb * brightness, 1.0);
}
