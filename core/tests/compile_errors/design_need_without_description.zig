const zui_design = @import("zui_design");

const SettingsWithoutPointer = struct {
    spacing: void,
    text_size: void,
    face: void,
    corner_shape: void,
    corner_radius: void,
    border_width: void,
    accent: void,
    theme: void,
    page: void,
    contrast: void,
    transparency: void,
    text_scale: void,
    reduced_motion: void,
    motion_style: void,
    motion_target: void,
    color_adjustment: void,
};

comptime {
    zui_design.checkDescribed(SettingsWithoutPointer);
}
