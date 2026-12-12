const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const design_id = tour.settings_appearance_id.child("design");

/// The tokens `kit`'s tour would resolve for `design` under the
/// preferences it last followed.
fn tokensIn(comptime kit: type, app: *const tour.Tour(kit), design: usize) kit.Tokens {
    var tokens: kit.Tokens = .{};
    var with_fonts = app.appearance.designs[design];
    with_fonts.type.typefaces = &app.typefaces;
    _ = zui_design.resolve(with_fonts, app.appearance.preferences.?, &tokens);
    return tokens;
}

test "the designs are zui's default, then every design zui_themes declares, grouped by kind: the desktops', the applications', the websites' and the games'" {
    const designs = tour.designs;
    const names = [_][]const u8{ "fluent", "libadwaita", "breeze", "professional", "tooling", "colourful", "for_children", "nerdy", "social", "angular", "boring", "hobby", "fun", "maximalist", "niche", "futuristic", "dystopian", "alien" };
    try testing.expectEqual(names.len + 1, designs.all.len);
    try testing.expectEqualStrings("default", designs.all[0].name);
    for (designs.all[1..], names) |named, name| {
        try testing.expectEqualStrings(name, named.name);
        try testing.expectEqual(designs.indexOf(name).?, designs.indexOf(named.name).?);
    }
    try testing.expectEqualStrings("Libadwaita", designs.labels[2]);
    try testing.expectEqualStrings("For children", designs.labels[designs.indexOf("for_children").?]);
    try testing.expectEqual(.comic_neue, designs.all[designs.indexOf("for_children").?].design.factors.face);
    for (designs.all, 0..) |named, index| try testing.expectEqual(index, zui_design.designIndexOf(named.design.factors, designs.all_designs, index).?);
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
    const last = tour.designs.all.len - 1;
    var previous = app.appearance.tokens;
    for (0..2 * last) |step| {
        const going_down = step < last;
        const design = if (going_down) step + 1 else 2 * last - step - 1;
        _ = try driven.driver.pressKeys(app, Tour.declare, &.{if (going_down) zui.Key.down else zui.Key.up});
        try testing.expectEqual(design, app.appearance.chosen_design);
        try testing.expectEqual(@as(?usize, design), app.appearance.shown(.design));
        _ = try driven.driver.frame(app, Tour.declare, &.{});
        const expected = tokensIn(kit, app, design);
        try testing.expect(std.meta.eql(expected, app.appearance.tokens));
        try testing.expect(!std.meta.eql(previous, app.appearance.tokens));
        try testing.expectEqual(expected.colors.get(.idle).get(.background), app.background());
        previous = app.appearance.tokens;
    }
}

test "Reset appearance takes the chosen design's own look back, and keeps the design" {
    const kit = tests.KitFor(tests.renderers[0]);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const libadwaita = tour.designs.indexOf("libadwaita").?;
    harness.tour.appearance.chooseDesign(libadwaita);
    harness.tour.appearance.write(.corner_radius, .bubble);
    harness.tour.appearance.write(.theme, .light);
    harness.tour.openSettings(.appearance);
    harness.ui.release(harness.frame(tests.default_window));
    try testing.expectEqual(@as(?usize, null), harness.tour.appearance.shown(.design));
    const reset_id = tour.settings_appearance_id.child("reset");
    for (0..150) |_| {
        if (harness.ui.focused(reset_id)) break;
        harness.pressKey(.tab);
    } else return error.ResetNotReachedByTab;
    harness.pressKey(.enter);
    try testing.expectEqual(libadwaita, harness.tour.appearance.chosen_design);
    try testing.expectEqual(@as(?usize, libadwaita), harness.tour.appearance.shown(.design));
    try testing.expectEqual(zui_design.Choices{}, harness.tour.appearance.choices);
}
