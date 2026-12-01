vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback) {
    float along = dot(point / max(size, vec2(1.0)), vec2(0.5));
    float from_band = along - (fract(material_parameters[1].x) * 1.6 - 0.3);
    float amount = exp(-from_band * from_band * 60.0);
    return mix(fallback, material_parameters[0], amount);
}
