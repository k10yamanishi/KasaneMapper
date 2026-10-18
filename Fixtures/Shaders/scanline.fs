/*{
    "DESCRIPTION": "A bright line sweeping across, for checking that every projector shows motion. A Kasane Mapper sample generator.",
    "CREDIT": "Kasane Mapper",
    "ISFVSN": "2",
    "CATEGORIES": ["Test Pattern"],
    "INPUTS": [
        { "NAME": "lineColor", "LABEL": "Color", "TYPE": "color", "DEFAULT": [0.2, 0.9, 1.0, 1.0] },
        { "NAME": "width", "LABEL": "Width", "TYPE": "float", "DEFAULT": 0.04, "MIN": 0.005, "MAX": 0.3 },
        { "NAME": "vertical", "LABEL": "Vertical", "TYPE": "bool", "DEFAULT": true },
        { "NAME": "period", "LABEL": "Seconds per Sweep", "TYPE": "float", "DEFAULT": 3.0, "MIN": 0.5, "MAX": 10.0 }
    ]
}*/

void main() {
    float pos = mod(TIME / period, 1.0);
    float x = vertical ? isf_FragNormCoord.x : 1.0 - isf_FragNormCoord.y;
    float d = abs(x - pos);
    float glow = exp(-d * d / (width * width));
    gl_FragColor = vec4(lineColor.rgb * glow, 1.0);
}
