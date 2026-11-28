const Context = @import("context.zig").Context;

/// The commands of items not built yet: each says which item builds it,
/// and exits with status 2.
pub fn viewer(context: *const Context, _: []const []const u8) !u8 {
    try context.out.writeAll("zui-profile: view is not built yet; 26-profile:07-viewer builds it\n");
    return 2;
}

pub fn scriptedRuns(context: *const Context, _: []const []const u8) !u8 {
    try context.out.writeAll("zui-profile: record and run are not built yet; 26-profile:09-scripted-runs builds them\n");
    return 2;
}
