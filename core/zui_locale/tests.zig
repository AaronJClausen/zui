const std = @import("std");
const testing = std.testing;
const zui = @import("zui");
const zui_locale = @import("zui_locale.zig");
const formatting = @import("formatting.zig");
const locale_data = @import("locale_data.zig");
const locales = @import("cldr/locales.zig");
const zon_reader = @import("zon_reader.zig");

const languages = .{
    .en = @import("test_locales/en.zon"),
    .fr = @import("test_locales/fr.zon"),
    .@"fr-CA" = @import("test_locales/fr-CA.zon"),
    .ar = @import("test_locales/ar.zon"),
};

const Messages = zui_locale.Catalog(.{ .base = .en, .languages = languages });

const Loadable = zui_locale.Catalog(.{
    .base = .en,
    .languages = languages,
    .runtime = .{ .locales = .{ .de, .fr }, .bytes_per_locale = 1024 },
});

const sync_finished: zui_locale.DateTime = .{ .date = .{ .year = 2026, .month = 11, .day = 28 }, .time = .{ .hour = 14, .minute = 5, .second = 9 } };

fn initMessages(comptime Catalog: type) !Catalog {
    return Catalog.init(testing.allocator);
}

test "the base's messages are looked up by key, written with their arguments" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);

    try testing.expectEqualStrings("en", messages.selected());
    try testing.expectEqualStrings("Harbor", messages.text(.window_title, .{}));
    try testing.expectEqualStrings("Welcome back, Ada", messages.text(.greeting, .{ .name = "Ada" }));
    try testing.expectEqualStrings("1 unread message", messages.text(.unread_messages, .{ .count = 1 }));
    try testing.expectEqualStrings("3 unread messages", messages.text(.unread_messages, .{ .count = @as(u32, 3) }));
    try testing.expectEqualStrings("Last synced 11/28/26, 2:05\u{202f}PM", messages.text(.last_sync, .{ .when = sync_finished }));
    try testing.expectEqualStrings("42% of storage used", messages.text(.storage_used, .{ .share = 0.42 }));
    try testing.expectEqualStrings("12.5 m below the surface", messages.text(.depth, .{ .depth = @as(f32, 12.5) }));
    try testing.expectEqualStrings("Opens Nov 28, 2026 at 2:05\u{202f}PM", messages.text(.opens, .{ .day = sync_finished.date, .hour = sync_finished.time }));
    try testing.expectEqualStrings("{7}", messages.text(.braces, .{ .count = 7 }));
    try testing.expectEqualStrings("Finished 1st", messages.text(.finished, .{ .place = 1 }));
    try testing.expectEqualStrings("Finished 4th", messages.text(.finished, .{ .place = 4 }));
    try messages.diagnostics().check();
}

test "a message without placeholders is its catalog's bytes" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    const title = messages.text(.window_title, .{});
    try testing.expectEqual(title.ptr, messages.text(.window_title, .{}).ptr);
}

test "results of different keys are held together, and textInto writes into the caller's buffer" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    const greeting = messages.text(.greeting, .{ .name = "Ada" });
    const unread = messages.text(.unread_messages, .{ .count = 2 });
    var other_buffer: [Messages.capacity(.greeting)]u8 = undefined;
    const other = messages.textInto(.greeting, .{ .name = "Grace" }, &other_buffer);
    try testing.expectEqualStrings("Welcome back, Ada", greeting);
    try testing.expectEqualStrings("2 unread messages", unread);
    try testing.expectEqualStrings("Welcome back, Grace", other);
}

test "the lowest i64 fits the capacity of an int" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    const written = messages.text(.unread_messages, .{ .count = std.math.minInt(i64) });
    try testing.expectEqualStrings("-9,223,372,036,854,775,808 unread messages", written);
    try testing.expect(written.len <= Messages.capacity(.unread_messages));
}

test "a capacity is the longest result in any declared language" {
    try testing.expectEqual(@as(usize, @max("Welcome back, ".len, "Bon retour, ".len, "مرحبًا بعودتك، ".len)) + 32, Messages.capacity(.greeting));
    try testing.expectEqual(@as(usize, "الشهر السابق".len), Messages.capacity(.previous_month));
    try testing.expectEqual(@as(usize, 2 * "الشهر السابق".len), Loadable.capacity(.previous_month));
}

test "a language shows its own messages, and one that leaves a message out takes its parent's" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);

    messages.choose(.fr);
    try testing.expectEqualStrings("fr", messages.selected());
    try testing.expectEqualStrings("Port", messages.text(.window_title, .{}));
    try testing.expectEqualStrings("3 messages non lus", messages.text(.unread_messages, .{ .count = 3 }));
    try testing.expectEqualStrings("Dernière synchronisation : 28 nov. 2026, 14:05:09", messages.text(.last_sync, .{ .when = sync_finished }));
    try testing.expectEqualStrings("42,0\u{a0}% de l’espace utilisé", messages.text(.storage_used, .{ .share = 0.42 }));
    try testing.expectEqualStrings("1\u{202f}000\u{202f}000 de messages non lus", messages.text(.unread_messages, .{ .count = 1_000_000 }));

    messages.choose(.@"fr-CA");
    try testing.expectEqualStrings("fr-CA", messages.selected());
    try testing.expectEqualStrings("Dernière synchro : 2026-11-28 14 h 05", messages.text(.last_sync, .{ .when = sync_finished }));
    try testing.expectEqualStrings("Port", messages.text(.window_title, .{}));
    try testing.expect(!messages.diagnostics().unmatched_locale);
}

