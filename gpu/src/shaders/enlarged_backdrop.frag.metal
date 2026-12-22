float4 enlargedBackdrop(constant BackdropReductionUniforms& reduction_uniforms, texture2d<float> source, float2 centre) {
    float2 sampled = (centre - reduction_uniforms.reduced_region.xy) / float(reduction_uniforms.reduction_factor) + 0.5;
    float2 near = floor(sampled);
    float2 far_share = sampled - near;
    int2 near_at = int2(near);
    int2 far_at = near_at + 1;
    float4 upper = mix(source.read(uint2(near_at)), source.read(uint2(int2(far_at.x, near_at.y))), far_share.x);
    float4 lower = mix(source.read(uint2(int2(near_at.x, far_at.y))), source.read(uint2(far_at)), far_share.x);
    return mix(upper, lower, far_share.y);
}

fragment float4 main0(
    Varyings varyings [[stage_in]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    constant BackdropReductionUniforms& reduction_uniforms [[buffer(1)]],
    texture2d<float> zui_texture_10 [[texture(10)]],
    sampler zui_sampler [[sampler(0)]]) {
    float2 centre = pixelCentre(draw_uniforms, varyings.position);
    float clip_coverage = clipCoverage(varyings, centre);
    if (clip_coverage == 0.0) discard_fragment();
    float level = quantize(shapeCoverage(varyings, localPoint(varyings, centre), varyings.shape_bounds, varyings.shape_radii, varyings.shape.y) * clip_coverage);
    if (level == 0.0) discard_fragment();
    return enlargedBackdrop(reduction_uniforms, zui_texture_10, centre) * level;
}
