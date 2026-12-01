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
