fn zuiMaterialColor(point: vec2<f32>, size: vec2<f32>, fallback: vec4<f32>) -> vec4<f32> {
    let along = dot(point / max(size, vec2<f32>(1.0)), vec2<f32>(0.5));
    let from_band = along - (fract(material_uniforms.material_parameters[1].x) * 1.6 - 0.3);
    let amount = exp(-from_band * from_band * 60.0);
    return mix(fallback, material_uniforms.material_parameters[0], amount);
}
