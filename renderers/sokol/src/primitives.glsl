@include include/primitive.glsl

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

@program primitive vs primitive_fs
