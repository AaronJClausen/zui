/// The app's screens, in the order the navigation lists them.
/// `zig build add -- <part> <name>` adds a line here.
pub const Screens = struct {
    blank: @import("screens/blank.zig").Screen = .{},
    browse: @import("screens/browse.zig").Screen = .{},
    dashboard: @import("screens/dashboard.zig").Screen = .{},
    form: @import("screens/form.zig").Screen = .{},
    loaded: @import("screens/loaded.zig").Screen = .{},
    live: @import("screens/live.zig").Screen = .{},
    settings: @import("screens/settings.zig").Screen = .{},
};
