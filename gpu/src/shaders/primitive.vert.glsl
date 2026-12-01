layout(location = 0) in uvec4 instance_header;
layout(location = 1) in uvec2 instance_tables;
layout(location = 2) in vec4 instance_bounds;
layout(location = 3) in vec4 instance_radii;
layout(location = 4) in uvec4 instance_atlas;
layout(location = 5) in vec4 instance_edge;
layout(location = 6) in vec4 instance_first;
layout(location = 7) in vec4 instance_second;
layout(location = 8) in uvec2 instance_texture;

const int table_row_texels = 1024;

vec4 tableTexelOfClips(int texel) {
    return ZUI_FETCH(zui_texture_0, ivec2(texel % table_row_texels, texel / table_row_texels));
}

vec4 tableTexelOfTransforms(int texel) {
    return ZUI_FETCH(zui_texture_1, ivec2(texel % table_row_texels, texel / table_row_texels));
}

#ifdef ZUI_EXTENDED_COLOR
vec4 workingColor(vec4 linear) {
    return vec4(encodeSigned(linear.rgb), linear.a);
}
#else
vec4 workingColor(vec4 unorm) {
    return unorm;
}
#endif

vec2 applyMap(vec4 linear, vec2 offset, vec2 point) {
    return vec2(linear.x * point.x + linear.z * point.y + offset.x, linear.y * point.x + linear.w * point.y + offset.y);
}

uint slotOfSceneTexture(uint scene_texture) {
    uvec4 first_four = scene_texture_in_slot[0];
    uvec4 last_four = scene_texture_in_slot[1];
    if (first_four.x == scene_texture) return 0u;
    if (first_four.y == scene_texture) return 1u;
    if (first_four.z == scene_texture) return 2u;
    if (first_four.w == scene_texture) return 3u;
    if (last_four.x == scene_texture) return 4u;
    if (last_four.y == scene_texture) return 5u;
    if (last_four.z == scene_texture) return 6u;
    if (last_four.w == scene_texture) return 7u;
    return 0u;
}

void main() {
    vec4 painted = instance_bounds;
    if (instance_header.x == kind_shadow && instance_edge.x > 0.0) {
        float reach = max(instance_edge.x, 1.0);
        painted = instance_bounds + vec4(-reach, -reach, reach, reach);
    }
    clip = tableTexelOfClips(int(instance_tables.x));
    vec4 device = painted;
    to_local_linear = vec4(1.0, 0.0, 0.0, 1.0);
    to_local_offset_and_presence = vec4(0.0);
    if (instance_tables.y != 0u) {
        int first_texel = 3 * int(instance_tables.y);
        vec4 to_device_linear = tableTexelOfTransforms(first_texel);
        vec4 to_device_offset_and_to_local_ab = tableTexelOfTransforms(first_texel + 1);
        vec4 to_local_cd_and_offset = tableTexelOfTransforms(first_texel + 2);
        vec2 to_device_offset = to_device_offset_and_to_local_ab.xy;
        vec2 top_left = applyMap(to_device_linear, to_device_offset, painted.xy);
        vec2 top_right = applyMap(to_device_linear, to_device_offset, painted.zy);
        vec2 bottom_right = applyMap(to_device_linear, to_device_offset, painted.zw);
        vec2 bottom_left = applyMap(to_device_linear, to_device_offset, painted.xw);
        device = vec4(min(min(top_left, top_right), min(bottom_right, bottom_left)), max(max(top_left, top_right), max(bottom_right, bottom_left)));
        to_local_linear = vec4(to_device_offset_and_to_local_ab.zw, to_local_cd_and_offset.xy);
        to_local_offset_and_presence = vec4(to_local_cd_and_offset.zw, 1.0, 0.0);
    }
    vec4 touched = vec4(
        max(max(floor(device.x - 1.0), floor(clip.x)), 0.0),
        max(max(floor(device.y - 1.0), floor(clip.y)), 0.0),
        min(min(ceil(device.z + 1.0), ceil(clip.z)), target_size.x),
        min(min(ceil(device.w + 1.0), ceil(clip.w)), target_size.y));
    touched.zw = max(touched.zw, touched.xy);
    int strip_corner = ZUI_VERTEX_INDEX;
    vec2 position = vec2((strip_corner & 1) == 0 ? touched.x : touched.z, (strip_corner & 2) == 0 ? touched.y : touched.w);
    float clip_x = position.x / target_size.x * 2.0 - 1.0;
    float clip_y = position.y / target_size.y * 2.0 - 1.0;
    gl_Position = vec4(clip_x, rows_count_up > 0.5 ? -clip_y : clip_y, 0.0, 1.0);

    shape = uvec4(instance_header.xyz, slotOfSceneTexture(instance_texture.x));
    shape_bounds = instance_bounds;
    shape_radii = instance_radii;
    shape_edge = instance_edge;
    bool mixes_linear_in_fragment = instance_header.x == kind_rectangle && instance_header.z == fill_linear_gradient;
    first_color = mixes_linear_in_fragment ? instance_first : workingColor(instance_first);
    second_color = mixes_linear_in_fragment ? instance_second : workingColor(instance_second);
    atlas_rectangle = instance_atlas;
}
