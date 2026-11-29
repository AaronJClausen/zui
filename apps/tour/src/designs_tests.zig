const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const design_id: zui.Id = .of("settings.design");

/// The tokens `kit`'s tour would resolve for `design` under the
/// preferences it last followed.
fn tokensIn(comptime kit: type, app: *const tour.Tour(kit), design: usize) kit.Tokens {
    var tokens: kit.Tokens = .{};
    _ = zui_design.resolve(kit.designWith(app.fonts, design), app.appearance.preferences.?, &tokens);
    return tokens;
}

test "the designs are zui's default, then every design zui_themes declares" {
    const designs = tour.designs;
    try testing.expectEqual(4, designs.all.len);
    try testing.expectEqualStrings("default", designs.all[0].name);
    for (designs.all[1..], [_][]const u8{ "fluent", "libadwaita", "breeze" }) |named, name| {
        try testing.expectEqualStrings(name, named.name);
        try testing.expectEqual(designs.indexOf(name).?, designs.indexOf(named.name).?);
    }
    try testing.expectEqualStrings("Libadwaita", designs.labels[2]);
    try testing.expectEqual(@as(?usize, null), designs.indexOf("aqua"));
    const options: tour.Options = try .parse(&.{ "tour", "--design", "breeze" });
    try testing.expectEqual(@as(?usize, 3), options.design);
    try testing.expectError(error.UnknownDesign, tour.Options.parse(&.{ "tour", "--design", "aqua" }));
}

test "the Settings page's design dropdown restyles the running tour from the next frame, through every design and back" {
    const kit = tests.KitFor(tests.renderers[0]);
    var driven: tests.Driven(kit) = .{};
    try driven.init();
    defer driven.deinit();
    const app = driven.tour;
    try driven.frames(3);
    app.openSettings(.appearance);
    try driven.frames(1);
    try testing.expect(try driven.tabReaches(design_id, 60));

    const Tour = @TypeOf(app.*);
    const steps = [_]struct { key: zui.Key, design: usize }{
        .{ .key = .down, .design = 1 },
        .{ .key = .down, .design = 2 },
        .{ .key = .down, .design = 3 },
        .{ .key = .up, .design = 2 },
        .{ .key = .up, .design = 1 },
        .{ .key = .up, .design = 0 },
    };
    var previous = app.appearance.tokens;
    for (steps) |step| {
        _ = try driven.driver.pressKeys(app, Tour.declare, &.{step.key});
        try testing.expectEqual(step.design, app.preference_choices.design);
        _ = try driven.driver.frame(app, Tour.declare, &.{});
        try testing.expectEqual(step.design, app.appearance.design);
        const expected = tokensIn(kit, app, step.design);
        try testing.expect(std.meta.eql(expected, app.appearance.tokens));
        try testing.expect(!std.meta.eql(previous, app.appearance.tokens));
        try testing.expectEqual(kit.backgroundWith(driven.ui.environment(), app.preference_choices), app.background());
        previous = app.appearance.tokens;
    }
}

test "Reset appearance goes back to zui's default design" {
    const kit = tests.KitFor(tests.renderers[0]);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.tour.preference_choices.design = tour.designs.indexOf("libadwaita").?;
    harness.tour.openSettings(.appearance);
    harness.ui.release(harness.frame(tests.default_window));
    try testing.expectEqual(harness.tour.preference_choices.design, harness.tour.appearance.design);
    try harness.click(.of("settings.reset"));
    try testing.expectEqual(@as(usize, 0), harness.tour.preference_choices.design);
    try testing.expectEqual(@as(usize, 0), harness.tour.appearance.design);
}
