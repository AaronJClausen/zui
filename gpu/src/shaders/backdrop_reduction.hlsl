cbuffer zui_uniforms_1 : register(b1) {
    float4 reduced_region;
    uint reduction_factor;
};

Texture2D<float4> zui_texture_10 : register(t10);
