ZUI_TEXTURE(10, zui_texture_10)

#ifdef ZUI_PRESENT_SCRGB

ZUI_UNIFORM_BLOCK(1) uniform zui_uniforms_1 {
    float sdr_white;
};

vec3 decodeSigned(vec3 encoded) {
    vec3 magnitude = abs(encoded);
    vec3 low = magnitude / 12.92;
    vec3 high = pow((magnitude + 0.055) / 1.055, vec3(2.4));
    return sign(encoded) * mix(high, low, lessThanEqual(magnitude, vec3(0.04045)));
}

void main() {
    vec4 scene = ZUI_FETCH(zui_texture_10, ivec2(floor(pixelCentre())));
    premultiplied_color = scene.a == 0.0 ? vec4(0.0) : vec4(decodeSigned(scene.rgb / scene.a) * scene.a * sdr_white, scene.a);
}

#else

void main() {
    premultiplied_color = ZUI_FETCH(zui_texture_10, ivec2(floor(pixelCentre())));
}

#endif
