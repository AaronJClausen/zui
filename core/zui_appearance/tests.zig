const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_widgets = @import("zui_widgets");
const zui_design = @import("zui_design");
const zui_appearance = @import("zui_appearance.zig");

const testing = std.testing;
const Setting = zui_design.Setting;
const Text = zui_testing.FixedMetricsText(u16);
const limits: zui.Limits = .{
    .max_elements = 2048,
    .max_text_bytes = 32768,
    .max_depth = 32,
    .max_render_commands = 4096,
    .state_slots = 512,
    .measure_cache_entries = 2048,
};
const Ui = zui.Context(.{ .limits = limits, .Text = Text, .features = .{ .semantics = true } });
const Tokens = zui.design.Tokens(Ui, void);
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
const AppearanceState = zui_appearance.State(Tokens);

const compact_design: zui.design.Design = compact: {
    var design = zui_design.default;
    design.name = "compact zui";
    design.factors.spacing = .compact;
    break :compact design;
};
const offered_designs = [_]zui.design.Design{ zui_design.default, compact_design };

const every_typeface: zui.design.Typefaces = .initFill(@as(?zui.design.Typeface, .{}));

const panel_id: zui.Id = .of("appearance");

fn settingId(comptime which: Setting) zui.Id {
    return panel_id.child(@tagName(which));
}

const Fixture = struct {
    text: Text = .{},
    ui: Ui = undefined,
    driver: zui_testing.Driver(Ui) = undefined,

    fn init(fixture: *Fixture) !void {
        fixture.ui = try .init(testing.allocator, testing.io, &fixture.text);
        fixture.driver = .{ .ui = &fixture.ui };
    }

    fn deinit(fixture: *Fixture) void {
        fixture.ui.deinit(testing.allocator);
    }
};

const Shape = enum { alone, row, panel };

/// Each control is at `settingId`, whatever the shape.
fn App(comptime shape: Shape, comptime settings: []const Setting) type {
    return struct {
        const Self = @This();

        state: AppearanceState = .{ .designs = &offered_designs, .typefaces = &every_typeface },
        changes: usize = 0,
        resolves: usize = 0,
        passed_on: ?zui.EnvironmentChange = null,

        fn declare(app: *Self, ui: *Ui) void {
            const followed = app.state.follow(ui.environment());
            if (followed.resolved) app.resolves += 1;
            if (followed.pass_on) |change| app.passed_on = change;
            const appearance = zui_appearance.of(Widgets{ .skin = .{ .tokens = &app.state.tokens } });
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(16), .child_gap = 8 } });
            defer ui.close();
            const changed = switch (shape) {
                .alone => appearance.setting(ui, settingId(settings[0]), settings[0], &app.state),
                .row => appearance.row(ui, settingId(settings[0]), settings[0], &app.state),
                .panel => appearance.panel(ui, panel_id, settings, &app.state),
            };
            if (changed) app.changes += 1;
        }
    };
}

fn followsSystem(comptime which: Setting) bool {
    return zui_design.descriptionOf(which).follows_system != null;
}

fn keyboardStartOf(comptime which: Setting, state: *const AppearanceState) zui.Id {
    const description = comptime zui_design.descriptionOf(which);
    const id = settingId(which);
    return switch (description.kind) {
        .few => segment: {
            const Value = zui_design.ValueOf(which);
            const first_value: usize = @intFromBool(followsSystem(which));
            const shown = state.shown(which) orelse break :segment id.indexedChild("segment", if (followsSystem(which)) 0 else first_value + std.enums.values(Value).len);
            const index = std.mem.indexOfScalar(Value, std.enums.values(Value), shown).?;
            break :segment id.indexedChild("segment", first_value + index);
        },
        .many => id,
        .steps, .range, .on_off => if (followsSystem(which)) id.child("system") else id,
        .color => id.indexedChild("swatch", 0),
    };
}

fn keysChangingFromKeyboardStart(comptime which: Setting) []const zui.Key {
    return switch (zui_design.descriptionOf(which).kind) {
        .few, .steps => &.{.right},
        .many => &.{.down},
        .range, .on_off => if (followsSystem(which)) &.{.space} else &.{.right},
        .color => &.{.space},
    };
}

const Chosen = struct { choices: zui_design.Choices, design: usize };

fn chosenOf(state: *const AppearanceState) Chosen {
    return .{ .choices = state.choices, .design = state.chosen_design };
}

fn expectChangedByKeyboard(comptime shape: Shape, comptime which: Setting, comptime settings: []const Setting) !void {
    const Offered = App(shape, settings);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Offered = .{};
    _ = try driver.frame(&app, Offered.declare, &.{});
    var frame = try driver.frame(&app, Offered.declare, &.{});
    if (frame.rectOf(settingId(which)) == null) {
        std.debug.print("{t} is not declared {t}\n", .{ which, shape });
        return error.SettingNotDeclared;
    }
    const before = chosenOf(&app.state);
    _ = try driver.focus(&app, Offered.declare, keyboardStartOf(which, &app.state));
    _ = try driver.pressKeys(&app, Offered.declare, keysChangingFromKeyboardStart(which));
    frame = try driver.frame(&app, Offered.declare, &.{});
    if (std.meta.eql(before, chosenOf(&app.state)) or app.changes == 0) {
        std.debug.print("{t}, {t}, did not change by keyboard\n", .{ which, shape });
        return error.NotChangedByKeyboard;
    }
    try testing.expect(frame.rectOf(settingId(which)) != null);
}

test "every setting zui_design describes is declared alone, in a row and in a panel, and changed by keyboard" {
    inline for (zui_appearance.all) |which| {
        try expectChangedByKeyboard(.alone, which, &.{which});
        try expectChangedByKeyboard(.row, which, &.{which});
        try expectChangedByKeyboard(.panel, which, zui_appearance.all);
    }
}

const nodeOf = zui_testing.frame_queries.nodeOf;

fn hasText(frame: anytype, content: []const u8) bool {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return true;
    }
    return false;
}

test "after a change of spacing the density and the design read Custom, and choosing a name writes its factors" {
    const Look = App(.panel, &.{ .design, .density, .spacing });
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Look = .{};
    _ = try driver.frame(&app, Look.declare, &.{});
    try testing.expectEqual(@as(?usize, 0), app.state.shown(.design));
    try testing.expectEqual(@as(?zui.design.Density, .comfortable), app.state.shown(.density));

    _ = try driver.focus(&app, Look.declare, settingId(.spacing));
    _ = try driver.pressKeys(&app, Look.declare, &.{.right});
    var frame = try driver.frame(&app, Look.declare, &.{});
    try testing.expectEqual(zui.design.Spacing.airy, app.state.factors().spacing);
    try testing.expectEqual(@as(?zui.design.Density, null), app.state.shown(.density));
    try testing.expectEqual(@as(?usize, null), app.state.shown(.design));
    try testing.expectEqualStrings("Custom", (try nodeOf(frame, settingId(.design))).value.text);
    try testing.expect((try nodeOf(frame, settingId(.density).indexedChild("segment", 3))).state.checked == .checked);
    try testing.expectEqualStrings("Custom", (try nodeOf(frame, settingId(.density).indexedChild("segment", 3))).label);

    _ = try driver.click(&app, Look.declare, settingId(.density).indexedChild("segment", 0));
    try testing.expectEqual(zui.design.Spacing.compact, app.state.factors().spacing);
    try testing.expectEqual(@as(?zui.design.Density, .compact), app.state.shown(.density));
    try testing.expectEqual(@as(?usize, 1), app.state.shown(.design));
    frame = try driver.frame(&app, Look.declare, &.{});
    try testing.expectError(error.NotListed, nodeOf(frame, settingId(.density).indexedChild("segment", 3)));

    _ = try driver.focus(&app, Look.declare, settingId(.design));
    _ = try driver.pressKeys(&app, Look.declare, &.{.up});
    try testing.expectEqual(@as(usize, 0), app.state.chosen_design);
    try testing.expectEqual(@as(?zui.design.Factors, null), app.state.choices.factors);
    try testing.expectEqual(@as(?zui.design.Density, .comfortable), app.state.shown(.density));
}

