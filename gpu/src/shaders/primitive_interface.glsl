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
