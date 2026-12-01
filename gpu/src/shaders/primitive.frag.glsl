ZUI_TEXTURE(2, zui_texture_2)
ZUI_TEXTURE(3, zui_texture_3)
ZUI_TEXTURE(4, zui_texture_4)
ZUI_TEXTURE(5, zui_texture_5)
ZUI_TEXTURE(6, zui_texture_6)
ZUI_TEXTURE(7, zui_texture_7)
ZUI_TEXTURE(8, zui_texture_8)
ZUI_TEXTURE(9, zui_texture_9)

layout(location = 0) out vec4 premultiplied_color;

const float sqrt_half = 0.70710677;
const float chamfer_inset = 0.58578646;

vec4 sceneTextureTexel(ivec2 at) {
    switch (shape.w) {
        case 1u: return ZUI_FETCH(zui_texture_3, at);
        case 2u: return ZUI_FETCH(zui_texture_4, at);
        case 3u: return ZUI_FETCH(zui_texture_5, at);
        case 4u: return ZUI_FETCH(zui_texture_6, at);
        case 5u: return ZUI_FETCH(zui_texture_7, at);
        case 6u: return ZUI_FETCH(zui_texture_8, at);
        case 7u: return ZUI_FETCH(zui_texture_9, at);
        default: return ZUI_FETCH(zui_texture_2, at);
    }
}

ivec2 sceneTextureSize() {
    switch (shape.w) {
        case 1u: return ZUI_SIZE(zui_texture_3);
        case 2u: return ZUI_SIZE(zui_texture_4);
        case 3u: return ZUI_SIZE(zui_texture_5);
        case 4u: return ZUI_SIZE(zui_texture_6);
        case 5u: return ZUI_SIZE(zui_texture_7);
        case 6u: return ZUI_SIZE(zui_texture_8);
        case 7u: return ZUI_SIZE(zui_texture_9);
        default: return ZUI_SIZE(zui_texture_2);
    }
}

vec4 levelsOf(vec4 unorm) {
    return floor(unorm * 255.0 + 0.5);
}

bool hasTransform() {
    return to_local_offset_and_presence.z > 0.5;
}

vec2 pixelCentre() {
    vec2 fragment = gl_FragCoord.xy;
    return vec2(fragment.x, rows_count_up > 0.5 ? target_size.y - fragment.y : fragment.y);
}

