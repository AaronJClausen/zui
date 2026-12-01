#ifdef ZUI_PRESENT_SCRGB

struct PresentUniforms {
    float sdr_white;
};

float3 decodeSigned(float3 encoded) {
    float3 magnitude = abs(encoded);
    float3 low = magnitude / 12.92;
    float3 high = pow((magnitude + 0.055) / 1.055, float3(2.4));
    return sign(encoded) * select(high, low, magnitude <= float3(0.04045));
}

fragment float4 main0(
    float4 position [[position]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    constant PresentUniforms& present_uniforms [[buffer(1)]],
    texture2d<float> zui_texture_10 [[texture(10)]],
    sampler zui_sampler [[sampler(0)]]) {
    float4 scene = zui_texture_10.read(uint2(int2(floor(pixelCentre(draw_uniforms, position)))));
    return scene.a == 0.0 ? float4(0.0) : float4(decodeSigned(scene.rgb / scene.a) * scene.a * present_uniforms.sdr_white, scene.a);
}

#else

fragment float4 main0(
    float4 position [[position]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    texture2d<float> zui_texture_10 [[texture(10)]],
    sampler zui_sampler [[sampler(0)]]) {
    return zui_texture_10.read(uint2(int2(floor(pixelCentre(draw_uniforms, position)))));
}

#endif
