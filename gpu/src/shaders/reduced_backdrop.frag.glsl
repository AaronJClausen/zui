void main() {
    int factor = int(reduction_factor);
    ivec2 region_first = ivec2(reduced_region.xy);
    ivec2 first = region_first + (ivec2(floor(pixelCentre())) - 1) * factor;
    ivec2 last = ivec2(reduced_region.zw) - 1;
    vec4 sum = vec4(0.0);
    for (int row = 0; row < factor; row++) {
        for (int column = 0; column < factor; column++) {
            sum += ZUI_FETCH(zui_texture_10, clamp(first + ivec2(column, row), region_first, last));
        }
    }
    premultiplied_color = sum / float(factor * factor);
}
