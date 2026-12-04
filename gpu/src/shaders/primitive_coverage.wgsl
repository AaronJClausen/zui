const sqrt_half = 0.70710677;
const chamfer_inset = 0.58578646;

fn hasTransform() -> bool {
    return to_local_offset_and_presence.z > 0.5;
}

fn localPoint(centre: vec2<f32>) -> vec2<f32> {
    if (ZUI_UNTRANSFORMED || !hasTransform()) {
        return centre;
    }
    let m = to_local_linear;
    return vec2<f32>(m.x * centre.x + m.z * centre.y + to_local_offset_and_presence.x, m.y * centre.x + m.w * centre.y + to_local_offset_and_presence.y);
}

fn quantize(coverage: f32) -> f32 {
    return floor(clamp(coverage, 0.0, 1.0) * 255.0 + 0.5) / 255.0;
}

fn clipCoverage(centre: vec2<f32>) -> f32 {
    let across = clamp(min(centre.x + 0.5, clip.z) - max(centre.x - 0.5, clip.x), 0.0, 1.0);
    let down = clamp(min(centre.y + 0.5, clip.w) - max(centre.y - 0.5, clip.y), 0.0, 1.0);
    return across * down;
}

fn edgeCoverage(d: f32, n: vec2<f32>) -> f32 {
    let a = max(abs(n.x), abs(n.y));
    var b = min(abs(n.x), abs(n.y));
    if (b < 1.0 / 4096.0) {
        b = 0.0;
    }
    let outer = (a + b) * 0.5;
    let inner = (a - b) * 0.5;
    if (d <= -outer) {
        return 1.0;
    }
    if (d >= outer) {
        return 0.0;
    }
    if (abs(d) <= inner) {
        return 0.5 - d / a;
    }
    if (d < 0.0) {
        return 1.0 - (d + outer) * (d + outer) / (2.0 * a * b);
    }
    return (outer - d) * (outer - d) / (2.0 * a * b);
}

fn deviceEdge(d: f32, n: vec2<f32>) -> f32 {
    if (ZUI_UNTRANSFORMED || !hasTransform()) {
        return edgeCoverage(d, n);
    }
    let m = to_local_linear;
    let g = vec2<f32>(m.x * n.x + m.y * n.y, m.z * n.x + m.w * n.y);
    let len = sqrt(g.x * g.x + g.y * g.y);
    if (len < 1.0 / 1048576.0) {
        return select(0.0, 1.0, d <= 0.0);
    }
    return edgeCoverage(d / len, g / len);
}

fn cornerDistance(corner_shape: u32, q: vec2<f32>, r: f32) -> vec3<f32> {
    if (corner_shape == corner_chamfer) {
        return vec3<f32>((q.x + q.y - r) * sqrt_half, sqrt_half, sqrt_half);
    }
    if (corner_shape == corner_continuous) {
        let squares = q * q;
        let norm = sqrt(sqrt(squares.x * squares.x + squares.y * squares.y));
        if (norm < 1.0 / 1024.0) {
            return vec3<f32>(-r, sqrt_half, sqrt_half);
        }
        let cubes = squares * q;
        let gradient = sqrt(cubes.x * cubes.x + cubes.y * cubes.y);
        return vec3<f32>((norm - r) * (norm * norm * norm) / gradient, cubes / gradient);
    }
    let len = sqrt(q.x * q.x + q.y * q.y);
    if (len < 1.0 / 1024.0) {
        return vec3<f32>(-r, sqrt_half, sqrt_half);
    }
    return vec3<f32>(len - r, q / len);
}

fn cornerOf(values: vec4<f32>, corner: i32) -> f32 {
    if (corner == 0) {
        return values.x;
    }
    if (corner == 1) {
        return values.y;
    }
    if (corner == 2) {
        return values.z;
    }
    return values.w;
}

fn fromCorner(corner: i32, p: vec2<f32>, box: vec4<f32>, r: f32) -> vec2<f32> {
    if (corner == 0) {
        return vec2<f32>((box.x + r) - p.x, (box.y + r) - p.y);
    }
    if (corner == 1) {
        return vec2<f32>(p.x - (box.z - r), (box.y + r) - p.y);
    }
    if (corner == 2) {
        return vec2<f32>(p.x - (box.z - r), p.y - (box.w - r));
    }
    return vec2<f32>((box.x + r) - p.x, p.y - (box.w - r));
}

fn shapeCoverage(p: vec2<f32>, box: vec4<f32>, radii: vec4<f32>, corner_shape: u32) -> f32 {
    if (!(box.x < box.z && box.y < box.w)) {
        return 0.0;
    }
    let across = max(0.0, deviceEdge(box.x - p.x, vec2<f32>(1.0, 0.0)) + deviceEdge(p.x - box.z, vec2<f32>(1.0, 0.0)) - 1.0);
    let down = max(0.0, deviceEdge(box.y - p.y, vec2<f32>(0.0, 1.0)) + deviceEdge(p.y - box.w, vec2<f32>(0.0, 1.0)) - 1.0);
    var coverage = across * down;
    if (ZUI_SQUARE_CORNERS) {
        return coverage;
    }
    for (var corner = 0; corner < 4; corner++) {
        let r = cornerOf(radii, corner);
        if (r == 0.0) {
            continue;
        }
        let q = fromCorner(corner, p, box, r);
        if (!(q.x > 0.0 && q.y > 0.0 && q.x < r + 1.0 && q.y < r + 1.0)) {
            continue;
        }
        let distance_and_normal = cornerDistance(corner_shape, q, r);
        let curve = deviceEdge(distance_and_normal.x, distance_and_normal.yz);
        coverage = select(min(coverage, curve), (min(coverage, curve) + coverage * curve) * 0.5, corner_shape == corner_chamfer);
    }
    return coverage;
}

fn covered(color: vec4<f32>, level: f32) -> vec4<f32> {
    let alpha = color.a * level;
    return vec4<f32>(color.rgb * alpha, alpha);
}
