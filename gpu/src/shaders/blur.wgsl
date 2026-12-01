struct BlurUniforms {
    blur_region: vec4<f32>,
    blur_tap_count: u32,
    blur_taps: array<vec4<f32>, 65>,
};

@group(1) @binding(1) var<uniform> blur_uniforms: BlurUniforms;

@group(0) @binding(10) var zui_texture_10: texture_2d<f32>;

fn blurTapOffsetAndWeight(tap: u32) -> vec2<f32> {
    let pair = blur_uniforms.blur_taps[tap / 2u];
    return select(pair.zw, pair.xy, (tap & 1u) == 0u);
}

fn blurAlong(centre: vec2<f32>, along_rows: bool) -> vec4<f32> {
    let region = blur_uniforms.blur_region;
    let along = select(centre.y, centre.x, along_rows);
    let first_centre = select(region.y, region.x, along_rows) + 0.5;
    let last_centre = select(region.w, region.z, along_rows) - 0.5;
    let last_index = i32(last_centre - 0.5);
    let pixel = vec2<i32>(floor(centre));
    var sum = vec4<f32>(0.0);
    for (var tap = 0u; tap < blur_uniforms.blur_tap_count; tap++) {
        let offset_and_weight = blurTapOffsetAndWeight(tap);
        let sampled = clamp(along + offset_and_weight.x, first_centre, last_centre) - 0.5;
        let near = floor(sampled);
        let far_share = sampled - near;
        let near_index = i32(near);
        let far_index = min(near_index + 1, last_index);
        let near_at = select(vec2<i32>(pixel.x, near_index), vec2<i32>(near_index, pixel.y), along_rows);
        let far_at = select(vec2<i32>(pixel.x, far_index), vec2<i32>(far_index, pixel.y), along_rows);
        let near_texel = textureLoad(zui_texture_10, near_at, 0);
        let far_texel = textureLoad(zui_texture_10, far_at, 0);
        sum += (near_texel + (far_texel - near_texel) * far_share) * offset_and_weight.y;
    }
    return sum;
}
