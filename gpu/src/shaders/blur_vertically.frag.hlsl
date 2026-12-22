float4 main(float4 position : SV_Position) : SV_Target {
    return blurAlong(pixelCentre(position), false);
}
