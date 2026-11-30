@include include/primitive.glsl

@fs backdrop_fs
@include_block coverage

layout(binding=10) uniform texture2D blurred;
layout(binding=2) uniform sampler blurred_sampler;
@image_sample_type blurred unfilterable_float
@sampler_type blurred_sampler nonfiltering

// What lies beneath, blurred into a target of this one's size, over the
// rectangle's shape.
void main() {
    vec2 centre = pixelCentre();
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    vec2 p = localPoint(centre);
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    frag_color = texelFetch(sampler2D(blurred, blurred_sampler), ivec2(gl_FragCoord.xy), 0) * level;
}
@end

@program backdrop vs backdrop_fs