vec2 localPoint(vec2 centre) {
    if (!hasTransform()) return centre;
    vec4 m = to_local_linear;
    return vec2(m.x * centre.x + m.z * centre.y + to_local_offset_and_presence.x, m.y * centre.x + m.w * centre.y + to_local_offset_and_presence.y);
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

#ifdef ZUI_REPLACE

void main() {
    vec2 centre = pixelCentre();
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    float level = quantize(shapeCoverage(localPoint(centre), shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    premultiplied_color = vec4(0.0, 0.0, 0.0, level);
}

#else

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

float glyphTexelLevel(int column, int row) {
    ivec2 size = ivec2(atlas_rectangle.zw);
    if (column < 0 || row < 0 || column >= size.x || row >= size.y) return 0.0;
    return levelsOf(sceneTextureTexel(ivec2(atlas_rectangle.xy) + ivec2(column, row))).g;
}

vec4 imageTexelLevels(int column, int row, ivec2 size) {
    return levelsOf(sceneTextureTexel(clamp(ivec2(column, row), ivec2(0), size - 1)));
}

ivec2 texelIndex(vec2 floors) {
    return ivec2(clamp(floors, vec2(-1048576.0), vec2(1048576.0)));
}

float glyphBilinearLevel(vec2 uv) {
    vec2 floors = floor(uv);
    vec2 t = uv - floors;
    ivec2 at = texelIndex(floors);
    float top_left = glyphTexelLevel(at.x, at.y);
    float top_right = glyphTexelLevel(at.x + 1, at.y);
    float bottom_left = glyphTexelLevel(at.x, at.y + 1);
    float bottom_right = glyphTexelLevel(at.x + 1, at.y + 1);
    float top = top_left + (top_right - top_left) * t.x;
    float bottom = bottom_left + (bottom_right - bottom_left) * t.x;
    return top + (bottom - top) * t.y;
}

vec4 imageBilinearLevels(vec2 uv, ivec2 size) {
    vec2 floors = floor(uv);
    vec2 t = uv - floors;
    ivec2 at = texelIndex(floors);
    vec4 top_left = imageTexelLevels(at.x, at.y, size);
    vec4 top_right = imageTexelLevels(at.x + 1, at.y, size);
    vec4 bottom_left = imageTexelLevels(at.x, at.y + 1, size);
    vec4 bottom_right = imageTexelLevels(at.x + 1, at.y + 1, size);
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

#ifdef ZUI_EXTENDED_COLOR
vec4 gradientColorAt(float amount) {
    vec3 from = oklabFromLinear(first_color.rgb);
    vec3 to = oklabFromLinear(second_color.rgb);
    vec3 mixed = linearFromOklab(from + (to - from) * amount);
    return vec4(encodeSigned(mixed), first_color.a + (second_color.a - first_color.a) * amount);
}
#else
vec3 linearFromUnorm(vec3 encoded) {
    vec3 low = encoded / 12.92;
    vec3 high = pow((encoded + 0.055) / 1.055, vec3(2.4));
    return mix(high, low, lessThanEqual(encoded, vec3(0.04045)));
}

vec4 gradientColorAt(float amount) {
    vec3 from = oklabFromLinear(linearFromUnorm(first_color.rgb));
    vec3 to = oklabFromLinear(linearFromUnorm(second_color.rgb));
    vec3 mixed = linearFromOklab(from + (to - from) * amount);
    vec3 rgb = floor(encodeSigned(clamp(mixed, 0.0, 1.0)) * 255.0 + 0.5) / 255.0;
    vec2 alpha_levels = levelsOf(vec4(first_color.a, second_color.a, 0.0, 0.0)).xy;
    float alpha = floor(alpha_levels.x + (alpha_levels.y - alpha_levels.x) * amount + 0.5) / 255.0;
    return vec4(rgb, alpha);
}
#endif

vec4 covered(vec4 color, float level) {
    float alpha = color.a * level;
    return vec4(color.rgb * alpha, alpha);
}

vec4 solidRectangle(vec2 p, float clip_coverage) {
    vec4 widths = shape_edge;
    bool has_border = widths != vec4(0.0);
    vec4 box = shape_bounds;
    vec4 inner = vec4(box.xy + widths.xy, box.zw - widths.zw);
    float half_shorter = min(inner.z - inner.x, inner.w - inner.y) * 0.5;
    float growth = shape.y == corner_chamfer ? chamfer_inset : 1.0;
    vec4 larger_widths = vec4(max(widths.x, widths.y), max(widths.z, widths.y), max(widths.z, widths.w), max(widths.x, widths.w));
    vec4 inner_radii = clamp(shape_radii - growth * larger_widths, vec4(0.0), vec4(max(half_shorter, 0.0)));
    float fill_coverage = shapeCoverage(p, inner, inner_radii, shape.y);
    float border_coverage = has_border ? max(0.0, shapeCoverage(p, box, shape_radii, shape.y) - fill_coverage) : 0.0;
    float fill_level = quantize(fill_coverage * clip_coverage);
    float border_level = quantize(border_coverage * clip_coverage);
    if (fill_level == 0.0 && border_level == 0.0) discard;
    float fill_alpha = first_color.a * fill_level;
    float border_alpha = second_color.a * border_level;
    return vec4(first_color.rgb * fill_alpha + second_color.rgb * border_alpha, min(1.0, fill_alpha + border_alpha));
}

vec4 linearGradient(vec2 p, float clip_coverage) {
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    float along = clamp((shape_edge.x * p.x + shape_edge.y * p.y) + shape_edge.z, 0.0, 1.0);
    return covered(gradientColorAt(along), level);
}

vec4 glyph(vec2 p, float clip_coverage) {
    vec4 box = shape_bounds;
    vec2 size = vec2(atlas_rectangle.zw);
    vec2 uv = vec2((p.x - box.x) * size.x / (box.z - box.x) - 0.5, (p.y - box.y) * size.y / (box.w - box.y) - 0.5);
    float level = quantize(glyphBilinearLevel(uv) / 255.0 * clip_coverage);
    if (level == 0.0) discard;
    return covered(first_color, level);
}

vec4 image(vec2 p, float clip_coverage) {
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    vec4 box = shape_bounds;
    vec4 source = shape_edge;
    ivec2 size = sceneTextureSize();
    vec2 uv = vec2(
        (source.x + (source.z - source.x) * ((p.x - box.x) / (box.z - box.x))) * float(size.x) - 0.5,
        (source.y + (source.w - source.y) * ((p.y - box.y) / (box.w - box.y))) * float(size.y) - 0.5);
    return covered(first_color * (imageBilinearLevels(uv, size) / 255.0), level);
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
        premultiplied_color = shape.z == fill_linear_gradient ? linearGradient(p, clip_coverage) : solidRectangle(p, clip_coverage);
    } else if (shape.x == kind_glyph) {
        premultiplied_color = glyph(p, clip_coverage);
    } else if (shape.x == kind_image) {
        premultiplied_color = image(p, clip_coverage);
    } else {
        premultiplied_color = shadow(p, clip_coverage);
    }
}

#endif
