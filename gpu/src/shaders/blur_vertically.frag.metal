fragment float4 main0(
    float4 position [[position]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    constant BlurUniforms& blur_uniforms [[buffer(1)]],
    texture2d<float> zui_texture_10 [[texture(10)]],
    sampler zui_sampler [[sampler(0)]]) {
    return blurAlong(blur_uniforms, zui_texture_10, pixelCentre(draw_uniforms, position), false);
}
