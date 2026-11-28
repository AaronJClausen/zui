const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = .{ .last_sync = "Last synced {when:datetime}" }, .fr = .{ .last_sync = "Synchronisé le {when:date}" } } });

export fn size() usize {
    return @sizeOf(Messages);
}
