@group(0) @binding(2) var zui_texture_2: texture_2d<f32>;
@group(0) @binding(3) var zui_texture_3: texture_2d<f32>;
@group(0) @binding(4) var zui_texture_4: texture_2d<f32>;
@group(0) @binding(5) var zui_texture_5: texture_2d<f32>;
@group(0) @binding(6) var zui_texture_6: texture_2d<f32>;
@group(0) @binding(7) var zui_texture_7: texture_2d<f32>;
@group(0) @binding(8) var zui_texture_8: texture_2d<f32>;
@group(0) @binding(9) var zui_texture_9: texture_2d<f32>;

fn sceneTextureTexel(at: vec2<i32>) -> vec4<f32> {
    switch (shape.w) {
        case 1u: { return textureLoad(zui_texture_3, at, 0); }
        case 2u: { return textureLoad(zui_texture_4, at, 0); }
        case 3u: { return textureLoad(zui_texture_5, at, 0); }
        case 4u: { return textureLoad(zui_texture_6, at, 0); }
        case 5u: { return textureLoad(zui_texture_7, at, 0); }
        case 6u: { return textureLoad(zui_texture_8, at, 0); }
        case 7u: { return textureLoad(zui_texture_9, at, 0); }
        default: { return textureLoad(zui_texture_2, at, 0); }
    }
}

fn sceneTextureSize() -> vec2<i32> {
    switch (shape.w) {
        case 1u: { return vec2<i32>(textureDimensions(zui_texture_3)); }
        case 2u: { return vec2<i32>(textureDimensions(zui_texture_4)); }
        case 3u: { return vec2<i32>(textureDimensions(zui_texture_5)); }
        case 4u: { return vec2<i32>(textureDimensions(zui_texture_6)); }
        case 5u: { return vec2<i32>(textureDimensions(zui_texture_7)); }
        case 6u: { return vec2<i32>(textureDimensions(zui_texture_8)); }
        case 7u: { return vec2<i32>(textureDimensions(zui_texture_9)); }
        default: { return vec2<i32>(textureDimensions(zui_texture_2)); }
    }
}

fn levelsOf(unorm_color: vec4<f32>) -> vec4<f32> {
    return floor(unorm_color * 255.0 + 0.5);
}

fn coverageAlone(centre: vec2<f32>) -> vec4<f32> {
    let clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) {
        discard;
    }
    let level = quantize(shapeCoverage(localPoint(centre), shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) {
        discard;
    }
    return vec4<f32>(0.0, 0.0, 0.0, level);
}

fn shadowDistance(p: vec2<f32>, box: vec4<f32>, radii: vec4<f32>, corner_shape: u32) -> f32 {
    let is_left = p.x < (box.x + box.z) * 0.5;
    let is_top = p.y < (box.y + box.w) * 0.5;
    let corner: i32 = select(select(2, 3, is_left), select(1, 0, is_left), is_top);
    let r = cornerOf(radii, corner);
    let q = fromCorner(corner, p, box, r);
    let sides = max(q.x, q.y) - r;
    if (!(q.x > 0.0 && q.y > 0.0)) {
        return sides;
    }
    return max(sides, cornerDistance(corner_shape, q, r).x);
}

fn glyphTexelLevel(column: i32, row: i32) -> f32 {
    let size = vec2<i32>(atlas_rectangle.zw);
    if (column < 0 || row < 0 || column >= size.x || row >= size.y) {
        return 0.0;
    }
    return levelsOf(sceneTextureTexel(vec2<i32>(atlas_rectangle.xy) + vec2<i32>(column, row))).g;
}

fn imageTexelLevels(column: i32, row: i32, size: vec2<i32>) -> vec4<f32> {
    return levelsOf(sceneTextureTexel(clamp(vec2<i32>(column, row), vec2<i32>(0), size - 1)));
}

fn texelIndex(floors: vec2<f32>) -> vec2<i32> {
    return vec2<i32>(clamp(floors, vec2<f32>(-1048576.0), vec2<f32>(1048576.0)));
}

fn glyphBilinearLevel(uv: vec2<f32>) -> f32 {
    let floors = floor(uv);
    let t = uv - floors;
    let at = texelIndex(floors);
    let top_left = glyphTexelLevel(at.x, at.y);
    let top_right = glyphTexelLevel(at.x + 1, at.y);
    let bottom_left = glyphTexelLevel(at.x, at.y + 1);
    let bottom_right = glyphTexelLevel(at.x + 1, at.y + 1);
    let top = top_left + (top_right - top_left) * t.x;
    let bottom = bottom_left + (bottom_right - bottom_left) * t.x;
    return top + (bottom - top) * t.y;
}

