const table_row_texels = 1024;

fn tableTexelOfClips(texel: i32) -> vec4<f32> {
    return textureLoad(zui_texture_0, vec2<i32>(texel % table_row_texels, texel / table_row_texels), 0);
}

fn tableTexelOfTransforms(texel: i32) -> vec4<f32> {
    return textureLoad(zui_texture_1, vec2<i32>(texel % table_row_texels, texel / table_row_texels), 0);
}

fn workingColor(color: vec4<f32>) -> vec4<f32> {
    if (ZUI_EXTENDED_COLOR) {
        return vec4<f32>(encodeSigned(color.rgb), color.a);
    }
    return color;
}

fn applyMap(linear_part: vec4<f32>, offset: vec2<f32>, point: vec2<f32>) -> vec2<f32> {
    return vec2<f32>(linear_part.x * point.x + linear_part.z * point.y + offset.x, linear_part.y * point.x + linear_part.w * point.y + offset.y);
}

fn slotOfSceneTexture(scene_texture: u32) -> u32 {
    let first_four = draw_uniforms.scene_texture_in_slot[0];
    let last_four = draw_uniforms.scene_texture_in_slot[1];
    if (first_four.x == scene_texture) {
        return 0u;
    }
    if (first_four.y == scene_texture) {
        return 1u;
    }
    if (first_four.z == scene_texture) {
        return 2u;
    }
    if (first_four.w == scene_texture) {
        return 3u;
    }
    if (last_four.x == scene_texture) {
        return 4u;
    }
    if (last_four.y == scene_texture) {
        return 5u;
    }
    if (last_four.z == scene_texture) {
        return 6u;
    }
    if (last_four.w == scene_texture) {
        return 7u;
    }
    return 0u;
}

@vertex
fn main(
    @builtin(vertex_index) vertex_index: u32,
    @location(0) instance_header: vec4<u32>,
    @location(1) instance_tables: vec2<u32>,
    @location(2) instance_bounds: vec4<f32>,
    @location(3) instance_radii: vec4<f32>,
    @location(4) instance_atlas: vec4<u32>,
    @location(5) instance_edge: vec4<f32>,
    @location(6) instance_first: vec4<f32>,
    @location(7) instance_second: vec4<f32>,
    @location(8) instance_texture: vec2<u32>,
) -> Varyings {
    var painted = instance_bounds;
    if (instance_header.x == kind_shadow && instance_edge.x > 0.0) {
        let reach = max(instance_edge.x, 1.0);
        painted = instance_bounds + vec4<f32>(-reach, -reach, reach, reach);
    }
    clip = tableTexelOfClips(i32(instance_tables.x));
    var device = painted;
    to_local_linear = vec4<f32>(1.0, 0.0, 0.0, 1.0);
    to_local_offset_and_presence = vec4<f32>(0.0);
    if (instance_tables.y != 0u) {
        let first_texel = 3 * i32(instance_tables.y);
        let to_device_linear = tableTexelOfTransforms(first_texel);
        let to_device_offset_and_to_local_ab = tableTexelOfTransforms(first_texel + 1);
        let to_local_cd_and_offset = tableTexelOfTransforms(first_texel + 2);
        let to_device_offset = to_device_offset_and_to_local_ab.xy;
        let top_left = applyMap(to_device_linear, to_device_offset, painted.xy);
        let top_right = applyMap(to_device_linear, to_device_offset, painted.zy);
        let bottom_right = applyMap(to_device_linear, to_device_offset, painted.zw);
        let bottom_left = applyMap(to_device_linear, to_device_offset, painted.xw);
        device = vec4<f32>(min(min(top_left, top_right), min(bottom_right, bottom_left)), max(max(top_left, top_right), max(bottom_right, bottom_left)));
        to_local_linear = vec4<f32>(to_device_offset_and_to_local_ab.zw, to_local_cd_and_offset.xy);
        to_local_offset_and_presence = vec4<f32>(to_local_cd_and_offset.zw, 1.0, 0.0);
    }
    let target_size = draw_uniforms.target_size;
    let touched_from = vec2<f32>(
        max(max(floor(device.x - 1.0), floor(clip.x)), 0.0),
        max(max(floor(device.y - 1.0), floor(clip.y)), 0.0));
    let touched_to = vec2<f32>(
        min(min(ceil(device.z + 1.0), ceil(clip.z)), target_size.x),
        min(min(ceil(device.w + 1.0), ceil(clip.w)), target_size.y));
    let touched = vec4<f32>(touched_from, max(touched_to, touched_from));
    let strip_corner = i32(vertex_index);
    let position = vec2<f32>(select(touched.z, touched.x, (strip_corner & 1) == 0), select(touched.w, touched.y, (strip_corner & 2) == 0));
    let clip_x = position.x / target_size.x * 2.0 - 1.0;
    let clip_y = position.y / target_size.y * 2.0 - 1.0;
    // WebGPU's clip space points y up over rows that count down, the reverse of Vulkan's.
    let clip_position = vec4<f32>(clip_x, select(-clip_y, clip_y, draw_uniforms.rows_count_up > 0.5), 0.0, 1.0);

    shape = vec4<u32>(instance_header.xyz, slotOfSceneTexture(instance_texture.x));
    shape_bounds = instance_bounds;
    shape_radii = instance_radii;
    shape_edge = instance_edge;
    let mixes_linear_in_fragment = instance_header.x == kind_rectangle && instance_header.z == fill_linear_gradient;
    first_color = select(workingColor(instance_first), instance_first, mixes_linear_in_fragment);
    second_color = select(workingColor(instance_second), instance_second, mixes_linear_in_fragment);
    atlas_rectangle = instance_atlas;
    return varyingsAt(clip_position);
}
