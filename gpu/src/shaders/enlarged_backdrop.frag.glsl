vec4 enlargedBackdrop(vec2 centre) {
    vec2 sampled = (centre - reduced_region.xy) / float(reduction_factor) + 0.5;
    vec2 near = floor(sampled);
    vec2 far_share = sampled - near;
    ivec2 near_at = ivec2(near);
    ivec2 far_at = near_at + 1;
    vec4 upper = mix(ZUI_FETCH(zui_texture_10, near_at), ZUI_FETCH(zui_texture_10, ivec2(far_at.x, near_at.y)), far_share.x);
    vec4 lower = mix(ZUI_FETCH(zui_texture_10, ivec2(near_at.x, far_at.y)), ZUI_FETCH(zui_texture_10, far_at), far_share.x);
    return mix(upper, lower, far_share.y);
}

void main() {
    vec2 centre = pixelCentre();
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    float level = quantize(shapeCoverage(localPoint(centre), shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    premultiplied_color = enlargedBackdrop(centre) * level;
}
