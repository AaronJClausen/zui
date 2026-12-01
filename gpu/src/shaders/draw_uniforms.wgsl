struct DrawUniforms {
    target_size: vec2<f32>,
    rows_count_up: f32,
    reserved_frame_word: f32,
    scene_texture_in_slot: array<vec4<u32>, 2>,
};

@group(1) @binding(0) var<uniform> draw_uniforms: DrawUniforms;
