struct MaterialUniforms {
    material_parameters: array<vec4<f32>, 2>,
};

@group(1) @binding(1) var<uniform> material_uniforms: MaterialUniforms;

@fragment
fn main(varyings: Varyings) -> @location(0) vec4<f32> {
    readVaryings(varyings);
    let centre = pixelCentre(varyings.position);
    let clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) {
        discard;
    }
    let p = localPoint(centre);
    let level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) {
        discard;
    }
    return covered(zuiMaterialColor(p - shape_bounds.xy, shape_bounds.zw - shape_bounds.xy, first_color), level);
}
