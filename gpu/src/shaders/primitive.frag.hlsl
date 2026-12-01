Texture2D<float4> zui_texture_2 : register(t2);
Texture2D<float4> zui_texture_3 : register(t3);
Texture2D<float4> zui_texture_4 : register(t4);
Texture2D<float4> zui_texture_5 : register(t5);
Texture2D<float4> zui_texture_6 : register(t6);
Texture2D<float4> zui_texture_7 : register(t7);
Texture2D<float4> zui_texture_8 : register(t8);
Texture2D<float4> zui_texture_9 : register(t9);

float4 sceneTextureTexel(int2 at) {
    switch (shape.w) {
        case 1u: return zui_texture_3.Load(int3(at, 0));
        case 2u: return zui_texture_4.Load(int3(at, 0));
        case 3u: return zui_texture_5.Load(int3(at, 0));
        case 4u: return zui_texture_6.Load(int3(at, 0));
        case 5u: return zui_texture_7.Load(int3(at, 0));
        case 6u: return zui_texture_8.Load(int3(at, 0));
        case 7u: return zui_texture_9.Load(int3(at, 0));
        default: return zui_texture_2.Load(int3(at, 0));
    }
}

int2 sizeOf(Texture2D<float4> scene_texture) {
    uint width;
    uint height;
    scene_texture.GetDimensions(width, height);
    return int2(width, height);
}

int2 sceneTextureSize() {
    switch (shape.w) {
        case 1u: return sizeOf(zui_texture_3);
        case 2u: return sizeOf(zui_texture_4);
        case 3u: return sizeOf(zui_texture_5);
        case 4u: return sizeOf(zui_texture_6);
        case 5u: return sizeOf(zui_texture_7);
        case 6u: return sizeOf(zui_texture_8);
        case 7u: return sizeOf(zui_texture_9);
        default: return sizeOf(zui_texture_2);
    }
}

float4 levelsOf(float4 unorm_color) {
    return floor(unorm_color * 255.0 + 0.5);
}

#ifdef ZUI_REPLACE