test "a setting that follows the system shows what the system says, takes a fixed value, and follows again" {
    const Themed = App(.alone, &.{.theme});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Themed = .{};
    var frame = try driver.frame(&app, Themed.declare, &.{.{ .environment = .{ .theme = .dark } }});
    frame = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqualStrings("System (Dark)", (try nodeOf(frame, settingId(.theme).indexedChild("segment", 0))).label);
    try testing.expect((try nodeOf(frame, settingId(.theme).indexedChild("segment", 0))).state.checked == .checked);
    try testing.expectEqual(zui.Environment.Theme.dark, app.state.preferences.?.theme);

    _ = try driver.click(&app, Themed.declare, settingId(.theme).indexedChild("segment", 1));
    frame = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqual(@as(?zui.Environment.Theme, .light), app.state.choices.theme);
    try testing.expectEqual(zui.Environment.Theme.light, app.state.preferences.?.theme);
    try testing.expect((try nodeOf(frame, settingId(.theme).indexedChild("segment", 1))).state.checked == .checked);

    _ = try driver.click(&app, Themed.declare, settingId(.theme).indexedChild("segment", 0));
    try testing.expectEqual(@as(?zui.Environment.Theme, null), app.state.choices.theme);
    frame = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqual(zui.Environment.Theme.dark, app.state.preferences.?.theme);
    frame = try driver.frame(&app, Themed.declare, &.{.{ .environment = .{ .theme = .light } }});
    frame = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqual(zui.Environment.Theme.light, app.state.preferences.?.theme);
    try testing.expectEqualStrings("System (Light)", (try nodeOf(frame, settingId(.theme).indexedChild("segment", 0))).label);
}

test "a chosen degree of reduced motion is passed on to the environment, and null when it follows the system again" {
    const Calm = App(.alone, &.{.reduced_motion});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Calm = .{};
    _ = try driver.frame(&app, Calm.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    try testing.expectEqual(@as(?zui.EnvironmentChange, null), app.passed_on);

    app.state.write(.reduced_motion, .some);
    _ = try driver.frame(&app, Calm.declare, &.{});
    try testing.expectEqual(zui.EnvironmentChange{ .reduced_motion_choice = .some }, app.passed_on.?);
    _ = try driver.frame(&app, Calm.declare, &.{.{ .environment = app.passed_on.? }});
    try testing.expectEqual(zui.ReducedMotion.some, fixture.ui.environment().reducedMotion());
    try testing.expectEqual(zui.ReducedMotion.some, app.state.preferences.?.reduced_motion);

    app.passed_on = null;
    app.state.write(.reduced_motion, null);
    _ = try driver.frame(&app, Calm.declare, &.{});
    try testing.expectEqual(zui.EnvironmentChange{ .reduced_motion_choice = null }, app.passed_on.?);
    _ = try driver.frame(&app, Calm.declare, &.{.{ .environment = app.passed_on.? }});
    try testing.expectEqual(zui.ReducedMotion.all, fixture.ui.environment().reducedMotion());
    try testing.expectEqual(zui.ReducedMotion.all, app.state.preferences.?.reduced_motion);
}

test "the motion style, the duration target and reduced motion are each drawn as a control" {
    const Moving = App(.panel, &.{ .motion_style, .motion_target, .reduced_motion });
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Moving = .{};
    const frame = try fixture.driver.frame(&app, Moving.declare, &.{});
    inline for (.{ .motion_style, .motion_target, .reduced_motion }) |setting| _ = try nodeOf(frame, settingId(setting));
}

const system_text_scale_id = settingId(.text_scale).child("system");

fn labelOf(frame: anytype, element_id: zui.Id) ![]const u8 {
    return (try nodeOf(frame, element_id)).label;
}

test "ticking System disables a slider where it stands and reports the system's value, and unticking gives the user's back" {
    const Scaled = App(.alone, &.{.text_scale});
    const slider = settingId(.text_scale);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Scaled = .{};
    app.state.write(.text_scale, 1.3);
    _ = try driver.frame(&app, Scaled.declare, &.{});
    var frame = try driver.frame(&app, Scaled.declare, &.{});
    try testing.expect(hasText(frame, "130%"));
    try testing.expectEqualStrings("Text scale", try labelOf(frame, slider));

    _ = try driver.click(&app, Scaled.declare, system_text_scale_id);
    frame = try driver.frame(&app, Scaled.declare, &.{});
    try testing.expectEqual(1, app.state.preferences.?.text_scale);
    const following = try nodeOf(frame, slider);
    try testing.expect(following.state.disabled);
    try testing.expectApproxEqAbs(1.3, following.value.range.value, 0.0001);
    try testing.expectEqualStrings("Text scale, System (100%)", following.label);
    try testing.expect(hasText(frame, "100%"));
    try testing.expect(!hasText(frame, "130%"));

    _ = try driver.click(&app, Scaled.declare, system_text_scale_id);
    frame = try driver.frame(&app, Scaled.declare, &.{});
    try testing.expectEqual(@as(?f32, 1.3), app.state.choices.text_scale);
    try testing.expectEqual(1.3, app.state.preferences.?.text_scale);
    try testing.expect(!(try nodeOf(frame, slider)).state.disabled);
    try testing.expect(hasText(frame, "130%"));
}

test "keys, drags and accessibility actions on a slider that System overrides change nothing" {
    const Scaled = App(.alone, &.{.text_scale});
    const slider = settingId(.text_scale);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Scaled = .{};
    app.state.write(.text_scale, 1.3);
    app.state.write(.text_scale, null);
    _ = try driver.frame(&app, Scaled.declare, &.{});
    _ = try driver.frame(&app, Scaled.declare, &.{});
    const before = app.state.choices;
    _ = try driver.focus(&app, Scaled.declare, slider);
    _ = try driver.pressKeys(&app, Scaled.declare, &.{ .right, .left, .page_up, .home, .end });
    _ = try driver.drag(&app, Scaled.declare, slider, .{ 0.5, 0.5 }, .{ 0.9, 0.5 });
    _ = try driver.click(&app, Scaled.declare, slider);
    const frame = try driver.frame(&app, Scaled.declare, &.{});
    try testing.expectEqual(before, app.state.choices);
    try testing.expectEqual(0, app.changes);
    try testing.expectEqual(0, (try nodeOf(frame, slider)).actions.count());
}

test "a user who never set a value sees the slider at the system's, and unticking System keeps it" {
    const Scaled = App(.alone, &.{.text_scale});
    const slider = settingId(.text_scale);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Scaled = .{};
    _ = try driver.frame(&app, Scaled.declare, &.{.{ .environment = .{ .text_scale = 1.5 } }});
    const frame = try driver.frame(&app, Scaled.declare, &.{});
    try testing.expectEqualStrings("System (150%)", try labelOf(frame, system_text_scale_id));
    try testing.expectEqual(1.5, (try nodeOf(frame, slider)).value.range.value);
    try testing.expect((try nodeOf(frame, slider)).state.disabled);
    try testing.expect(hasText(frame, "150%"));

    _ = try driver.click(&app, Scaled.declare, system_text_scale_id);
    _ = try driver.frame(&app, Scaled.declare, &.{.{ .environment = .{ .text_scale = 1 } }});
    try testing.expectEqual(@as(?f32, 1.5), app.state.choices.text_scale);
    _ = try driver.focus(&app, Scaled.declare, slider);
    _ = try driver.pressKeys(&app, Scaled.declare, &.{.right});
    try testing.expectApproxEqAbs(1.55, app.state.choices.text_scale.?, 0.001);
}

test "a value kept while following the system survives being saved and read back" {
    const Scaled = App(.alone, &.{.text_scale});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var saved: AppearanceState = .{ .designs = &offered_designs };
    saved.write(.text_scale, 1.3);
    saved.write(.text_scale, null);
    var bytes: [2048]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&bytes);
    try std.zon.stringify.serialize(saved.choices, .{}, &writer);
    try writer.writeByte(0);
    const source = writer.buffered();

    var app: Scaled = .{};
    app.state.choices = try std.zon.parse.fromSlice(zui_design.Choices, testing.allocator, source[0 .. source.len - 1 :0], null, .{});
    try testing.expectEqual(saved.choices, app.state.choices);
    _ = try driver.frame(&app, Scaled.declare, &.{});
    try testing.expectEqual(1, app.state.preferences.?.text_scale);
    _ = try driver.click(&app, Scaled.declare, system_text_scale_id);
    try testing.expectEqual(@as(?f32, 1.3), app.state.choices.text_scale);
}

