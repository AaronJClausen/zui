const zui = @import("zui");

const Roles = enum {
    panel,
    on_panel,

    pub const zuiPairs = .{ .panel = .on_panel, .on_panel = .panel };
    pub const zuiKinds = .{ .panel = zui.design.SurfaceKind{ .depth = .raised } };
};

comptime {
    _ = zui.design.Tokens(zui.Context(.{}), Roles);
}
