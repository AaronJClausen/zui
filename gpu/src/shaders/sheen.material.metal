float4 zuiMaterialColor(float2 position, float2 size, float4 fallback, constant MaterialUniforms& material_uniforms) {
    float along = dot(position / max(size, float2(1.0)), float2(0.5));
    float from_band = along - (fract(material_uniforms.material_parameters[1].x) * 1.6 - 0.3);
    float amount = exp(-from_band * from_band * 60.0);
    return mix(fallback, material_uniforms.material_parameters[0], float4(amount));
}