test "ticking System moves neither a slider, its thumb nor its row, at each scale, mirrored and at larger text" {
    const Ranges = App(.panel, &.{ .contrast, .transparency, .text_scale });
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for ([_]f32{ 1, 2 }) |text_scale| for ([_]f32{ narrow_window_width, 1200 }) |width| {
        errdefer std.debug.print("scale {d}, {t}, text {d}, {d} wide\n", .{ scale, direction, text_scale, width });
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        driver.scale = .{ scale, scale };
        driver.viewport = .{ width, 1200 };
        var app: Ranges = .{};
        app.state.write(.contrast, 0.3);
        app.state.write(.transparency, 0.3);
        app.state.write(.text_scale, text_scale);
        const settings = .{ .contrast, .transparency, .text_scale };
        var before: [settings.len][3]zui.Rect = undefined;
        var frame = try settleFrames(&fixture, &app, Ranges.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } }, .{ .environment = .{ .text_scale = text_scale } } });
        inline for (settings, &before) |which, *rects| rects.* = rectsOfSlider(frame, which);
        inline for (settings) |which| _ = try driver.click(&app, Ranges.declare, settingId(which).child("system"));
        frame = try settleFrames(&fixture, &app, Ranges.declare, &.{});
        inline for (settings, before) |which, rects| {
            try testing.expectEqual(null, app.state.shown(which));
            try testing.expectEqual(rects, rectsOfSlider(frame, which));
        }
    };
}

fn rectsOfSlider(frame: anytype, comptime which: Setting) [3]zui.Rect {
    const id = settingId(which);
    return .{ frame.rectOf(id).?, frame.rectOf(id.child("thumb")).?, frame.rectOf(id.child("row")).? };
}

test "contrast is at the system's end until the user unticks System and turns it, and follows the system again when set back" {
    const Contrasted = App(.alone, &.{.contrast});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Contrasted = .{};
    _ = try driver.frame(&app, Contrasted.declare, &.{.{ .environment = .{ .contrast = .high } }});
    var frame = try driver.frame(&app, Contrasted.declare, &.{});
    try testing.expectEqualStrings("System (100%)", (try nodeOf(frame, settingId(.contrast).child("system"))).label);
    try testing.expectEqual(@as(f32, 1), app.state.preferences.?.contrast);
    _ = try driver.click(&app, Contrasted.declare, settingId(.contrast).child("system"));
    _ = try driver.focus(&app, Contrasted.declare, settingId(.contrast));
    _ = try driver.pressKeys(&app, Contrasted.declare, &.{.left});
    const turned_down = app.state.choices.contrast.?;
    try testing.expect(turned_down < 1 and turned_down > 0.9);
    _ = try driver.frame(&app, Contrasted.declare, &.{.{ .environment = .{ .contrast = .normal } }});
    frame = try driver.frame(&app, Contrasted.declare, &.{});
    try testing.expectEqual(turned_down, app.state.preferences.?.contrast);
    _ = try driver.click(&app, Contrasted.declare, settingId(.contrast).child("system"));
    _ = try driver.frame(&app, Contrasted.declare, &.{});
    try testing.expectEqual(@as(?f32, null), app.state.choices.contrast);
    try testing.expectEqual(@as(?f32, turned_down), app.state.choices.kept.contrast);
    try testing.expectEqual(@as(f32, 0), app.state.preferences.?.contrast);
}

test "a color takes a swatch, a color from its picker, and the system's again" {
    const Accented = App(.alone, &.{.accent});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Accented = .{};
    const system_accent: zui.Color = .{ .r = 0x20, .g = 0x60, .b = 0xa0, .a = 255 };
    _ = try driver.frame(&app, Accented.declare, &.{.{ .environment = .{ .accent = system_accent } }});
    var frame = try driver.frame(&app, Accented.declare, &.{});
    try testing.expect(hasText(frame, "System (#2060a0)"));

    _ = try driver.click(&app, Accented.declare, settingId(.accent).indexedChild("swatch", 2));
    try testing.expectEqual(zui_appearance.default_accent_swatches[2], app.state.factors().accent.?);
    frame = try driver.frame(&app, Accented.declare, &.{});
    try testing.expect((try nodeOf(frame, settingId(.accent).indexedChild("swatch", 2))).state.selected);

    _ = try driver.click(&app, Accented.declare, settingId(.accent).child("more"));
    frame = try driver.frame(&app, Accented.declare, &.{});
    try testing.expect(fixture.ui.focused(settingId(.accent).child("picker").child("hue")));
    _ = try driver.pressKeys(&app, Accented.declare, &.{.right});
    try testing.expect(!app.state.factors().accent.?.eql(zui_appearance.default_accent_swatches[2]));

    _ = try driver.pressKeys(&app, Accented.declare, &.{.escape});
    _ = try driver.click(&app, Accented.declare, settingId(.accent).child("system"));
    try testing.expectEqual(@as(?zui.Color, null), app.state.factors().accent);
    frame = try driver.frame(&app, Accented.declare, &.{});
    try testing.expectEqual(system_accent, app.state.preferences.?.system_accent.?);
}

test "a page takes a swatch, the theme shows the side it makes, and the design's own or a theme returns the design's page" {
    const Paged = App(.panel, &.{ .theme, .page });
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Paged = .{};
    _ = try driver.frame(&app, Paged.declare, &.{.{ .environment = .{ .theme = .light } }});
    var frame = try driver.frame(&app, Paged.declare, &.{});
    try testing.expect(hasText(frame, "Design's own"));
    try testing.expectEqual(app.state.designPage(), app.state.tokens.colors.get(.idle).get(.background));

    const dark_swatch = 3;
    const dark_page = zui_appearance.default_page_swatches[dark_swatch];
    _ = try driver.click(&app, Paged.declare, settingId(.page).indexedChild("swatch", dark_swatch));
    frame = try driver.frame(&app, Paged.declare, &.{});
    try testing.expectEqual(@as(?zui.Color, dark_page), app.state.choices.page);
    try testing.expectEqual(dark_page, app.state.tokens.colors.get(.idle).get(.background));
    try testing.expectEqual(zui.Environment.Theme.dark, app.state.preferences.?.theme);
    try testing.expectEqual(@as(?zui.Environment.Theme, .dark), app.state.shown(.theme));
    try testing.expect((try nodeOf(frame, settingId(.theme).indexedChild("segment", 2))).state.checked == .checked);

    _ = try driver.click(&app, Paged.declare, settingId(.page).child("own"));
    frame = try driver.frame(&app, Paged.declare, &.{});
    try testing.expectEqual(@as(?zui.Color, null), app.state.choices.page);
    try testing.expectEqual(zui.Environment.Theme.light, app.state.preferences.?.theme);

    _ = try driver.click(&app, Paged.declare, settingId(.page).indexedChild("swatch", dark_swatch));
    _ = try driver.click(&app, Paged.declare, settingId(.theme).indexedChild("segment", 0));
    frame = try driver.frame(&app, Paged.declare, &.{});
    try testing.expectEqual(@as(?zui.Color, null), app.state.choices.page);
    try testing.expectEqual(@as(?zui.Environment.Theme, null), app.state.choices.theme);
    try testing.expectEqual(app.state.designPage(), app.state.tokens.colors.get(.idle).get(.background));
}

