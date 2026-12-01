float4 levelsOf(float4 unorm_color) {
    return floor(unorm_color * 255.0 + 0.5);
}

#ifdef ZUI_REPLACE

fragment float4 main0(
    Varyings varyings [[stage_in]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    sampler zui_sampler [[sampler(0)]]) {
    float2 centre = pixelCentre(draw_uniforms, varyings.position);
    float clip_coverage = clipCoverage(varyings, centre);
    if (clip_coverage == 0.0) discard_fragment();
    float level = quantize(shapeCoverage(varyings, localPoint(varyings, centre), varyings.shape_bounds, varyings.shape_radii, varyings.shape.y) * clip_coverage);
    if (level == 0.0) discard_fragment();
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

float glyphTexelLevel(thread const Varyings& varyings, texture2d<float> scene_texture, int column, int row) {
    int2 size = int2(varyings.atlas_rectangle.zw);
    if (column < 0 || row < 0 || column >= size.x || row >= size.y) {
        return 0.0;
    } else {
        return levelsOf(scene_texture.read(uint2(int2(varyings.atlas_rectangle.xy) + int2(column, row)))).g;
    }
}

float4 imageTexelLevels(texture2d<float> scene_texture, int column, int row, int2 size) {
    return levelsOf(scene_texture.read(uint2(clamp(int2(column, row), int2(0), size - 1))));
}

int2 texelIndex(float2 floors) {
    return int2(clamp(floors, float2(-1048576.0), float2(1048576.0)));
}

float glyphBilinearLevel(thread const Varyings& varyings, texture2d<float> scene_texture, float2 uv) {
    float2 floors = floor(uv);
    float2 t = uv - floors;
    int2 at = texelIndex(floors);
    float top_left = glyphTexelLevel(varyings, scene_texture, at.x, at.y);
    float top_right = glyphTexelLevel(varyings, scene_texture, at.x + 1, at.y);
    float bottom_left = glyphTexelLevel(varyings, scene_texture, at.x, at.y + 1);
    float bottom_right = glyphTexelLevel(varyings, scene_texture, at.x + 1, at.y + 1);
    float top = top_left + (top_right - top_left) * t.x;
    float bottom = bottom_left + (bottom_right - bottom_left) * t.x;
    return top + (bottom - top) * t.y;
}

float4 imageBilinearLevels(texture2d<float> scene_texture, float2 uv, int2 size) {
    float2 floors = floor(uv);
    float2 t = uv - floors;
    int2 at = texelIndex(floors);
    float4 top_left = imageTexelLevels(scene_texture, at.x, at.y, size);
    float4 top_right = imageTexelLevels(scene_texture, at.x + 1, at.y, size);
    float4 bottom_left = imageTexelLevels(scene_texture, at.x, at.y + 1, size);
    float4 bottom_right = imageTexelLevels(scene_texture, at.x + 1, at.y + 1, size);
    float4 top = top_left + (top_right - top_left) * t.x;
    float4 bottom = bottom_left + (bottom_right - bottom_left) * t.x;
    return top + (bottom - top) * t.y;
}

float3 cubeRoot(float3 value) {
    return sign(value) * pow(abs(value), float3(1.0 / 3.0));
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
float4 gradientColorAt(thread const Varyings& varyings, float amount) {
    float4 first_color = varyings.first_color;
    float4 second_color = varyings.second_color;
    float3 from = oklabFromLinear(first_color.rgb);
    float3 to = oklabFromLinear(second_color.rgb);
    float3 mixed = linearFromOklab(from + (to - from) * amount);
    return float4(encodeSigned(mixed), first_color.a + (second_color.a - first_color.a) * amount);
}
#else
float3 linearFromUnorm(float3 encoded) {
    float3 low = encoded / 12.92;
    float3 high = pow((encoded + 0.055) / 1.055, float3(2.4));
    return select(high, low, encoded <= float3(0.04045));
}

float4 gradientColorAt(thread const Varyings& varyings, float amount) {
    float4 first_color = varyings.first_color;
    float4 second_color = varyings.second_color;
    float3 from = oklabFromLinear(linearFromUnorm(first_color.rgb));
    float3 to = oklabFromLinear(linearFromUnorm(second_color.rgb));
    float3 mixed = linearFromOklab(from + (to - from) * amount);
    float3 rgb = floor(encodeSigned(clamp(mixed, float3(0.0), float3(1.0))) * 255.0 + 0.5) / 255.0;
    float2 alpha_levels = levelsOf(float4(first_color.a, second_color.a, 0.0, 0.0)).xy;
    float alpha = floor(alpha_levels.x + (alpha_levels.y - alpha_levels.x) * amount + 0.5) / 255.0;
    return float4(rgb, alpha);
}
#endif

float4 solidRectangle(thread const Varyings& varyings, float2 p, float clip_coverage) {
    float4 widths = varyings.shape_edge;
    bool has_border = any(widths != float4(0.0));
    float4 box = varyings.shape_bounds;
    float4 inner = float4(box.xy + widths.xy, box.zw - widths.zw);
    float half_shorter = min(inner.z - inner.x, inner.w - inner.y) * 0.5;
    float growth = varyings.shape.y == corner_chamfer ? chamfer_inset : 1.0;
    float4 larger_widths = float4(max(widths.x, widths.y), max(widths.z, widths.y), max(widths.z, widths.w), max(widths.x, widths.w));
    float4 inner_radii = clamp(varyings.shape_radii - growth * larger_widths, float4(0.0), float4(max(half_shorter, 0.0)));
    float fill_coverage = shapeCoverage(varyings, p, inner, inner_radii, varyings.shape.y);
    float border_coverage = has_border ? max(0.0, shapeCoverage(varyings, p, box, varyings.shape_radii, varyings.shape.y) - fill_coverage) : 0.0;
    float fill_level = quantize(fill_coverage * clip_coverage);
    float border_level = quantize(border_coverage * clip_coverage);
    if (fill_level == 0.0 && border_level == 0.0) discard_fragment();
    float fill_alpha = varyings.first_color.a * fill_level;
    float border_alpha = varyings.second_color.a * border_level;
    return float4(varyings.first_color.rgb * fill_alpha + varyings.second_color.rgb * border_alpha, min(1.0, fill_alpha + border_alpha));
}

float4 linearGradient(thread const Varyings& varyings, float2 p, float clip_coverage) {
    float level = quantize(shapeCoverage(varyings, p, varyings.shape_bounds, varyings.shape_radii, varyings.shape.y) * clip_coverage);
    if (level == 0.0) discard_fragment();
    float4 edge = varyings.shape_edge;
    float along = clamp((edge.x * p.x + edge.y * p.y) + edge.z, 0.0, 1.0);
    return covered(gradientColorAt(varyings, along), level);
}

float4 glyph(thread const Varyings& varyings, texture2d<float> scene_texture, float2 p, float clip_coverage) {
    float4 box = varyings.shape_bounds;
    float2 size = float2(varyings.atlas_rectangle.zw);
    float2 uv = float2((p.x - box.x) * size.x / (box.z - box.x) - 0.5, (p.y - box.y) * size.y / (box.w - box.y) - 0.5);
    float level = quantize(glyphBilinearLevel(varyings, scene_texture, uv) / 255.0 * clip_coverage);
    if (level == 0.0) discard_fragment();
    return covered(varyings.first_color, level);
}

float4 image(thread const Varyings& varyings, texture2d<float> scene_texture, float2 p, float clip_coverage) {
    float level = quantize(shapeCoverage(varyings, p, varyings.shape_bounds, varyings.shape_radii, varyings.shape.y) * clip_coverage);
    if (level == 0.0) discard_fragment();
    float4 box = varyings.shape_bounds;
    float4 source = varyings.shape_edge;
    int2 size = int2(uint2(scene_texture.get_width(), scene_texture.get_height()));
    float2 uv = float2(
        (source.x + (source.z - source.x) * ((p.x - box.x) / (box.z - box.x))) * float(size.x) - 0.5,
        (source.y + (source.w - source.y) * ((p.y - box.y) / (box.w - box.y))) * float(size.y) - 0.5);
    return covered(varyings.first_color * (imageBilinearLevels(scene_texture, uv, size) / 255.0), level);
}

float4 textured(thread const Varyings& varyings, texture2d<float> scene_texture, float2 p, float clip_coverage) {
    if (varyings.shape.x == kind_glyph) {
        return glyph(varyings, scene_texture, p, clip_coverage);
    } else {
        return image(varyings, scene_texture, p, clip_coverage);
    }
}

float4 shadow(thread const Varyings& varyings, float2 p, float clip_coverage) {
    float blur = varyings.shape_edge.x;
    float coverage;
    if (blur == 0.0) {
        coverage = shapeCoverage(varyings, p, varyings.shape_bounds, varyings.shape_radii, varyings.shape.y);
    } else {
        float x = clamp(shadowDistance(p, varyings.shape_bounds, varyings.shape_radii, varyings.shape.y) / max(blur, 1.0), 0.0, 1.0);
        coverage = 1.0 - x * x * (3.0 - 2.0 * x);
    }
    float level = quantize(coverage * clip_coverage);
    if (level == 0.0) discard_fragment();
    return covered(varyings.first_color, level);
}

fragment float4 main0(
    Varyings varyings [[stage_in]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    texture2d<float> zui_texture_2 [[texture(2)]],
    texture2d<float> zui_texture_3 [[texture(3)]],
    texture2d<float> zui_texture_4 [[texture(4)]],
    texture2d<float> zui_texture_5 [[texture(5)]],
    texture2d<float> zui_texture_6 [[texture(6)]],
    texture2d<float> zui_texture_7 [[texture(7)]],
    texture2d<float> zui_texture_8 [[texture(8)]],
    texture2d<float> zui_texture_9 [[texture(9)]],
    sampler zui_sampler [[sampler(0)]]) {
    float2 centre = pixelCentre(draw_uniforms, varyings.position);
    float clip_coverage = clipCoverage(varyings, centre);
    if (clip_coverage == 0.0) discard_fragment();
    float2 p = localPoint(varyings, centre);
    if (varyings.shape.x == kind_rectangle) {
        if (varyings.shape.z == fill_linear_gradient) return linearGradient(varyings, p, clip_coverage);
        return solidRectangle(varyings, p, clip_coverage);
    } else if (varyings.shape.x == kind_glyph || varyings.shape.x == kind_image) {
        switch (varyings.shape.w) {
            case 1u: return textured(varyings, zui_texture_3, p, clip_coverage);
            case 2u: return textured(varyings, zui_texture_4, p, clip_coverage);
            case 3u: return textured(varyings, zui_texture_5, p, clip_coverage);
            case 4u: return textured(varyings, zui_texture_6, p, clip_coverage);
            case 5u: return textured(varyings, zui_texture_7, p, clip_coverage);
            case 6u: return textured(varyings, zui_texture_8, p, clip_coverage);
            case 7u: return textured(varyings, zui_texture_9, p, clip_coverage);
            default: return textured(varyings, zui_texture_2, p, clip_coverage);
        }
    } else {
        return shadow(varyings, p, clip_coverage);
    }
}

#endif
