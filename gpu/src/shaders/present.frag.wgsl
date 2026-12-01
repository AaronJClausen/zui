@group(0) @binding(10) var zui_texture_10: texture_2d<f32>;

struct PresentUniforms {
    sdr_white: f32,
};

@group(1) @binding(1) var<uniform> present_uniforms: PresentUniforms;

fn decodeSigned(encoded: vec3<f32>) -> vec3<f32> {
    let magnitude = abs(encoded);
    let low = magnitude / 12.92;
    let high = pow((magnitude + 0.055) / 1.055, vec3<f32>(2.4));
    return sign(encoded) * select(high, low, magnitude <= vec3<f32>(0.04045));
}

@fragment
fn main(@builtin(position) position: vec4<f32>) -> @location(0) vec4<f32> {
    let scene = textureLoad(zui_texture_10, vec2<i32>(floor(pixelCentre(position))), 0);
    if (!ZUI_PRESENT_SCRGB) {
        return scene;
    }
    if (scene.a == 0.0) {
        return vec4<f32>(0.0);
    }
    return vec4<f32>(decodeSigned(scene.rgb / scene.a) * scene.a * present_uniforms.sdr_white, scene.a);
}