test "the face offers only the faces given a typeface, and the one shown" {
    const Faced = App(.alone, &.{.face});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Faced = .{};
    var only_monospace: zui.design.Typefaces = .initFill(null);
    only_monospace.set(.monospace, .{});
    app.state.typefaces = &only_monospace;
    var frame = try driver.frame(&app, Faced.declare, &.{});
    try testing.expectEqualStrings("The app's own", (try nodeOf(frame, settingId(.face).indexedChild("segment", 0))).label);
    try testing.expectEqualStrings("Monospace", (try nodeOf(frame, settingId(.face).indexedChild("segment", 1))).label);
    try testing.expectError(error.NotListed, nodeOf(frame, settingId(.face).indexedChild("segment", 2)));
    app.state.write(.face, .comic_neue);
    frame = try driver.frame(&app, Faced.declare, &.{});
    try testing.expectEqualStrings("Comic Neue", (try nodeOf(frame, settingId(.face).indexedChild("segment", 2))).label);
    try testing.expect((try nodeOf(frame, settingId(.face).indexedChild("segment", 2))).state.checked == .checked);
    app.state.typefaces = null;
    app.state.write(.face, .application);
    frame = try driver.frame(&app, Faced.declare, &.{});
    try testing.expectError(error.NotListed, nodeOf(frame, settingId(.face).indexedChild("segment", 1)));
}

test "a panel of three settings declares those three and no other, in zui's order" {
    const listed = [_]Setting{ .theme, .accent, .spacing };
    const Three = App(.panel, &listed);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Three = .{};
    _ = try fixture.driver.frame(&app, Three.declare, &.{});
    const frame = try fixture.driver.frame(&app, Three.declare, &.{});
    inline for (zui_appearance.all) |which| {
        const is_listed = std.mem.indexOfScalar(Setting, &listed, which) != null;
        try testing.expectEqual(is_listed, frame.rectOf(settingId(which)) != null);
    }
    try testing.expect(frame.rectOf(settingId(.theme)).?.y < frame.rectOf(settingId(.accent)).?.y);
    try testing.expect(frame.rectOf(settingId(.accent)).?.y < frame.rectOf(settingId(.spacing)).?.y);
    try testing.expectEqualStrings("Color and theme", (try nodeOf(frame, panel_id.child("color_and_theme"))).label);
    try testing.expectEqualStrings("Size, spacing and shape", (try nodeOf(frame, panel_id.child("size_spacing_and_shape"))).label);
    try testing.expectError(error.NotListed, nodeOf(frame, panel_id.child("text_and_layout")));
}

test "a panel of every setting draws the five groups in order, each setting inside its group's box" {
    const Everything = App(.panel, zui_appearance.all);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.driver.viewport = .{ 960, 3000 };
    var app: Everything = .{};
    const frame = try settleFrames(&fixture, &app, Everything.declare, &.{});
    const titles = [_][]const u8{ "Presets", "Color and theme", "Size, spacing and shape", "Text and layout", "Animation, motion and performance" };
    var above: f32 = 0;
    inline for (comptime std.enums.values(zui_design.SettingGroup), titles) |group, title| {
        const group_id = panel_id.child(@tagName(group));
        const box = frame.rectOf(group_id).?;
        try testing.expectEqualStrings(title, (try nodeOf(frame, group_id)).label);
        try testing.expect(box.y >= above);
        above = box.y + box.height;
        inline for (zui_appearance.all) |which| {
            const row = frame.rectOf(settingId(which).child("row")).?;
            const inside = row.y >= box.y and row.y + row.height <= box.y + box.height;
            try testing.expectEqual(zui_design.descriptionOf(which).group == group, inside);
        }
    }
}

test "rows an application declares in an open group sit in its box under the settings, and a reset takes the settings back" {
    const Editor = struct {
        const line_numbers: zui.Id = .of("line_numbers");

        state: AppearanceState = .{ .designs = &offered_designs },
        line_numbers_shown: bool = false,
        changes: usize = 0,

        fn declare(app: *@This(), ui: *Ui) void {
            _ = app.state.follow(ui.environment());
            const widgets: Widgets = .{ .skin = .{ .tokens = &app.state.tokens } };
            const appearance = zui_appearance.of(widgets);
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both } });
            defer ui.close();
            const text = appearance.openGroup(ui, panel_id, .text_and_layout, &app.state);
            widgets.labeledRowWith(ui, "Line numbers", .{ .divider_above = true });
            _ = widgets.toggle(ui, line_numbers, "", &app.line_numbers_shown, .{ .label = "Line numbers" });
            ui.close();
            text.end(ui);
            if (text.changed) app.changes += 1;
            if (appearance.resetButton(ui, panel_id, zui_appearance.text_and_layout, &app.state)) app.changes += 1;
        }
    };
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Editor = .{};
    app.state.write(.text_scale, 1.25);
    var frame = try settleFrames(&fixture, &app, Editor.declare, &.{});
    const box = frame.rectOf(panel_id.child("text_and_layout")).?;
    const own = frame.rectOf(Editor.line_numbers).?;
    const last_setting = frame.rectOf(settingId(zui_appearance.text_and_layout[zui_appearance.text_and_layout.len - 1])).?;
    try testing.expect(own.y >= last_setting.y + last_setting.height);
    try testing.expect(own.y + own.height <= box.y + box.height);

    _ = try driver.click(&app, Editor.declare, Editor.line_numbers);
    try testing.expect(app.line_numbers_shown);
    try testing.expectEqual(0, app.changes);
    _ = try driver.click(&app, Editor.declare, panel_id.child("reset"));
    try testing.expectEqual(1, app.changes);
    try testing.expectEqual(zui_design.Choices{}, app.state.choices);
    try testing.expect(app.line_numbers_shown);
    frame = try driver.frame(&app, Editor.declare, &.{});
    try testing.expect((try nodeOf(frame, panel_id.child("reset"))).state.disabled);
}

test "a panel's reset writes each listed setting back, and leaves the others" {
    const Reset = App(.panel, &.{ .spacing, .theme });
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Reset = .{};
    var frame = try driver.frame(&app, Reset.declare, &.{});
    try testing.expect((try nodeOf(frame, panel_id.child("reset"))).state.disabled);
    zui_design.choose(&app.state.choices, app.state.presets(), .spacing, .roomy);
    zui_design.choose(&app.state.choices, app.state.presets(), .face, .monospace);
    zui_design.choose(&app.state.choices, app.state.presets(), .theme, .dark);
    zui_design.choose(&app.state.choices, app.state.presets(), .contrast, 1);
    frame = try driver.frame(&app, Reset.declare, &.{});
    try testing.expect(!(try nodeOf(frame, panel_id.child("reset"))).state.disabled);
    _ = try driver.click(&app, Reset.declare, panel_id.child("reset"));
    try testing.expectEqual(zui.design.Spacing.comfortable, app.state.factors().spacing);
    try testing.expectEqual(zui.design.Face.monospace, app.state.factors().face);
    try testing.expectEqual(@as(?zui.Environment.Theme, null), app.state.choices.theme);
    try testing.expectEqual(@as(?f32, 1), app.state.choices.contrast);
}

