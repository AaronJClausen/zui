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
