fn enlargedBackdrop(centre: vec2<f32>) -> vec4<f32> {
    let sampled = (centre - reduction_uniforms.reduced_region.xy) / f32(reduction_uniforms.reduction_factor) + 0.5;
    let near = floor(sampled);
    let far_share = sampled - near;
    let near_at = vec2<i32>(near);
    let far_at = near_at + 1;
    let upper = mix(textureLoad(zui_texture_10, near_at, 0), textureLoad(zui_texture_10, vec2<i32>(far_at.x, near_at.y), 0), far_share.x);
    let lower = mix(textureLoad(zui_texture_10, vec2<i32>(near_at.x, far_at.y), 0), textureLoad(zui_texture_10, far_at, 0), far_share.x);
    return mix(upper, lower, far_share.y);
}

@fragment
fn main(varyings: Varyings) -> @location(0) vec4<f32> {
    readVaryings(varyings);
    let centre = pixelCentre(varyings.position);
    let clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) {
        discard;
    }
    let level = quantize(shapeCoverage(localPoint(centre), shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) {
        discard;
    }
    return enlargedBackdrop(centre) * level;
}