test "follow resolves the tokens only when the choices, the environment or the design change" {
    const Themed = App(.alone, &.{.theme});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Themed = .{};
    _ = try driver.frame(&app, Themed.declare, &.{});
    _ = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqual(1, app.resolves);
    _ = try driver.frame(&app, Themed.declare, &.{.{ .environment = .{ .theme = .dark } }});
    try testing.expectEqual(2, app.resolves);
    var expected: Tokens = .{};
    _ = zui_design.resolve(zui_design.default, .{ .theme = .dark }, &expected);
    try testing.expectEqual(expected.colors.get(.idle).get(.surface), app.state.tokens.colors.get(.idle).get(.surface));
    app.state.chooseDesign(1);
    _ = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqual(3, app.resolves);
    try testing.expectEqual(compact_design.spacing.get(.compact).control_heights.get(.medium), app.state.tokens.control_heights.get(.medium));
    app.state.beneath_chrome = .{ .darkest = .rgb(0x121212), .lightest = .rgb(0x372c55) };
    _ = try driver.frame(&app, Themed.declare, &.{});
    _ = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqual(4, app.resolves);
}

test "a change of typefaces alone resolves the tokens again" {
    const Themed = App(.alone, &.{.face});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Themed = .{};
    const first: zui.design.Typefaces = .initFill(@as(?zui.design.Typeface, .{ .fonts = .{ .regular = 1, .strong = 1, .monospace = 1 } }));
    const second: zui.design.Typefaces = .initFill(@as(?zui.design.Typeface, .{ .fonts = .{ .regular = 2, .strong = 2, .monospace = 2 } }));
    app.state.typefaces = &first;
    _ = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqual(1, app.resolves);
    try testing.expectEqual(@as(u16, 1), app.state.tokens.text_styles.get(.body).font);
    app.state.typefaces = &second;
    _ = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqual(2, app.resolves);
    try testing.expectEqual(@as(u16, 2), app.state.tokens.text_styles.get(.body).font);
    _ = try driver.frame(&app, Themed.declare, &.{});
    try testing.expectEqual(2, app.resolves);
}

test "an application's words replace the English a field at a time" {
    const Themed = App(.row, &.{.theme});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Themed = .{};
    app.state.words.settings.theme.label = "Thème";
    app.state.words.settings.theme.values.dark = "Sombre";
    app.state.words.system_says = "Système : {}";
    _ = try fixture.driver.frame(&app, Themed.declare, &.{.{ .environment = .{ .theme = .dark } }});
    const frame = try fixture.driver.frame(&app, Themed.declare, &.{});
    try testing.expect(hasText(frame, "Thème"));
    try testing.expectEqualStrings("Système : Sombre", (try nodeOf(frame, settingId(.theme).indexedChild("segment", 0))).label);
    try testing.expectEqualStrings("Sombre", (try nodeOf(frame, settingId(.theme).indexedChild("segment", 2))).label);
}

const group_lists = .{ zui_appearance.presets, zui_appearance.color_and_theme, zui_appearance.size_spacing_and_shape, zui_appearance.text_and_layout, zui_appearance.motion_and_performance };

test "the groups' lists, one after another, are every setting in zui's order" {
    try testing.expectEqualSlices(Setting, std.enums.values(Setting), zui_appearance.all);
    var position: usize = 0;
    inline for (group_lists, comptime std.enums.values(zui_design.SettingGroup)) |settings, group| {
        inline for (settings) |which| {
            try testing.expectEqual(which, zui_appearance.all[position]);
            try testing.expectEqual(group, zui_design.descriptionOf(which).group);
            position += 1;
        }
    }
    try testing.expectEqual(zui_appearance.all.len, position);
}

const page_room = 16;

fn auditGlance(comptime Component: type, permutation: zui_design.Permutation, preview: anytype) !void {
    var resolved: Tokens = .{};
    _ = zui_design.resolve(zui_design.default, permutation.axes.preferences(zui_design.default.factors, .{}), &resolved);
    const skinned: Widgets = .{ .skin = .{ .tokens = &resolved } };
    var events: [zui_design.Axes.environment_change_count]zui.Event = undefined;
    for (permutation.axes.environmentChanges(), &events) |change, *event| event.* = .{ .environment = change };

    const Shown = struct {
        widgets: Widgets,
        preview: @TypeOf(preview),

        fn declare(shown: *@This(), ui: *Ui) void {
            ui.open(.{
                .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(16) },
                .decoration = .{ .background = shown.widgets.skin.tokens.colors.get(.idle).get(.surface) },
            });
            Component.declare(shown.widgets, ui, shown.preview);
            ui.close();
        }
    };
    var shown: Shown = .{ .widgets = skinned, .preview = preview };
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.driver.viewport = .{ 960, 1400 };
    _ = try fixture.driver.frame(&shown, Shown.declare, &events);
    _ = try fixture.driver.frame(&shown, Shown.declare, &.{});
    const frame = try fixture.driver.pressKeys(&shown, Shown.declare, &.{.tab});
    const options: zui_design.AuditOptions = .fromTokens(&resolved, permutation.axes.contrast);
    var room: [page_room]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    for (findings.slice()) |finding| std.debug.print("{s} {d} {any}: element {?d} {any}\n", .{ @typeName(Component), permutation.preview, permutation.axes, finding.element, finding.measured });
    try testing.expectEqual(0, findings.slice().len + findings.dropped);
}

test "every appearance component's glance permutations audit clean" {
    inline for (zui_appearance.previews.all) |Component| {
        const Glance = zui_design.Permutations(Component, .glance);
        for (0..Glance.count) |index| {
            const permutation = Glance.at(index);
            try auditGlance(Component, permutation, Glance.preview(permutation));
        }
    }
}

test "every appearance component audits clean in every scheme" {
    inline for (zui_appearance.previews.all) |Component| {
        const Glance = zui_design.Permutations(Component, .glance);
        for (std.enums.values(zui_design.Scheme)) |scheme| {
            for (0..Glance.preview_count) |preview| {
                const permutation: zui_design.Permutation = .{
                    .axes = .{ .theme = if (scheme == .light or scheme == .light_high_contrast) .light else .dark, .contrast = scheme.environmentContrast() },
                    .preview = @intCast(preview),
                };
                try auditGlance(Component, permutation, Glance.preview(permutation));
            }
        }
    }
}

const narrow_window_width = 360;
const frames_to_settle = 6;

fn expectPanelFitsNarrowWindow(comptime settings: []const Setting, text_scale: f32) !void {
    const Panel = App(.panel, settings);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Panel = .{};
    app.state.design_labels = &.{ "zui", "Compact" };
    fixture.driver.viewport = .{ narrow_window_width, 4000 };
    const frame = try settleFrames(&fixture, &app, Panel.declare, &.{.{ .environment = .{ .text_scale = text_scale } }});
    var sideways: usize = 0;
    for (0..frame.elementCount()) |index| {
        const rect = frame.inspect(@intCast(index)).rect;
        if (rect.x < -0.5 or rect.x + rect.width > narrow_window_width + 0.5) {
            std.debug.print("element {d} at {any} runs past the window at text scale {d}\n", .{ index, rect, text_scale });
            sideways += 1;
        }
    }
    const options: zui_design.AuditOptions = .fromTokensAt(&app.state.tokens, 0);
    var room: [page_room]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    for (findings.slice()) |finding| std.debug.print("text scale {d}: {any}\n", .{ text_scale, finding });
    try testing.expectEqual(0, sideways);
    try testing.expectEqual(0, findings.slice().len + findings.dropped);
}

test "a panel of every setting, and of each group, fits a window 360 units wide at text scales of 1 and 2" {
    inline for (.{zui_appearance.all} ++ group_lists) |settings| {
        for ([_]f32{ 1, 2 }) |text_scale| try expectPanelFitsNarrowWindow(settings, text_scale);
    }
}

test "a panel's reset makes a need follow the system and forgets the value the user had set" {
    const Reset = App(.panel, &.{ .contrast, .transparency, .text_scale });
    const reset = panel_id.child("reset");
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var app: Reset = .{};
    app.state.write(.contrast, 0.5);
    app.state.write(.contrast, null);
    app.state.write(.text_scale, 1.3);
    var frame = try driver.frame(&app, Reset.declare, &.{});
    try testing.expect(!(try nodeOf(frame, reset)).state.disabled);
    _ = try driver.click(&app, Reset.declare, reset);
    try testing.expectEqual(zui_design.Choices{}, app.state.choices);
    frame = try driver.frame(&app, Reset.declare, &.{});
    try testing.expect((try nodeOf(frame, reset)).state.disabled);
}

