struct Varyings {
    float4 position [[position]];
    uint4 shape [[flat]];
    float4 shape_bounds [[flat]];
    float4 shape_radii [[flat]];
    float4 shape_edge [[flat]];
    float4 first_color [[flat]];
    float4 second_color [[flat]];
    float4 clip [[flat]];
    float4 to_local_linear [[flat]];
    float4 to_local_offset_and_presence [[flat]];
    uint4 atlas_rectangle [[flat]];
};

constant uint kind_rectangle __attribute__((unused)) = 0u;
constant uint kind_glyph __attribute__((unused)) = 1u;
constant uint kind_image __attribute__((unused)) = 2u;
constant uint kind_shadow __attribute__((unused)) = 3u;
constant uint fill_linear_gradient __attribute__((unused)) = 1u;
constant uint corner_continuous __attribute__((unused)) = 1u;
constant uint corner_chamfer __attribute__((unused)) = 2u;

float3 encodeSigned(float3 linear_rgb) {
    float3 magnitude = abs(linear_rgb);
    float3 low = magnitude * 12.92;
    float3 high = 1.055 * pow(magnitude, float3(1.0 / 2.4)) - 0.055;
    return sign(linear_rgb) * select(high, low, magnitude <= float3(0.0031308));
}
