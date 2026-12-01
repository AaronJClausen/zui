fn pixelCentre(fragment_position: vec4<f32>) -> vec2<f32> {
    let fragment = fragment_position.xy;
    return vec2<f32>(fragment.x, select(fragment.y, draw_uniforms.target_size.y - fragment.y, draw_uniforms.rows_count_up > 0.5));
}
