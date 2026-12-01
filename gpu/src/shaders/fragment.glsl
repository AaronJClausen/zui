layout(location = 0) out vec4 premultiplied_color;

vec2 pixelCentre() {
    vec2 fragment = gl_FragCoord.xy;
    return vec2(fragment.x, rows_count_up > 0.5 ? target_size.y - fragment.y : fragment.y);
}
