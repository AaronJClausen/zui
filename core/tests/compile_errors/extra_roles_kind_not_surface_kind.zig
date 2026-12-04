const zui = @import("zui");

const Roles = enum {
    panel,
    on_panel,

    pub const zuiPairs = .{ .on_panel = .panel };
    pub const zuiKinds = .{ .panel = 3 };
};

comptime {
    _ = zui.design.Tokens(zui.Context(.{}), Roles);
}
