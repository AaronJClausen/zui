const std = @import("std");
const zui_locale = @import("zui_locale");

const crowded = crowded: {
    @setEvalBranchQuota(100_000);
    var text: []const u8 = "";
    for (0..256) |index| text = text ++ std.fmt.comptimePrint("{{p{d}:int}}", .{index});
    break :crowded text;
};

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .crowded = crowded } } });

export fn size() usize {
    return @sizeOf(Messages);
}
