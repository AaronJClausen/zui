#version 450
#define ZUI_VERTEX_INDEX gl_VertexIndex
#define ZUI_VARYING_LOCATION(index) layout(location = index)
#define ZUI_UNIFORM_BLOCK(range) layout(std140, set = 1, binding = range)
#define ZUI_TEXTURE(slot, name) layout(set = 0, binding = slot) uniform texture2D name;
#define ZUI_FETCH(name, at) texelFetch(sampler2D(name, zui_sampler), at, 0)
#define ZUI_SIZE(name) textureSize(sampler2D(name, zui_sampler), 0)
layout(set = 0, binding = 16) uniform sampler zui_sampler;
#define ZUI_VARYING in
ZUI_UNIFORM_BLOCK(0) uniform zui_uniforms_0 {
    vec2 target_size;
    float rows_count_up;
    float reserved_frame_word;
    uvec4 scene_texture_in_slot[2];
};

ZUI_TEXTURE(0, zui_texture_0)
ZUI_TEXTURE(1, zui_texture_1)

ZUI_VARYING_LOCATION(0) flat ZUI_VARYING uvec4 shape;
ZUI_VARYING_LOCATION(1) flat ZUI_VARYING vec4 shape_bounds;
ZUI_VARYING_LOCATION(2) flat ZUI_VARYING vec4 shape_radii;
ZUI_VARYING_LOCATION(3) flat ZUI_VARYING vec4 shape_edge;
ZUI_VARYING_LOCATION(4) flat ZUI_VARYING vec4 first_color;
ZUI_VARYING_LOCATION(5) flat ZUI_VARYING vec4 second_color;
ZUI_VARYING_LOCATION(6) flat ZUI_VARYING vec4 clip;
ZUI_VARYING_LOCATION(7) flat ZUI_VARYING vec4 to_local_linear;
ZUI_VARYING_LOCATION(8) flat ZUI_VARYING vec4 to_local_offset_and_presence;
ZUI_VARYING_LOCATION(9) flat ZUI_VARYING uvec4 atlas_rectangle;

const uint kind_rectangle = 0u;
const uint kind_glyph = 1u;
const uint kind_image = 2u;
const uint kind_shadow = 3u;
const uint fill_linear_gradient = 1u;
const uint corner_continuous = 1u;
const uint corner_chamfer = 2u;

vec3 encodeSigned(vec3 linear) {
    vec3 magnitude = abs(linear);
    vec3 low = magnitude * 12.92;
    vec3 high = 1.055 * pow(magnitude, vec3(1.0 / 2.4)) - 0.055;
    return sign(linear) * mix(high, low, lessThanEqual(magnitude, vec3(0.0031308)));
}

layout(location = 0) out vec4 premultiplied_color;

vec2 pixelCentre() {
    vec2 fragment = gl_FragCoord.xy;
    return vec2(fragment.x, rows_count_up > 0.5 ? target_size.y - fragment.y : fragment.y);
}

const float sqrt_half = 0.70710677;
const float chamfer_inset = 0.58578646;

bool hasTransform() {
    return to_local_offset_and_presence.z > 0.5;
}

vec2 localPoint(vec2 centre) {
#ifdef ZUI_UNTRANSFORMED
    return centre;
#else
    if (!hasTransform()) return centre;
    vec4 m = to_local_linear;
    return vec2(m.x * centre.x + m.z * centre.y + to_local_offset_and_presence.x, m.y * centre.x + m.w * centre.y + to_local_offset_and_presence.y);
#endif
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
#ifdef ZUI_UNTRANSFORMED
    return edgeCoverage(d, n);
#else
    if (!hasTransform()) return edgeCoverage(d, n);
    vec4 m = to_local_linear;
    vec2 g = vec2(m.x * n.x + m.y * n.y, m.z * n.x + m.w * n.y);
    float len = sqrt(g.x * g.x + g.y * g.y);
    if (len < 1.0 / 1048576.0) return d <= 0.0 ? 1.0 : 0.0;
    return edgeCoverage(d / len, g / len);
#endif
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
#ifndef ZUI_SQUARE_CORNERS
    for (int corner = 0; corner < 4; corner++) {
        float r = cornerOf(radii, corner);
        if (r == 0.0) continue;
        vec2 q = fromCorner(corner, p, box, r);
        if (!(q.x > 0.0 && q.y > 0.0 && q.x < r + 1.0 && q.y < r + 1.0)) continue;
        vec3 distance_and_normal = cornerDistance(corner_shape, q, r);
        float curve = deviceEdge(distance_and_normal.x, distance_and_normal.yz);
        coverage = corner_shape == corner_chamfer ? (min(coverage, curve) + coverage * curve) * 0.5 : min(coverage, curve);
    }
#endif
    return coverage;
}

vec4 covered(vec4 color, float level) {
    float alpha = color.a * level;
    return vec4(color.rgb * alpha, alpha);
}

ZUI_UNIFORM_BLOCK(1) uniform zui_uniforms_1 {
    vec4 material_parameters[2];
};

vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback);

void main() {
    vec2 centre = pixelCentre();
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    vec2 p = localPoint(centre);
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    premultiplied_color = covered(zuiMaterialColor(p - shape_bounds.xy, shape_bounds.zw - shape_bounds.xy, first_color), level);
}

vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback) {
    return material_parameters[0];
}
