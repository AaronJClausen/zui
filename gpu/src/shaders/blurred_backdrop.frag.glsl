void main() {
    vec2 centre = pixelCentre();
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    float level = quantize(shapeCoverage(localPoint(centre), shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    premultiplied_color = blurAlong(centre, false) * level;
}
