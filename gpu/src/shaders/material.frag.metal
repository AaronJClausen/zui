struct MaterialUniforms {
    float4 material_parameters[2];
};

float4 zuiMaterialColor(float2 position, float2 size, float4 fallback, constant MaterialUniforms& material_uniforms);

fragment float4 main0(
    Varyings varyings [[stage_in]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    constant MaterialUniforms& material_uniforms [[buffer(1)]],
    sampler zui_sampler [[sampler(0)]]) {
    float2 centre = pixelCentre(draw_uniforms, varyings.position);
    float clip_coverage = clipCoverage(varyings, centre);
    if (clip_coverage == 0.0) discard_fragment();
    float2 p = localPoint(varyings, centre);
    float4 box = varyings.shape_bounds;
    float level = quantize(shapeCoverage(varyings, p, box, varyings.shape_radii, varyings.shape.y) * clip_coverage);
    if (level == 0.0) discard_fragment();
    return covered(zuiMaterialColor(p - box.xy, box.zw - box.xy, varyings.first_color, material_uniforms), level);
}