fn imageBilinearLevels(uv: vec2<f32>, size: vec2<i32>) -> vec4<f32> {
    let floors = floor(uv);
    let t = uv - floors;
    let at = texelIndex(floors);
    let top_left = imageTexelLevels(at.x, at.y, size);
    let top_right = imageTexelLevels(at.x + 1, at.y, size);
    let bottom_left = imageTexelLevels(at.x, at.y + 1, size);
    let bottom_right = imageTexelLevels(at.x + 1, at.y + 1, size);
    let top = top_left + (top_right - top_left) * t.x;
    let bottom = bottom_left + (bottom_right - bottom_left) * t.x;
    return top + (bottom - top) * t.y;
}

fn cubeRoot(value: vec3<f32>) -> vec3<f32> {
    return sign(value) * pow(abs(value), vec3<f32>(1.0 / 3.0));
}

fn oklabFromLinear(rgb: vec3<f32>) -> vec3<f32> {
    let lms = cubeRoot(vec3<f32>(
        0.4122214708 * rgb.r + 0.5363325363 * rgb.g + 0.0514459929 * rgb.b,
        0.2119034982 * rgb.r + 0.6806995451 * rgb.g + 0.1073969566 * rgb.b,
        0.0883024619 * rgb.r + 0.2817188376 * rgb.g + 0.6299787005 * rgb.b));
    return vec3<f32>(
        0.2104542553 * lms.x + 0.7936177850 * lms.y - 0.0040720468 * lms.z,
        1.9779984951 * lms.x - 2.4285922050 * lms.y + 0.4505937099 * lms.z,
        0.0259040371 * lms.x + 0.7827717662 * lms.y - 0.8086757660 * lms.z);
}

fn linearFromOklab(lab: vec3<f32>) -> vec3<f32> {
    let roots = vec3<f32>(
        lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z,
        lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z,
        lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z);
    let lms = roots * roots * roots;
    return vec3<f32>(
        4.0767416621 * lms.x - 3.3077115913 * lms.y + 0.2309699292 * lms.z,
        -1.2684380046 * lms.x + 2.6097574011 * lms.y - 0.3413193965 * lms.z,
        -0.0041960863 * lms.x - 0.7034186147 * lms.y + 1.7076147010 * lms.z);
}

fn linearFromUnorm(encoded: vec3<f32>) -> vec3<f32> {
    let low = encoded / 12.92;
    let high = pow((encoded + 0.055) / 1.055, vec3<f32>(2.4));
    return select(high, low, encoded <= vec3<f32>(0.04045));
}

fn gradientColorAt(amount: f32) -> vec4<f32> {
    if (ZUI_EXTENDED_COLOR) {
        let from_lab = oklabFromLinear(first_color.rgb);
        let to_lab = oklabFromLinear(second_color.rgb);
        let mixed = linearFromOklab(from_lab + (to_lab - from_lab) * amount);
        return vec4<f32>(encodeSigned(mixed), first_color.a + (second_color.a - first_color.a) * amount);
    }
    let from_lab = oklabFromLinear(linearFromUnorm(first_color.rgb));
    let to_lab = oklabFromLinear(linearFromUnorm(second_color.rgb));
    let mixed = linearFromOklab(from_lab + (to_lab - from_lab) * amount);
    let rgb = floor(encodeSigned(clamp(mixed, vec3<f32>(0.0), vec3<f32>(1.0))) * 255.0 + 0.5) / 255.0;
    let alpha_levels = levelsOf(vec4<f32>(first_color.a, second_color.a, 0.0, 0.0)).xy;
    let alpha = floor(alpha_levels.x + (alpha_levels.y - alpha_levels.x) * amount + 0.5) / 255.0;
    return vec4<f32>(rgb, alpha);
}

