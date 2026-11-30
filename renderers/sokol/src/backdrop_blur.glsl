@vs vs
layout(binding=0) uniform vs_params {
    // Left, top, right and bottom of the pixels drawn.
    vec4 region;
    // The target's width and height.
    vec4 target;
};

void main() {
    int corner = gl_VertexIndex;
    vec2 position = vec2((corner & 1) == 0 ? region.x : region.z, (corner & 2) == 0 ? region.y : region.w);
    gl_Position = vec4(position.x / target.x * 2.0 - 1.0, 1.0 - position.y / target.y * 2.0, 0.0, 1.0);
}
@end

@fs fs
layout(binding=1) uniform fs_params {
    // The axis blurred along, x and y, and the number of taps.
    vec4 axis_and_count;
    // The first and last pixel centres sampled along the axis, as the
    // fragment's coordinates count them.
    vec4 limits;
    vec4 source_size;
    // Each tap's offset from the pixel and its weight.
    vec4 taps[129];
};

layout(binding=0) uniform texture2D source;
layout(binding=0) uniform sampler source_sampler;

out vec4 frag_color;

void main() {
    vec2 axis = axis_and_count.xy;
    int count = int(axis_and_count.z);
    vec2 at = gl_FragCoord.xy;
    float along = dot(at, axis);
    vec4 sum = vec4(0.0);
    for (int tap = 0; tap < count; tap++) {
        float sampled = clamp(along + taps[tap].x, limits.x, limits.y);
        vec2 coordinate = at + axis * (sampled - along);
        sum += texture(sampler2D(source, source_sampler), coordinate / source_size.xy) * taps[tap].y;
    }
    frag_color = sum;
}
@end

@program backdrop_blur vs fs
