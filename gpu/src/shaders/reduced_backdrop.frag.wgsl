@fragment
fn main(@builtin(position) position: vec4<f32>) -> @location(0) vec4<f32> {
    let factor = i32(reduction_uniforms.reduction_factor);
    let region_first = vec2<i32>(reduction_uniforms.reduced_region.xy);
    let first = region_first + (vec2<i32>(floor(pixelCentre(position))) - 1) * factor;
    let last = vec2<i32>(reduction_uniforms.reduced_region.zw) - 1;
    var sum = vec4<f32>(0.0);
    for (var row = 0; row < factor; row++) {
        for (var column = 0; column < factor; column++) {
            sum += textureLoad(zui_texture_10, clamp(first + vec2<i32>(column, row), region_first, last), 0);
        }
    }
    return sum / f32(factor * factor);
}
