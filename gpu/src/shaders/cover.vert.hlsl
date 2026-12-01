float4 main(uint vertex_index : SV_VertexID) : SV_Position {
    int strip_corner = int(vertex_index);
    return float4((strip_corner & 1) == 0 ? -1.0 : 1.0, (strip_corner & 2) == 0 ? -1.0 : 1.0, 0.0, 1.0);
}
