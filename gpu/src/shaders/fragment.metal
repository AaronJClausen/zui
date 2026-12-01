float2 pixelCentre(constant DrawUniforms& draw_uniforms, float4 fragment_position) {
    float2 window_position = fragment_position.xy;
    return float2(window_position.x, draw_uniforms.rows_count_up > 0.5 ? draw_uniforms.target_size.y - window_position.y : window_position.y);
}
