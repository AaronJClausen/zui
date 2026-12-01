float4 zuiMaterialColor(float2 position, float2 size, float4 fallback) {
    float along = dot(position / max(size, (float2)1.0), (float2)0.5);
    float from_band = along - (frac(material_parameters[1].x) * 1.6 - 0.3);
    float amount = exp(-from_band * from_band * 60.0);
    return lerp(fallback, material_parameters[0], amount);
}