fn settleFrames(fixture: *Fixture, app: anytype, comptime declare: anytype, events: []const zui.Event) !*const Ui.Frame {
    var frame = try fixture.driver.frame(app, declare, events);
    for (0..frames_to_settle) |_| frame = try fixture.driver.frame(app, declare, &.{});
    return frame;
}

test "a choice too wide beside its label goes under it, then becomes a dropdown, and returns as the room does" {
    const Density = App(.panel, &.{.density});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Density = .{};
    const density_id = settingId(.density);
    const row_id = density_id.child("row");

    fixture.driver.viewport = .{ 1200, 800 };
    var frame = try settleFrames(&fixture, &app, Density.declare, &.{});
    try testing.expect(frame.rectOf(density_id).?.x > frame.rectOf(row_id).?.x + 100);
    try testing.expectEqual(zui.SemanticRole.group, (try nodeOf(frame, density_id)).role);

    fixture.driver.viewport = .{ narrow_window_width, 800 };
    frame = try settleFrames(&fixture, &app, Density.declare, &.{});
    try testing.expectEqual(frame.rectOf(row_id).?.x, frame.rectOf(density_id).?.x);
    try testing.expect(frame.rectOf(density_id).?.y > frame.rectOf(row_id).?.y + 20);
    try testing.expectEqual(zui.SemanticRole.group, (try nodeOf(frame, density_id)).role);

    frame = try settleFrames(&fixture, &app, Density.declare, &.{.{ .environment = .{ .text_scale = 2 } }});
    try testing.expectEqual(zui.SemanticRole.combo_box, (try nodeOf(frame, density_id)).role);

    fixture.driver.viewport = .{ 1200, 800 };
    frame = try settleFrames(&fixture, &app, Density.declare, &.{.{ .environment = .{ .text_scale = 1 } }});
    try testing.expect(frame.rectOf(density_id).?.x > frame.rectOf(row_id).?.x + 100);
    try testing.expectEqual(zui.SemanticRole.group, (try nodeOf(frame, density_id)).role);
}

test "a slider's system checkbox goes above it under its label, and a color's swatches wrap into lines" {
    const Both = App(.panel, &.{ .contrast, .accent });
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Both = .{};
    fixture.driver.viewport = .{ narrow_window_width, 1200 };
    const frame = try settleFrames(&fixture, &app, Both.declare, &.{.{ .environment = .{ .text_scale = 2 } }});
    const checkbox = frame.rectOf(settingId(.contrast).child("system")).?;
    const slider = frame.rectOf(settingId(.contrast)).?;
    try testing.expect(slider.y >= checkbox.y + checkbox.height);
    const first_swatch = frame.rectOf(settingId(.accent).indexedChild("swatch", 0)).?;
    const last_swatch = frame.rectOf(settingId(.accent).indexedChild("swatch", zui_appearance.default_accent_swatches.len - 1)).?;
    try testing.expect(last_swatch.y > first_swatch.y);
}

test "a row judges its room again when the text scale changes, and returns beside once it is back" {
    const Density = App(.panel, &.{.density});
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Density = .{};
    const density_id = settingId(.density);
    const row_id = density_id.child("row");
    fixture.driver.viewport = .{ 600, 800 };

    var frame = try settleFrames(&fixture, &app, Density.declare, &.{.{ .environment = .{ .text_scale = 1 } }});
    const beside_at_first = frame.rectOf(density_id).?.x > frame.rectOf(row_id).?.x + 100;
    try testing.expect(beside_at_first);

    frame = try settleFrames(&fixture, &app, Density.declare, &.{.{ .environment = .{ .text_scale = 2 } }});
    try testing.expect(frame.rectOf(density_id).?.x <= frame.rectOf(row_id).?.x + 100);

    frame = try settleFrames(&fixture, &app, Density.declare, &.{.{ .environment = .{ .text_scale = 1 } }});
    try testing.expect(frame.rectOf(density_id).?.x > frame.rectOf(row_id).?.x + 100);
}

test "a settled narrow panel asks for no more frames" {
    const Everything = App(.panel, zui_appearance.all);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Everything = .{};
    app.state.design_labels = &.{ "zui", "Compact" };
    fixture.driver.viewport = .{ narrow_window_width, 4000 };
    _ = try settleFrames(&fixture, &app, Everything.declare, &.{ .{ .environment = .{ .text_scale = 2 } }, .{ .environment = .{ .reduced_motion = true } } });
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
}

test "a slider being dragged stays where it is while its changes alter the row's inputs, and the panel settles after the release" {
    const Everything = App(.panel, zui_appearance.all);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Everything = .{};
    app.state.design_labels = &.{ "zui", "Compact" };
    const driver = &fixture.driver;
    driver.viewport = .{ narrow_window_width, 4000 };
    app.state.write(.text_scale, 1);
    var frame = try settleFrames(&fixture, &app, Everything.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    const slider_id = settingId(.text_scale);
    const slider_before = frame.rectOf(slider_id).?;
    const thumb = frame.rectOf(slider_id.child("thumb")).?;
    const row_before = frame.rectOf(slider_id.child("row")).?;
    try testing.expect(slider_before.x == row_before.x);

    const steps = 5;
    const step_distance = 10;
    var pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ thumb.x + thumb.width / 2, thumb.y + thumb.height / 2 }, .at = driver.now };
    _ = try driver.frame(&app, Everything.declare, &.{.{ .pointer_move = .{ .pointer = pointer } }});
    pointer.buttons = .of(&.{.primary});
    _ = try driver.frame(&app, Everything.declare, &.{.{ .pointer_down = .{ .pointer = pointer } }});
    var last_scale: f32 = app.state.choices.text_scale orelse 1;
    for (0..steps) |_| {
        pointer.position[0] += step_distance;
        _ = try driver.frame(&app, Everything.declare, &.{.{ .pointer_move = .{ .pointer = pointer } }});
        frame = try driver.frame(&app, Everything.declare, &.{.{ .pointer_move = .{ .pointer = pointer } }});
        const dragged = frame.rectOf(slider_id).?;
        try testing.expectEqual(slider_before.x, dragged.x);
        try testing.expectEqual(frame.rectOf(slider_id.child("row")).?.x, dragged.x);
        const scale = app.state.choices.text_scale orelse return error.ValueNotChosen;
        try testing.expect(scale > last_scale);
        last_scale = scale;
    }
    pointer.buttons = .{};
    _ = try driver.frame(&app, Everything.declare, &.{.{ .pointer_up = .{ .pointer = pointer } }});
    for (0..frames_to_settle) |_| frame = try driver.frame(&app, Everything.declare, &.{});

    const options: zui_design.AuditOptions = .fromTokensAt(&app.state.tokens, 0);
    var room: [page_room]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    for (findings.slice()) |finding| std.debug.print("{any}\n", .{finding});
    try testing.expectEqual(0, findings.slice().len + findings.dropped);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
}

