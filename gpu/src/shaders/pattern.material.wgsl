const pattern_tau: f32 = 6.2831853;

fn patternColor(red_and_green: f32, blue_and_alpha: f32) -> vec4<f32> {
    let packed_channels = vec2<f32>(red_and_green, blue_and_alpha);
    let high = floor(packed_channels / 256.0);
    let low = packed_channels - high * 256.0;
    return vec4<f32>(high.x, low.x, high.y, low.y) / 255.0;
}

fn patternSheen(point: vec2<f32>, size: vec2<f32>, phase: f32) -> f32 {
    let along = dot(point / max(size, vec2<f32>(1.0)), vec2<f32>(0.5));
    let from_band = along - (fract(phase) * 1.6 - 0.3);
    return exp(-from_band * from_band * 60.0);
}

fn patternAurora(point: vec2<f32>, scale: f32, phase: f32) -> f32 {
    let at = point / max(scale, 1.0);
    let turn = phase * pattern_tau;
    let curtain = sin(at.x * 1.7 + turn + 1.3 * sin(at.y * 0.8 - turn * 0.5));
    let ripple = sin(at.y * 2.3 - turn * 0.7 + sin(at.x * 0.9 + turn));
    return clamp(0.5 + 0.3 * curtain + 0.2 * ripple, 0.0, 1.0);
}

fn zuiMaterialColor(point: vec2<f32>, size: vec2<f32>, fallback: vec4<f32>) -> vec4<f32> {
    let parameters = material_uniforms.material_parameters;
    let first = patternColor(parameters[0].x, parameters[0].y);
    let second = patternColor(parameters[0].z, parameters[0].w);
    let pattern = parameters[1].x;
    let phase = parameters[1].y;
    var amount = 0.0;
    if (pattern > 1.5) {
        amount = patternAurora(point, parameters[1].z, phase);
    } else if (pattern > 0.5) {
        amount = patternSheen(point, size, phase);
    }
    return mix(first, second, vec4<f32>(amount));
}
