const zui = @import("zui");
const zui_profile = @import("zui_profile");

const App = struct {
    clicks: u32 = 0,
};

export fn observeFrame(diagnostics: *const zui.Diagnostics) void {
    zui_profile.observe(App, diagnostics);
}
