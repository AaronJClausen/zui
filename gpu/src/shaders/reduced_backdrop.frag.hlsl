float4 main(float4 position : SV_Position) : SV_Target {
    int factor = int(reduction_factor);
    int2 region_first = int2(reduced_region.xy);
    int2 first = region_first + (int2(floor(pixelCentre(position))) - 1) * factor;
    int2 last = int2(reduced_region.zw) - 1;
    float4 sum = (float4)0.0;
    for (int row = 0; row < factor; row++) {
        for (int column = 0; column < factor; column++) {
            sum += zui_texture_10.Load(int3(clamp(first + int2(column, row), region_first, last), 0));
        }
    }
    return sum / float(factor * factor);
}
