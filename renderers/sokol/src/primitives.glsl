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
    if (d < 0.0) return 1.0 - (d + outer) * (d + outer) / (2.0 * a * b);
    return (outer - d) * (outer - d) / (2.0 * a * b);
}

float deviceEdge(float d, vec2 n) {
    if (!hasTransform()) return edgeCoverage(d, n);
    vec4 m = to_local_linear;
    vec2 g = vec2(m.x * n.x + m.y * n.y, m.z * n.x + m.w * n.y);
    float len = sqrt(g.x * g.x + g.y * g.y);
    if (len < 1.0 / 1048576.0) return d <= 0.0 ? 1.0 : 0.0;
    return edgeCoverage(d / len, g / len);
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

@fs primitive_fs
@include_block coverage

layout(binding=0) uniform texture2D slot0;
layout(binding=1) uniform texture2D slot1;
layout(binding=2) uniform texture2D slot2;
layout(binding=3) uniform texture2D slot3;
layout(binding=4) uniform texture2D slot4;
layout(binding=5) uniform texture2D slot5;
layout(binding=6) uniform texture2D slot6;
layout(binding=7) uniform texture2D slot7;
layout(binding=0) uniform sampler texel_sampler;
@image_sample_type slot0 unfilterable_float
@image_sample_type slot1 unfilterable_float
@image_sample_type slot2 unfilterable_float
@image_sample_type slot3 unfilterable_float
@image_sample_type slot4 unfilterable_float
@image_sample_type slot5 unfilterable_float
@image_sample_type slot6 unfilterable_float
@image_sample_type slot7 unfilterable_float
@sampler_type texel_sampler nonfiltering

const uint kind_rectangle = 0u;
const uint kind_glyph = 1u;
const uint kind_image = 2u;
const uint fill_linear_gradient = 1u;

vec4 slotTexel(ivec2 at) {
    switch (shape.w) {
        case 1u: return texelFetch(sampler2D(slot1, texel_sampler), at, 0);
        case 2u: return texelFetch(sampler2D(slot2, texel_sampler), at, 0);
        case 3u: return texelFetch(sampler2D(slot3, texel_sampler), at, 0);
        case 4u: return texelFetch(sampler2D(slot4, texel_sampler), at, 0);
        case 5u: return texelFetch(sampler2D(slot5, texel_sampler), at, 0);
        case 6u: return texelFetch(sampler2D(slot6, texel_sampler), at, 0);
        case 7u: return texelFetch(sampler2D(slot7, texel_sampler), at, 0);
        default: return texelFetch(sampler2D(slot0, texel_sampler), at, 0);
    }
}

ivec2 slotSize() {
    switch (shape.w) {
        case 1u: return textureSize(sampler2D(slot1, texel_sampler), 0);
        case 2u: return textureSize(sampler2D(slot2, texel_sampler), 0);
        case 3u: return textureSize(sampler2D(slot3, texel_sampler), 0);
        case 4u: return textureSize(sampler2D(slot4, texel_sampler), 0);
        case 5u: return textureSize(sampler2D(slot5, texel_sampler), 0);
        case 6u: return textureSize(sampler2D(slot6, texel_sampler), 0);
        case 7u: return textureSize(sampler2D(slot7, texel_sampler), 0);
        default: return textureSize(sampler2D(slot0, texel_sampler), 0);
    }
}

// A glyph's coverage at a texel of its rectangle in the atlas, 0 outside it.
float glyphTexel(int column, int row) {
    ivec2 size = ivec2(atlas_rectangle.zw);
    if (column < 0 || row < 0 || column >= size.x || row >= size.y) return 0.0;
    return slotTexel(ivec2(atlas_rectangle.xy) + ivec2(column, row)).g;
}

vec4 imageTexel(int column, int row, ivec2 size) {
    return slotTexel(clamp(ivec2(column, row), ivec2(0), size - 1));
}

ivec2 texelIndex(vec2 floors) {
    return ivec2(clamp(floors, vec2(-1048576.0), vec2(1048576.0)));
}

float glyphBilinear(vec2 uv) {
    vec2 floors = floor(uv);
    vec2 t = uv - floors;
    ivec2 at = texelIndex(floors);
    float top_left = glyphTexel(at.x, at.y);
    float top_right = glyphTexel(at.x + 1, at.y);
    float bottom_left = glyphTexel(at.x, at.y + 1);
    float bottom_right = glyphTexel(at.x + 1, at.y + 1);
    float top = top_left + (top_right - top_left) * t.x;
    float bottom = bottom_left + (bottom_right - bottom_left) * t.x;
    return top + (bottom - top) * t.y;
}

vec4 imageBilinear(vec2 uv, ivec2 size) {
    vec2 floors = floor(uv);
    vec2 t = uv - floors;
    ivec2 at = texelIndex(floors);
    vec4 top_left = imageTexel(at.x, at.y, size);
    vec4 top_right = imageTexel(at.x + 1, at.y, size);
    vec4 bottom_left = imageTexel(at.x, at.y + 1, size);
    vec4 bottom_right = imageTexel(at.x + 1, at.y + 1, size);
    vec4 top = top_left + (top_right - top_left) * t.x;
    vec4 bottom = bottom_left + (bottom_right - bottom_left) * t.x;
    return top + (bottom - top) * t.y;
}

vec3 cubeRoot(vec3 value) {
    return sign(value) * pow(abs(value), vec3(1.0 / 3.0));
}

vec3 oklabFromLinear(vec3 rgb) {
    vec3 lms = cubeRoot(vec3(
        0.4122214708 * rgb.r + 0.5363325363 * rgb.g + 0.0514459929 * rgb.b,
        0.2119034982 * rgb.r + 0.6806995451 * rgb.g + 0.1073969566 * rgb.b,
        0.0883024619 * rgb.r + 0.2817188376 * rgb.g + 0.6299787005 * rgb.b));
    return vec3(
        0.2104542553 * lms.x + 0.7936177850 * lms.y - 0.0040720468 * lms.z,
        1.9779984951 * lms.x - 2.4285922050 * lms.y + 0.4505937099 * lms.z,
        0.0259040371 * lms.x + 0.7827717662 * lms.y - 0.8086757660 * lms.z);
}

vec3 linearFromOklab(vec3 lab) {
    vec3 roots = vec3(
        lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z,
        lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z,
        lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z);
    vec3 lms = roots * roots * roots;
    return vec3(
        4.0767416621 * lms.x - 3.3077115913 * lms.y + 0.2309699292 * lms.z,
        -1.2684380046 * lms.x + 2.6097574011 * lms.y - 0.3413193965 * lms.z,
        -0.0041960863 * lms.x - 0.7034186147 * lms.y + 1.7076147010 * lms.z);
}

// `first_color` mixed toward `second_color` by `amount` in OKLab, as the
// colors' own type mixes them: an 8-bit color rounded to its levels.
vec4 mixOklab(float amount) {
    vec3 from = oklabFromLinear(decodeSigned(first_color.rgb));
    vec3 to = oklabFromLinear(decodeSigned(second_color.rgb));
    vec3 mixed = linearFromOklab(from + (to - from) * amount);
    if (colors_and_scale.x > 0.5) {
        vec3 rgb = floor(encodeSigned(clamp(mixed, 0.0, 1.0)) * 255.0 + 0.5) / 255.0;
        float alpha = floor(first_color.a * 255.0 + (second_color.a * 255.0 - first_color.a * 255.0) * amount + 0.5) / 255.0;
        return vec4(rgb, alpha);
    }
    return vec4(encodeSigned(mixed), first_color.a + (second_color.a - first_color.a) * amount);
}

vec4 solidRectangle(vec2 p, float clip_coverage) {
    vec4 widths = shape_edge;
    bool has_border = widths != vec4(0.0);
    vec4 box = shape_bounds;
    vec4 inner = vec4(box.xy + widths.xy, box.zw - widths.zw);
    float half_shorter = min(inner.z - inner.x, inner.w - inner.y) * 0.5;
    float growth = shape.y == corner_chamfer ? chamfer_inset : 1.0;
    vec4 larger_widths = vec4(max(widths.x, widths.y), max(widths.z, widths.y), max(widths.z, widths.w), max(widths.x, widths.w));
    vec4 inner_radii = clamp(shape_radii - growth * larger_widths, vec4(0.0), vec4(half_shorter));
    float fill_coverage = shapeCoverage(p, inner, inner_radii, shape.y);
    float border_coverage = has_border ? max(0.0, shapeCoverage(p, box, shape_radii, shape.y) - fill_coverage) : 0.0;
    float fill_level = quantize(fill_coverage * clip_coverage);
    float border_level = quantize(border_coverage * clip_coverage);
    if (fill_level == 0.0 && border_level == 0.0) discard;
    float fill_alpha = first_color.a * fill_level;
    float border_alpha = second_color.a * border_level;
    return targetColor(vec4(first_color.rgb * fill_alpha + second_color.rgb * border_alpha, min(1.0, fill_alpha + border_alpha)));
}

vec4 linearGradient(vec2 p, float clip_coverage) {
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    float along = clamp((shape_edge.x * p.x + shape_edge.y * p.y) + shape_edge.z, 0.0, 1.0);
    return covered(mixOklab(along), level);
}

vec4 glyph(vec2 p, float clip_coverage) {
    vec4 box = shape_bounds;
    vec2 size = vec2(atlas_rectangle.zw);
    vec2 uv = vec2((p.x - box.x) * size.x / (box.z - box.x) - 0.5, (p.y - box.y) * size.y / (box.w - box.y) - 0.5);
    float level = quantize(glyphBilinear(uv) * clip_coverage);
    if (level == 0.0) discard;
    return covered(first_color, level);
}

vec4 image(vec2 p, float clip_coverage) {
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    vec4 box = shape_bounds;
    vec4 source = shape_edge;
    ivec2 size = slotSize();
    vec2 uv = vec2(
        (source.x + (source.z - source.x) * ((p.x - box.x) / (box.z - box.x))) * float(size.x) - 0.5,
        (source.y + (source.w - source.y) * ((p.y - box.y) / (box.w - box.y))) * float(size.y) - 0.5);
    return covered(first_color * imageBilinear(uv, size), level);
}

vec4 shadow(vec2 p, float clip_coverage) {
    float blur = shape_edge.x;
    float coverage;
    if (blur == 0.0) {
        coverage = shapeCoverage(p, shape_bounds, shape_radii, shape.y);
    } else {
        float x = clamp(shadowDistance(p, shape_bounds, shape_radii, shape.y) / max(blur, 1.0), 0.0, 1.0);
        coverage = 1.0 - x * x * (3.0 - 2.0 * x);
    }
    float level = quantize(coverage * clip_coverage);
    if (level == 0.0) discard;
    return covered(first_color, level);
}

void main() {
    vec2 centre = pixelCentre();
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    vec2 p = localPoint(centre);
    if (shape.x == kind_rectangle) {
        frag_color = shape.z == fill_linear_gradient ? linearGradient(p, clip_coverage) : solidRectangle(p, clip_coverage);
    } else if (shape.x == kind_glyph) {
        frag_color = glyph(p, clip_coverage);
    } else if (shape.x == kind_image) {
        frag_color = image(p, clip_coverage);
    } else {
        frag_color = shadow(p, clip_coverage);
    }
}
@end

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

@program primitive vs primitive_fs
@program material vs material_fs
