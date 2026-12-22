fragment float4 main0(
    float4 position [[position]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    constant BackdropReductionUniforms& reduction_uniforms [[buffer(1)]],
    texture2d<float> zui_texture_10 [[texture(10)]],
    sampler zui_sampler [[sampler(0)]]) {
    int factor = int(reduction_uniforms.reduction_factor);
    int2 region_first = int2(reduction_uniforms.reduced_region.xy);
    int2 first = region_first + (int2(floor(pixelCentre(draw_uniforms, position))) - 1) * factor;
    int2 last = int2(reduction_uniforms.reduced_region.zw) - 1;
    float4 sum = float4(0.0);
    for (int row = 0; row < factor; row++) {
        for (int column = 0; column < factor; column++) {
            sum += zui_texture_10.read(uint2(clamp(first + int2(column, row), region_first, last)));
        }
    }
    return sum / float(factor * factor);
}
