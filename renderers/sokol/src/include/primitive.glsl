@vs vs
layout(binding=0) uniform vs_params {
    // Width and height in pixels, whether colors arrive linear, and 0.
    vec4 target_and_colors;
    // The scene's texture index bound to each of the eight slots.
    vec4 slot_textures[2];
};

layout(binding=8) uniform texture2D clips;
layout(binding=9) uniform texture2D transforms;
layout(binding=1) uniform sampler table_sampler;
@image_sample_type clips unfilterable_float
@image_sample_type transforms unfilterable_float
@sampler_type table_sampler nonfiltering

in uvec4 header;
in uvec2 tables;
in vec4 bounds;
in vec4 radii;
in uvec4 atlas;
in vec4 edge;
in vec4 first;
in vec4 second;
in uvec2 texture_index;

flat out uvec4 shape;
flat out vec4 shape_bounds;
flat out vec4 shape_radii;
flat out vec4 shape_edge;
flat out vec4 first_color;
flat out vec4 second_color;
flat out vec4 clip;
flat out vec4 to_local_linear;
flat out vec4 to_local_offset;
flat out uvec4 atlas_rectangle;

const uint kind_shadow = 3u;

vec3 encodeSigned(vec3 linear) {
    vec3 magnitude = abs(linear);
    vec3 low = magnitude * 12.92;
    vec3 high = 1.055 * pow(magnitude, vec3(1.0 / 2.4)) - 0.055;
    return sign(linear) * mix(high, low, lessThanEqual(magnitude, vec3(0.0031308)));
}

vec4 workingColor(vec4 color) {
    return target_and_colors.z > 0.5 ? vec4(encodeSigned(color.rgb), color.a) : color;
}

vec2 applyMap(vec4 linear, vec2 offset, vec2 point) {
    return vec2(linear.x * point.x + linear.z * point.y + offset.x, linear.y * point.x + linear.w * point.y + offset.y);
}

uint slotOf(uint texture) {
    vec4 index = vec4(float(texture));
    bvec4 low = equal(slot_textures[0], index);
    bvec4 high = equal(slot_textures[1], index);
    if (low.x) return 0u;
    if (low.y) return 1u;
    if (low.z) return 2u;
    if (low.w) return 3u;
    if (high.x) return 4u;
    if (high.y) return 5u;
    if (high.z) return 6u;
    if (high.w) return 7u;
    return 0u;
}

void main() {
    vec4 painted = bounds;
    if (header.x == kind_shadow && edge.x > 0.0) {
        float reach = max(edge.x, 1.0);
        painted = bounds + vec4(-reach, -reach, reach, reach);
    }
    clip = texelFetch(sampler2D(clips, table_sampler), ivec2(int(tables.x), 0), 0);
    vec4 device = painted;
    to_local_linear = vec4(1.0, 0.0, 0.0, 1.0);
    to_local_offset = vec4(0.0);
    if (tables.y != 0u) {
        int first_texel = 3 * int(tables.y);
        vec4 a = texelFetch(sampler2D(transforms, table_sampler), ivec2(first_texel, 0), 0);
        vec4 b = texelFetch(sampler2D(transforms, table_sampler), ivec2(first_texel + 1, 0), 0);
        vec4 c = texelFetch(sampler2D(transforms, table_sampler), ivec2(first_texel + 2, 0), 0);
        vec2 to_device_offset = b.xy;
        vec2 corner_a = applyMap(a, to_device_offset, painted.xy);
        vec2 corner_b = applyMap(a, to_device_offset, painted.zy);
        vec2 corner_c = applyMap(a, to_device_offset, painted.zw);
        vec2 corner_d = applyMap(a, to_device_offset, painted.xw);
        device = vec4(min(min(corner_a, corner_b), min(corner_c, corner_d)), max(max(corner_a, corner_b), max(corner_c, corner_d)));
        to_local_linear = vec4(b.zw, c.xy);
        to_local_offset = vec4(c.zw, 1.0, 0.0);
    }
    vec2 target = target_and_colors.xy;
    vec4 touched = vec4(
        max(max(floor(device.x - 1.0), floor(clip.x)), 0.0),
        max(max(floor(device.y - 1.0), floor(clip.y)), 0.0),
        min(min(ceil(device.z + 1.0), ceil(clip.z)), target.x),
        min(min(ceil(device.w + 1.0), ceil(clip.w)), target.y));
    touched.zw = max(touched.zw, touched.xy);
    int corner = gl_VertexIndex;
    vec2 position = vec2((corner & 1) == 0 ? touched.x : touched.z, (corner & 2) == 0 ? touched.y : touched.w);
    gl_Position = vec4(position.x / target.x * 2.0 - 1.0, 1.0 - position.y / target.y * 2.0, 0.0, 1.0);

    shape = uvec4(header.xyz, slotOf(texture_index.x));
    shape_bounds = bounds;
    shape_radii = radii;
    shape_edge = edge;
    first_color = workingColor(first);
    second_color = workingColor(second);
    atlas_rectangle = atlas;
}
@end

