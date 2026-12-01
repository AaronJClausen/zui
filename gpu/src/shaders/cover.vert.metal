struct CoverVertex {
    float4 position [[position]];
};

vertex CoverVertex main0(
    uint vertex_index [[vertex_id]],
    sampler zui_sampler [[sampler(0)]]) {
    int strip_corner = int(vertex_index);
    CoverVertex cover;
    cover.position = float4((strip_corner & 1) == 0 ? -1.0 : 1.0, (strip_corner & 2) == 0 ? -1.0 : 1.0, 0.0, 1.0);
    return cover;
}
