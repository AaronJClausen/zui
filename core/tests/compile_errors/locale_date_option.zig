const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .opens = "Opens {day:date.long}" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