@block coverage
layout(binding=1) uniform fs_params {
    // Width and height in pixels, whether rows count up from the bottom,
    // and whether the target holds linear light.
    vec4 target_and_output;
    // Whether colors were 8 bits a channel, and pixels per layout unit.
    vec4 colors_and_scale;
};

flat in uvec4 shape;
flat in vec4 shape_bounds;
flat in vec4 shape_radii;
flat in vec4 shape_edge;
flat in vec4 first_color;
flat in vec4 second_color;
flat in vec4 clip;
flat in vec4 to_local_linear;
flat in vec4 to_local_offset;
flat in uvec4 atlas_rectangle;
out vec4 frag_color;

const float sqrt_half = 0.70710677;
const float chamfer_inset = 0.58578646;
const uint corner_chamfer = 2u;
const uint corner_continuous = 1u;

bool hasTransform() {
    return to_local_offset.z > 0.5;
}

vec2 pixelCentre() {
    vec2 fragment = gl_FragCoord.xy;
    return vec2(fragment.x, target_and_output.z > 0.5 ? target_and_output.y - fragment.y : fragment.y);
}

vec2 localPoint(vec2 centre) {
    if (!hasTransform()) return centre;
    vec4 m = to_local_linear;
    return vec2(m.x * centre.x + m.z * centre.y + to_local_offset.x, m.y * centre.x + m.w * centre.y + to_local_offset.y);
}

float quantize(float coverage) {
    return floor(clamp(coverage, 0.0, 1.0) * 255.0 + 0.5) / 255.0;
}

float clipCoverage(vec2 centre) {
    float across = clamp(min(centre.x + 0.5, clip.z) - max(centre.x - 0.5, clip.x), 0.0, 1.0);
    float down = clamp(min(centre.y + 0.5, clip.w) - max(centre.y - 0.5, clip.y), 0.0, 1.0);
    return across * down;
}

float edgeCoverage(float d, vec2 n) {
    float a = max(abs(n.x), abs(n.y));
    float b = min(abs(n.x), abs(n.y));
    if (b < 1.0 / 4096.0) b = 0.0;
    float outer = (a + b) * 0.5;
    float inner = (a - b) * 0.5;
    if (d <= -outer) return 1.0;
    if (d >= outer) return 0.0;
    if (abs(d) <= inner) return 0.5 - d / a;
    // With `b` zero, `inner` is `outer` and these lines are unreachable;
    // the `max` keeps Direct3D's compiler from warning of a division by
    // zero on them.
    float corner_area = 2.0 * a * max(b, 1.0 / 4096.0);
    if (d < 0.0) return 1.0 - (d + outer) * (d + outer) / corner_area;
    return (outer - d) * (outer - d) / corner_area;
}

float deviceEdge(float d, vec2 n) {
    // One call of `edgeCoverage`, last, keeps Direct3D's compiler from
    // warning of an uninitialized result where it inlines two.
    if (hasTransform()) {
        vec4 m = to_local_linear;
        vec2 g = vec2(m.x * n.x + m.y * n.y, m.z * n.x + m.w * n.y);
        float len = sqrt(g.x * g.x + g.y * g.y);
        if (len < 1.0 / 1048576.0) return d <= 0.0 ? 1.0 : 0.0;
        d = d / len;
        n = g / len;
    }
    return edgeCoverage(d, n);
}

