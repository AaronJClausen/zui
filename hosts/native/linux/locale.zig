const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const linux_interaction = @import("../shared/linux_interaction.zig");

pub const LocaleVariables = struct {
    lc_all: ?[]const u8 = null,
    lc_messages: ?[]const u8 = null,
    lc_time: ?[:0]const u8 = null,
    lang: ?[]const u8 = null,

    pub fn ofProcess() LocaleVariables {
        return .{ .lc_all = variable("LC_ALL"), .lc_messages = variable("LC_MESSAGES"), .lc_time = timeLocaleOfProcess(), .lang = variable("LANG") };
    }

    fn timeLocaleOfProcess() ?[:0]const u8 {
        for ([_]?[:0]const u8{ variable("LC_ALL"), variable("LC_TIME"), variable("LANG") }) |value| {
            if (value) |text| if (text.len > 0) return text;
        }
        return null;
    }

    fn variable(comptime name: [:0]const u8) ?[:0]const u8 {
        return if (std.c.getenv(name)) |value| std.mem.span(value) else null;
    }

    fn firstNonEmpty(self: LocaleVariables) ?[]const u8 {
        for ([_]?[]const u8{ self.lc_all, self.lc_messages, self.lang }) |value| {
            if (value) |text| if (text.len > 0) return text;
        }
        return null;
    }
};

const glibc = struct {
    const Locale = opaque {};
    const time_mask = 1 << 2;
    const first_weekday_item = 0x20068;
    const week_origin_item = 0x20066;

    extern "c" fn newlocale(category_mask: c_int, name: [*:0]const u8, base: ?*Locale) ?*Locale;
    extern "c" fn freelocale(locale: *Locale) void;
    extern "c" fn nl_langinfo_l(item: c_int, locale: *Locale) ?[*]const u8;
};

/// Null for `C` and `POSIX`, which are no one's choice, for a locale that is
/// not installed, and without glibc, which alone tells it.
pub fn firstWeekday(variables: LocaleVariables) ?zui.Weekday {
    if (!builtin.abi.isGnu()) return null;
    const name = variables.lc_time orelse return null;
    const codeset_start = std.mem.indexOfScalar(u8, name, '.') orelse name.len;
    for ([_][]const u8{ "C", "POSIX" }) |unchosen| if (std.mem.eql(u8, name[0..codeset_start], unchosen)) return null;
    const time_locale = glibc.newlocale(glibc.time_mask, name, null) orelse return null;
    defer glibc.freelocale(time_locale);
    const first = glibc.nl_langinfo_l(glibc.first_weekday_item, time_locale) orelse return null;
    // This item's value is the pointer itself.
    const week_origin = @intFromPtr(glibc.nl_langinfo_l(glibc.week_origin_item, time_locale));
    return linux_interaction.firstWeekdayFromLocale(first[0], week_origin);
}

