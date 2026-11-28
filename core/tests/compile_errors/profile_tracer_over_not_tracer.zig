const zui_profile = @import("zui_profile");

const Fonts = struct {
    pub fn zuiMeasure() void {}
};

comptime {
    _ = zui_profile.TracerOver(Fonts);
}
