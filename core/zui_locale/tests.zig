const std = @import("std");
const testing = std.testing;
const zui = @import("zui");
const zui_locale = @import("zui_locale.zig");
const formatting = @import("formatting.zig");
const locale_data = @import("locale_data.zig");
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
    try testing.expectEqualStrings("Last synced 2026-11-28 14:05", messages.text(.last_sync, .{ .when = sync_finished }));
    try testing.expectEqualStrings("42% of storage used", messages.text(.storage_used, .{ .share = 0.42 }));
    try testing.expectEqualStrings("12.5 m below the surface", messages.text(.depth, .{ .depth = @as(f32, 12.5) }));
    try testing.expectEqualStrings("Opens 2026 Nov 28 at 14:05", messages.text(.opens, .{ .day = sync_finished.date, .hour = sync_finished.time }));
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

test "results of different keys are held together, and format writes into the caller's buffer" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    const greeting = messages.text(.greeting, .{ .name = "Ada" });
    const unread = messages.text(.unread_messages, .{ .count = 2 });
    var other_buffer: [Messages.capacity(.greeting)]u8 = undefined;
    const other = messages.format(.greeting, .{ .name = "Grace" }, &other_buffer);
    try testing.expectEqualStrings("Welcome back, Ada", greeting);
    try testing.expectEqualStrings("2 unread messages", unread);
    try testing.expectEqualStrings("Welcome back, Grace", other);
}

test "the lowest i64 fits the capacity of an int" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    const written = messages.text(.unread_messages, .{ .count = std.math.minInt(i64) });
    try testing.expectEqualStrings("-9223372036854775808 unread messages", written);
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
    try testing.expectEqualStrings("Dernière synchronisation : 2026 Nov 28 14:05:09", messages.text(.last_sync, .{ .when = sync_finished }));
    try testing.expectEqualStrings("42.0% de l’espace utilisé", messages.text(.storage_used, .{ .share = 0.42 }));

    messages.choose(.@"fr-CA");
    try testing.expectEqualStrings("fr-CA", messages.selected());
    try testing.expectEqualStrings("Dernière synchro : 2026-11-28 14:05", messages.text(.last_sync, .{ .when = sync_finished }));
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
    try testing.expectEqualStrings("3 رسالة غير مقروءة", messages.text(.unread_messages, .{ .count = 3 }));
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
    try testing.expectEqualStrings("1234.50", messages.number(1234.5, 2, &buffer));
    try testing.expectEqualStrings("-7", messages.number(@as(i8, -7), 0, &buffer));
    try testing.expectEqualStrings("12.5%", messages.percent(0.125, 1, &buffer));
    try testing.expectEqual(@as(u32, 0), messages.diagnostics().out_of_range);
    try testing.expectEqualStrings("999999999999999", messages.number(1e20, 0, &buffer));
    try testing.expectEqualStrings("-999999999999999.9", messages.number(@as(i64, std.math.minInt(i64)), 1, &buffer));
    try testing.expectEqualStrings("NaN", messages.number(std.math.nan(f64), 0, &buffer));
    try testing.expectEqualStrings("-∞", messages.number(-std.math.inf(f32), 3, &buffer));
    try testing.expectEqual(@as(u32, 4), messages.diagnostics().out_of_range);
}

test "dates are written in the locale's patterns, and one out of range as the nearest" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    var buffer: [Messages.date_capacity]u8 = undefined;
    try testing.expectEqualStrings("2026-11-28", messages.date(sync_finished.date, .short, &buffer));
    try testing.expectEqualStrings("2026 Nov 28", messages.date(sync_finished.date, .medium, &buffer));
    try testing.expectEqualStrings("14:05", messages.time(sync_finished.time, .short, &buffer));
    try testing.expectEqualStrings("14:05:09", messages.time(sync_finished.time, .medium, &buffer));
    try testing.expectEqualStrings("2026-11-28 14:05", messages.dateTime(sync_finished, .short, &buffer));
    try testing.expectEqual(@as(u32, 0), messages.diagnostics().out_of_range);
    try testing.expectEqualStrings("2025-02-28", messages.date(.{ .year = 2025, .month = 2, .day = 30 }, .short, &buffer));
    try testing.expectEqualStrings("9999-12-31", messages.date(.{ .year = 12000, .month = 13, .day = 40 }, .short, &buffer));
    try testing.expectEqualStrings("23:59", messages.time(.{ .hour = 25, .minute = 70 }, .short, &buffer));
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
    try testing.expectEqual(zui_locale.Weekday.monday, names.first_weekday);
}

test "the root rules choose one for 1 and other otherwise" {
    var messages = try initMessages(Messages);
    defer messages.deinit(testing.allocator);
    try testing.expectEqual(zui_locale.Category.one, messages.cardinal(1));
    try testing.expectEqual(zui_locale.Category.other, messages.cardinal(0));
    try testing.expectEqual(zui_locale.Category.other, messages.ordinal(2));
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
    try testing.expectEqualStrings("Dernière synchro : 2026-11-28 14:05", messages.text(.last_sync, .{ .when = sync_finished }));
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

test "a tag's reading direction is its script's, or its language's" {
    try testing.expectEqual(zui.ReadingDirection.right_to_left, locale_data.directionOf("ar"));
    try testing.expectEqual(zui.ReadingDirection.right_to_left, locale_data.directionOf("he-IL"));
    try testing.expectEqual(zui.ReadingDirection.left_to_right, locale_data.directionOf("fr-CA"));
    try testing.expectEqual(zui.ReadingDirection.left_to_right, locale_data.directionOf("az-Latn"));
    try testing.expectEqual(zui.ReadingDirection.right_to_left, locale_data.directionOf("az-Arab-IR"));
}

test "grouped digits follow the locale's group sizes" {
    var data = locale_data.root;
    data.primary_grouping = 3;
    data.secondary_grouping = 2;
    var buffer: [64]u8 = undefined;
    var out: formatting.Output = .{ .buffer = &buffer };
    formatting.writeInt(&out, &data, -1234567);
    try testing.expectEqualStrings("-12,34,567", out.written());
    data.secondary_grouping = 0;
    out = .{ .buffer = &buffer };
    formatting.writeInt(&out, &data, 1234567);
    try testing.expectEqualStrings("1,234,567", out.written());
}

test "a quoted literal in a date pattern is written as it is" {
    var data = locale_data.root;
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