pub const Language = struct {
    locale: zui.Locale = .default,
    direction: zui.ReadingDirection = .left_to_right,

    /// `@latin`, `@cyrillic` and `@devanagari` become the tag's script; any
    /// other modifier is dropped.
    ///
    /// ```zig
    /// const language: Language = .of(.{ .lang = "sr_RS.UTF-8@latin" });
    /// // language.locale.tag() is "sr-Latn-RS", read left to right.
    /// ```
    pub fn of(variables: LocaleVariables) Language {
        const name = variables.firstNonEmpty() orelse return .{};
        const modifier_start = std.mem.indexOfScalar(u8, name, '@');
        const script = if (modifier_start) |start| scriptOfModifier(name[start + 1 ..]) else null;
        const without_modifier = name[0 .. modifier_start orelse name.len];
        const language_and_territory = without_modifier[0 .. std.mem.indexOfScalar(u8, without_modifier, '.') orelse without_modifier.len];

        var subtags = std.mem.splitScalar(u8, language_and_territory, '_');
        const language = subtags.first();
        const territory = subtags.next();
        if (subtags.next() != null) return .{};
        if (!isLanguageSubtag(language)) return .{};
        if (territory) |region| if (!isRegionSubtag(region)) return .{};

        var tag_buffer: [zui.Locale.capacity]u8 = undefined;
        var tag_len: usize = 0;
        for (language) |letter| {
            tag_buffer[tag_len] = std.ascii.toLower(letter);
            tag_len += 1;
        }
        if (script) |script_subtag| {
            tag_buffer[tag_len] = '-';
            @memcpy(tag_buffer[tag_len + 1 ..][0..script_subtag.len], script_subtag);
            tag_len += 1 + script_subtag.len;
        }
        if (territory) |region| {
            tag_buffer[tag_len] = '-';
            tag_len += 1;
            for (region) |character| {
                tag_buffer[tag_len] = std.ascii.toUpper(character);
                tag_len += 1;
            }
        }
        const right_to_left = script == null and writtenRightToLeft(tag_buffer[0..language.len], territory);
        return .{
            .locale = zui.Locale.parse(tag_buffer[0..tag_len]) catch unreachable,
            .direction = if (right_to_left) .right_to_left else .left_to_right,
        };
    }

    fn scriptOfModifier(modifier: []const u8) ?[]const u8 {
        if (std.mem.eql(u8, modifier, "latin")) return "Latn";
        if (std.mem.eql(u8, modifier, "cyrillic")) return "Cyrl";
        if (std.mem.eql(u8, modifier, "devanagari")) return "Deva";
        return null;
    }

    fn isLanguageSubtag(subtag: []const u8) bool {
        if (subtag.len < 2 or subtag.len > 3) return false;
        for (subtag) |character| if (!std.ascii.isAlphabetic(character)) return false;
        return true;
    }

    fn isRegionSubtag(subtag: []const u8) bool {
        const isRegionCharacter: *const fn (u8) bool = switch (subtag.len) {
            2 => std.ascii.isAlphabetic,
            3 => std.ascii.isDigit,
            else => return false,
        };
        for (subtag) |character| if (!isRegionCharacter(character)) return false;
        return true;
    }

    const right_to_left_languages = [_][]const u8{ "ar", "arc", "ckb", "dv", "fa", "he", "iw", "ks", "ps", "sd", "syr", "ug", "ur", "yi" };

    /// Written in Latin or another left-to-right script except in these
    /// territories.
    const right_to_left_in_territories = [_]struct { language: []const u8, territories: []const []const u8 }{
        .{ .language = "az", .territories = &.{"IR"} },
        .{ .language = "ku", .territories = &.{ "IQ", "IR" } },
        .{ .language = "pa", .territories = &.{"PK"} },
    };

    fn writtenRightToLeft(language: []const u8, territory: ?[]const u8) bool {
        for (right_to_left_languages) |right_to_left| if (std.mem.eql(u8, language, right_to_left)) return true;
        const region = territory orelse return false;
        for (right_to_left_in_territories) |exception| {
            if (!std.mem.eql(u8, language, exception.language)) continue;
            for (exception.territories) |right_to_left_region| if (std.ascii.eqlIgnoreCase(region, right_to_left_region)) return true;
        }
        return false;
    }
};

const testing = std.testing;

fn expectLanguage(expected_tag: []const u8, expected_direction: zui.ReadingDirection, variables: LocaleVariables) !void {
    const language: Language = .of(variables);
    try testing.expectEqualStrings(expected_tag, language.locale.tag());
    try testing.expectEqual(expected_direction, language.direction);
}

test "a POSIX locale name is its BCP 47 tag, without its codeset or modifier" {
    try expectLanguage("fr-CA", .left_to_right, .{ .lang = "fr_CA.UTF-8@euro" });
    try expectLanguage("pt-BR", .left_to_right, .{ .lang = "pt_BR" });
    try expectLanguage("de", .left_to_right, .{ .lang = "de" });
    try expectLanguage("es-419", .left_to_right, .{ .lang = "es_419.UTF-8" });
}

test "a latin or cyrillic modifier is the tag's script" {
    try expectLanguage("sr-Latn-RS", .left_to_right, .{ .lang = "sr_RS@latin" });
    try expectLanguage("uz-Cyrl-UZ", .left_to_right, .{ .lang = "uz_UZ.UTF-8@cyrillic" });
}