test "a color's picker opens in its first frame where it stays, at each edge of the window, in both directions and at text scales 1 and 2" {
    const Edged = struct {
        state: AppearanceState = .{ .designs = &offered_designs, .typefaces = &every_typeface },
        at: zui.Alignment2,

        fn declare(app: *@This(), ui: *Ui) void {
            _ = app.state.follow(ui.environment());
            const appearance = zui_appearance.of(Widgets{ .skin = .{ .tokens = &app.state.tokens } });
            ui.open(.{ .layout = .{ .sizing = .grow_both, .child_alignment = app.at } });
            _ = appearance.setting(ui, settingId(.accent), .accent, &app.state);
            ui.close();
        }
    };
    for ([_]f32{ 1, 2 }) |text_scale| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for (std.enums.values(zui.Alignment)) |across| for (std.enums.values(zui.Alignment)) |down| {
        errdefer std.debug.print("{d} {t} {t} {t}\n", .{ text_scale, direction, across, down });
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        var app: Edged = .{ .at = .{ .x = across, .y = down } };
        _ = try driver.frame(&app, Edged.declare, &.{ .{ .environment = .{ .reduced_motion = true } }, .{ .environment = .{ .direction = direction } }, .{ .environment = .{ .text_scale = text_scale } } });
        for (0..2) |_| _ = try driver.frame(&app, Edged.declare, &.{});
        const panel = settingId(.accent).child("popover").child("panel");
        const opened = (try driver.click(&app, Edged.declare, settingId(.accent).child("more"))).rectOf(panel) orelse return error.NotOpened;
        for (0..3) |_| try testing.expectEqual(opened, (try driver.frame(&app, Edged.declare, &.{})).rectOf(panel).?);
    };
}

const motion_settings = [_]Setting{ .motion_style, .motion_target, .reduced_motion };
const sample_id = panel_id.child("motion_sample");
const sample_track_id = sample_id.child("track");
const sample_mark_id = sample_id.child("mark");
const animations_are_off = "Stopped.";

test "no option of a motion setting reads None, and each label is pinned to its value" {
    const words: zui_appearance.Words = .{};
    inline for (.{ .motion_style, .motion_target, .reduced_motion }) |which| {
        inline for (@typeInfo(zui_design.ValueOf(which)).@"enum".fields) |tag| {
            try testing.expect(!std.mem.eql(u8, "None", @field(@field(words.settings, @tagName(which)).values, tag.name)));
        }
    }
    try testing.expectEqualStrings("Animation style", words.settings.motion_style.label);
    try testing.expectEqualStrings("Instant", words.settings.motion_style.values.none);
    try testing.expectEqualStrings("Smooth", words.settings.motion_style.values.smooth);
    try testing.expectEqualStrings("Bouncy", words.settings.motion_style.values.bouncy);
    try testing.expectEqualStrings("Animations", words.settings.reduced_motion.label);
    try testing.expectEqualStrings("All", words.settings.reduced_motion.values.none);
    try testing.expectEqualStrings("No slow ones", words.settings.reduced_motion.values.some);
    try testing.expectEqualStrings("Quick ones only", words.settings.reduced_motion.values.most);
    try testing.expectEqualStrings("Off", words.settings.reduced_motion.values.all);
    try testing.expectEqualStrings("Fastest", words.settings.motion_target.values.fastest);
    try testing.expectEqualStrings("Animations are off.", words.animations_are_off);
}

test "following the system reads the system's degree of animations in the same words" {
    const Calm = App(.row, &.{.reduced_motion});
    for ([_]bool{ false, true }, [_][]const u8{ "System (All)", "System (Off)" }) |reduced, expected| {
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        var app: Calm = .{};
        _ = try fixture.driver.frame(&app, Calm.declare, &.{.{ .environment = .{ .reduced_motion = reduced } }});
        try testing.expect(hasText(try fixture.driver.frame(&app, Calm.declare, &.{}), expected));
    }
}

fn countTextsEndingWith(frame: anytype, suffix: []const u8) usize {
    var count: usize = 0;
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.endsWith(u8, command.payload.text.content, suffix)) count += 1;
    }
    return count;
}

test "the animation style and speed are disabled, with their reason, while animations are off by the user or by the system" {
    const Moving = App(.panel, &motion_settings);
    const Case = struct { system_reduces: bool, chosen: ?zui.ReducedMotion, off: bool };
    const cases = [_]Case{
        .{ .system_reduces = false, .chosen = null, .off = false },
        .{ .system_reduces = true, .chosen = null, .off = true },
        .{ .system_reduces = false, .chosen = .all, .off = true },
        .{ .system_reduces = true, .chosen = .all, .off = true },
        .{ .system_reduces = true, .chosen = .none, .off = false },
        .{ .system_reduces = true, .chosen = .some, .off = false },
        .{ .system_reduces = false, .chosen = .most, .off = false },
    };
    for (cases) |case| {
        errdefer std.debug.print("{any}\n", .{case});
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.driver.viewport = .{ 960, 1200 };
        var app: Moving = .{};
        app.state.words.animations_are_off = animations_are_off;
        app.state.write(.reduced_motion, case.chosen);
        const frame = try settleFrames(&fixture, &app, Moving.declare, &.{.{ .environment = .{ .reduced_motion = case.system_reduces } }});
        try testing.expectEqual(case.off, (try nodeOf(frame, settingId(.motion_style))).state.disabled);
        try testing.expectEqual(case.off, (try nodeOf(frame, settingId(.motion_target))).state.disabled);
        try testing.expect(!(try nodeOf(frame, settingId(.reduced_motion))).state.disabled);
        const style_and_speed_and_sample: usize = if (case.off) 3 else 0;
        try testing.expectEqual(style_and_speed_and_sample, countTextsEndingWith(frame, animations_are_off));
    }
}

test "the animation style and speed are disabled the frame the user chooses off, and enabled the frame they choose again" {
    const Moving = App(.panel, &motion_settings);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: Moving = .{};
    fixture.driver.viewport = .{ 960, 1200 };
    var frame = try settleFrames(&fixture, &app, Moving.declare, &.{});
    try testing.expect(!(try nodeOf(frame, settingId(.motion_style))).state.disabled);
    app.state.write(.reduced_motion, .all);
    frame = try fixture.driver.frame(&app, Moving.declare, &.{});
    try testing.expect((try nodeOf(frame, settingId(.motion_style))).state.disabled);
    try testing.expect((try nodeOf(frame, settingId(.motion_target))).state.disabled);
    app.state.write(.reduced_motion, .some);
    frame = try fixture.driver.frame(&app, Moving.declare, &.{});
    try testing.expect(!(try nodeOf(frame, settingId(.motion_style))).state.disabled);
    try testing.expect(!(try nodeOf(frame, settingId(.motion_target))).state.disabled);
}

const most_frames_to_rest = 240;

fn framesUntilRest(fixture: *Fixture, app: anytype, comptime declare: anytype) !usize {
    for (0..most_frames_to_rest) |frames| {
        if (fixture.ui.nextFrame() == .on_event) return frames;
        _ = try fixture.driver.frame(app, declare, &.{});
    }
    return error.NeverRests;
}

const SampleRects = struct { track: zui.Rect, mark: zui.Rect };

fn sampleRects(frame: anytype) SampleRects {
    return .{ .track = frame.rectOf(sample_track_id).?, .mark = frame.rectOf(sample_mark_id).? };
}

fn expectAtStart(rects: SampleRects, direction: zui.ReadingDirection) !void {
    const start_gap = if (direction == .left_to_right) rects.mark.x - rects.track.x else rects.track.x + rects.track.width - rects.mark.x - rects.mark.width;
    const far_gap = if (direction == .left_to_right) rects.track.x + rects.track.width - rects.mark.x - rects.mark.width else rects.mark.x - rects.track.x;
    try testing.expect(start_gap >= 0);
    try testing.expect(far_gap > start_gap + rects.mark.width);
}

fn expectAtFarEnd(rects: SampleRects, direction: zui.ReadingDirection) !void {
    const near_gap = if (direction == .left_to_right) rects.mark.x - rects.track.x else rects.track.x + rects.track.width - rects.mark.x - rects.mark.width;
    const far_gap = if (direction == .left_to_right) rects.track.x + rects.track.width - rects.mark.x - rects.mark.width else rects.mark.x - rects.track.x;
    try testing.expect(far_gap >= 0);
    try testing.expect(near_gap > far_gap + rects.mark.width);
}

