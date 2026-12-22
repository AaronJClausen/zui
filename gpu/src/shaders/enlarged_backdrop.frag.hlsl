float4 enlargedBackdrop(float2 centre) {
    float2 sampled = (centre - reduced_region.xy) / float(reduction_factor) + 0.5;
    float2 near = floor(sampled);
    float2 far_share = sampled - near;
    int2 near_at = int2(near);
    int2 far_at = near_at + 1;
    float4 upper = lerp(zui_texture_10.Load(int3(near_at, 0)), zui_texture_10.Load(int3(far_at.x, near_at.y, 0)), far_share.x);
    float4 lower = lerp(zui_texture_10.Load(int3(near_at.x, far_at.y, 0)), zui_texture_10.Load(int3(far_at, 0)), far_share.x);
    return lerp(upper, lower, far_share.y);
}

float4 main(Varyings varyings) : SV_Target {
    readVaryings(varyings);
    float2 centre = pixelCentre(varyings.position);
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    float level = quantize(shapeCoverage(localPoint(centre), shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    return enlargedBackdrop(centre) * level;
}
