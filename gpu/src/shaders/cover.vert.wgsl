@vertex
fn main(@builtin(vertex_index) vertex_index: u32) -> @builtin(position) vec4<f32> {
    let strip_corner = i32(vertex_index);
    return vec4<f32>(select(1.0, -1.0, (strip_corner & 1) == 0), select(1.0, -1.0, (strip_corner & 2) == 0), 0.0, 1.0);
}
