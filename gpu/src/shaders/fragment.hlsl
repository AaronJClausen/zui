float2 pixelCentre(float4 fragment_position) {
    float2 fragment = fragment_position.xy;
    return float2(fragment.x, rows_count_up > 0.5 ? target_size.y - fragment.y : fragment.y);
}