vec3 cornerDistance(uint corner_shape, vec2 q, float r) {
    if (corner_shape == corner_chamfer) return vec3((q.x + q.y - r) * sqrt_half, sqrt_half, sqrt_half);
    if (corner_shape == corner_continuous) {
        vec2 squares = q * q;
        float norm = sqrt(sqrt(squares.x * squares.x + squares.y * squares.y));
        if (norm < 1.0 / 1024.0) return vec3(-r, sqrt_half, sqrt_half);
        vec2 cubes = squares * q;
        float gradient = sqrt(cubes.x * cubes.x + cubes.y * cubes.y);
        return vec3((norm - r) * (norm * norm * norm) / gradient, cubes / gradient);
    }
    float len = sqrt(q.x * q.x + q.y * q.y);
    if (len < 1.0 / 1024.0) return vec3(-r, sqrt_half, sqrt_half);
    return vec3(len - r, q / len);
}

float cornerOf(vec4 values, int corner) {
    if (corner == 0) return values.x;
    if (corner == 1) return values.y;
    if (corner == 2) return values.z;
    return values.w;
}

vec2 fromCorner(int corner, vec2 p, vec4 box, float r) {
    if (corner == 0) return vec2((box.x + r) - p.x, (box.y + r) - p.y);
    if (corner == 1) return vec2(p.x - (box.z - r), (box.y + r) - p.y);
    if (corner == 2) return vec2(p.x - (box.z - r), p.y - (box.w - r));
    return vec2((box.x + r) - p.x, p.y - (box.w - r));
}

float shapeCoverage(vec2 p, vec4 box, vec4 radii, uint corner_shape) {
    if (!(box.x < box.z && box.y < box.w)) return 0.0;
    float across = max(0.0, deviceEdge(box.x - p.x, vec2(1.0, 0.0)) + deviceEdge(p.x - box.z, vec2(1.0, 0.0)) - 1.0);
    float down = max(0.0, deviceEdge(box.y - p.y, vec2(0.0, 1.0)) + deviceEdge(p.y - box.w, vec2(0.0, 1.0)) - 1.0);
    float coverage = across * down;
    for (int corner = 0; corner < 4; corner++) {
        float r = cornerOf(radii, corner);
        if (r == 0.0) continue;
        vec2 q = fromCorner(corner, p, box, r);
        if (!(q.x > 0.0 && q.y > 0.0 && q.x < r + 1.0 && q.y < r + 1.0)) continue;
        vec3 distance_and_normal = cornerDistance(corner_shape, q, r);
        float curve = deviceEdge(distance_and_normal.x, distance_and_normal.yz);
        coverage = corner_shape == corner_chamfer ? (min(coverage, curve) + coverage * curve) * 0.5 : min(coverage, curve);
    }
    return coverage;
}

float shadowDistance(vec2 p, vec4 box, vec4 radii, uint corner_shape) {
    bool is_left = p.x < (box.x + box.z) * 0.5;
    bool is_top = p.y < (box.y + box.w) * 0.5;
    int corner = is_top ? (is_left ? 0 : 1) : (is_left ? 3 : 2);
    float r = cornerOf(radii, corner);
    vec2 q = fromCorner(corner, p, box, r);
    float sides = max(q.x, q.y) - r;
    if (!(q.x > 0.0 && q.y > 0.0)) return sides;
    return max(sides, cornerDistance(corner_shape, q, r).x);
}

vec3 decodeSigned(vec3 encoded) {
    vec3 magnitude = abs(encoded);
    vec3 low = magnitude / 12.92;
    vec3 high = pow((magnitude + 0.055) / 1.055, vec3(2.4));
    return sign(encoded) * mix(high, low, lessThanEqual(magnitude, vec3(0.04045)));
}

vec3 encodeSigned(vec3 linear) {
    vec3 magnitude = abs(linear);
    vec3 low = magnitude * 12.92;
    vec3 high = 1.055 * pow(magnitude, vec3(1.0 / 2.4)) - 0.055;
    return sign(linear) * mix(high, low, lessThanEqual(magnitude, vec3(0.0031308)));
}

// A premultiplied color as the target blends it: in an SDR target in
// sRGB's encoding, in a half-float one in linear light.
vec4 targetColor(vec4 premultiplied) {
    if (target_and_output.w < 0.5 || premultiplied.a <= 0.0) return premultiplied;
    return vec4(decodeSigned(premultiplied.rgb / premultiplied.a) * premultiplied.a, premultiplied.a);
}

// `color`, straight, covering `coverage` of the pixel.
vec4 covered(vec4 color, float coverage) {
    float alpha = color.a * coverage;
    return targetColor(vec4(color.rgb * alpha, alpha));
}
@end
