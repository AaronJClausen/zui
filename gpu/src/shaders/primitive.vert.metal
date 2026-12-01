constant uint table_row_texels = 1024u;

float4 tableTexel(texture2d<float> table, uint texel) {
    return table.read(uint2(texel % table_row_texels, texel / table_row_texels));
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

uint slotOfSceneTexture(constant DrawUniforms& draw_uniforms, uint scene_texture) {
    uint4 first_four = draw_uniforms.scene_texture_in_slot[0];
    uint4 last_four = draw_uniforms.scene_texture_in_slot[1];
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

struct Instance {
    uint4 header [[attribute(0)]];
    uint2 tables [[attribute(1)]];
    float4 bounds [[attribute(2)]];
    float4 radii [[attribute(3)]];
    uint4 atlas [[attribute(4)]];
    float4 edge [[attribute(5)]];
    float4 first [[attribute(6)]];
    float4 second [[attribute(7)]];
    uint2 scene_texture [[attribute(8)]];
};

vertex Varyings main0(
    Instance instance [[stage_in]],
    uint vertex_index [[vertex_id]],
    constant DrawUniforms& draw_uniforms [[buffer(0)]],
    texture2d<float> zui_texture_0 [[texture(0)]],
    texture2d<float> zui_texture_1 [[texture(1)]],
    sampler zui_sampler [[sampler(0)]]) {
    Varyings varyings;
    float4 painted = instance.bounds;
    if (instance.header.x == kind_shadow && instance.edge.x > 0.0) {
        float reach = max(instance.edge.x, 1.0);
        painted = instance.bounds + float4(-reach, -reach, reach, reach);
    }
    varyings.clip = tableTexel(zui_texture_0, instance.tables.x);
    float4 device_bounds = painted;
    varyings.to_local_linear = float4(1.0, 0.0, 0.0, 1.0);
    varyings.to_local_offset_and_presence = float4(0.0);
    if (instance.tables.y != 0u) {
        uint first_texel = 3u * instance.tables.y;
        float4 to_device_linear = tableTexel(zui_texture_1, first_texel);
        float4 to_device_offset_and_to_local_ab = tableTexel(zui_texture_1, first_texel + 1u);
        float4 to_local_cd_and_offset = tableTexel(zui_texture_1, first_texel + 2u);
        float2 to_device_offset = to_device_offset_and_to_local_ab.xy;
        float2 top_left = applyMap(to_device_linear, to_device_offset, painted.xy);
        float2 top_right = applyMap(to_device_linear, to_device_offset, painted.zy);
        float2 bottom_right = applyMap(to_device_linear, to_device_offset, painted.zw);
        float2 bottom_left = applyMap(to_device_linear, to_device_offset, painted.xw);
        device_bounds = float4(min(min(top_left, top_right), min(bottom_right, bottom_left)), max(max(top_left, top_right), max(bottom_right, bottom_left)));
        varyings.to_local_linear = float4(to_device_offset_and_to_local_ab.zw, to_local_cd_and_offset.xy);
        varyings.to_local_offset_and_presence = float4(to_local_cd_and_offset.zw, 1.0, 0.0);
    }
    float4 clip = varyings.clip;
    float2 target_size = draw_uniforms.target_size;
    float4 touched = float4(
        max(max(floor(device_bounds.x - 1.0), floor(clip.x)), 0.0),
        max(max(floor(device_bounds.y - 1.0), floor(clip.y)), 0.0),
        min(min(ceil(device_bounds.z + 1.0), ceil(clip.z)), target_size.x),
        min(min(ceil(device_bounds.w + 1.0), ceil(clip.w)), target_size.y));
    touched.zw = max(touched.zw, touched.xy);
    int strip_corner = int(vertex_index);
    float2 position = float2((strip_corner & 1) == 0 ? touched.x : touched.z, (strip_corner & 2) == 0 ? touched.y : touched.w);
    float clip_x = position.x / target_size.x * 2.0 - 1.0;
    float clip_y = position.y / target_size.y * 2.0 - 1.0;
    // Metal's clip space points y up over rows that count down, the reverse of Vulkan's.
    varyings.position = float4(clip_x, draw_uniforms.rows_count_up > 0.5 ? clip_y : -clip_y, 0.0, 1.0);

    varyings.shape = uint4(instance.header.xyz, slotOfSceneTexture(draw_uniforms, instance.scene_texture.x));
    varyings.shape_bounds = instance.bounds;
    varyings.shape_radii = instance.radii;
    varyings.shape_edge = instance.edge;
    bool mixes_linear_in_fragment = instance.header.x == kind_rectangle && instance.header.z == fill_linear_gradient;
    varyings.first_color = mixes_linear_in_fragment ? instance.first : workingColor(instance.first);
    varyings.second_color = mixes_linear_in_fragment ? instance.second : workingColor(instance.second);
    varyings.atlas_rectangle = instance.atlas;
    return varyings;
}
