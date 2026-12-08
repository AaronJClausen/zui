const std = @import("std");
const zui = @import("zui");

/// Whether any of the application's windows can be seen.
pub const ApplicationVisibility = struct {
    in_background: bool = false,

    pub const Windows = struct { open: usize = 0, seen: usize = 0 };

    /// What to report to every window, or null for no change.
    pub fn update(self: *ApplicationVisibility, windows: Windows) ?zui.Lifecycle {
        const in_background = windows.seen == 0;
        if (windows.open == 0 or in_background == self.in_background) return null;
        self.in_background = in_background;
        return if (in_background) .background else .foreground;
    }
};

test "the application is in the background while it has windows and none can be seen, each change reported once" {
    var visibility: ApplicationVisibility = .{};
    try std.testing.expectEqual(null, visibility.update(.{ .open = 2, .seen = 2 }));
    try std.testing.expectEqual(null, visibility.update(.{ .open = 2, .seen = 1 }));
    try std.testing.expectEqual(zui.Lifecycle.background, visibility.update(.{ .open = 2, .seen = 0 }).?);
    try std.testing.expectEqual(null, visibility.update(.{ .open = 1, .seen = 0 }));
    try std.testing.expectEqual(zui.Lifecycle.foreground, visibility.update(.{ .open = 1, .seen = 1 }).?);
    try std.testing.expectEqual(null, visibility.update(.{}));
}
