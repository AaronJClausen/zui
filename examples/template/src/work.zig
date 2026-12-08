/// What background work hands to the UI, read with `ui.source(.name)`.
pub const Sources = struct {
    loaded: @import("work/loaded.zig").Source = .{},
    live: @import("work/live.zig").Source = .{},
};

/// What the UI asks of background work. Each `start` runs between frames;
/// a screen only writes down what it wants.
pub const Work = struct {
    loaded: @import("work/loaded.zig").Work = .{},
    live: @import("work/live.zig").Work = .{},
};
