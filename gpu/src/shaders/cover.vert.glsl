void main() {
    int strip_corner = ZUI_VERTEX_INDEX;
    gl_Position = vec4((strip_corner & 1) == 0 ? -1.0 : 1.0, (strip_corner & 2) == 0 ? -1.0 : 1.0, 0.0, 1.0);
}
