const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .finished = .{ .ordinal = "place", .one = "Finished {place:int}st" } } } });

export fn size() usize {
    return @sizeOf(Messages);
}