float4 main(Varyings varyings) : SV_Target {
    readVaryings(varyings);
    float2 centre = pixelCentre(varyings.position);
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    float level = quantize(shapeCoverage(localPoint(centre), shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    return float4(0.0, 0.0, 0.0, level);
}

#else

float shadowDistance(float2 p, float4 box, float4 radii, uint corner_shape) {
    bool is_left = p.x < (box.x + box.z) * 0.5;
    bool is_top = p.y < (box.y + box.w) * 0.5;
    int corner = is_top ? (is_left ? 0 : 1) : (is_left ? 3 : 2);
    float r = cornerOf(radii, corner);
    float2 q = fromCorner(corner, p, box, r);
    float sides = max(q.x, q.y) - r;
    if (!(q.x > 0.0 && q.y > 0.0)) {
        return sides;
    } else {
        return max(sides, cornerDistance(corner_shape, q, r).x);
    }
}

float glyphTexelLevel(int column, int row) {
    int2 size = int2(atlas_rectangle.zw);
    if (column < 0 || row < 0 || column >= size.x || row >= size.y) {
        return 0.0;
    } else {
        return levelsOf(sceneTextureTexel(int2(atlas_rectangle.xy) + int2(column, row))).g;
    }
}

float4 imageTexelLevels(int column, int row, int2 size) {
    return levelsOf(sceneTextureTexel(clamp(int2(column, row), (int2)0, size - 1)));
}

int2 texelIndex(float2 floors) {
    return int2(clamp(floors, (float2)-1048576.0, (float2)1048576.0));
}

float glyphBilinearLevel(float2 uv) {
    float2 floors = floor(uv);
    float2 t = uv - floors;
    int2 at = texelIndex(floors);
    float top_left = glyphTexelLevel(at.x, at.y);
    float top_right = glyphTexelLevel(at.x + 1, at.y);
    float bottom_left = glyphTexelLevel(at.x, at.y + 1);
    float bottom_right = glyphTexelLevel(at.x + 1, at.y + 1);
    float top = top_left + (top_right - top_left) * t.x;
    float bottom = bottom_left + (bottom_right - bottom_left) * t.x;
    return top + (bottom - top) * t.y;
}

float4 imageBilinearLevels(float2 uv, int2 size) {
    float2 floors = floor(uv);
    float2 t = uv - floors;
    int2 at = texelIndex(floors);
    float4 top_left = imageTexelLevels(at.x, at.y, size);
    float4 top_right = imageTexelLevels(at.x + 1, at.y, size);
    float4 bottom_left = imageTexelLevels(at.x, at.y + 1, size);
    float4 bottom_right = imageTexelLevels(at.x + 1, at.y + 1, size);
    float4 top = top_left + (top_right - top_left) * t.x;
    float4 bottom = bottom_left + (bottom_right - bottom_left) * t.x;
    return top + (bottom - top) * t.y;
}

float3 cubeRoot(float3 value) {
    return sign(value) * pow(abs(value), (float3)(1.0 / 3.0));
}

float3 oklabFromLinear(float3 rgb) {
    float3 lms = cubeRoot(float3(
        0.4122214708 * rgb.r + 0.5363325363 * rgb.g + 0.0514459929 * rgb.b,
        0.2119034982 * rgb.r + 0.6806995451 * rgb.g + 0.1073969566 * rgb.b,
        0.0883024619 * rgb.r + 0.2817188376 * rgb.g + 0.6299787005 * rgb.b));
    return float3(
        0.2104542553 * lms.x + 0.7936177850 * lms.y - 0.0040720468 * lms.z,
        1.9779984951 * lms.x - 2.4285922050 * lms.y + 0.4505937099 * lms.z,
        0.0259040371 * lms.x + 0.7827717662 * lms.y - 0.8086757660 * lms.z);
}

float3 linearFromOklab(float3 lab) {
    float3 roots = float3(
        lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z,
        lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z,
        lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z);
    float3 lms = roots * roots * roots;
    return float3(
        4.0767416621 * lms.x - 3.3077115913 * lms.y + 0.2309699292 * lms.z,
        -1.2684380046 * lms.x + 2.6097574011 * lms.y - 0.3413193965 * lms.z,
        -0.0041960863 * lms.x - 0.7034186147 * lms.y + 1.7076147010 * lms.z);
}

#ifdef ZUI_EXTENDED_COLOR
float4 gradientColorAt(float amount) {
    float3 from = oklabFromLinear(first_color.rgb);
    float3 to = oklabFromLinear(second_color.rgb);
    float3 mixed = linearFromOklab(from + (to - from) * amount);
    return float4(encodeSigned(mixed), first_color.a + (second_color.a - first_color.a) * amount);
}
#else
float3 linearFromUnorm(float3 encoded) {
    float3 low = encoded / 12.92;
    // An 8-bit channel is never negative; abs tells fxc so.
    float3 high = pow(abs(encoded + 0.055) / 1.055, (float3)2.4);
    return encoded <= 0.04045 ? low : high;
}

float4 gradientColorAt(float amount) {
    float3 from = oklabFromLinear(linearFromUnorm(first_color.rgb));
    float3 to = oklabFromLinear(linearFromUnorm(second_color.rgb));
    float3 mixed = linearFromOklab(from + (to - from) * amount);
    float3 rgb = floor(encodeSigned(clamp(mixed, 0.0, 1.0)) * 255.0 + 0.5) / 255.0;
    float2 alpha_levels = levelsOf(float4(first_color.a, second_color.a, 0.0, 0.0)).xy;
    float alpha = floor(alpha_levels.x + (alpha_levels.y - alpha_levels.x) * amount + 0.5) / 255.0;
    return float4(rgb, alpha);
}
#endif

float4 solidRectangle(float2 p, float clip_coverage) {
    float4 widths = shape_edge;
    bool has_border = any(widths != 0.0);
    float4 box = shape_bounds;
    float4 inner = float4(box.xy + widths.xy, box.zw - widths.zw);
    float half_shorter = min(inner.z - inner.x, inner.w - inner.y) * 0.5;
    float growth = shape.y == corner_chamfer ? chamfer_inset : 1.0;
    float4 larger_widths = float4(max(widths.x, widths.y), max(widths.z, widths.y), max(widths.z, widths.w), max(widths.x, widths.w));
    float4 inner_radii = clamp(shape_radii - growth * larger_widths, (float4)0.0, (float4)max(half_shorter, 0.0));
    float fill_coverage = shapeCoverage(p, inner, inner_radii, shape.y);
    float border_coverage = has_border ? max(0.0, shapeCoverage(p, box, shape_radii, shape.y) - fill_coverage) : 0.0;
    float fill_level = quantize(fill_coverage * clip_coverage);
    float border_level = quantize(border_coverage * clip_coverage);
    if (fill_level == 0.0 && border_level == 0.0) discard;
    float fill_alpha = first_color.a * fill_level;
    float border_alpha = second_color.a * border_level;
    return float4(first_color.rgb * fill_alpha + second_color.rgb * border_alpha, min(1.0, fill_alpha + border_alpha));
}

float4 linearGradient(float2 p, float clip_coverage) {
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    float along = clamp((shape_edge.x * p.x + shape_edge.y * p.y) + shape_edge.z, 0.0, 1.0);
    return covered(gradientColorAt(along), level);
}

float4 glyph(float2 p, float clip_coverage) {
    float4 box = shape_bounds;
    float2 size = float2(atlas_rectangle.zw);
    float2 uv = float2((p.x - box.x) * size.x / (box.z - box.x) - 0.5, (p.y - box.y) * size.y / (box.w - box.y) - 0.5);
    float level = quantize(glyphBilinearLevel(uv) / 255.0 * clip_coverage);
    if (level == 0.0) discard;
    return covered(first_color, level);
}

float4 image(float2 p, float clip_coverage) {
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    float4 box = shape_bounds;
    float4 source = shape_edge;
    int2 size = sceneTextureSize();
    float2 uv = float2(
        (source.x + (source.z - source.x) * ((p.x - box.x) / (box.z - box.x))) * float(size.x) - 0.5,
        (source.y + (source.w - source.y) * ((p.y - box.y) / (box.w - box.y))) * float(size.y) - 0.5);
    return covered(first_color * (imageBilinearLevels(uv, size) / 255.0), level);
}

float4 shadow(float2 p, float clip_coverage) {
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

float4 main(Varyings varyings) : SV_Target {
    readVaryings(varyings);
    float2 centre = pixelCentre(varyings.position);
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    float2 p = localPoint(centre);
    // A ternary would run both of its sides, and the side not taken may discard.
    if (shape.x == kind_rectangle) {
        if (shape.z == fill_linear_gradient) return linearGradient(p, clip_coverage);
        return solidRectangle(p, clip_coverage);
    } else if (shape.x == kind_glyph) {
        return glyph(p, clip_coverage);
    } else if (shape.x == kind_image) {
        return image(p, clip_coverage);
    } else {
        return shadow(p, clip_coverage);
    }
}

#endif
