const zui_design = @import("zui_design");

const SettingsWithoutBorderWidth = struct {
    spacing: void,
    text_size: void,
    face: void,
    corner_shape: void,
    corner_radius: void,
    accent: void,
    theme: void,
    contrast: void,
    reduced_transparency: void,
    text_scale: void,
    reduced_motion: void,
    pointer: void,
    color_adjustment: void,
};

comptime {
    zui_design.checkDescribed(SettingsWithoutBorderWidth);
}