test "a tag matches without regard to case or underscores, and falls back along its chain" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);

    messages.select("FR_ca");
    try testing.expectEqualStrings("fr-CA", messages.selected());
    try testing.expect(!messages.diagnostics().unmatched_locale);

    messages.select("fr-BE");
    try testing.expectEqualStrings("fr", messages.selected());
    try testing.expect(messages.diagnostics().unmatched_locale);

    messages.select("nl-NL");
    try testing.expectEqualStrings("en", messages.selected());
    try testing.expectEqualStrings("Harbor", messages.text(.window_title, .{}));
    try testing.expect(messages.diagnostics().unmatched_locale);
}

test "the reading direction is the language's, so Arabic mirrors the root" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    try testing.expectEqual(zui.Mirrored.no, messages.mirrored());
    messages.select("ar-EG");
    try testing.expectEqualStrings("ar", messages.selected());
    try testing.expectEqual(zui.ReadingDirection.right_to_left, messages.direction());
    try testing.expectEqual(zui.Mirrored.yes, messages.mirrored());
    try testing.expectEqualStrings("الميناء", messages.text(.window_title, .{}));
    try testing.expectEqualStrings("3 رسائل غير مقروءة", messages.text(.unread_messages, .{ .count = 3 }));
    try testing.expectEqualStrings("11 رسالة غير مقروءة", messages.text(.unread_messages, .{ .count = 11 }));
    try testing.expectEqualStrings("رسالتان غير مقروءتين", messages.text(.unread_messages, .{ .count = 2 }));
}

test "follow selects the environment's locale only when it changes" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    var environment: zui.Environment = .{};
    messages.follow(&environment);
    try testing.expectEqualStrings("en", messages.selected());

    environment.locale = try .parse("fr_CA");
    messages.follow(&environment);
    try testing.expectEqualStrings("fr-CA", messages.selected());

    messages.choose(.ar);
    messages.follow(&environment);
    try testing.expectEqualStrings("ar", messages.selected());
}

test "a text argument longer than its placeholder is cut at a whole codepoint and counted" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    const name = "Ada " ++ "é" ** 20;
    const written = messages.text(.greeting, .{ .name = name });
    try testing.expectEqualStrings("Welcome back, Ada " ++ "é" ** 14, written);
    try testing.expectEqual(@as(u32, 1), messages.diagnostics().cut_arguments);
    try testing.expectError(error.CapacityExceeded, messages.diagnostics().check());
}

test "numbers are rounded half to even, and past 15 digits are the largest of 15" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    var buffer: [Messages.number_capacity]u8 = undefined;
    try testing.expectEqualStrings("2", messages.number(2.5, 0, &buffer));
    try testing.expectEqualStrings("4", messages.number(3.5, 0, &buffer));
    try testing.expectEqualStrings("1,234.50", messages.number(1234.5, 2, &buffer));
    try testing.expectEqualStrings("-7", messages.number(@as(i8, -7), 0, &buffer));
    try testing.expectEqualStrings("12.5%", messages.percent(0.125, 1, &buffer));
    try testing.expectEqual(@as(u32, 0), messages.diagnostics().out_of_range);
    try testing.expectEqualStrings("999,999,999,999,999", messages.number(1e20, 0, &buffer));
    try testing.expectEqualStrings("-999,999,999,999,999.9", messages.number(@as(i64, std.math.minInt(i64)), 1, &buffer));
    try testing.expectEqualStrings("NaN", messages.number(std.math.nan(f64), 0, &buffer));
    try testing.expectEqualStrings("-∞", messages.number(-std.math.inf(f32), 3, &buffer));
    try testing.expectEqual(@as(u32, 4), messages.diagnostics().out_of_range);
}

test "dates are written in the locale's patterns, and one out of range as the nearest" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    var buffer: [Messages.date_capacity]u8 = undefined;
    try testing.expectEqualStrings("11/28/26", messages.date(sync_finished.date, .short, &buffer));
    try testing.expectEqualStrings("Nov 28, 2026", messages.date(sync_finished.date, .medium, &buffer));
    try testing.expectEqualStrings("2:05\u{202f}PM", messages.time(sync_finished.time, .short, &buffer));
    try testing.expectEqualStrings("2:05:09\u{202f}PM", messages.time(sync_finished.time, .medium, &buffer));
    try testing.expectEqualStrings("11/28/26, 2:05\u{202f}PM", messages.dateTime(sync_finished, .short, &buffer));
    try testing.expectEqual(@as(u32, 0), messages.diagnostics().out_of_range);
    try testing.expectEqualStrings("2/28/25", messages.date(.{ .year = 2025, .month = 2, .day = 30 }, .short, &buffer));
    try testing.expectEqualStrings("12/31/99", messages.date(.{ .year = 12000, .month = 13, .day = 40 }, .short, &buffer));
    try testing.expectEqualStrings("11:59\u{202f}PM", messages.time(.{ .hour = 25, .minute = 70 }, .short, &buffer));
    try testing.expectEqual(@as(u32, 3), messages.diagnostics().out_of_range);
}

test "date names come from the locale, from Monday" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    const names = messages.dateNames();
    try testing.expectEqualStrings("January", names.months[0]);
    try testing.expectEqualStrings("Dec", names.months_abbreviated[11]);
    try testing.expectEqualStrings("Monday", names.weekdays[0]);
    try testing.expectEqualStrings("Su", names.weekdays_short[6]);
    try testing.expectEqual(zui_locale.Weekday.sunday, names.first_weekday);
}

