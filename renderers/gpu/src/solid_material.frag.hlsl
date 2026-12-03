SamplerState zui_sampler : register(s0);
cbuffer zui_uniforms_0 : register(b0) {
    float2 target_size;
    float rows_count_up;
    float reserved_frame_word;
    uint4 scene_texture_in_slot[2];
};

Texture2D<float4> zui_texture_0 : register(t0);
Texture2D<float4> zui_texture_1 : register(t1);

struct Varyings {
    float4 position : SV_Position;
    nointerpolation uint4 shape : ZUI_VARYING0;
    nointerpolation float4 shape_bounds : ZUI_VARYING1;
    nointerpolation float4 shape_radii : ZUI_VARYING2;
    nointerpolation float4 shape_edge : ZUI_VARYING3;
    nointerpolation float4 first_color : ZUI_VARYING4;
    nointerpolation float4 second_color : ZUI_VARYING5;
    nointerpolation float4 clip : ZUI_VARYING6;
    nointerpolation float4 to_local_linear : ZUI_VARYING7;
    nointerpolation float4 to_local_offset_and_presence : ZUI_VARYING8;
    nointerpolation uint4 atlas_rectangle : ZUI_VARYING9;
};

static uint4 shape;
static float4 shape_bounds;
static float4 shape_radii;
static float4 shape_edge;
static float4 first_color;
static float4 second_color;
static float4 clip;
static float4 to_local_linear;
static float4 to_local_offset_and_presence;
static uint4 atlas_rectangle;

Varyings varyingsAt(float4 position) {
    Varyings varyings;
    varyings.position = position;
    varyings.shape = shape;
    varyings.shape_bounds = shape_bounds;
    varyings.shape_radii = shape_radii;
    varyings.shape_edge = shape_edge;
    varyings.first_color = first_color;
    varyings.second_color = second_color;
    varyings.clip = clip;
    varyings.to_local_linear = to_local_linear;
    varyings.to_local_offset_and_presence = to_local_offset_and_presence;
    varyings.atlas_rectangle = atlas_rectangle;
    return varyings;
}

void readVaryings(Varyings varyings) {
    shape = varyings.shape;
    shape_bounds = varyings.shape_bounds;
    shape_radii = varyings.shape_radii;
    shape_edge = varyings.shape_edge;
    first_color = varyings.first_color;
    second_color = varyings.second_color;
    clip = varyings.clip;
    to_local_linear = varyings.to_local_linear;
    to_local_offset_and_presence = varyings.to_local_offset_and_presence;
    atlas_rectangle = varyings.atlas_rectangle;
}

static const uint kind_rectangle = 0u;
static const uint kind_glyph = 1u;
static const uint kind_image = 2u;
static const uint kind_shadow = 3u;
static const uint fill_linear_gradient = 1u;
static const uint corner_continuous = 1u;
static const uint corner_chamfer = 2u;

float3 encodeSigned(float3 linear_rgb) {
    float3 magnitude = abs(linear_rgb);
    float3 low = magnitude * 12.92;
    float3 high = 1.055 * pow(magnitude, (float3)(1.0 / 2.4)) - 0.055;
    return sign(linear_rgb) * (magnitude <= 0.0031308 ? low : high);
}

float2 pixelCentre(float4 fragment_position) {
    float2 fragment = fragment_position.xy;
    return float2(fragment.x, rows_count_up > 0.5 ? target_size.y - fragment.y : fragment.y);
}

static const float sqrt_half = 0.70710677;
static const float chamfer_inset = 0.58578646;

bool hasTransform() {
    return to_local_offset_and_presence.z > 0.5;
}

float2 localPoint(float2 centre) {
    if (!hasTransform()) {
        return centre;
    } else {
        float4 m = to_local_linear;
        return float2(m.x * centre.x + m.z * centre.y + to_local_offset_and_presence.x, m.y * centre.x + m.w * centre.y + to_local_offset_and_presence.y);
    }
}

float quantize(float coverage) {
    return floor(clamp(coverage, 0.0, 1.0) * 255.0 + 0.5) / 255.0;
}

float clipCoverage(float2 centre) {
    float across = clamp(min(centre.x + 0.5, clip.z) - max(centre.x - 0.5, clip.x), 0.0, 1.0);
    float down = clamp(min(centre.y + 0.5, clip.w) - max(centre.y - 0.5, clip.y), 0.0, 1.0);
    return across * down;
}

