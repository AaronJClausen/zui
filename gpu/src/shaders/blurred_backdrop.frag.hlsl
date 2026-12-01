float4 main(Varyings varyings) : SV_Target {
    readVaryings(varyings);
    float2 centre = pixelCentre(varyings.position);
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    float level = quantize(shapeCoverage(localPoint(centre), shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    return blurAlong(centre, false) * level;
}