test "a loaded catalog shows at once, and a key it lacks falls back and is reported" {
    var messages = try initMessages(Loadable);
    defer messages.deinit(testing.allocator);
    messages.select("de-AT");
    try testing.expectEqualStrings("en", messages.selected());

    try messages.load(.de,
        \\.{
        \\    // Ein Katalog, geladen nach der Veröffentlichung.
        \\    .window_title = "Hafen",
        \\    .greeting = "Willkommen zurück, {name:text.32}",
        \\    .unread_messages = .{ .plural = "count", .one = "{count:int} ungelesene Nachricht", .other = "{count:int} ungelesene Nachrichten" },
        \\    .@"braces" = "\u{7B}{{count:int}}\x7d",
        \\}
    );
    try testing.expectEqualStrings("de", messages.selected());
    try testing.expectEqualStrings("Hafen", messages.text(.window_title, .{}));
    try testing.expectEqualStrings("Willkommen zurück, Ada", messages.text(.greeting, .{ .name = "Ada" }));
    try testing.expectEqualStrings("1 ungelesene Nachricht", messages.text(.unread_messages, .{ .count = 1 }));
    try testing.expectEqualStrings("{5}", messages.text(.braces, .{ .count = 5 }));
    try testing.expectEqualStrings("Next month", messages.text(.next_month, .{}));
    const fallbacks = std.meta.fields(Loadable.Key).len - 4;
    try testing.expectEqual(@as(u32, fallbacks), messages.diagnostics().fallbacks);
    try messages.diagnostics().check();
}

test "a catalog loaded over a compiled one takes precedence for the keys it has" {
    var messages = try initMessages(Loadable);
    defer messages.deinit(testing.allocator);
    messages.choose(.@"fr-CA");
    try messages.load(.fr,
        \\.{ .window_title = "Havre",
        \\   .previous_month =
        \\       \\Mois
        \\       \\précédent
        \\   ,
        \\}
    );
    try testing.expectEqualStrings("fr-CA", messages.selected());
    try testing.expectEqualStrings("Havre", messages.text(.window_title, .{}));
    try testing.expectEqualStrings("Mois\nprécédent", messages.text(.previous_month, .{}));
    try testing.expectEqualStrings("Mois suivant", messages.text(.next_month, .{}));
    try testing.expectEqualStrings("Dernière synchro : 2026-11-28 14 h 05", messages.text(.last_sync, .{ .when = sync_finished }));
}

test "a plain string serves a plural message in a language with one form" {
    var messages = try initMessages(Loadable);
    defer messages.deinit(testing.allocator);
    try messages.load(.de, ".{ .unread_messages = \"Ungelesen: {count:int}\" }");
    messages.choose(.de);
    try testing.expectEqualStrings("Ungelesen: 1", messages.text(.unread_messages, .{ .count = 1 }));
    try testing.expectEqualStrings("Ungelesen: 2", messages.text(.unread_messages, .{ .count = 2 }));
}

fn expectRefused(messages: anytype, expected: anyerror, reason: []const u8, bytes: []const u8) !void {
    try testing.expectError(expected, messages.load(.de, bytes));
    const refusal = messages.diagnostics().first_refusal orelse return error.TestExpectedRefusal;
    try testing.expectEqualStrings("de", refusal.tag.tag());
    try testing.expectEqualStrings(reason, refusal.text());
}

test "a catalog that fails the check is refused whole, in the compile-time check's words" {
    const cases = [_]struct { anyerror, []const u8, []const u8 }{
        .{ error.Malformed, "zui_locale: de's catalog cannot be read at byte 27", ".{ .window_title = \"Hafen }" },
        .{ error.Malformed, "zui_locale: de's catalog is not UTF-8", ".{ .window_title = \"\xff\" }" },
        .{ error.Malformed, "zui_locale: de's window_title is not UTF-8", ".{ .window_title = \"\\xff\" }" },
        .{ error.Mismatch, "zui_locale: de has a message unread_mesages, which en does not", ".{ .unread_mesages = \"x\" }" },
        .{ error.Mismatch, "zui_locale: de's greeting has the placeholder {nom:text.32}, which en's does not", ".{ .greeting = \"Hallo {nom:text.32}\" }" },
        .{ error.Mismatch, "zui_locale: de's greeting lacks the placeholder {name:text.32}, which en's has", ".{ .greeting = \"Hallo\" }" },
        .{ error.Mismatch, "zui_locale: de's last_sync has {when:date}, where en's has {when:datetime}", ".{ .last_sync = \"{when:date}\" }" },
        .{ error.Mismatch, "zui_locale: de's greeting has {name:text.16}, where en's has {name:text.32}", ".{ .greeting = \"{name:text.16}\" }" },
        .{ error.Mismatch, "zui_locale: de's storage_used has a malformed placeholder {share:percentage}; a type is text, int, number, percent, date, time or datetime", ".{ .storage_used = \"{share:percentage}\" }" },
        .{ error.Mismatch, "zui_locale: de's greeting has a { with no } at byte 6; write {{ for a brace", ".{ .greeting = \"Hallo {name:text.32\" }" },
        .{ error.Mismatch, "zui_locale: de's depth has {depth:number.9}; a number takes 0 to 6 fraction digits", ".{ .depth = \"{depth:number.9}\" }" },
        .{ error.Mismatch, "zui_locale: de's unread_messages lacks the form other, which de's cardinal rules choose for 0", ".{ .unread_messages = .{ .plural = \"count\", .one = \"{count:int}\" } }" },
        .{ error.Mismatch, "zui_locale: de's unread_messages lacks the form one, which de's cardinal rules choose for 1", ".{ .unread_messages = .{ .plural = \"count\", .other = \"{count:int}\" } }" },
        .{ error.Mismatch, "zui_locale: de's unread_messages has the form few, which de's cardinal rules never choose", ".{ .unread_messages = .{ .plural = \"count\", .one = \"{count:int}\", .few = \"{count:int}\", .other = \"{count:int}\" } }" },
        .{ error.Mismatch, "zui_locale: de's finished has the form two, which de's ordinal rules never choose", ".{ .finished = .{ .ordinal = \"place\", .two = \"{place:int}.\", .other = \"{place:int}.\" } }" },
        .{ error.Mismatch, "zui_locale: de's unread_messages chooses its form by place, which is not one of its int placeholders", ".{ .unread_messages = .{ .plural = \"place\", .other = \"{count:int}\" } }" },
        .{ error.Mismatch, "zui_locale: de's unread_messages has the field lots; a plural message has plural or ordinal, and the forms zero, one, two, few, many and other", ".{ .unread_messages = .{ .plural = \"count\", .lots = \"{count:int}\" } }" },
        .{ error.NoRoom, "zui_locale: de's catalog is 1099 bytes, more than runtime.bytes_per_locale, 1024", ".{ .window_title = \"" ++ "a" ** 1076 ++ "\" }" },
    };
    for (cases) |case| {
        var messages = try initMessages(Loadable);
        defer messages.deinit(testing.allocator);
        try messages.load(.de, ".{ .window_title = \"Hafen\" }");
        messages.choose(.de);
        try expectRefused(&messages, case[0], case[1], case[2]);
        try testing.expectEqual(@as(u32, 1), messages.diagnostics().refused_catalogs);
        try testing.expectEqualStrings("Hafen", messages.text(.window_title, .{}));
        try testing.expectError(error.CatalogRefused, messages.diagnostics().check());
    }
}

