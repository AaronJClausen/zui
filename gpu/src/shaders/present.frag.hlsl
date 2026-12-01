Texture2D<float4> zui_texture_10 : register(t10);

#ifdef ZUI_PRESENT_SCRGB

cbuffer zui_uniforms_1 : register(b1) {
    float sdr_white;
};

float3 decodeSigned(float3 encoded) {
    float3 magnitude = abs(encoded);
    float3 low = magnitude / 12.92;
    float3 high = pow((magnitude + 0.055) / 1.055, (float3)2.4);
    return sign(encoded) * (magnitude <= 0.04045 ? low : high);
}

float4 main(float4 position : SV_Position) : SV_Target {
    float4 scene = zui_texture_10.Load(int3(int2(floor(pixelCentre(position))), 0));
    return scene.a == 0.0 ? (float4)0.0 : float4(decodeSigned(scene.rgb / scene.a) * scene.a * sdr_white, scene.a);
}

#else

float4 main(float4 position : SV_Position) : SV_Target {
    return zui_texture_10.Load(int3(int2(floor(pixelCentre(position))), 0));
}

#endif
