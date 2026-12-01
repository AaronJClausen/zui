static const uint table_row_texels = 1024u;

float4 tableTexelOfClips(uint texel) {
    return zui_texture_0.Load(int3(texel % table_row_texels, texel / table_row_texels, 0));
}

float4 tableTexelOfTransforms(uint texel) {
    return zui_texture_1.Load(int3(texel % table_row_texels, texel / table_row_texels, 0));
}

#ifdef ZUI_EXTENDED_COLOR
float4 workingColor(float4 linear_color) {
    return float4(encodeSigned(linear_color.rgb), linear_color.a);
}
#else
float4 workingColor(float4 unorm_color) {
    return unorm_color;
}
#endif

float2 applyMap(float4 linear_part, float2 offset, float2 position) {
    return float2(linear_part.x * position.x + linear_part.z * position.y + offset.x, linear_part.y * position.x + linear_part.w * position.y + offset.y);
}

uint slotOfSceneTexture(uint scene_texture) {
    uint4 first_four = scene_texture_in_slot[0];
    uint4 last_four = scene_texture_in_slot[1];
    if (first_four.x == scene_texture) {
        return 0u;
    } else if (first_four.y == scene_texture) {
        return 1u;
    } else if (first_four.z == scene_texture) {
        return 2u;
    } else if (first_four.w == scene_texture) {
        return 3u;
    } else if (last_four.x == scene_texture) {
        return 4u;
    } else if (last_four.y == scene_texture) {
        return 5u;
    } else if (last_four.z == scene_texture) {
        return 6u;
    } else if (last_four.w == scene_texture) {
        return 7u;
    } else {
        return 0u;
    }
}

Varyings main(
    uint vertex_index : SV_VertexID,
    uint4 instance_header : ZUI_ATTRIBUTE0,
    uint2 instance_tables : ZUI_ATTRIBUTE1,
    float4 instance_bounds : ZUI_ATTRIBUTE2,
    float4 instance_radii : ZUI_ATTRIBUTE3,
    uint4 instance_atlas : ZUI_ATTRIBUTE4,
    float4 instance_edge : ZUI_ATTRIBUTE5,
    float4 instance_first : ZUI_ATTRIBUTE6,
    float4 instance_second : ZUI_ATTRIBUTE7,
    uint2 instance_texture : ZUI_ATTRIBUTE8) {
    float4 painted = instance_bounds;
    if (instance_header.x == kind_shadow && instance_edge.x > 0.0) {
        float reach = max(instance_edge.x, 1.0);
        painted = instance_bounds + float4(-reach, -reach, reach, reach);
    }
    clip = tableTexelOfClips(instance_tables.x);
    float4 device = painted;
    to_local_linear = float4(1.0, 0.0, 0.0, 1.0);
    to_local_offset_and_presence = (float4)0.0;
    if (instance_tables.y != 0u) {
        uint first_texel = 3u * instance_tables.y;
        float4 to_device_linear = tableTexelOfTransforms(first_texel);
        float4 to_device_offset_and_to_local_ab = tableTexelOfTransforms(first_texel + 1u);
        float4 to_local_cd_and_offset = tableTexelOfTransforms(first_texel + 2u);
        float2 to_device_offset = to_device_offset_and_to_local_ab.xy;
        float2 top_left = applyMap(to_device_linear, to_device_offset, painted.xy);
        float2 top_right = applyMap(to_device_linear, to_device_offset, painted.zy);
        float2 bottom_right = applyMap(to_device_linear, to_device_offset, painted.zw);
        float2 bottom_left = applyMap(to_device_linear, to_device_offset, painted.xw);
        device = float4(min(min(top_left, top_right), min(bottom_right, bottom_left)), max(max(top_left, top_right), max(bottom_right, bottom_left)));
        to_local_linear = float4(to_device_offset_and_to_local_ab.zw, to_local_cd_and_offset.xy);
        to_local_offset_and_presence = float4(to_local_cd_and_offset.zw, 1.0, 0.0);
    }
    float4 touched = float4(
        max(max(floor(device.x - 1.0), floor(clip.x)), 0.0),
        max(max(floor(device.y - 1.0), floor(clip.y)), 0.0),
        min(min(ceil(device.z + 1.0), ceil(clip.z)), target_size.x),
        min(min(ceil(device.w + 1.0), ceil(clip.w)), target_size.y));
    touched.zw = max(touched.zw, touched.xy);
    int strip_corner = int(vertex_index);
    float2 position = float2((strip_corner & 1) == 0 ? touched.x : touched.z, (strip_corner & 2) == 0 ? touched.y : touched.w);
    float clip_x = position.x / target_size.x * 2.0 - 1.0;
    float clip_y = position.y / target_size.y * 2.0 - 1.0;
    // Direct3D's clip space points y up over rows that count down, the reverse of Vulkan's.
    float4 clip_position = float4(clip_x, rows_count_up > 0.5 ? clip_y : -clip_y, 0.0, 1.0);

    shape = uint4(instance_header.xyz, slotOfSceneTexture(instance_texture.x));
    shape_bounds = instance_bounds;
    shape_radii = instance_radii;
    shape_edge = instance_edge;
    bool mixes_linear_in_fragment = instance_header.x == kind_rectangle && instance_header.z == fill_linear_gradient;
    first_color = mixes_linear_in_fragment ? instance_first : workingColor(instance_first);
    second_color = mixes_linear_in_fragment ? instance_second : workingColor(instance_second);
    atlas_rectangle = instance_atlas;
    return varyingsAt(clip_position);
}
