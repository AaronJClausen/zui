struct BackdropReductionUniforms {
    reduced_region: vec4<f32>,
    reduction_factor: u32,
};

@group(1) @binding(1) var<uniform> reduction_uniforms: BackdropReductionUniforms;

@group(0) @binding(10) var zui_texture_10: texture_2d<f32>;
