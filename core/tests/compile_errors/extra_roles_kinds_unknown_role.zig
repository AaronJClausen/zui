const zui = @import("zui");

const Roles = enum {
    panel,
    on_panel,

    pub const zuiPairs = .{ .on_panel = .panel };
    pub const zuiKinds = .{ .panel = zui.design.SurfaceKind{ .depth = .raised }, .logo = zui.design.SurfaceKind{ .depth = .sunken } };
};

comptime {
    _ = zui.design.Tokens(zui.Context(.{}), Roles);
}