test "a loaded message longer than its bound is refused alone, and its key falls back" {
    var messages = try initMessages(Loadable);
    defer messages.deinit(testing.allocator);
    messages.choose(.de);
    try messages.load(.de, ".{ .window_title = \"" ++ "Hafen" ** 6 ++ "\", .next_month = \"Nächster Monat\" }");
    try testing.expectEqualStrings("Harbor", messages.text(.window_title, .{}));
    try testing.expectEqualStrings("Nächster Monat", messages.text(.next_month, .{}));
    const diagnostics = messages.diagnostics();
    try testing.expectEqual(@as(u32, 1), diagnostics.messages_too_long);
    try testing.expectEqual(@as(u32, std.meta.fields(Loadable.Key).len - 1), diagnostics.fallbacks);
    try testing.expectEqualStrings("zui_locale: de's window_title can be 30 bytes long, past 2 times its longest compiled result, 14", diagnostics.first_refusal.?.text());
    try testing.expectError(error.CatalogRefused, diagnostics.check());
}

test "nothing is allocated after init, and deinit frees what init allocated" {
    var counting: std.testing.FailingAllocator = .init(testing.allocator, .{});
    const gpa = counting.allocator();
    var messages = try Loadable.init(gpa);
    const allocations = counting.allocations;

    messages.select("fr-CA");
    _ = messages.text(.greeting, .{ .name = "Ada" });
    _ = messages.text(.unread_messages, .{ .count = 5 });
    try messages.load(.de, ".{ .window_title = \"Hafen\" }");
    messages.choose(.de);
    _ = messages.text(.window_title, .{});
    try testing.expectError(error.Mismatch, messages.load(.de, ".{ .nonsense = \"x\" }"));
    var environment: zui.Environment = .{ .locale = try .parse("ar") };
    messages.follow(&environment);
    _ = messages.text(.last_sync, .{ .when = sync_finished });
    var number_buffer: [Loadable.number_capacity]u8 = undefined;
    var date_buffer: [Loadable.date_capacity]u8 = undefined;
    _ = messages.number(1234567.891, 2, &number_buffer);
    _ = messages.percent(0.256, 1, &number_buffer);
    _ = messages.dateTime(sync_finished, .medium, &date_buffer);
    _ = messages.dateNames();
    _ = messages.cardinal(1_000_000);

    try testing.expectEqual(allocations, counting.allocations);
    messages.deinit(gpa);
    try testing.expectEqual(counting.allocated_bytes, counting.freed_bytes);
}

test "a failed init frees what it allocated" {
    for (0..8) |fail_index| {
        var failing: std.testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = fail_index });
        if (Loadable.init(failing.allocator())) |made| {
            var messages = made;
            messages.deinit(failing.allocator());
        } else |err| try testing.expectEqual(error.OutOfMemory, err);
        try testing.expectEqual(failing.allocated_bytes, failing.freed_bytes);
    }
}

test "the weekday of a date" {
    try testing.expectEqual(@as(usize, 5), formatting.weekdayOf(.{ .year = 2026, .month = 11, .day = 28 }));
    try testing.expectEqual(@as(usize, 0), formatting.weekdayOf(.{ .year = 1, .month = 1, .day = 1 }));
    try testing.expectEqual(@as(usize, 2), formatting.weekdayOf(.{ .year = 2000, .month = 3, .day = 1 }));
}

test "a tag's reading direction is CLDR's character order" {
    try testing.expectEqual(zui.ReadingDirection.right_to_left, locale_data.forTag("ar").direction);
    try testing.expectEqual(zui.ReadingDirection.right_to_left, locale_data.forTag("he").direction);
    try testing.expectEqual(zui.ReadingDirection.right_to_left, locale_data.forTag("ur-IN").direction);
    try testing.expectEqual(zui.ReadingDirection.left_to_right, locale_data.forTag("fr-CA").direction);
    try testing.expectEqual(zui.ReadingDirection.left_to_right, locale_data.forTag("az-Latn").direction);
    try testing.expectEqual(zui.ReadingDirection.left_to_right, locale_data.forTag("kk-Cyrl").direction);
    try testing.expectEqual(zui.ReadingDirection.right_to_left, locale_data.forTag("kk-Arab").direction);
}