float edgeCoverage(float d, float2 n) {
    float a = max(abs(n.x), abs(n.y));
    float b = min(abs(n.x), abs(n.y));
    if (b < 1.0 / 4096.0) b = 0.0;
    float outer = (a + b) * 0.5;
    float inner = (a - b) * 0.5;
    // Where b is 0, inner is outer and abs(d) <= inner already holds; testing b
    // there shows fxc that the divisions after it never divide by 0.
    if (d <= -outer) {
        return 1.0;
    } else if (d >= outer) {
        return 0.0;
    } else if (b == 0.0 || abs(d) <= inner) {
        return 0.5 - d / a;
    } else if (d < 0.0) {
        return 1.0 - (d + outer) * (d + outer) / (2.0 * a * b);
    } else {
        return (outer - d) * (outer - d) / (2.0 * a * b);
    }
}

float deviceEdge(float d, float2 n) {
    if (!hasTransform()) {
        return edgeCoverage(d, n);
    } else {
        float4 m = to_local_linear;
        float2 g = float2(m.x * n.x + m.y * n.y, m.z * n.x + m.w * n.y);
        float len = sqrt(g.x * g.x + g.y * g.y);
        if (len < 1.0 / 1048576.0) {
            return d <= 0.0 ? 1.0 : 0.0;
        } else {
            return edgeCoverage(d / len, g / len);
        }
    }
}

float3 cornerDistance(uint corner_shape, float2 q, float r) {
    if (corner_shape == corner_chamfer) {
        return float3((q.x + q.y - r) * sqrt_half, sqrt_half, sqrt_half);
    } else if (corner_shape == corner_continuous) {
        float2 squares = q * q;
        float norm = sqrt(sqrt(squares.x * squares.x + squares.y * squares.y));
        if (norm < 1.0 / 1024.0) {
            return float3(-r, sqrt_half, sqrt_half);
        } else {
            float2 cubes = squares * q;
            float gradient = sqrt(cubes.x * cubes.x + cubes.y * cubes.y);
            return float3((norm - r) * (norm * norm * norm) / gradient, cubes / gradient);
        }
    } else {
        float len = sqrt(q.x * q.x + q.y * q.y);
        if (len < 1.0 / 1024.0) {
            return float3(-r, sqrt_half, sqrt_half);
        } else {
            return float3(len - r, q / len);
        }
    }
}

float cornerOf(float4 values, int corner) {
    if (corner == 0) {
        return values.x;
    } else if (corner == 1) {
        return values.y;
    } else if (corner == 2) {
        return values.z;
    } else {
        return values.w;
    }
}

float2 fromCorner(int corner, float2 p, float4 box, float r) {
    if (corner == 0) {
        return float2((box.x + r) - p.x, (box.y + r) - p.y);
    } else if (corner == 1) {
        return float2(p.x - (box.z - r), (box.y + r) - p.y);
    } else if (corner == 2) {
        return float2(p.x - (box.z - r), p.y - (box.w - r));
    } else {
        return float2((box.x + r) - p.x, p.y - (box.w - r));
    }
}

float shapeCoverage(float2 p, float4 box, float4 radii, uint corner_shape) {
    if (!(box.x < box.z && box.y < box.w)) {
        return 0.0;
    } else {
        float across = max(0.0, deviceEdge(box.x - p.x, float2(1.0, 0.0)) + deviceEdge(p.x - box.z, float2(1.0, 0.0)) - 1.0);
        float down = max(0.0, deviceEdge(box.y - p.y, float2(0.0, 1.0)) + deviceEdge(p.y - box.w, float2(0.0, 1.0)) - 1.0);
        float coverage = across * down;
        for (int corner = 0; corner < 4; corner++) {
            float r = cornerOf(radii, corner);
            if (r == 0.0) continue;
            float2 q = fromCorner(corner, p, box, r);
            if (!(q.x > 0.0 && q.y > 0.0 && q.x < r + 1.0 && q.y < r + 1.0)) continue;
            float3 distance_and_normal = cornerDistance(corner_shape, q, r);
            float curve = deviceEdge(distance_and_normal.x, distance_and_normal.yz);
            coverage = corner_shape == corner_chamfer ? (min(coverage, curve) + coverage * curve) * 0.5 : min(coverage, curve);
        }
        return coverage;
    }
}

float4 covered(float4 color, float level) {
    float alpha = color.a * level;
    return float4(color.rgb * alpha, alpha);
}

cbuffer zui_uniforms_1 : register(b1) {
    float4 material_parameters[2];
};

float4 zuiMaterialColor(float2 position, float2 size, float4 fallback);

float4 main(Varyings varyings) : SV_Target {
    readVaryings(varyings);
    float2 centre = pixelCentre(varyings.position);
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    float2 p = localPoint(centre);
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    return covered(zuiMaterialColor(p - shape_bounds.xy, shape_bounds.zw - shape_bounds.xy, first_color), level);
}

float4 zuiMaterialColor(float2 position, float2 size, float4 fallback) {
    return material_parameters[0];
}
