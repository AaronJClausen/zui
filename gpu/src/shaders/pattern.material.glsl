const float pattern_tau = 6.2831853;

vec4 patternColor(float red_and_green, float blue_and_alpha) {
    vec2 packed_channels = vec2(red_and_green, blue_and_alpha);
    vec2 high = floor(packed_channels / 256.0);
    vec2 low = packed_channels - high * 256.0;
    return vec4(high.x, low.x, high.y, low.y) / 255.0;
}

float patternSheen(vec2 point, vec2 size, float phase) {
    float along = dot(point / max(size, vec2(1.0)), vec2(0.5));
    float from_band = along - (fract(phase) * 1.6 - 0.3);
    return exp(-from_band * from_band * 60.0);
}

float patternAurora(vec2 point, float scale, float phase) {
    vec2 at = point / max(scale, 1.0);
    float turn = phase * pattern_tau;
    float curtain = sin(at.x * 1.7 + turn + 1.3 * sin(at.y * 0.8 - turn * 0.5));
    float ripple = sin(at.y * 2.3 - turn * 0.7 + sin(at.x * 0.9 + turn));
    return clamp(0.5 + 0.3 * curtain + 0.2 * ripple, 0.0, 1.0);
}

vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback) {
    vec4 first = patternColor(material_parameters[0].x, material_parameters[0].y);
    vec4 second = patternColor(material_parameters[0].z, material_parameters[0].w);
    float pattern = material_parameters[1].x;
    float phase = material_parameters[1].y;
    float amount = 0.0;
    if (pattern > 1.5) {
        amount = patternAurora(point, material_parameters[1].z, phase);
    } else if (pattern > 0.5) {
        amount = patternSheen(point, size, phase);
    }
    return mix(first, second, amount);
}
