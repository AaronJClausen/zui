cbuffer zui_uniforms_1 : register(b1) {
    float4 material_parameters[2];
};

float4 zuiMaterialColor(float2 position, float2 size, float4 fallback);

float4 main(Varyings varyings) : SV_Target {
    readVaryings(varyings);
    float2 centre = pixelCentre(varyings.position);
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    float2 p = localPoint(centre);
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    return covered(zuiMaterialColor(p - shape_bounds.xy, shape_bounds.zw - shape_bounds.xy, first_color), level);
}
