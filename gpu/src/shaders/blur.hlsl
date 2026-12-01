cbuffer zui_uniforms_1 : register(b1) {
    float4 blur_region;
    uint blur_tap_count;
    float4 blur_taps[65];
};

Texture2D<float4> zui_texture_10 : register(t10);

float2 blurTapOffsetAndWeight(uint tap) {
    float4 pair = blur_taps[tap / 2u];
    return (tap & 1u) == 0u ? pair.xy : pair.zw;
}

float4 blurAlong(float2 centre, bool along_rows) {
    float along = along_rows ? centre.x : centre.y;
    float first_centre = (along_rows ? blur_region.x : blur_region.y) + 0.5;
    float last_centre = (along_rows ? blur_region.z : blur_region.w) - 0.5;
    int last_index = int(last_centre - 0.5);
    int2 pixel = int2(floor(centre));
    float4 sum = (float4)0.0;
    for (uint tap = 0u; tap < blur_tap_count; tap++) {
        float2 offset_and_weight = blurTapOffsetAndWeight(tap);
        float sampled = clamp(along + offset_and_weight.x, first_centre, last_centre) - 0.5;
        float near = floor(sampled);
        float far_share = sampled - near;
        int near_index = int(near);
        int far_index = min(near_index + 1, last_index);
        int2 near_at = along_rows ? int2(near_index, pixel.y) : int2(pixel.x, near_index);
        int2 far_at = along_rows ? int2(far_index, pixel.y) : int2(pixel.x, far_index);
        float4 near_texel = zui_texture_10.Load(int3(near_at, 0));
        float4 far_texel = zui_texture_10.Load(int3(far_at, 0));
        sum += (near_texel + (far_texel - near_texel) * far_share) * offset_and_weight.y;
    }
    return sum;
}