test "LC_ALL wins over LC_MESSAGES, which wins over LANG, and an empty one is passed over" {
    try expectLanguage("ja-JP", .left_to_right, .{ .lc_all = "ja_JP.UTF-8", .lc_messages = "fr_FR", .lang = "de_DE" });
    try expectLanguage("fr-FR", .left_to_right, .{ .lc_all = "", .lc_messages = "fr_FR", .lang = "de_DE" });
    try expectLanguage("de-DE", .left_to_right, .{ .lc_messages = "", .lang = "de_DE" });
}

test "LC_TIME's first weekday is read where its locale is installed, and C, POSIX and an unknown locale have none" {
    for ([_]?[:0]const u8{ null, "C", "C.UTF-8", "POSIX", "xx_XX.UTF-8" }) |lc_time| try testing.expectEqual(null, firstWeekday(.{ .lc_time = lc_time }));
    if (firstWeekday(.{ .lc_time = "en_US.UTF-8" })) |weekday| try testing.expectEqual(zui.Weekday.sunday, weekday);
    if (firstWeekday(.{ .lc_time = "de_DE.UTF-8" })) |weekday| try testing.expectEqual(zui.Weekday.monday, weekday);
}

test "C, POSIX, nothing set and a name that is no language leave the default" {
    for ([_]LocaleVariables{
        .{},
        .{ .lang = "" },
        .{ .lang = "C" },
        .{ .lang = "C.UTF-8" },
        .{ .lang = "POSIX" },
        .{ .lang = "english" },
        .{ .lang = "en_USA" },
        .{ .lang = "en_US_POSIX" },
        .{ .lang = "e1_US" },
        .{ .lc_all = "C", .lang = "fr_FR" },
    }) |variables| {
        try testing.expectEqual(Language{}, Language.of(variables));
    }
}

test "a devanagari modifier is the tag's script, and reads left to right whatever the language" {
    try expectLanguage("sd-Deva-IN", .left_to_right, .{ .lang = "sd_IN.UTF-8@devanagari" });
    try expectLanguage("ks-Deva-IN", .left_to_right, .{ .lang = "ks_IN@devanagari" });
    try expectLanguage("sd-IN", .right_to_left, .{ .lang = "sd_IN" });
    try expectLanguage("ks-IN", .right_to_left, .{ .lang = "ks_IN.UTF-8" });
}

test "a language written in Latin where one territory writes it in Arabic script reads left to right outside it" {
    try expectLanguage("ku-TR", .left_to_right, .{ .lang = "ku_TR.UTF-8" });
    try expectLanguage("ku", .left_to_right, .{ .lang = "ku" });
    try expectLanguage("ku-IQ", .right_to_left, .{ .lang = "ku_IQ" });
    try expectLanguage("az-AZ", .left_to_right, .{ .lang = "az_AZ" });
    try expectLanguage("az-IR", .right_to_left, .{ .lang = "az_IR" });
    try expectLanguage("pa-IN", .left_to_right, .{ .lang = "pa_IN" });
    try expectLanguage("pa-PK", .right_to_left, .{ .lang = "pa_PK" });
    try expectLanguage("ckb-IQ", .right_to_left, .{ .lang = "ckb_IQ" });
}

test "a language written right to left reads right to left, unless its script is Latin or Cyrillic" {
    try expectLanguage("ar-EG", .right_to_left, .{ .lang = "ar_EG.UTF-8" });
    try expectLanguage("he-IL", .right_to_left, .{ .lang = "he_IL" });
    try expectLanguage("fa-IR", .right_to_left, .{ .lang = "fa_IR" });
    try expectLanguage("ur-PK", .right_to_left, .{ .lang = "UR_pk" });
    try expectLanguage("yi", .right_to_left, .{ .lang = "yi" });
    try expectLanguage("ku-Latn-TR", .left_to_right, .{ .lang = "ku_TR@latin" });
    try expectLanguage("en-US", .left_to_right, .{ .lang = "en_US.UTF-8" });
}
