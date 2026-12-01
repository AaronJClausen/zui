fragment float4 main0(
    Varyings varyings [[stage_in]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    constant BlurUniforms& blur_uniforms [[buffer(1)]],
    texture2d<float> zui_texture_10 [[texture(10)]],
    sampler zui_sampler [[sampler(0)]]) {
    float2 centre = pixelCentre(draw_uniforms, varyings.position);
    float clip_coverage = clipCoverage(varyings, centre);
    if (clip_coverage == 0.0) discard_fragment();
    float level = quantize(shapeCoverage(varyings, localPoint(varyings, centre), varyings.shape_bounds, varyings.shape_radii, varyings.shape.y) * clip_coverage);
    if (level == 0.0) discard_fragment();
    return blurAlong(blur_uniforms, zui_texture_10, centre, false) * level;
}
