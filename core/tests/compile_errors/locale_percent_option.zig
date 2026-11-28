const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .storage_used = "{share:percent.7} of storage used" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
