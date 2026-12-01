ZUI_UNIFORM_BLOCK(1) uniform zui_uniforms_1 {
    vec4 material_parameters[2];
};

vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback);

void main() {
    vec2 centre = pixelCentre();
    float clip_coverage = clipCoverage(centre);
    if (clip_coverage == 0.0) discard;
    vec2 p = localPoint(centre);
    float level = quantize(shapeCoverage(p, shape_bounds, shape_radii, shape.y) * clip_coverage);
    if (level == 0.0) discard;
    premultiplied_color = covered(zuiMaterialColor(p - shape_bounds.xy, shape_bounds.zw - shape_bounds.xy, first_color), level);
}
