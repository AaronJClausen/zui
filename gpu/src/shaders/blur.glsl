ZUI_UNIFORM_BLOCK(1) uniform zui_uniforms_1 {
    vec4 blur_region;
    uint blur_tap_count;
    vec4 blur_taps[65];
};

ZUI_TEXTURE(10, zui_texture_10)

vec2 blurTapOffsetAndWeight(uint tap) {
    vec4 pair = blur_taps[tap / 2u];
    return (tap & 1u) == 0u ? pair.xy : pair.zw;
}

vec4 blurAlong(vec2 centre, bool along_rows) {
    float along = along_rows ? centre.x : centre.y;
    float first_centre = (along_rows ? blur_region.x : blur_region.y) + 0.5;
    float last_centre = (along_rows ? blur_region.z : blur_region.w) - 0.5;
    int last_index = int(last_centre - 0.5);
    ivec2 pixel = ivec2(floor(centre));
    vec4 sum = vec4(0.0);
    for (uint tap = 0u; tap < blur_tap_count; tap++) {
        vec2 offset_and_weight = blurTapOffsetAndWeight(tap);
        float sampled = clamp(along + offset_and_weight.x, first_centre, last_centre) - 0.5;
        float near = floor(sampled);
        float far_share = sampled - near;
        int near_index = int(near);
        int far_index = min(near_index + 1, last_index);
        ivec2 near_at = along_rows ? ivec2(near_index, pixel.y) : ivec2(pixel.x, near_index);
        ivec2 far_at = along_rows ? ivec2(far_index, pixel.y) : ivec2(pixel.x, far_index);
        vec4 near_texel = ZUI_FETCH(zui_texture_10, near_at);
        vec4 far_texel = ZUI_FETCH(zui_texture_10, far_at);
        sum += (near_texel + (far_texel - near_texel) * far_share) * offset_and_weight.y;
    }
    return sum;
}
