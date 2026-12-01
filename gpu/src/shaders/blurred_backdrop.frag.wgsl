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
    return blurAlong(centre, false) * level;
}
