const zui = @import("zui");

const Ui = zui.Context(.{});

export fn entry(ui: *Ui) void {
    _ = ui.call(.{ .open_url = "https://ziglang.org/" }, null);
}