fn writtenInt(comptime tag: []const u8, value: i64, buffer: []u8) []const u8 {
    var out: formatting.Output = .{ .buffer = buffer };
    formatting.writeInt(&out, &comptime locale_data.forTag(tag), value);
    return out.written();
}

test "grouped digits follow the locale's group sizes and fewest grouped digits" {
    var buffer: [64]u8 = undefined;
    try testing.expectEqualStrings("-12,34,567", writtenInt("hi", -1234567, &buffer));
    try testing.expectEqualStrings("12,34,567", writtenInt("en-IN", 1234567, &buffer));
    try testing.expectEqualStrings("1,234,567", writtenInt("en", 1234567, &buffer));
    try testing.expectEqualStrings("1234", writtenInt("es", 1234, &buffer));
    try testing.expectEqualStrings("12.345", writtenInt("es", 12345, &buffer));
    try testing.expectEqualStrings("1.234", writtenInt("de", 1234, &buffer));
}

test "a tag CLDR lacks takes its nearest parent's data" {
    try testing.expectEqualStrings("es-419", locales.tags[locale_data.tableIndex("es-JP")]);
    try testing.expectEqualStrings("fr", locales.tags[locale_data.tableIndex("fr-AQ")]);
    try testing.expectEqualStrings("fr-CA", locales.tags[locale_data.tableIndex("FR_ca")]);
    try testing.expectEqualStrings("zh-Hant", locales.tags[locale_data.tableIndex("zh-Hant-TW")]);
    try testing.expectEqualStrings("sr-Latn", locales.tags[locale_data.tableIndex("sr-Latn-RS")]);
}

test "a quoted literal in a date pattern is written as it is" {
    var data = locale_data.forTag("en");
    data.date_patterns[0] = "EEEE d 'de' MMMM 'o''clock' y";
    var buffer: [64]u8 = undefined;
    var out: formatting.Output = .{ .buffer = &buffer };
    formatting.writeDatePattern(&out, &data, data.date_patterns[0], .{ .year = 2026, .month = 11, .day = 28 }, null);
    try testing.expectEqualStrings("Saturday 28 de November o'clock 2026", out.written());
    try testing.expect(out.len <= formatting.datePatternCapacity(&data, data.date_patterns[0]));
}

test "the reader reads ZON's strings, names and comments" {
    var reader: zon_reader.Reader = .{ .bytes = ".{ // a comment\n .@\"fr-CA\" = \"a\\tb\\u{e9}\\\"\", }" };
    var out: [32]u8 = undefined;
    try reader.beginStruct();
    try testing.expectEqualStrings("fr-CA", (try reader.nextField(true)).?);
    const len = try reader.string(&out);
    try testing.expectEqualStrings("a\tbé\"", out[0..len]);
    try testing.expectEqual(@as(?[]const u8, null), try reader.nextField(false));
    try testing.expect(reader.atEnd());
}

fn expectSamples(tag: []const u8, rule: []const u8, choose: *const fn (u64) zui_locale.Category, samples: locale_data.SampleRanges) !void {
    for (samples, 0..) |ranges, index| {
        const category: zui_locale.Category = @enumFromInt(index);
        for (ranges) |range| {
            for (range[0]..range[1] + 1) |count| {
                const chosen = choose(count);
                if (chosen != category) {
                    std.log.err("{s}'s {s} rules choose {t} for {d}, where CLDR's samples say {t}", .{ tag, rule, chosen, count, category });
                    return error.TestUnexpectedCategory;
                }
            }
        }
    }
}

const LocaleSamples = struct {
    tag: []const u8,
    cardinal: *const fn (u64) zui_locale.Category,
    ordinal: *const fn (u64) zui_locale.Category,
    cardinal_samples: locale_data.SampleRanges,
    ordinal_samples: locale_data.SampleRanges,
};

const every_locale_samples = every: {
    @setEvalBranchQuota(100_000);
    var listed: [locales.tags.len]LocaleSamples = undefined;
    for (&listed, locales.tags, 0..) |*samples, tag, index| {
        const rules = locales.table(index).rules;
        samples.* = .{
            .tag = tag,
            .cardinal = rules.cardinal,
            .ordinal = rules.ordinal,
            .cardinal_samples = rules.cardinal_samples,
            .ordinal_samples = rules.ordinal_samples,
        };
    }
    break :every listed;
};

test "CLDR's integer samples choose their category in every generated locale" {
    for (every_locale_samples) |locale| {
        try expectSamples(locale.tag, "cardinal", locale.cardinal, locale.cardinal_samples);
        try expectSamples(locale.tag, "ordinal", locale.ordinal, locale.ordinal_samples);
    }
}

const World = zui_locale.Catalog(.{
    .base = .en,
    .languages = .{ .en = .{ .window_title = "Harbor" } },
    .runtime = .{ .locales = .{ .de, .fr, .ar, .ja, .he, .@"ar-EG" }, .bytes_per_locale = 1024 },
});

const in_march: zui_locale.DateTime = .{ .date = .{ .year = 2026, .month = 3, .day = 7 }, .time = .{ .hour = 14, .minute = 5, .second = 9 } };

const Written = struct {
    tag: []const u8,
    number: []const u8,
    negative: []const u8,
    percent: []const u8,
    dates: [2][]const u8,
    times: [2][]const u8,
    date_times: [2][]const u8,
};

