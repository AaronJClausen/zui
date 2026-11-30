@include include/primitive.glsl

@fs material_fs
@include_block coverage

layout(binding=2) uniform material_params {
    vec4 material_first;
    vec4 material_second;
    // Width and height in layout units, and the width of one wave.
    vec4 size_and_scale;
    // The pattern: 0 solid, 1 sheen, 2 aurora; and its phase in turns.
    vec4 pattern_and_phase;
};

const float tau = 6.2831853;

float sheen(vec2 local, vec2 size, float phase) {
    float along = dot(local / max(size, vec2(1.0)), vec2(0.5));
    float from_band = along - (fract(phase) * 1.6 - 0.3);
    return exp(-from_band * from_band * 60.0);
}

float aurora(vec2 local, float scale, float phase) {
    vec2 point = local / max(scale, 1.0);
    float turn = phase * tau;
    float curtain = sin(point.x * 1.7 + turn + 1.3 * sin(point.y * 0.8 - turn * 0.5));
    float ripple = sin(point.y * 2.3 - turn * 0.7 + sin(point.x * 0.9 + turn));
    return clamp(0.5 + 0.3 * curtain + 0.2 * ripple, 0.0, 1.0);
}

void main() {
    vec2 centre = pixelCentre();
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    vec2 p = localPoint(centre);
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    vec2 local = (p - shape_bounds.xy) / colors_and_scale.y;
    float amount = 0.0;
    if (pattern_and_phase.x > 1.5) {
        amount = aurora(local, size_and_scale.z, pattern_and_phase.y);
    } else if (pattern_and_phase.x > 0.5) {
        amount = sheen(local, size_and_scale.xy, pattern_and_phase.y);
    }
    frag_color = covered(mix(material_first, material_second, amount), level);
}
@end

@program material vs material_fs
