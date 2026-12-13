const zui = @import("zui");

/// A window setup that every sample is checked in.
pub const View = struct {
    name: []const u8,
    size: [2]u32,
    theme: zui.Environment.Theme = .light,
    contrast: zui.Environment.Contrast = .normal,
    text_scale: f32 = 1,

    pub fn events(view: View) [4]zui.Event {
        return .{
            .{ .environment = .{ .theme = view.theme } },
            .{ .environment = .{ .contrast = view.contrast } },
            .{ .environment = .{ .text_scale = view.text_scale } },
            .{ .environment = .{ .reduced_motion = true } },
        };
    }
};

pub const all = [_]View{
    .{ .name = "narrow", .size = .{ 480, 720 } },
    .{ .name = "wide", .size = .{ 960, 720 } },
    .{ .name = "narrow-dark", .size = .{ 480, 720 }, .theme = .dark },
    .{ .name = "narrow-contrast", .size = .{ 480, 720 }, .contrast = .high },
    .{ .name = "narrow-large-text", .size = .{ 480, 720 }, .text_scale = 1.5 },
};