const five_locales = [_]Written{
    .{
        .tag = "en",
        .number = "1,234,567.89",
        .negative = "-0.5",
        .percent = "25.6%",
        .dates = .{ "3/7/26", "Mar 7, 2026" },
        .times = .{ "2:05\u{202f}PM", "2:05:09\u{202f}PM" },
        .date_times = .{ "3/7/26, 2:05\u{202f}PM", "Mar 7, 2026, 2:05:09\u{202f}PM" },
    },
    .{
        .tag = "de",
        .number = "1.234.567,89",
        .negative = "-0,5",
        .percent = "25,6\u{a0}%",
        .dates = .{ "07.03.26", "07.03.2026" },
        .times = .{ "14:05", "14:05:09" },
        .date_times = .{ "07.03.26, 14:05", "07.03.2026, 14:05:09" },
    },
    .{
        .tag = "fr",
        .number = "1\u{202f}234\u{202f}567,89",
        .negative = "-0,5",
        .percent = "25,6\u{a0}%",
        .dates = .{ "07/03/2026", "7 mars 2026" },
        .times = .{ "14:05", "14:05:09" },
        .date_times = .{ "07/03/2026 14:05", "7 mars 2026, 14:05:09" },
    },
    .{
        .tag = "ar",
        .number = "1,234,567.89",
        .negative = "\u{200e}-0.5",
        .percent = "25.6\u{200e}%\u{200e}",
        .dates = .{ "7\u{200f}/3\u{200f}/2026", "07\u{200f}/03\u{200f}/2026" },
        .times = .{ "2:05 م", "2:05:09 م" },
        .date_times = .{ "7\u{200f}/3\u{200f}/2026، 2:05 م", "07\u{200f}/03\u{200f}/2026، 2:05:09 م" },
    },
    .{
        .tag = "ja",
        .number = "1,234,567.89",
        .negative = "-0.5",
        .percent = "25.6%",
        .dates = .{ "2026/03/07", "2026/03/07" },
        .times = .{ "14:05", "14:05:09" },
        .date_times = .{ "2026/03/07 14:05", "2026/03/07 14:05:09" },
    },
};

test "the same number, date and time read as CLDR writes them in English, German, French, Arabic and Japanese" {
    var messages = try initMessages(World);
    defer messages.deinit(testing.allocator);
    var number_buffer: [World.number_capacity]u8 = undefined;
    var date_buffer: [World.date_capacity]u8 = undefined;
    for (five_locales) |expected| {
        messages.select(expected.tag);
        try testing.expectEqualStrings(expected.number, messages.number(1234567.891, 2, &number_buffer));
        try testing.expectEqualStrings(expected.negative, messages.number(-0.5, 1, &number_buffer));
        try testing.expectEqualStrings(expected.percent, messages.percent(0.256, 1, &number_buffer));
        inline for (.{ .short, .medium }, 0..) |length, index| {
            try testing.expectEqualStrings(expected.dates[index], messages.date(in_march.date, length, &date_buffer));
            try testing.expectEqualStrings(expected.times[index], messages.time(in_march.time, length, &date_buffer));
            try testing.expectEqualStrings(expected.date_times[index], messages.dateTime(in_march, length, &date_buffer));
        }
    }
    try messages.diagnostics().check();
}

test "a locale whose default numbering system is Arabic's writes Arabic-Indic digits" {
    var messages = try initMessages(World);
    defer messages.deinit(testing.allocator);
    var buffer: [World.number_capacity]u8 = undefined;
    messages.select("ar-EG");
    try testing.expectEqualStrings("١٬٢٣٤٬٥٦٧٫٨٩", messages.number(1234567.891, 2, &buffer));
    try testing.expectEqualStrings("\u{61c}-٠٫٥", messages.number(-0.5, 1, &buffer));
    try testing.expectEqualStrings("٢٥٫٦٪\u{61c}", messages.percent(0.256, 1, &buffer));
}

test "a pattern's B writes the period of the day CLDR names" {
    const data = locale_data.forTag("zh-Hant");
    var buffer: [64]u8 = undefined;
    const cases = [_]struct { zui_locale.Time, []const u8 }{
        .{ .{ .hour = 0, .minute = 0 }, "午夜12:00" },
        .{ .{ .hour = 0, .minute = 30 }, "凌晨12:30" },
        .{ .{ .hour = 7, .minute = 15 }, "清晨7:15" },
        .{ .{ .hour = 12, .minute = 30 }, "中午12:30" },
        .{ .{ .hour = 14, .minute = 5 }, "下午2:05" },
        .{ .{ .hour = 21, .minute = 0 }, "晚上9:00" },
    };
    for (cases) |case| {
        var out: formatting.Output = .{ .buffer = &buffer };
        formatting.writeDatePattern(&out, &data, data.time_patterns[0], null, case[0]);
        try testing.expectEqualStrings(case[1], out.written());
    }
}

test "date names come from each locale" {
    var messages = try initMessages(World);
    defer messages.deinit(testing.allocator);
    const expected = [_]struct { []const u8, [4][]const u8, zui_locale.Weekday }{
        .{ "en", .{ "January", "Mar", "Monday", "Su" }, .sunday },
        .{ "de", .{ "Januar", "März", "Montag", "So." }, .monday },
        .{ "fr", .{ "janvier", "mars", "lundi", "di" }, .monday },
        .{ "ar", .{ "يناير", "مارس", "الاثنين", "أحد" }, .saturday },
        .{ "ja", .{ "1月", "3月", "月曜日", "日" }, .sunday },
    };
    for (expected) |locale| {
        messages.select(locale[0]);
        const names = messages.dateNames();
        try testing.expectEqualStrings(locale[1][0], names.months[0]);
        try testing.expectEqualStrings(locale[1][1], names.months_abbreviated[2]);
        try testing.expectEqualStrings(locale[1][2], names.weekdays[0]);
        try testing.expectEqualStrings(locale[1][3], names.weekdays_short[6]);
        try testing.expectEqual(locale[2], names.first_weekday);
    }
}