fn solidRectangle(p: vec2<f32>, clip_coverage: f32) -> vec4<f32> {
    let widths = shape_edge;
    let has_border = any(widths != vec4<f32>(0.0));
    let box = shape_bounds;
    let inner = vec4<f32>(box.xy + widths.xy, box.zw - widths.zw);
    let half_shorter = min(inner.z - inner.x, inner.w - inner.y) * 0.5;
    let growth = select(1.0, chamfer_inset, shape.y == corner_chamfer);
    let larger_widths = vec4<f32>(max(widths.x, widths.y), max(widths.z, widths.y), max(widths.z, widths.w), max(widths.x, widths.w));
    let inner_radii = clamp(shape_radii - growth * larger_widths, vec4<f32>(0.0), vec4<f32>(max(half_shorter, 0.0)));
    let fill_coverage = shapeCoverage(p, inner, inner_radii, shape.y);
    var border_coverage = 0.0;
    if (has_border && !ZUI_BORDERLESS) {
        border_coverage = max(0.0, shapeCoverage(p, box, shape_radii, shape.y) - fill_coverage);
    }
    let fill_level = quantize(fill_coverage * clip_coverage);
    let border_level = quantize(border_coverage * clip_coverage);
    if (fill_level == 0.0 && border_level == 0.0) {
        discard;
    }
    let fill_alpha = first_color.a * fill_level;
    let border_alpha = second_color.a * border_level;
    return vec4<f32>(first_color.rgb * fill_alpha + second_color.rgb * border_alpha, min(1.0, fill_alpha + border_alpha));
}

fn linearGradient(p: vec2<f32>, clip_coverage: f32) -> vec4<f32> {
    let level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) {
        discard;
    }
    let along = clamp((shape_edge.x * p.x + shape_edge.y * p.y) + shape_edge.z, 0.0, 1.0);
    return covered(gradientColorAt(along), level);
}

fn glyph(p: vec2<f32>, clip_coverage: f32) -> vec4<f32> {
    let box = shape_bounds;
    let size = vec2<f32>(atlas_rectangle.zw);
    let uv = vec2<f32>((p.x - box.x) * size.x / (box.z - box.x) - 0.5, (p.y - box.y) * size.y / (box.w - box.y) - 0.5);
    let level = quantize(glyphBilinearLevel(uv) / 255.0 * clip_coverage);
    if (level == 0.0) {
        discard;
    }
    return covered(first_color, level);
}

fn image(p: vec2<f32>, clip_coverage: f32) -> vec4<f32> {
    let level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) {
        discard;
    }
    let box = shape_bounds;
    let source = shape_edge;
    let size = sceneTextureSize();
    let uv = vec2<f32>(
        (source.x + (source.z - source.x) * ((p.x - box.x) / (box.z - box.x))) * f32(size.x) - 0.5,
        (source.y + (source.w - source.y) * ((p.y - box.y) / (box.w - box.y))) * f32(size.y) - 0.5);
    return covered(first_color * (imageBilinearLevels(uv, size) / 255.0), level);
}

fn shadow(p: vec2<f32>, clip_coverage: f32) -> vec4<f32> {
    let blur = shape_edge.x;
    var coverage: f32;
    if (blur == 0.0) {
        coverage = shapeCoverage(p, shape_bounds, shape_radii, shape.y);
    } else {
        let x = clamp(shadowDistance(p, shape_bounds, shape_radii, shape.y) / max(blur, 1.0), 0.0, 1.0);
        coverage = 1.0 - x * x * (3.0 - 2.0 * x);
    }
    let level = quantize(coverage * clip_coverage);
    if (level == 0.0) {
        discard;
    }
    return covered(first_color, level);
}

@fragment
fn main(varyings: Varyings) -> @location(0) vec4<f32> {
    readVaryings(varyings);
    let centre = pixelCentre(varyings.position);
    if (ZUI_REPLACE) {
        return coverageAlone(centre);
    }
    let clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) {
        discard;
    }
    let p = localPoint(centre);
    if (ZUI_ONLY_SOLID_RECTANGLES) {
        return solidRectangle(p, clip_coverage);
    }
    if (ZUI_ONLY_GRADIENTS) {
        return linearGradient(p, clip_coverage);
    }
    if (ZUI_ONLY_GLYPHS) {
        return glyph(p, clip_coverage);
    }
    if (ZUI_ONLY_IMAGES) {
        return image(p, clip_coverage);
    }
    if (ZUI_ONLY_SHADOWS) {
        return shadow(p, clip_coverage);
    }
    // A select would run both of its sides, and the side not taken may discard.
    if (shape.x == kind_rectangle) {
        if (shape.z == fill_linear_gradient) {
            return linearGradient(p, clip_coverage);
        }
        return solidRectangle(p, clip_coverage);
    } else if (shape.x == kind_glyph) {
        return glyph(p, clip_coverage);
    } else if (shape.x == kind_image) {
        return image(p, clip_coverage);
    }
    return shadow(p, clip_coverage);
}
