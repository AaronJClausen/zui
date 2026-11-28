const zui_locale = @import("zui_locale");

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = .{ .en = @import("locale_fixtures/en.zon"), .fr = @import("locale_fixtures/fr.zon") } });

export fn show(messages: *Messages) usize {
    return messages.text(.unread_messages, .{ .count = @as(u64, 3) }).len;
}