test "a plural message's category is its language's" {
    var messages = try initMessages(World);
    defer messages.deinit(testing.allocator);
    const Category = zui_locale.Category;
    try testing.expectEqual(Category.one, messages.cardinal(1));
    try testing.expectEqual(Category.one, messages.cardinal(-1));
    try testing.expectEqual(Category.other, messages.cardinal(0));
    try testing.expectEqual(Category.two, messages.ordinal(22));
    try testing.expectEqual(Category.few, messages.ordinal(3));
    try testing.expectEqual(Category.other, messages.ordinal(13));
    messages.select("fr");
    try testing.expectEqual(Category.one, messages.cardinal(0));
    try testing.expectEqual(Category.many, messages.cardinal(2_000_000));
    try testing.expectEqual(Category.other, messages.cardinal(1_000_001));
    messages.select("ar");
    for ([_]struct { i64, Category }{ .{ 0, .zero }, .{ 1, .one }, .{ 2, .two }, .{ 3, .few }, .{ 11, .many }, .{ 100, .other } }) |case| {
        try testing.expectEqual(case[1], messages.cardinal(case[0]));
    }
    messages.select("ja");
    try testing.expectEqual(Category.other, messages.cardinal(1));
}

test "every result fits its capacity, and the longest number fills it exactly" {
    var messages = try initMessages(World);
    defer messages.deinit(testing.allocator);
    var number_buffer: [World.number_capacity]u8 = undefined;
    var date_buffer: [World.date_capacity]u8 = undefined;
    var uncut_buffer: [512]u8 = undefined;
    var longest_number: usize = 0;
    inline for (.{ "en", "de", "fr", "ar", "ja", "he", "ar-EG" }) |tag| {
        messages.select(tag);
        const data = comptime locale_data.forTag(tag);
        const lowest: formatting.Decimal = .{ .negative = true, .scaled = 999_999_999_999_999_999_999 };
        var uncut: formatting.Output = .{ .buffer = &uncut_buffer };
        formatting.writePercent(&uncut, &data, lowest, 6);
        const written = messages.percent(-999_999_999_999_999.999999, 6, &number_buffer);
        try testing.expectEqualStrings(uncut.written(), written);
        longest_number = @max(longest_number, written.len, messages.number(-999_999_999_999_999.999999, 6, &number_buffer).len);
        for (1..13) |month| {
            for ([_]u8{ 0, 11, 12, 23 }) |hour| {
                const when: zui_locale.DateTime = .{ .date = .{ .year = 9999, .month = @intCast(month), .day = 28 }, .time = .{ .hour = hour, .minute = 59, .second = 59 } };
                inline for (.{ .short, .medium }) |length| {
                    const date_time = messages.dateTime(when, length, &date_buffer);
                    uncut = .{ .buffer = &uncut_buffer };
                    const index = @intFromEnum(@as(zui_locale.Length, length));
                    formatting.writeDateTimePattern(&uncut, &data, data.date_time_patterns[index], data.date_patterns[index], data.time_patterns[index], when);
                    try testing.expectEqualStrings(uncut.written(), date_time);
                }
            }
        }
    }
    try testing.expectEqual(World.number_capacity, longest_number);
}

test "a loaded Hebrew catalog mirrors the root, as Arabic does" {
    var messages = try initMessages(World);
    defer messages.deinit(testing.allocator);
    try messages.load(.he, ".{ .window_title = \"נמל\" }");
    try messages.load(.ar, ".{ .window_title = \"الميناء\" }");
    messages.select("he");
    try testing.expectEqualStrings("he", messages.selected());
    try testing.expectEqual(zui.Mirrored.yes, messages.mirrored());
    messages.select("ar");
    try testing.expectEqual(zui.Mirrored.yes, messages.mirrored());
    messages.select("ja");
    try testing.expectEqual(zui.Mirrored.no, messages.mirrored());
}

const Pseudo = zui_locale.Catalog(.{
    .base = .en,
    .languages = .{ .en = .{
        .save = "Save",
        .greeting = "Welcome back, {name:text.32}",
        .unread = .{ .plural = "count", .one = "{count:int} unread message", .other = "{count:int} unread messages" },
        .cafe = "Café",
        .japanese = "日本語",
        .count_only = "{count:int}",
        .braces = "{{Save}}",
    } },
    .pseudo = true,
});

const PseudoOverFrench = zui_locale.Catalog(.{
    .base = .fr,
    .languages = .{ .fr = @import("test_locales/fr.zon") },
    .pseudo = true,
});

test "the pseudo-locale accents each letter, lengthens by 40% with tildes, and brackets" {
    var messages = try initMessages(Pseudo);
    defer messages.deinit(testing.allocator);
    try testing.expectEqualStrings("Save", messages.text(.save, .{}));

    messages.choose(.@"en-XA");
    try testing.expectEqualStrings("en-XA", messages.selected());
    try testing.expectEqualStrings("[Šåvé~~]", messages.text(.save, .{}));
    try testing.expectEqualStrings("[Çåfé~~]", messages.text(.cafe, .{}));
    try testing.expect(!messages.diagnostics().unmatched_locale);
}

test "non-ASCII text is left as it is and counted by codepoints" {
    var messages = try initMessages(Pseudo);
    defer messages.deinit(testing.allocator);
    messages.choose(.@"en-XA");
    try testing.expectEqualStrings("[日本語~~]", messages.text(.japanese, .{}));
}