test "the sample's mark crosses its track when pressed or when a motion setting changes, and rests asking for no frame" {
    const Moving = App(.panel, &motion_settings);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    driver.viewport = .{ 960, 1200 };
    var app: Moving = .{};
    var frame = try settleFrames(&fixture, &app, Moving.declare, &.{});
    const start = sampleRects(frame);
    try expectAtStart(start, .left_to_right);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    frame = try driver.click(&app, Moving.declare, sample_track_id);
    try testing.expect(fixture.ui.nextFrame() != .on_event);
    const crossing = try framesUntilRest(&fixture, &app, Moving.declare);
    try testing.expect(crossing > 3);
    frame = try driver.frame(&app, Moving.declare, &.{});
    try expectAtFarEnd(sampleRects(frame), .left_to_right);
    try testing.expectEqual(start.mark.y, sampleRects(frame).mark.y);

    app.state.write(.motion_target, .slowest);
    frame = try driver.frame(&app, Moving.declare, &.{});
    try testing.expect(fixture.ui.nextFrame() != .on_event);
    _ = try framesUntilRest(&fixture, &app, Moving.declare);
    try expectAtStart(sampleRects(try driver.frame(&app, Moving.declare, &.{})), .left_to_right);

    app.state.write(.motion_style, .bouncy);
    _ = try driver.frame(&app, Moving.declare, &.{});
    try testing.expect(fixture.ui.nextFrame() != .on_event);
    _ = try framesUntilRest(&fixture, &app, Moving.declare);
    try expectAtFarEnd(sampleRects(try driver.frame(&app, Moving.declare, &.{})), .left_to_right);
}

test "the sample lands at once where the style is instant or the degree drops its pace, and holds at the start while animations are off" {
    const Moving = App(.panel, &motion_settings);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    driver.viewport = .{ 960, 1200 };
    var app: Moving = .{};
    var frame = try settleFrames(&fixture, &app, Moving.declare, &.{});

    app.state.write(.motion_style, .none);
    frame = try driver.frame(&app, Moving.declare, &.{});
    try expectAtFarEnd(sampleRects(frame), .left_to_right);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    app.state.write(.motion_style, .smooth);
    _ = try settleFrames(&fixture, &app, Moving.declare, &.{});
    try expectAtStart(sampleRects(frame), .left_to_right);
    app.state.write(.reduced_motion, .most);
    frame = try driver.frame(&app, Moving.declare, &.{});
    try expectAtFarEnd(sampleRects(frame), .left_to_right);
    _ = try framesUntilRest(&fixture, &app, Moving.declare);
    frame = try driver.click(&app, Moving.declare, sample_track_id);
    try expectAtStart(sampleRects(frame), .left_to_right);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    app.state.write(.reduced_motion, .all);
    frame = try driver.frame(&app, Moving.declare, &.{});
    try expectAtStart(sampleRects(frame), .left_to_right);
    _ = try framesUntilRest(&fixture, &app, Moving.declare);
    frame = try driver.click(&app, Moving.declare, sample_track_id);
    try expectAtStart(sampleRects(frame), .left_to_right);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
    app.state.write(.motion_style, .bouncy);
    frame = try settleFrames(&fixture, &app, Moving.declare, &.{});
    try expectAtStart(sampleRects(frame), .left_to_right);
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    app.state.write(.reduced_motion, .some);
    _ = try driver.frame(&app, Moving.declare, &.{});
    try testing.expect(fixture.ui.nextFrame() != .on_event);
    _ = try framesUntilRest(&fixture, &app, Moving.declare);
    try expectAtFarEnd(sampleRects(try driver.frame(&app, Moving.declare, &.{})), .left_to_right);
}

test "the sample is decorative to assistive technology, and its track takes no pointer while animations are off" {
    const Moving = App(.panel, &motion_settings);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.driver.viewport = .{ 960, 1200 };
    var app: Moving = .{};
    var frame = try settleFrames(&fixture, &app, Moving.declare, &.{});
    try testing.expectError(error.NotListed, nodeOf(frame, sample_track_id));
    try testing.expectError(error.NotListed, nodeOf(frame, sample_mark_id));
    try testing.expectError(error.NotListed, nodeOf(frame, sample_id));
    try testing.expect(frame.rectOf(sample_id.child("row")) != null);
    frame = try settleFrames(&fixture, &app, Moving.declare, &.{.{ .environment = .{ .reduced_motion = true } }});
    try testing.expectError(error.NotListed, nodeOf(frame, sample_track_id));
}

test "the sample sits in the group's box under its settings, whether a panel or an open group draws it, and not beside a lone row" {
    const Moving = App(.panel, &motion_settings);
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.driver.viewport = .{ 960, 1200 };
    var app: Moving = .{};
    const frame = try settleFrames(&fixture, &app, Moving.declare, &.{});
    const box = frame.rectOf(panel_id.child("motion_and_performance")).?;
    const row = frame.rectOf(sample_id.child("row")).?;
    const last_setting = frame.rectOf(settingId(.reduced_motion).child("row")).?;
    try testing.expect(row.y >= last_setting.y + last_setting.height);
    try testing.expect(row.y + row.height <= box.y + box.height);

    const Opened = struct {
        state: AppearanceState = .{ .designs = &offered_designs },

        fn declare(opened: *@This(), ui: *Ui) void {
            _ = opened.state.follow(ui.environment());
            const widgets: Widgets = .{ .skin = .{ .tokens = &opened.state.tokens } };
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both } });
            defer ui.close();
            const group = zui_appearance.of(widgets).openGroup(ui, panel_id, .motion_and_performance, &opened.state);
            group.end(ui);
        }
    };
    var opened: Opened = .{};
    const opened_frame = try settleFrames(&fixture, &opened, Opened.declare, &.{});
    try testing.expect(opened_frame.rectOf(sample_track_id) != null);

    const Alone = App(.row, &.{.reduced_motion});
    var alone: Alone = .{};
    const alone_frame = try settleFrames(&fixture, &alone, Alone.declare, &.{});
    try testing.expectEqual(null, alone_frame.rectOf(sample_track_id));
}

test "the sample's mark rests the same distance from each end of its track, inside it, at each scale, mirrored and at larger text" {
    const Moving = App(.panel, &motion_settings);
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| for ([_]f32{ 1, 2 }) |text_scale| for ([_]f32{ narrow_window_width, 1200 }) |width| {
        errdefer std.debug.print("scale {d}, {t}, text {d}, {d} wide\n", .{ scale, direction, text_scale, width });
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        const driver = &fixture.driver;
        driver.scale = .{ scale, scale };
        driver.viewport = .{ width, 3000 };
        var app: Moving = .{};
        var frame = try settleFrames(&fixture, &app, Moving.declare, &.{ .{ .environment = .{ .direction = direction } }, .{ .environment = .{ .text_scale = text_scale } } });
        const start = sampleRects(frame);
        _ = try driver.click(&app, Moving.declare, sample_track_id);
        _ = try framesUntilRest(&fixture, &app, Moving.declare);
        frame = try driver.frame(&app, Moving.declare, &.{});
        const far = sampleRects(frame);
        try testing.expectEqual(start.track, far.track);
        try testing.expectEqual(start.mark.width, far.mark.width);
        const tolerance = 0.5 / scale + 0.01;
        const track_end = start.track.x + start.track.width;
        const start_margin = if (direction == .left_to_right) start.mark.x - start.track.x else track_end - start.mark.x - start.mark.width;
        const far_margin = if (direction == .left_to_right) track_end - far.mark.x - far.mark.width else far.mark.x - start.track.x;
        try testing.expectApproxEqAbs(start_margin, far_margin, tolerance);
        try testing.expect(start_margin >= 0);
        try testing.expect(far.mark.y + far.mark.height / 2 - (far.track.y + far.track.height / 2) < tolerance);
        try testing.expect(track_end <= width + 0.5 and start.track.x >= -0.5);
    };
}
