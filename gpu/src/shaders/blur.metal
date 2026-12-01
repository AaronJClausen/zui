struct BlurUniforms {
    float4 blur_region;
    uint blur_tap_count;
    float4 blur_taps[65];
};

float2 blurTapOffsetAndWeight(constant BlurUniforms& blur_uniforms, uint tap) {
    float4 pair = blur_uniforms.blur_taps[tap / 2u];
    return (tap & 1u) == 0u ? pair.xy : pair.zw;
}

float4 blurAlong(constant BlurUniforms& blur_uniforms, texture2d<float> source, float2 centre, bool along_rows) {
    float4 region = blur_uniforms.blur_region;
    float along = along_rows ? centre.x : centre.y;
    float first_centre = (along_rows ? region.x : region.y) + 0.5;
    float last_centre = (along_rows ? region.z : region.w) - 0.5;
    int last_index = int(last_centre - 0.5);
    int2 pixel = int2(floor(centre));
    float4 sum = float4(0.0);
    for (uint tap = 0u; tap < blur_uniforms.blur_tap_count; tap++) {
        float2 offset_and_weight = blurTapOffsetAndWeight(blur_uniforms, tap);
        float sampled = clamp(along + offset_and_weight.x, first_centre, last_centre) - 0.5;
        float near = floor(sampled);
        float far_share = sampled - near;
        int near_index = int(near);
        int far_index = min(near_index + 1, last_index);
        int2 near_at = along_rows ? int2(near_index, pixel.y) : int2(pixel.x, near_index);
        int2 far_at = along_rows ? int2(far_index, pixel.y) : int2(pixel.x, far_index);
        float4 near_texel = source.read(uint2(near_at));
        float4 far_texel = source.read(uint2(far_at));
        sum += (near_texel + (far_texel - near_texel) * far_share) * offset_and_weight.y;
    }
    return sum;
}