test "a placeholder's result is written as the base's, inside the brackets" {
    var messages = try initMessages(Pseudo);
    defer messages.deinit(testing.allocator);
    messages.choose(.@"en-XA");
    try testing.expectEqualStrings("[Ŵéļçömé båçķ, Ada~~~~~~]", messages.text(.greeting, .{ .name = "Ada" }));
    try testing.expectEqualStrings("[5]", messages.text(.count_only, .{ .count = 5 }));
    try testing.expectEqualStrings("[{Šåvé}~~~]", messages.text(.braces, .{}));
}

test "each plural form is made from the base's, and its category is the base rules' choice" {
    var messages = try initMessages(Pseudo);
    defer messages.deinit(testing.allocator);
    messages.choose(.@"en-XA");
    try testing.expectEqualStrings("[1 ûñŕéåď méššåĝé~~~~~~]", messages.text(.unread, .{ .count = 1 }));
    try testing.expectEqualStrings("[1,200 ûñŕéåď méššåĝéš~~~~~~~]", messages.text(.unread, .{ .count = 1200 }));
    try testing.expectEqual(zui_locale.Category.other, messages.cardinal(2));
}

test "a pseudo-locale takes the base's plurals, numbers and dates" {
    var messages = try initMessages(PseudoOverFrench);
    defer messages.deinit(testing.allocator);
    var number_buffer: [PseudoOverFrench.number_capacity]u8 = undefined;
    var date_buffer: [PseudoOverFrench.date_capacity]u8 = undefined;
    inline for (.{ .@"en-XA", .@"ar-XB" }) |tag| {
        messages.choose(tag);
        try testing.expectEqual(zui_locale.Category.many, messages.cardinal(1_000_000));
        try testing.expectEqualStrings("1\u{202f}234,5", messages.number(1234.5, 1, &number_buffer));
        try testing.expectEqualStrings("28/11/2026", messages.date(sync_finished.date, .short, &date_buffer));
        try testing.expectEqualStrings("[1\u{202f}000\u{202f}000 ďé méššåĝéš ñöñ ļûš~~~~~~~~]", messages.text(.unread_messages, .{ .count = 1_000_000 }));
    }
}

test "ar-XB has en-XA's text and a right-to-left direction, and en-XA reads left to right" {
    var messages = try initMessages(Pseudo);
    defer messages.deinit(testing.allocator);
    messages.choose(.@"en-XA");
    try testing.expectEqual(zui.ReadingDirection.left_to_right, messages.direction());
    try testing.expectEqual(zui.Mirrored.no, messages.mirrored());

    messages.choose(.@"ar-XB");
    try testing.expectEqualStrings("ar-XB", messages.selected());
    try testing.expectEqual(zui.ReadingDirection.right_to_left, messages.direction());
    try testing.expectEqual(zui.Mirrored.yes, messages.mirrored());
    try testing.expectEqualStrings("[Šåvé~~]", messages.text(.save, .{}));
    try testing.expectEqualStrings("[1 ûñŕéåď méššåĝé~~~~~~]", messages.text(.unread, .{ .count = 1 }));

    messages.select("AR_xb");
    try testing.expectEqualStrings("ar-XB", messages.selected());
    messages.select("en");
    try testing.expectEqual(zui.Mirrored.no, messages.mirrored());
}

test "a pseudo-locale follows the environment like any other" {
    var messages = try initMessages(Pseudo);
    defer messages.deinit(testing.allocator);
    var environment: zui.Environment = .{ .locale = try .parse("ar-XB") };
    messages.follow(&environment);
    try testing.expectEqualStrings("ar-XB", messages.selected());
    try testing.expectEqual(zui.Mirrored.yes, messages.mirrored());
}

test "without pseudo the pseudo tags are not declared" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    messages.select("en-XA");
    try testing.expectEqualStrings("en", messages.selected());
    try testing.expect(messages.diagnostics().unmatched_locale);
}

test "a capacity counts the lengthening and the accented letters' bytes" {
    try testing.expectEqual(@as(usize, "[Šåvé~~]".len), Pseudo.capacity(.save));
    try testing.expectEqual(@as(usize, "[Ŵéļçömé båçķ, ~~~~~~]".len + 32), Pseudo.capacity(.greeting));

    var messages = try initMessages(Pseudo);
    defer messages.deinit(testing.allocator);
    inline for (.{ "en", "en-XA", "ar-XB" }) |tag| {
        messages.select(tag);
        try testing.expect(messages.text(.greeting, .{ .name = "é" ** 16 }).len <= Pseudo.capacity(.greeting));
        try testing.expect(messages.text(.unread, .{ .count = std.math.minInt(i64) }).len <= Pseudo.capacity(.unread));
    }
    messages.choose(.@"en-XA");
    try testing.expectEqual(Pseudo.capacity(.greeting), messages.text(.greeting, .{ .name = "é" ** 16 }).len);
    try messages.diagnostics().check();
}

test "nothing is allocated after init with pseudo-locales" {
    var counting: std.testing.FailingAllocator = .init(testing.allocator, .{});
    const gpa = counting.allocator();
    var messages = try Pseudo.init(gpa);
    const allocations = counting.allocations;
    messages.choose(.@"en-XA");
    _ = messages.text(.greeting, .{ .name = "Ada" });
    messages.choose(.@"ar-XB");
    _ = messages.text(.unread, .{ .count = 3 });
    _ = messages.text(.save, .{});
    try testing.expectEqual(allocations, counting.allocations);
    messages.deinit(gpa);
    try testing.expectEqual(counting.allocated_bytes, counting.freed_bytes);
}
