const std = @import("std");
const zui = @import("zui");

/// Hands `push`, with `context`, a `zui.EnvironmentChange` for each field of
/// `current` that differs from `reported`, or for every field when nothing
/// was reported yet; true when it handed one. `Settings` names its fields as
/// the cases of `zui.EnvironmentChange`.
pub fn deliverChanges(
    comptime Settings: type,
    reported: ?Settings,
    current: Settings,
    context: anytype,
    comptime push: fn (@TypeOf(context), zui.EnvironmentChange) void,
) bool {
    var changed = false;
    inline for (std.meta.fields(Settings)) |field| {
        const value = @field(current, field.name);
        if (reported == null or !sameValue(field.type, @field(reported.?, field.name), value)) {
            push(context, @unionInit(zui.EnvironmentChange, field.name, value));
            changed = true;
        }
    }
    return changed;
}

fn sameValue(comptime T: type, left: T, right: T) bool {
    if (T == zui.Locale) return left.eql(right);
    return std.meta.eql(left, right);
}

const testing = std.testing;

const TestSettings = struct {
    theme: zui.Environment.Theme,
    text_scale: f32,
    locale: zui.Locale,
    accent: ?zui.Color,
};

const Collected = struct {
    changes: [8]zui.EnvironmentChange = undefined,
    count: usize = 0,

    fn push(self: *Collected, change: zui.EnvironmentChange) void {
        self.changes[self.count] = change;
        self.count += 1;
    }
};

fn settings(locale_tag: []const u8) TestSettings {
    return .{
        .theme = .light,
        .text_scale = 1,
        .locale = zui.Locale.parse(locale_tag) catch unreachable,
        .accent = null,
    };
}

test "the first report sends every field" {
    var collected: Collected = .{};
    try testing.expect(deliverChanges(TestSettings, null, settings("en-US"), &collected, Collected.push));
    try testing.expectEqual(std.meta.fields(TestSettings).len, collected.count);
    try testing.expectEqual(zui.EnvironmentChange{ .theme = .light }, collected.changes[0]);
    try testing.expectEqual(zui.EnvironmentChange{ .text_scale = 1 }, collected.changes[1]);
    try testing.expect(collected.changes[2].locale.eql(settings("en-US").locale));
    try testing.expectEqual(zui.EnvironmentChange{ .accent = null }, collected.changes[3]);
}

test "an unchanged report sends none" {
    var collected: Collected = .{};
    try testing.expect(!deliverChanges(TestSettings, settings("en-US"), settings("en-US"), &collected, Collected.push));
    try testing.expectEqual(0, collected.count);
}

test "one changed field sends one change" {
    var collected: Collected = .{};
    var current = settings("en-US");
    current.theme = .dark;
    try testing.expect(deliverChanges(TestSettings, settings("en-US"), current, &collected, Collected.push));
    try testing.expectEqual(1, collected.count);
    try testing.expectEqual(zui.EnvironmentChange{ .theme = .dark }, collected.changes[0]);
}

test "an optional and a locale compare by value" {
    var collected: Collected = .{};
    var current = settings("en-US");
    var reported = settings("en-US");
    current.accent = .{ .r = 20, .g = 40, .b = 60 };
    reported.accent = current.accent;
    try testing.expect(!deliverChanges(TestSettings, reported, current, &collected, Collected.push));

    reported.locale.bytes[zui.Locale.capacity - 1] = 'x';
    try testing.expect(!deliverChanges(TestSettings, reported, current, &collected, Collected.push));

    current.accent.?.g = 50;
    current.locale = try zui.Locale.parse("fr-CA");
    try testing.expect(deliverChanges(TestSettings, reported, current, &collected, Collected.push));
    try testing.expectEqual(2, collected.count);
    try testing.expect(collected.changes[0] == .locale);
    try testing.expect(collected.changes[1] == .accent);
}
