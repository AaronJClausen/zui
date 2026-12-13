const std = @import("std");
const zui = @import("zui");

/// Whether any of the application's windows can be seen.
pub const ApplicationVisibility = struct {
    in_background: bool = false,

    pub const Windows = struct {
        open: usize = 0,
        seen: usize = 0,

        /// Counts the entries of `windows` that are `in_use`, and of those the ones `isSeen` accepts.
        pub fn count(windows: anytype, comptime isSeen: anytype) Windows {
            var counts: Windows = .{};
            for (windows) |*window| if (window.in_use) {
                counts.open += 1;
                counts.seen += @intFromBool(isSeen(window));
            };
            return counts;
        }
    };

    /// What to report to every window, or null for no change.
    pub fn update(self: *ApplicationVisibility, windows: Windows) ?zui.Lifecycle {
        const in_background = windows.seen == 0;
        if (windows.open == 0 or in_background == self.in_background) return null;
        self.in_background = in_background;
        return if (in_background) .background else .foreground;
    }
};

const CountedWindow = struct {
    in_use: bool = false,
    hidden: bool = false,

    fn isSeen(self: *const CountedWindow) bool {
        return !self.hidden;
    }
};

test "no window in use counts as none open and none seen" {
    const windows: [3]CountedWindow = .{ .{}, .{ .hidden = true }, .{} };
    try std.testing.expectEqual(ApplicationVisibility.Windows{}, ApplicationVisibility.Windows.count(&windows, CountedWindow.isSeen));
}

test "some windows seen counts every window in use as open and the unhidden ones as seen" {
    const windows: [4]CountedWindow = .{ .{ .in_use = true }, .{ .in_use = true, .hidden = true }, .{ .hidden = true }, .{ .in_use = true } };
    try std.testing.expectEqual(ApplicationVisibility.Windows{ .open = 3, .seen = 2 }, ApplicationVisibility.Windows.count(&windows, CountedWindow.isSeen));
}

test "every window in use seen counts as all seen, and none seen as in the background" {
    var windows: [2]CountedWindow = .{ .{ .in_use = true }, .{ .in_use = true } };
    try std.testing.expectEqual(ApplicationVisibility.Windows{ .open = 2, .seen = 2 }, ApplicationVisibility.Windows.count(&windows, CountedWindow.isSeen));
    for (&windows) |*window| window.hidden = true;
    const none_seen = ApplicationVisibility.Windows.count(&windows, CountedWindow.isSeen);
    try std.testing.expectEqual(ApplicationVisibility.Windows{ .open = 2, .seen = 0 }, none_seen);
    var visibility: ApplicationVisibility = .{};
    try std.testing.expectEqual(zui.Lifecycle.background, visibility.update(none_seen).?);
}

test "the application is in the background while it has windows and none can be seen, each change reported once" {
    var visibility: ApplicationVisibility = .{};
    try std.testing.expectEqual(null, visibility.update(.{ .open = 2, .seen = 2 }));
    try std.testing.expectEqual(null, visibility.update(.{ .open = 2, .seen = 1 }));
    try std.testing.expectEqual(zui.Lifecycle.background, visibility.update(.{ .open = 2, .seen = 0 }).?);
    try std.testing.expectEqual(null, visibility.update(.{ .open = 1, .seen = 0 }));
    try std.testing.expectEqual(zui.Lifecycle.foreground, visibility.update(.{ .open = 1, .seen = 1 }).?);
    try std.testing.expectEqual(null, visibility.update(.{}));
}
