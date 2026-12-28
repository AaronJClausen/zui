const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_widgets = @import("zui_widgets.zig");
const zui_design = @import("zui_design");
const EveryContainer = @import("containers_tests.zig").EveryContainer;
const EveryInput = @import("inputs_tests.zig").EveryInput;
const EveryOverlay = @import("overlays_tests.zig").EveryOverlay;
const EveryFeedback = @import("feedback_tests.zig").EveryFeedback;

const testing = std.testing;
const Text = zui_testing.FixedMetricsText(u16);
const Ui = zui.Context(.{
    .limits = .{
        .max_elements = 512,
        .max_text_bytes = 8192,
        .max_depth = 16,
        .max_render_commands = 1024,
        .state_slots = 512,
        .measure_cache_entries = 1024,
    },
    .Text = Text,
});
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
const Driver = zui_testing.Driver(Ui);

fn TokensIn(comptime ContextType: type, preferences: zui_design.Preferences) zui.design.Tokens(ContextType, void) {
    @setEvalBranchQuota(10_000_000);
    var tokens: zui.design.Tokens(ContextType, void) = .{};
    _ = zui_design.resolve(zui_design.default, preferences, &tokens);
    return tokens;
}

const dark_tokens = TokensIn(Ui, .{ .theme = .dark });
const light_tokens = TokensIn(Ui, .{ .theme = .light });

const widgets: Widgets = .{ .skin = .{ .tokens = &dark_tokens } };

fn skinStyle(part: zui_widgets.Part) zui_widgets.Style(Ui) {
    return widgets.skin.zuiStyle(part, .idle, &.{});
}

const Fixture = struct {
    text: Text = .{},
    ui: Ui = undefined,
    driver: Driver = undefined,

    fn init(fixture: *Fixture) !void {
        fixture.ui = try .init(testing.allocator, testing.io, &fixture.text);
        fixture.driver = .{ .ui = &fixture.ui };
    }

    fn deinit(fixture: *Fixture) void {
        fixture.ui.deinit(testing.allocator);
    }
};

const Form = struct {
    const ids = zui.ids(.{ "save", "locked", "autosave", "locked_checkbox", "volume", "level", "name", "quality", "other" });

    clicks: u32 = 0,
    locked_clicks: u32 = 0,
    autosave: bool = false,
    autosave_toggles: u32 = 0,
    locked_checkbox: bool = false,
    volume: f32 = 0.5,
    level: u8 = 3,
    name_bytes: [16]u8 = undefined,
    name: zui_widgets.EditableText = undefined,
    submitted: u32 = 0,
    quality: enum { low, medium, high_quality } = .medium,
    quality_changes: u32 = 0,

    fn init(form: *Form, initial_name: []const u8) void {
        form.* = .{};
        form.name = .init(&form.name_bytes, initial_name);
    }

    fn declare(form: *Form, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) }, .padding = .all(10), .child_gap = 10 } });
        if (widgets.button(ui, ids.save, "Save", .{})) form.clicks += 1;
        if (widgets.button(ui, ids.locked, "Locked", .{ .disabled = true })) form.locked_clicks += 1;
        if (widgets.checkbox(ui, ids.autosave, "Autosave", &form.autosave, .{})) form.autosave_toggles += 1;
        _ = widgets.checkbox(ui, ids.locked_checkbox, "Locked", &form.locked_checkbox, .{ .disabled = true });
        _ = widgets.slider(ui, ids.volume, &form.volume, .{});
        _ = widgets.slider(ui, ids.level, &form.level, .{ .min = 0, .max = 10 });
        if (widgets.textField(ui, ids.name, &form.name, .{ .placeholder = "Name" }).submitted) form.submitted += 1;
        if (widgets.dropdownEnum(ui, ids.quality, &form.quality, .{})) form.quality_changes += 1;
        if (widgets.button(ui, ids.other, "Other", .{})) {}
        ui.close();
    }
};

fn start(fixture: *Fixture, form: *Form, initial_name: []const u8) !void {
    try fixture.init();
    form.init(initial_name);
    _ = try fixture.driver.frame(form, Form.declare, &.{});
}

test "a button reports each click once, and a disabled one never" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "");
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.click(&form, Form.declare, Form.ids.save);
    try testing.expectEqual(@as(u32, 1), form.clicks);
    _ = try driver.frame(&form, Form.declare, &.{});
    try testing.expectEqual(@as(u32, 1), form.clicks);

    _ = try driver.pressKeys(&form, Form.declare, &.{.enter});
    try testing.expectEqual(@as(u32, 2), form.clicks);

    _ = try driver.click(&form, Form.declare, Form.ids.locked);
    _ = try driver.focus(&form, Form.declare, Form.ids.locked);
    _ = try driver.pressKeys(&form, Form.declare, &.{.space});
    try testing.expectEqual(@as(u32, 0), form.locked_clicks);
}

test "a checkbox toggles by pointer and by keyboard" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "");
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.click(&form, Form.declare, Form.ids.autosave);
    try testing.expect(form.autosave);
    _ = try driver.pressKeys(&form, Form.declare, &.{.space});
    try testing.expect(!form.autosave);
    try testing.expectEqual(@as(u32, 2), form.autosave_toggles);

    _ = try driver.click(&form, Form.declare, Form.ids.locked_checkbox);
    _ = try driver.focus(&form, Form.declare, Form.ids.locked_checkbox);
    _ = try driver.pressKeys(&form, Form.declare, &.{.space});
    try testing.expect(!form.locked_checkbox);
}

test "a slider follows a drag and clamps at its ends" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "");
    defer fixture.deinit();
    const driver = &fixture.driver;

    const rect = fixture.ui.rectOf(Form.ids.volume).?;
    const thumb_width = skinStyle(.slider_thumb).size[0];
    const quarter = (thumb_width / 2 + (rect.width - thumb_width) * 0.25) / rect.width;
    _ = try driver.drag(&form, Form.declare, Form.ids.volume, .{ 0.5, 0.5 }, .{ quarter, 0.5 });
    try testing.expectApproxEqAbs(@as(f32, 0.25), form.volume, 1e-4);

    _ = try driver.drag(&form, Form.declare, Form.ids.volume, .{ 0.5, 0.5 }, .{ 3, 0.5 });
    try testing.expectEqual(@as(f32, 1), form.volume);
    _ = try driver.drag(&form, Form.declare, Form.ids.volume, .{ 0.5, 0.5 }, .{ -2, 0.5 });
    try testing.expectEqual(@as(f32, 0), form.volume);
}

test "the slider thumb is drawn at the value" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "");
    defer fixture.deinit();

    form.volume = 0.25;
    const frame = try fixture.driver.frame(&form, Form.declare, &.{});
    const track = frame.rectOf(Form.ids.volume).?;
    const thumb = thumbOf(frame.commands(), track) orelse return error.ThumbNotFound;
    const travel = track.width - skinStyle(.slider_thumb).size[0];
    try testing.expectApproxEqAbs(track.x + travel * 0.25, thumb.x, 0.5);
}

fn thumbOf(commands: []const Ui.RenderCommand, track: zui.Rect) ?zui.Rect {
    for (commands) |command| {
        if (command.payload != .rectangle) continue;
        const bounds = command.bounds;
        const inside = bounds.x >= track.x and bounds.x + bounds.width <= track.x + track.width and bounds.y >= track.y and bounds.y + bounds.height <= track.y + track.height;
        const thumb_size = skinStyle(.slider_thumb).size;
        if (inside and bounds.width == thumb_size[0] and bounds.height == thumb_size[1]) return bounds;
    }
    return null;
}

test "an integer slider rounds and steps with the keyboard" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "");
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.focus(&form, Form.declare, Form.ids.level);
    _ = try driver.pressKeys(&form, Form.declare, &.{.right});
    try testing.expectEqual(@as(u8, 4), form.level);
    _ = try driver.pressKeys(&form, Form.declare, &.{.end});
    try testing.expectEqual(@as(u8, 10), form.level);
    _ = try driver.pressKeys(&form, Form.declare, &.{.right});
    try testing.expectEqual(@as(u8, 10), form.level);
    _ = try driver.pressKeys(&form, Form.declare, &.{.home});
    _ = try driver.pressKeys(&form, Form.declare, &.{.left});
    try testing.expectEqual(@as(u8, 0), form.level);

    _ = try driver.clickAt(&form, Form.declare, Form.ids.level, .{ 0.5, 0.5 });
    try testing.expectEqual(@as(u8, 5), form.level);
}

test "a text field edits at the caret" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "ad");
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.focus(&form, Form.declare, Form.ids.name);
    _ = try driver.typeText(&form, Form.declare, "a");
    try testing.expectEqualStrings("ada", form.name.slice());

    _ = try driver.pressKeys(&form, Form.declare, &.{ .home, .delete });
    try testing.expectEqualStrings("da", form.name.slice());
    _ = try driver.typeText(&form, Form.declare, "A");
    try testing.expectEqualStrings("Ada", form.name.slice());
    _ = try driver.pressKeys(&form, Form.declare, &.{.end});
    _ = try driver.typeText(&form, Form.declare, " \x08Lovelace\n");
    try testing.expectEqualStrings("Ada Lovelace", form.name.slice());
    _ = try driver.pressKeys(&form, Form.declare, &.{ .backspace, .enter });
    try testing.expectEqualStrings("Ada Lovelac", form.name.slice());
    try testing.expectEqual(@as(u32, 1), form.submitted);
    _ = try driver.pressKeys(&form, Form.declare, &.{.numpad_enter});
    try testing.expectEqual(@as(u32, 2), form.submitted);
}

fn caretDrawn(frame: *const Ui.Frame) bool {
    for (frame.commands()) |command| if (command.id == Form.ids.name.child("caret").hash and command.payload == .rectangle) return true;
    return false;
}

test "a focused field's caret blinks by the setting, asking for a frame only at each flip, and typing or moving shows it again" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "ad");
    defer fixture.deinit();
    const driver = &fixture.driver;
    driver.frame_interval_ns = 0;
    _ = try driver.focus(&form, Form.declare, Form.ids.name);
    driver.now = driver.now.addSeconds(10);
    try testing.expect(caretDrawn(try driver.frame(&form, Form.declare, &.{})));
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    _ = try driver.frame(&form, Form.declare, &.{.{ .environment = .{ .caret_blink_seconds = 0.5 } }});
    var typed_at = driver.now;
    _ = try driver.typeText(&form, Form.declare, "a");
    for ([_]f64{ 0.5, 1, 1.5 }, [_]bool{ false, true, false }) |due, drawn| {
        try testing.expectEqual(zui.NextFrame{ .at = typed_at.addSeconds(due) }, fixture.ui.nextFrame());
        driver.now = typed_at.addSeconds(due);
        try testing.expectEqual(drawn, caretDrawn(try driver.frame(&form, Form.declare, &.{})));
    }
    typed_at = driver.now;
    try testing.expect(caretDrawn(try driver.pressKeys(&form, Form.declare, &.{.left})));
    try testing.expectEqual(zui.NextFrame{ .at = typed_at.addSeconds(0.5) }, fixture.ui.nextFrame());

    driver.now = typed_at.addSeconds(0.5);
    const unfocused = try driver.frame(&form, Form.declare, &.{.{ .environment = .{ .window_focused = false } }});
    try testing.expect(caretDrawn(unfocused));
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());
    driver.now = driver.now.addSeconds(10.5);
    try testing.expect(caretDrawn(try driver.frame(&form, Form.declare, &.{.{ .environment = .{ .window_focused = true } }})));
    try testing.expectEqual(zui.NextFrame{ .at = driver.now.addSeconds(0.5) }, fixture.ui.nextFrame());

    fixture.ui.requestFocus(.none);
    _ = try driver.frame(&form, Form.declare, &.{});
    try testing.expect(!caretDrawn(try driver.frame(&form, Form.declare, &.{})));
    try testing.expectEqual(zui.NextFrame.on_event, fixture.ui.nextFrame());

    driver.now = driver.now.addSeconds(10.5);
    try testing.expect(caretDrawn(try driver.focus(&form, Form.declare, Form.ids.name)));
    try testing.expectEqual(zui.NextFrame{ .at = driver.now.addSeconds(0.5) }, fixture.ui.nextFrame());
}

test "a text field moves and deletes whole characters" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "né");
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.focus(&form, Form.declare, Form.ids.name);
    _ = try driver.pressKeys(&form, Form.declare, &.{.backspace});
    try testing.expectEqualStrings("n", form.name.slice());

    form.name.set("éa");
    _ = try driver.pressKeys(&form, Form.declare, &.{ .home, .right });
    _ = try driver.typeText(&form, Form.declare, "-");
    try testing.expectEqualStrings("é-a", form.name.slice());
}

test "a text field stops at its buffer, at a character boundary" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "0123456789abcde");
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.focus(&form, Form.declare, Form.ids.name);
    _ = try driver.typeText(&form, Form.declare, "é");
    try testing.expectEqualStrings("0123456789abcde", form.name.slice());
    _ = try driver.typeText(&form, Form.declare, "fg");
    try testing.expectEqualStrings("0123456789abcdef", form.name.slice());
}

test "clicking a text field places the caret at the nearest boundary" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "abcdef");
    defer fixture.deinit();
    const driver = &fixture.driver;

    // Characters are 8 wide: 3 * 8 + 2 is nearest the boundary after "c",
    // 3 * 8 + 6 nearest the one after "d".
    const field = fixture.ui.rectOf(Form.ids.name).?;
    const text_start = field.x + skinStyle(.text_field).padding.left;
    _ = try driver.clickAt(&form, Form.declare, Form.ids.name, .{ (text_start + 3 * 8 + 2 - field.x) / field.width, 0.5 });
    _ = try driver.typeText(&form, Form.declare, "|");
    try testing.expectEqualStrings("abc|def", form.name.slice());

    form.name.set("abcdef");
    _ = try driver.clickAt(&form, Form.declare, Form.ids.name, .{ (text_start + 3 * 8 + 6 - field.x) / field.width, 0.5 });
    _ = try driver.typeText(&form, Form.declare, "|");
    try testing.expectEqualStrings("abcd|ef", form.name.slice());
}

test "a long text field scrolls to keep the caret visible" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try fixture.init();
    defer fixture.deinit();
    form.init("");
    const driver = &fixture.driver;
    const Narrow = struct {
        fn declare(narrow_form: *Form, ui: *Ui) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(100) } } });
            _ = widgets.textField(ui, Form.ids.name, &narrow_form.name, .{});
            ui.close();
        }
    };
    _ = try driver.frame(&form, Narrow.declare, &.{});
    _ = try driver.focus(&form, Narrow.declare, Form.ids.name);
    _ = try driver.typeText(&form, Narrow.declare, "0123456789abcde");
    var frame = try driver.frame(&form, Narrow.declare, &.{});
    const field = frame.rectOf(Form.ids.name).?;
    try testing.expectEqual(@as(f32, 100), field.width);
    var caret = frame.rectOf(Form.ids.name.child("caret")).?;
    try testing.expect(caret.x + caret.width <= field.x + field.width);
    try testing.expect(caret.x >= field.x);

    const caret_at_end = caret.x;
    _ = try driver.clickAt(&form, Narrow.declare, Form.ids.name, .{ (caret_at_end - 4 * 8 - field.x) / field.width, 0.5 });
    _ = try driver.typeText(&form, Narrow.declare, "|");
    try testing.expectEqualStrings("0123456789a|bcde", form.name.slice());

    _ = try driver.pressKeys(&form, Narrow.declare, &.{.home});
    frame = try driver.frame(&form, Narrow.declare, &.{});
    caret = frame.rectOf(Form.ids.name.child("caret")).?;
    try testing.expectEqual(field.x + skinStyle(.text_field).padding.left, caret.x);
}

test "a dropdown opens, chooses, and closes" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "");
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.click(&form, Form.declare, Form.ids.quality);
    var frame = try driver.frame(&form, Form.declare, &.{});
    const button = frame.rectOf(Form.ids.quality).?;
    const third_option = frame.rectOf(Form.ids.quality.indexedChild("option", 2)) orelse return error.PopupNotOpen;
    try testing.expect(third_option.y > button.y + button.height);
    try zui_testing.checkCommands(frame);

    _ = try driver.click(&form, Form.declare, Form.ids.quality.indexedChild("option", 2));
    try testing.expectEqual(.high_quality, form.quality);
    try testing.expectEqual(@as(u32, 1), form.quality_changes);
    frame = try driver.frame(&form, Form.declare, &.{});
    try testing.expect(frame.rectOf(Form.ids.quality.indexedChild("option", 0)) == null);
    try testing.expect(fixture.ui.focused(Form.ids.quality));

    _ = try driver.pressKeys(&form, Form.declare, &.{.up});
    try testing.expectEqual(.medium, form.quality);
    try testing.expectEqual(@as(u32, 2), form.quality_changes);
}

test "a dropdown closes on Escape and on a click outside, without changing" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "");
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.click(&form, Form.declare, Form.ids.quality);
    _ = try driver.pressKeys(&form, Form.declare, &.{.escape});
    var frame = try driver.frame(&form, Form.declare, &.{});
    try testing.expect(frame.rectOf(Form.ids.quality.indexedChild("option", 0)) == null);

    _ = try driver.click(&form, Form.declare, Form.ids.quality);
    _ = try driver.frame(&form, Form.declare, &.{});
    _ = try driver.clickAt(&form, Form.declare, Form.ids.save, .{ 4, 0.5 });
    frame = try driver.frame(&form, Form.declare, &.{});
    try testing.expect(frame.rectOf(Form.ids.quality.indexedChild("option", 0)) == null);
    try testing.expectEqual(.medium, form.quality);
    try testing.expectEqual(@as(u32, 0), form.quality_changes);
}

test "an open dropdown keeps Tab inside its list" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "");
    defer fixture.deinit();
    const driver = &fixture.driver;

    _ = try driver.click(&form, Form.declare, Form.ids.quality);
    _ = try driver.frame(&form, Form.declare, &.{});
    try testing.expect(fixture.ui.focused(Form.ids.quality.indexedChild("option", 1)));
    for (0..3) |_| _ = try driver.pressKeys(&form, Form.declare, &.{.tab});
    try testing.expect(fixture.ui.focused(Form.ids.quality.indexedChild("option", 1)));
    _ = try driver.pressKeys(&form, Form.declare, &.{.enter});
    try testing.expectEqual(.medium, form.quality);
}

test "widgets render valid commands" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "Ada");
    defer fixture.deinit();
    form.autosave = true;
    const frame = try fixture.driver.frame(&form, Form.declare, &.{});
    try zui_testing.checkCommands(frame);
    try testing.expect(frame.diagnostics.ok());
}

const ThemedButton = struct {
    const save: zui.Id = .of("save");

    themed: Widgets = .{ .skin = .{ .tokens = &light_tokens } },

    fn declare(app: *ThemedButton, ui: *Ui) void {
        _ = app.themed.button(ui, save, "Save", .{});
    }

    fn background(frame: *const Ui.Frame) !zui.Color {
        for (frame.commands()) |command| {
            if (command.id == save.hash and command.payload == .rectangle) return command.payload.rectangle.color;
        }
        return error.NoBackground;
    }
};

test "widgets follow the tokens they point at from the frame those change" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var app: ThemedButton = .{};
    const driver = &fixture.driver;

    const light_accent = light_tokens.colors.get(.idle).get(.accent);
    const dark_accent = dark_tokens.colors.get(.idle).get(.accent);
    try testing.expectEqual(light_accent, try ThemedButton.background(try driver.frame(&app, ThemedButton.declare, &.{})));
    app.themed.skin.tokens = &dark_tokens;
    try testing.expectEqual(dark_accent, try ThemedButton.background(try driver.frame(&app, ThemedButton.declare, &.{})));
    app.themed.skin.tokens = &light_tokens;
    try testing.expectEqual(light_accent, try ThemedButton.background(try driver.frame(&app, ThemedButton.declare, &.{})));
}

test "controls ask for a cursor while hovered" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "");
    defer fixture.deinit();
    const driver = &fixture.driver;

    try testing.expectEqual(zui.Cursor.pointer, (try driver.hover(&form, Form.declare, Form.ids.save)).requests().cursor);
    try testing.expectEqual(zui.Cursor.text, (try driver.hover(&form, Form.declare, Form.ids.name)).requests().cursor);
    try testing.expectEqual(zui.Cursor.default, (try driver.hover(&form, Form.declare, Form.ids.locked)).requests().cursor);
}

test "a focused text field asks for text input at its caret" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "Ada");
    defer fixture.deinit();
    const driver = &fixture.driver;

    try testing.expectEqual(@as(?zui.TextInputSession, null), (try driver.frame(&form, Form.declare, &.{})).requests().text_input);
    const frame = try driver.focus(&form, Form.declare, Form.ids.name);
    const area = frame.requests().text_input orelse return error.NoTextInputRequested;
    try testing.expectEqual(frame.rectOf(Form.ids.name.child("caret")).?, area.caret);
    try testing.expect(area.caret.x > frame.rectOf(Form.ids.name).?.x);
}

test "a focused text field applies the host's edits of its revision, drops older ones, and tells its text and revision" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "Ada");
    defer fixture.deinit();
    const driver = &fixture.driver;
    const field = Form.ids.name.hash;

    const focused = (try driver.focus(&form, Form.declare, Form.ids.name)).requests().text_input.?;
    try testing.expectEqualStrings("Ada", focused.surrounding);
    try testing.expectEqual([2]u32{ 3, 3 }, focused.selection);
    const revision = focused.revision;

    var session = (try driver.frame(&form, Form.declare, &.{
        .{ .text_edit = .{ .field = field, .revision = revision, .replace = .{ 0, 3 }, .text = "Grace", .at = .zero } },
        .{ .text_edit = .{ .field = field, .revision = revision -% 1, .replace = .{ 0, 5 }, .text = "", .at = .zero } },
    })).requests().text_input.?;
    try testing.expectEqualStrings("Grace", form.name.slice());
    try testing.expectEqualStrings("Grace", session.surrounding);
    try testing.expectEqual([2]u32{ 5, 5 }, session.selection);
    try testing.expectEqual(revision, session.revision);

    session = (try driver.frame(&form, Form.declare, &.{.{ .text = "!" }})).requests().text_input.?;
    try testing.expectEqualStrings("Grace!", form.name.slice());
    try testing.expectEqual(revision +% 1, session.revision);

    session = (try driver.frame(&form, Form.declare, &.{
        .{ .text_edit = .{ .field = field, .revision = revision, .replace = .{ 0, 6 }, .text = "", .at = .zero } },
    })).requests().text_input.?;
    try testing.expectEqualStrings("Grace!", form.name.slice());
}

test "a text field applies an edit sent before a key or typed text, and drops one sent after either changed it" {
    const second: zui.Instant = .fromNanoseconds(2);
    for ([_]struct { events: []const zui.Event, name: []const u8 }{
        .{ .events = &.{ editOfFirstLetter(.zero), .{ .text = "!" } }, .name = "Oda!" },
        .{ .events = &.{ .{ .text = "!" }, editOfFirstLetter(.zero) }, .name = "Ada!" },
        .{ .events = &.{ editOfFirstLetter(.zero), .{ .key_down = .{ .key = .home, .at = second } }, .{ .text = "!" } }, .name = "!Oda" },
        .{ .events = &.{ .{ .key_down = .{ .key = .backspace, .at = .zero } }, editOfFirstLetter(second) }, .name = "Ad" },
        .{ .events = &.{ .{ .key_down = .{ .key = .shift, .at = .zero } }, editOfFirstLetter(second) }, .name = "Oda" },
    }) |sent| {
        var fixture: Fixture = .{};
        var form: Form = undefined;
        try start(&fixture, &form, "Ada");
        defer fixture.deinit();
        const driver = &fixture.driver;
        const focused = (try driver.focus(&form, Form.declare, Form.ids.name)).requests().text_input.?;
        var events: [3]zui.Event = undefined;
        for (sent.events, events[0..sent.events.len]) |event, *own_revision| {
            own_revision.* = event;
            if (own_revision.* == .text_edit) own_revision.text_edit.revision = focused.revision;
        }
        _ = try driver.frame(&form, Form.declare, events[0..sent.events.len]);
        try testing.expectEqualStrings(sent.name, form.name.slice());
    }
}

fn editOfFirstLetter(at: zui.Instant) zui.Event {
    return .{ .text_edit = .{ .field = Form.ids.name.hash, .revision = 0, .replace = .{ 0, 1 }, .text = "O", .selection = .{ 3, 3 }, .at = at } };
}

test "a key that deletes and text of the same length typed after it advance a text field's revision" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "Ada");
    defer fixture.deinit();
    const driver = &fixture.driver;
    const focused = (try driver.focus(&form, Form.declare, Form.ids.name)).requests().text_input.?;
    const retyped = (try driver.frame(&form, Form.declare, &.{ .{ .key_down = .{ .key = .backspace, .at = .zero } }, .{ .text = "o" } })).requests().text_input.?;
    try testing.expectEqualStrings("Ado", form.name.slice());
    try testing.expectEqual(focused.revision +% 1, retyped.revision);
}

test "a focused text field draws the text being composed at its caret, underlined, without changing its text" {
    var fixture: Fixture = .{};
    var form: Form = undefined;
    try start(&fixture, &form, "Ada");
    defer fixture.deinit();
    const driver = &fixture.driver;
    const field = Form.ids.name.hash;

    const plain = try driver.focus(&form, Form.declare, Form.ids.name);
    const plain_caret = plain.rectOf(Form.ids.name.child("caret")).?;
    const composing = try driver.frame(&form, Form.declare, &.{
        .{ .composition = .{ .field = field, .text = "かな", .caret = 3, .at = .zero } },
    });
    try testing.expectEqualStrings("Ada", form.name.slice());
    const composed_before = composing.rectOf(Form.ids.name.child("composed before")) orelse return error.CompositionNotDrawn;
    const composed_after = composing.rectOf(Form.ids.name.child("composed after")) orelse return error.CompositionNotDrawn;
    const caret = composing.rectOf(Form.ids.name.child("caret")).?;
    try testing.expect(caret.x > plain_caret.x);
    try testing.expect(composed_before.x < caret.x and composed_after.x >= caret.x);

    const committed = try driver.frame(&form, Form.declare, &.{.{ .text = "かな" }});
    try testing.expectEqualStrings("Adaかな", form.name.slice());
    try testing.expectEqual(@as(?zui.Rect, null), committed.rectOf(Form.ids.name.child("composed before")));
}

test "a password field keeps its text from the input method" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var secret_bytes: [16]u8 = undefined;
    var secret: zui_widgets.EditableText = .init(&secret_bytes, "hunter2");
    const Secret = struct {
        fn declare(text: *zui_widgets.EditableText, ui: *Ui) void {
            _ = widgets.textField(ui, .of("secret"), text, .{ .purpose = .password });
        }
    };
    _ = try fixture.driver.frame(&secret, Secret.declare, &.{});
    const session = (try fixture.driver.focus(&secret, Secret.declare, .of("secret"))).requests().text_input.?;
    try testing.expect(session.hints.concealed);
    try testing.expectEqualStrings("", session.surrounding);
}

const AccessibleUi = zui.Context(.{
    .limits = .{ .max_elements = 256, .max_text_bytes = 4096, .max_depth = 16, .max_render_commands = 512, .state_slots = 256, .measure_cache_entries = 1024 },
    .Text = Text,
    .features = .{ .semantics = true },
});
const accessible_tokens = TokensIn(AccessibleUi, .{});
const accessible_widgets: zui_widgets.Widgets(AccessibleUi, zui_widgets.DesignSkin(AccessibleUi)) = .{ .skin = .{ .tokens = &accessible_tokens } };

const AccessibleForm = struct {
    const ids = zui.ids(.{ "save", "autosave", "advanced", "volume", "name", "quality" });

    clicks: u32 = 0,
    autosave: bool = true,
    advanced: bool = false,
    volume: u8 = 4,
    name_bytes: [16]u8 = undefined,
    name: zui_widgets.EditableText = undefined,
    quality: enum { low, medium, high_quality } = .medium,

    fn declare(form: *AccessibleForm, ui: *AccessibleUi) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) }, .child_gap = 10 } });
        if (accessible_widgets.button(ui, ids.save, "Save", .{})) form.clicks += 1;
        _ = accessible_widgets.checkbox(ui, ids.autosave, "Autosave", &form.autosave, .{});
        _ = accessible_widgets.disclosure(ui, ids.advanced, "Advanced", &form.advanced);
        _ = accessible_widgets.slider(ui, ids.volume, &form.volume, .{ .max = 10, .label = "Volume" });
        _ = accessible_widgets.textField(ui, ids.name, &form.name, .{ .placeholder = "Name" });
        _ = accessible_widgets.dropdownEnum(ui, ids.quality, &form.quality, .{ .label = "Quality" });
        ui.close();
    }

    fn node(frame: *const AccessibleUi.Frame, id: zui.Id) !zui.SemanticNode {
        for (frame.semantics()) |listed| {
            if (listed.id == id.hash) return listed;
        }
        return error.NotListed;
    }
};

test "each control lists what it is, and answers the actions it lists" {
    var text: Text = .{};
    var ui: AccessibleUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    var driver: zui_testing.Driver(AccessibleUi) = .{ .ui = &ui };
    var form: AccessibleForm = .{};
    form.name = .init(&form.name_bytes, "Ada");
    const ids = AccessibleForm.ids;
    const node = AccessibleForm.node;

    var frame = try driver.frame(&form, AccessibleForm.declare, &.{});
    try testing.expectEqual(@as(usize, 6), frame.semantics().len);

    const save = try node(frame, ids.save);
    try testing.expectEqual(zui.SemanticRole.button, save.role);
    try testing.expectEqualStrings("Save", save.label);
    try testing.expect(save.actions.contains(.invoke));

    const autosave = try node(frame, ids.autosave);
    try testing.expectEqual(zui.SemanticRole.checkbox, autosave.role);
    try testing.expectEqualStrings("Autosave", autosave.label);
    try testing.expectEqual(zui.SemanticChecked.checked, autosave.state.checked);

    const advanced = try node(frame, ids.advanced);
    try testing.expectEqual(zui.SemanticRole.button, advanced.role);
    try testing.expectEqual(zui.SemanticExpanded.collapsed, advanced.state.expanded);

    const volume = try node(frame, ids.volume);
    try testing.expectEqual(zui.SemanticRole.slider, volume.role);
    try testing.expectEqualStrings("Volume", volume.label);
    try testing.expectEqual(zui.SemanticRange{ .value = 4, .min = 0, .max = 10, .step = 1 }, volume.value.range);
    try testing.expect(volume.actions.contains(.adjust));

    const name = try node(frame, ids.name);
    try testing.expectEqual(zui.SemanticRole.text_field, name.role);
    try testing.expectEqualStrings("Name", name.label);
    try testing.expectEqualStrings("Ada", name.value.text);

    const quality = try node(frame, ids.quality);
    try testing.expectEqual(zui.SemanticRole.combo_box, quality.role);
    try testing.expectEqualStrings("Quality", quality.label);
    try testing.expectEqualStrings("Medium", quality.value.text);
    try testing.expectEqual(zui.SemanticExpanded.collapsed, quality.state.expanded);

    _ = try driver.action(&form, AccessibleForm.declare, ids.save, .invoke);
    try testing.expectEqual(@as(u32, 1), form.clicks);
    frame = try driver.action(&form, AccessibleForm.declare, ids.autosave, .invoke);
    try testing.expect(!form.autosave);
    try testing.expectEqual(zui.SemanticChecked.unchecked, (try node(frame, ids.autosave)).state.checked);
    frame = try driver.action(&form, AccessibleForm.declare, ids.advanced, .invoke);
    try testing.expectEqual(zui.SemanticExpanded.expanded, (try node(frame, ids.advanced)).state.expanded);
    frame = try driver.action(&form, AccessibleForm.declare, ids.volume, .{ .adjust = 3 });
    try testing.expectEqual(@as(u8, 7), form.volume);
    try testing.expectEqual(@as(f64, 7), (try node(frame, ids.volume)).value.range.value);
    frame = try driver.action(&form, AccessibleForm.declare, ids.name, .focus);
    try testing.expect((try node(frame, ids.name)).state.focused);

    frame = try driver.action(&form, AccessibleForm.declare, ids.quality, .invoke);
    try testing.expectEqual(zui.SemanticExpanded.expanded, (try node(frame, ids.quality)).state.expanded);
    const popup = try node(frame, ids.quality.child("popup"));
    try testing.expectEqual(zui.SemanticRole.list_box, popup.role);
    try testing.expect(popup.actions.contains(.dismiss));
    const third = try node(frame, ids.quality.indexedChild("option", 2));
    try testing.expectEqual(zui.SemanticRole.option, third.role);
    try testing.expectEqualStrings("High quality", third.label);
    try testing.expect((try node(frame, ids.quality.indexedChild("option", 1))).state.selected);
    try testing.expect(!third.state.selected);

    frame = try driver.action(&form, AccessibleForm.declare, ids.quality.child("popup"), .dismiss);
    try testing.expectError(error.NotListed, node(frame, ids.quality.child("popup")));
    try testing.expectEqual(.medium, form.quality);

    _ = try driver.action(&form, AccessibleForm.declare, ids.quality, .invoke);
    frame = try driver.action(&form, AccessibleForm.declare, ids.quality.indexedChild("option", 2), .invoke);
    try testing.expectEqual(.high_quality, form.quality);
    try testing.expectEqualStrings("High quality", (try node(frame, ids.quality)).value.text);
    try testing.expect(frame.diagnostics.ok());
}

const LabeledForm = struct {
    const ids = zui.ids(.{ "tabs", "segments", "rooms", "sort" });
    const Pane = enum { overview, activity };
    const Room = enum { single, double_room };

    pane: Pane = .overview,
    room: Room = .single,
    sort: Room = .double_room,
    labels: zui_widgets.TagLabels(Pane) = .{ .overview = "Übersicht", .activity = "Aktivität" },

    fn declare(form: *LabeledForm, ui: *AccessibleUi) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(400) }, .child_gap = 10 } });
        _ = accessible_widgets.tabs(ui, ids.tabs, &form.pane, .{ .labels = form.labels });
        _ = accessible_widgets.segmented(ui, ids.segments, &form.pane, .{ .labels = form.labels });
        _ = accessible_widgets.radioGroup(ui, ids.rooms, &form.room, .{ .labels = .{ .single = "Einzel", .double_room = "Doppel" } });
        _ = accessible_widgets.dropdownEnum(ui, ids.sort, &form.sort, .{ .label = "Sort", .labels = .{ .single = "Einzel", .double_room = "Doppel" } });
        ui.close();
    }

    fn drawsText(frame: *const AccessibleUi.Frame, content: []const u8) bool {
        for (frame.commands()) |command| switch (command.payload) {
            .text => |text| if (std.mem.eql(u8, text.content, content)) return true,
            else => {},
        };
        return false;
    }
};

test "tabs, segments, radio options and a dropdown's options take the labels given, by tag" {
    var text: Text = .{};
    var ui: AccessibleUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    var driver: zui_testing.Driver(AccessibleUi) = .{ .ui = &ui };
    var form: LabeledForm = .{};
    const ids = LabeledForm.ids;
    const node = AccessibleForm.node;

    var frame = try driver.frame(&form, LabeledForm.declare, &.{});
    for ([_][]const u8{ "Übersicht", "Aktivität", "Einzel", "Doppel" }) |content| try testing.expect(LabeledForm.drawsText(frame, content));
    for ([_][]const u8{ "Overview", "Activity", "Single", "Double room" }) |content| try testing.expect(!LabeledForm.drawsText(frame, content));
    try testing.expectEqualStrings("Aktivität", (try node(frame, ids.tabs.indexedChild("tab", 1))).label);
    try testing.expectEqualStrings("Aktivität", (try node(frame, ids.segments.indexedChild("segment", 1))).label);
    try testing.expectEqualStrings("Doppel", (try node(frame, ids.rooms.indexedChild("option", 1))).label);
    try testing.expectEqualStrings("Doppel", (try node(frame, ids.sort)).value.text);

    form.labels.activity = "Activité";
    frame = try driver.frame(&form, LabeledForm.declare, &.{});
    try testing.expectEqualStrings("Activité", (try node(frame, ids.tabs.indexedChild("tab", 1))).label);
    try testing.expect(!LabeledForm.drawsText(frame, "Aktivität"));
    try testing.expect(frame.diagnostics.ok());
}

test "labels from identifiers" {
    try testing.expectEqualStrings("Max fps", zui_widgets.labelFromIdentifier("max_fps"));
    try testing.expectEqualStrings("X", zui_widgets.labelFromIdentifier("x"));
    try testing.expectEqualStrings("", zui_widgets.labelFromIdentifier(""));
}

test "EditableText inserts and removes in place" {
    var bytes: [8]u8 = undefined;
    var text: zui_widgets.EditableText = .init(&bytes, "held");
    try testing.expectEqual(@as(usize, 4), text.insert(2, "llo world"));
    try testing.expectEqualStrings("hello ld", text.slice());
    text.remove(0, 6);
    try testing.expectEqualStrings("ld", text.slice());
}

const ScrollingSettings = struct {
    const ids = zui.ids(.{ "settings", "brightness" });

    brightness: f32 = 0.5,

    fn declare(settings: *ScrollingSettings, ui: *Ui) void {
        ui.open(.{ .id = ids.settings, .scroll = .{}, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(300), .height = .fixed(200) } } });
        _ = widgets.slider(ui, ids.brightness, &settings.brightness, .{});
        ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(300), .height = .fixed(1000) } } });
        ui.close();
    }
};

test "a slider in a list that scrolls by dragging keeps a horizontal drag, and the list a vertical one" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var settings: ScrollingSettings = .{};
    _ = try driver.frame(&settings, ScrollingSettings.declare, &.{});

    _ = try driver.dragFingers(&settings, ScrollingSettings.declare, ScrollingSettings.ids.brightness, &.{.{ .from = .{ 0.5, 0.5 }, .to = .{ 1.5, 0.6 } }});
    try testing.expectEqual(@as(f32, 1), settings.brightness);
    try testing.expectEqual([2]f32{ 0, 0 }, fixture.ui.scrollOffset(ScrollingSettings.ids.settings));

    _ = try driver.dragFingers(&settings, ScrollingSettings.declare, ScrollingSettings.ids.brightness, &.{.{ .from = .{ 0.5, 0.5 }, .to = .{ 0.4, -2 } }});
    try testing.expectApproxEqAbs(@as(f32, 0.5), settings.brightness, 1e-4); // set where the finger landed, then left alone
    try testing.expect(fixture.ui.scrollOffset(ScrollingSettings.ids.settings)[1] > 0);
}

const LassoMap = struct {
    const id: zui.Id = .of("map");

    selection: zui_widgets.Lasso = .{},
    lassos: u32 = 0,
    panned: [2]f32 = .{ 0, 0 },

    fn declare(map: *LassoMap, ui: *Ui) void {
        if (ui.manipulation(id)) |moved| {
            map.panned[0] += moved.translation[0];
            map.panned[1] += moved.translation[1];
        }
        ui.box(.{ .id = id, .gestures = .{ .pan = .both, .zoom = true, .custom = true }, .layout = .{ .sizing = .{ .width = .fixed(400), .height = .fixed(300) } } });
        if (widgets.lasso(ui, id, &map.selection)) map.lassos += 1;
    }
};

fn pointerAt(driver: *const Driver, kind: zui.PointerKind, position: [2]f32) zui.Pointer {
    return .{ .id = @enumFromInt(7), .kind = kind, .position = position, .at = driver.now };
}

test "a lasso written as a module function draws with a pen and leaves fingers to pan the map" {
    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var map: LassoMap = .{};
    _ = try driver.frame(&map, LassoMap.declare, &.{});

    _ = try driver.frame(&map, LassoMap.declare, &.{
        .{ .pointer_down = .{ .pointer = pointerAt(driver, .pen, .{ 100, 100 }) } },
        .{ .pointer_move = .{ .pointer = pointerAt(driver, .pen, .{ 150, 100 }) } },
    });
    _ = try driver.frame(&map, LassoMap.declare, &.{.{ .pointer_move = .{ .pointer = pointerAt(driver, .pen, .{ 150, 150 }) } }});
    _ = try driver.frame(&map, LassoMap.declare, &.{.{ .pointer_up = .{ .pointer = pointerAt(driver, .pen, .{ 100, 150 }) } }});
    try testing.expectEqual(@as(u32, 1), map.lassos);
    try testing.expectEqualSlices([2]f32, &.{ .{ 100, 100 }, .{ 150, 100 }, .{ 150, 150 }, .{ 100, 150 } }, map.selection.points());
    try testing.expectEqual([2]f32{ 0, 0 }, map.panned);
    try testing.expect(!fixture.ui.clicked(LassoMap.id));

    // The finger's first frame waits for the lasso to decline it; then
    // the map pans by all of it, from where it pressed.
    _ = try driver.frame(&map, LassoMap.declare, &.{
        .{ .pointer_down = .{ .pointer = pointerAt(driver, .touch, .{ 200, 200 }) } },
        .{ .pointer_move = .{ .pointer = pointerAt(driver, .touch, .{ 240, 190 }) } },
    });
    try testing.expectEqual([2]f32{ 0, 0 }, map.panned);
    _ = try driver.frame(&map, LassoMap.declare, &.{});
    try testing.expectEqual([2]f32{ 40, -10 }, map.panned);
    _ = try driver.frame(&map, LassoMap.declare, &.{.{ .pointer_move = .{ .pointer = pointerAt(driver, .touch, .{ 250, 190 }) } }});
    _ = try driver.frame(&map, LassoMap.declare, &.{.{ .pointer_up = .{ .pointer = pointerAt(driver, .touch, .{ 250, 190 }) } }});
    try testing.expectEqual([2]f32{ 50, -10 }, map.panned);
    try testing.expectEqual(@as(u32, 1), map.lassos);
}

fn EveryWidget(comptime SkinnedWidgets: type) type {
    return struct {
        const Self = @This();
        const ids = struct {
            const expanded: zui.Id = .of("expanded");
            const collapsed: zui.Id = .of("collapsed");
            const button: zui.Id = .of("button");
            const variants = [_]zui.Id{ .of("secondary"), .of("tonal"), .of("tertiary"), .of("danger") };
            const disabled_button: zui.Id = .of("disabled_button");
            const small_button: zui.Id = .of("small_button");
            const large_button: zui.Id = .of("large_button");
            const checked: zui.Id = .of("checked");
            const unchecked: zui.Id = .of("unchecked");
            const slider: zui.Id = .of("slider");
            const field: zui.Id = .of("field");
            const empty_field: zui.Id = .of("empty_field");
            const dropdown: zui.Id = .of("dropdown");
        };

        widgets: SkinnedWidgets,
        expanded: bool = true,
        collapsed: bool = false,
        checked: bool = true,
        unchecked: bool = false,
        level: f32 = 0.5,
        field_bytes: [16]u8 = undefined,
        field: zui_widgets.EditableText = undefined,
        empty_field_bytes: [16]u8 = undefined,
        empty_field: zui_widgets.EditableText = undefined,
        choice: usize = 1,

        fn init(form: *Self, skinned: SkinnedWidgets) void {
            form.* = .{ .widgets = skinned };
            form.field = .init(&form.field_bytes, "Ada");
            form.empty_field = .init(&form.empty_field_bytes, "");
        }

        fn declare(form: *Self, ui: *Ui) void {
            const widgets_in_use = form.widgets;
            ui.open(.{ .layout = .{ .padding = .all(10), .child_gap = 10 } });
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(300) }, .child_gap = 10 } });
            widgets_in_use.label(ui, "label");
            widgets_in_use.mutedLabel(ui, "muted");
            widgets_in_use.labelWith(ui, "accent", .{ .tone = .accent });
            inline for (comptime std.enums.values(zui.design.TypeRole)) |role| widgets_in_use.labelWith(ui, @tagName(role), .{ .role = role });
            widgets_in_use.labeledRow(ui, "row");
            _ = widgets_in_use.disclosure(ui, ids.expanded, "expanded", &form.expanded);
            ui.close();
            widgets_in_use.labeledRowWith(ui, "described", .{ .description = "description", .divider_above = true });
            ui.close();
            _ = widgets_in_use.disclosure(ui, ids.collapsed, "collapsed", &form.collapsed);
            ui.close();
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(200) }, .child_gap = 10 } });
            _ = widgets_in_use.button(ui, ids.button, "button", .{});
            inline for (comptime std.enums.values(zui_widgets.ButtonVariant)[1..], ids.variants) |variant, id| {
                _ = widgets_in_use.button(ui, id, @tagName(variant), .{ .variant = variant });
            }
            _ = widgets_in_use.button(ui, ids.disabled_button, "disabled", .{ .disabled = true });
            _ = widgets_in_use.button(ui, ids.small_button, "small", .{ .size = .small, .leading_icon = .check });
            _ = widgets_in_use.button(ui, ids.large_button, "large", .{ .size = .large });
            _ = widgets_in_use.checkbox(ui, ids.checked, "checked", &form.checked, .{});
            _ = widgets_in_use.checkbox(ui, ids.unchecked, "unchecked", &form.unchecked, .{});
            ui.close();
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(260) }, .child_gap = 10 } });
            _ = widgets_in_use.slider(ui, ids.slider, &form.level, .{ .step = 0.25, .ticks = true });
            _ = widgets_in_use.textField(ui, ids.field, &form.field, .{ .label = "field", .show_label = true, .help = "help", .leading_icon = .search, .trailing = "kg" });
            _ = widgets_in_use.textField(ui, ids.empty_field, &form.empty_field, .{ .placeholder = "empty", .error_message = "error" });
            _ = widgets_in_use.dropdown(ui, ids.dropdown, &form.choice, &.{ "one", "two", "three" }, .{});
            ui.close();
            ui.close();
        }
    };
}

const UniformSkin = struct {
    look: zui_widgets.Style(Ui),

    pub fn zuiStyle(skin: *const UniformSkin, _: zui_widgets.Part, _: zui.WidgetState, _: *const zui.Environment) zui_widgets.Style(Ui) {
        return skin.look;
    }
};

test "a skin of data alone restyles every widget" {
    const fill: zui.Color = .rgb(0x102030);
    const outline: zui.Color = .rgb(0x405060);
    const ring: zui.Color = .rgb(0x708090);
    const ink: zui.Color = .rgb(0xa0b0c0);
    const uniform: UniformSkin = .{ .look = .{
        .background = fill,
        .border = .{ .color = outline, .widths = .all(1) },
        .focus_ring = .{ .color = ring, .widths = .all(3) },
        .text = .{ .color = ink, .size = 10 },
        .size = .{ 14, 22 },
        .glyph = "*",
    } };
    const SkinnedForm = EveryWidget(zui_widgets.Widgets(Ui, UniformSkin));

    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    var form: SkinnedForm = undefined;
    form.init(.{ .skin = uniform });
    _ = try fixture.driver.frame(&form, SkinnedForm.declare, &.{});
    _ = try fixture.driver.click(&form, SkinnedForm.declare, SkinnedForm.ids.dropdown);
    const frame = try fixture.driver.focus(&form, SkinnedForm.declare, SkinnedForm.ids.field);

    var rectangles: usize = 0;
    var rings: usize = 0;
    var texts: usize = 0;
    for (frame.commands()) |command| switch (command.payload) {
        .rectangle => |rectangle| {
            try testing.expectEqual(fill, rectangle.color);
            rectangles += 1;
        },
        .border => |border| {
            if (std.meta.eql(border.color, ring)) rings += 1 else try testing.expectEqual(outline, border.color);
        },
        .text => |text| {
            try testing.expectEqual(ink, text.style.color);
            try testing.expectEqual(@as(f32, 10), text.style.size);
            texts += 1;
        },
        else => {},
    };
    try testing.expectEqual(@as(usize, 1), rings);
    try testing.expect(frame.rectOf(SkinnedForm.ids.dropdown.child("popup")) != null);
    try testing.expectEqual(@as(usize, 28), rectangles);
    try testing.expectEqual(@as(usize, 45), texts);
    for ([_]zui.Id{ SkinnedForm.ids.expanded, SkinnedForm.ids.button, SkinnedForm.ids.checked, SkinnedForm.ids.slider, SkinnedForm.ids.field, SkinnedForm.ids.dropdown }) |id| {
        try testing.expectEqual(@as(f32, 22), frame.rectOf(id).?.height);
    }
    try testing.expect(frame.diagnostics.ok());
}

const AskedOfSkin = struct {
    parts: std.EnumArray(zui_widgets.Part, bool) = .initFill(false),
    states: std.EnumArray(zui.WidgetState, bool) = .initFill(false),
};

const RecordingSkin = struct {
    asked: *AskedOfSkin,

    pub fn zuiStyle(skin: *const RecordingSkin, part: zui_widgets.Part, state: zui.WidgetState, _: *const zui.Environment) zui_widgets.Style(Ui) {
        skin.asked.parts.set(part, true);
        skin.asked.states.set(state, true);
        return .{ .size = .{ 12, 24 } };
    }
};

test "every part and every state reach the skin" {
    var asked: AskedOfSkin = .{};
    const Recorded = zui_widgets.Widgets(Ui, RecordingSkin);
    const SkinnedForm = EveryWidget(Recorded);
    const SkinnedContainers = EveryContainer(Recorded);
    const SkinnedInputs = EveryInput(Recorded);
    const SkinnedOverlays = EveryOverlay(Recorded);
    const SkinnedFeedback = EveryFeedback(Recorded);
    const Both = struct {
        form: SkinnedForm,
        containers: SkinnedContainers,
        inputs: SkinnedInputs,
        overlays: SkinnedOverlays,
        feedback: SkinnedFeedback,

        fn declare(both: *@This(), ui: *Ui) void {
            ui.open(.{ .layout = .{ .sizing = .grow_both } });
            SkinnedForm.declare(&both.form, ui);
            SkinnedContainers.declare(&both.containers, ui);
            SkinnedInputs.declare(&both.inputs, ui);
            SkinnedOverlays.declare(&both.overlays, ui);
            SkinnedFeedback.declare(&both.feedback, ui);
            ui.close();
        }
    };

    var fixture: Fixture = .{};
    try fixture.init();
    defer fixture.deinit();
    const driver = &fixture.driver;
    var both: Both = .{ .form = undefined, .containers = .{ .widgets = .{ .skin = .{ .asked = &asked } } }, .inputs = undefined, .overlays = undefined, .feedback = .{ .widgets = .{ .skin = .{ .asked = &asked } } } };
    both.form.init(.{ .skin = .{ .asked = &asked } });
    both.inputs.init(.{ .skin = .{ .asked = &asked } });
    both.overlays.init(.{ .skin = .{ .asked = &asked } });
    _ = try driver.frame(&both, Both.declare, &.{});
    _ = try driver.hover(&both, Both.declare, SkinnedForm.ids.button);
    _ = try driver.drag(&both, Both.declare, SkinnedForm.ids.slider, .{ 0.5, 0.5 }, .{ 0.6, 0.5 });
    _ = try driver.focus(&both, Both.declare, SkinnedForm.ids.field);
    _ = try driver.click(&both, Both.declare, SkinnedForm.ids.dropdown);
    _ = try driver.frame(&both, Both.declare, &.{});
    _ = try driver.focus(&both, Both.declare, SkinnedOverlays.ids.anchor);
    // A key that is not a modifier shows the focus, so the tooltip opens.
    _ = try driver.pressKeys(&both, Both.declare, &.{.f12});
    both.overlays.open = true;
    _ = try driver.frame(&both, Both.declare, &.{});
    _ = try driver.frame(&both, Both.declare, &.{});

    // A context that draws no gradients asks for no edge fades; the
    // containers' own tests draw them.
    const drawn_only_with_gradients = [_]zui_widgets.Part{ .scroll_edge_fade, .scroll_edge_fade_raised };
    const drawn_only_by_a_finger_or_with_ticks = [_]zui_widgets.Part{ .scroll_handle, .scroll_tick };
    for (std.enums.values(zui_widgets.Part)) |part| {
        if (std.mem.indexOfScalar(zui_widgets.Part, &drawn_only_with_gradients, part) != null) continue;
        if (std.mem.indexOfScalar(zui_widgets.Part, &drawn_only_by_a_finger_or_with_ticks, part) != null) continue;
        if (std.mem.indexOfScalar(zui_widgets.Part, &zui_widgets.data_parts, part) != null) continue;
        if (std.mem.indexOfScalar(zui_widgets.Part, &zui_widgets.views_parts, part) != null) continue;
        if (!asked.parts.get(part)) {
            std.debug.print("never asked for {t}\n", .{part});
            return error.PartNeverStyled;
        }
    }
    for (std.enums.values(zui.WidgetState)) |state| {
        if (!asked.states.get(state)) {
            std.debug.print("never asked in {t}\n", .{state});
            return error.StateNeverStyled;
        }
    }
}

test "widgets add nothing to a skin known at compile time" {
    const EmptySkin = struct {
        pub fn zuiStyle(_: *const @This(), _: zui_widgets.Part, _: zui.WidgetState, _: *const zui.Environment) zui_widgets.Style(Ui) {
            return .{};
        }
    };
    try testing.expectEqual(0, @sizeOf(zui_widgets.Widgets(Ui, EmptySkin)));
    try testing.expectEqual(@sizeOf(zui_widgets.DesignSkin(Ui)), @sizeOf(Widgets));
    try testing.expectEqual(@sizeOf(UniformSkin), @sizeOf(zui_widgets.Widgets(Ui, UniformSkin)));
}

test "every widget in the design skin meets its contrast and target floor in every scheme and density" {
    const SkinnedForm = EveryWidget(Widgets);
    const OnPage = struct {
        fn declare(form: *SkinnedForm, ui: *Ui) void {
            const page = form.widgets.skin.tokens.colors.get(.idle).get(.surface);
            ui.open(.{ .layout = .{ .sizing = .grow_both }, .decoration = .{ .background = page } });
            SkinnedForm.declare(form, ui);
            ui.close();
        }
    };
    for (std.enums.values(zui_design.Scheme)) |scheme| {
        for (std.enums.values(zui.design.Density)) |density| {
            const theme: zui.Environment.Theme = if (scheme == .light or scheme == .light_high_contrast) .light else .dark;
            const tokens = TokensIn(Ui, (zui_design.Axes{ .theme = theme, .contrast = scheme.environmentContrast(), .spacing = density }).preferences(zui_design.default.factors, .{}));
            var fixture: Fixture = .{};
            try fixture.init();
            defer fixture.deinit();
            var form: SkinnedForm = undefined;
            form.init(.{ .skin = .{ .tokens = &tokens } });
            fixture.driver.viewport = .{ 800, 1000 };
            _ = try fixture.driver.frame(&form, OnPage.declare, &.{});
            _ = try fixture.driver.click(&form, OnPage.declare, SkinnedForm.ids.dropdown);
            const frame = try fixture.driver.focus(&form, OnPage.declare, SkinnedForm.ids.dropdown.indexedChild("option", 0));
            const options: zui_design.AuditOptions = .fromTokens(&tokens, scheme.environmentContrast());
            var room: [16]zui_design.Finding = undefined;
            const findings = zui_design.audit(frame, options, &room);
            for (findings.slice()) |finding| switch (finding.measured) {
                .text_contrast, .focus_ring_contrast => |contrast| std.debug.print("{s} {t}: {t} Lc {d:.1} {d:.2}:1 fg {any} bg {any}\n", .{ scheme.name(), density, finding.measured, contrast.measured.lightness_contrast, contrast.measured.ratio, contrast.foreground, contrast.background }),
                else => std.debug.print("{s} {t}: {any}\n", .{ scheme.name(), density, finding.measured }),
            };
            try testing.expectEqual(0, findings.slice().len + findings.dropped);
        }
    }
}

fn tokensAtBorderWidth(border_width: zui.design.BorderWidth, contrast: zui.Environment.Contrast) zui.design.Tokens(Ui, void) {
    var factors = zui_design.default.factors;
    factors.border_width = border_width;
    var tokens: zui.design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(zui_design.default, .{ .theme = .dark, .contrast = zui_design.contrastDialOf(contrast), .factors = factors }, &tokens);
    return tokens;
}

fn isMutedEdgeOrRim(tokens: *const zui.design.Tokens(Ui, void), state: zui.WidgetState, color: zui.Color) bool {
    if (color.eql(tokens.colors.get(state).get(.outline_muted)) or color.eql(tokens.colors.get(state).get(.rim))) return true;
    for (tokens.elevations.values) |lift| if (lift.rim) |rim| if (color.eql(rim)) return true;
    return false;
}

test "at no border width the design skin draws no muted edge, rim or divider, and a control's edge stays" {
    const tokens = tokensAtBorderWidth(.none, .normal);
    const skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &tokens };
    for (std.enums.values(zui_widgets.Part)) |part| {
        for (std.enums.values(zui.WidgetState)) |state| {
            const style = skin.zuiStyle(part, state, &.{});
            const border = style.border orelse continue;
            const widest = @max(@max(border.widths.left, border.widths.right), @max(border.widths.top, border.widths.bottom));
            if (widest > 0 and isMutedEdgeOrRim(&tokens, state, border.color)) {
                std.debug.print("{t} {t} draws a muted edge or rim {d} wide\n", .{ part, state, widest });
                return error.TestUnexpectedResult;
            }
        }
    }
    const divider_thickness: []const struct { zui_widgets.Part, usize } = &.{
        .{ .divider, 0 },       .{ .menu_separator, 1 }, .{ .toolbar_separator, 0 }, .{ .segmented_separator, 0 },
        .{ .split_divider, 0 }, .{ .tree_guide, 0 },
    };
    for (divider_thickness) |line| try testing.expectEqual(0, skin.zuiStyle(line[0], .idle, &.{}).size[line[1]]);
    try testing.expectEqual(zui.Edges.all(2), skin.zuiStyle(.text_field, .focused, &.{}).focus_ring.?.widths);
    try testing.expectEqual(zui.Edges.all(2), skin.zuiStyle(.text_field_error, .idle, &.{}).border.?.widths);
    try testing.expectEqual(zui.Edges.all(1.5), skin.zuiStyle(.checkbox_box, .idle, &.{}).border.?.widths);
    try testing.expectEqual(zui.Edges.all(2), skin.zuiStyle(.checkbox_box, .idle, &.{}).focus_ring.?.widths);
}

test "a radio's ring and its dot take the indicator's full radius in the design's shape, which draws them as circles" {
    var tokens: zui.design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(zui_design.default, .{ .theme = .dark }, &tokens);
    const skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &tokens };
    for ([_]zui_widgets.Part{ .radio_circle, .radio_circle_selected }) |part| {
        for (std.enums.values(zui.WidgetState)) |state| {
            const style = skin.zuiStyle(part, state, &.{});
            try testing.expectEqual(zui.CornerRadius.all(zui_design.bubble_radius), style.corner_radius);
            try testing.expectEqual(tokens.corner_shapes.get(.indicator), style.corner_shape);
        }
    }

    var sharp_design = zui_design.default;
    sharp_design.shapes.set(.indicator, .sharp);
    var sharp_tokens: zui.design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(sharp_design, .{ .theme = .dark }, &sharp_tokens);
    const sharp_skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &sharp_tokens };
    const asked_for = sharp_skin.zuiStyle(.radio_circle, .idle, &.{});
    try testing.expectEqual(zui.CornerRadius.all(4), asked_for.corner_radius);
    try testing.expectEqual(zui.CornerShape.continuous, asked_for.corner_shape);
}

const ShapedUi = zui.Context(.{ .limits = .{ .max_elements = 16, .max_render_commands = 32 }, .Text = Text, .corner_shapes = .initFull() });

/// The shapes of a part's fill and of its border, drawn at `size` with its
/// style's corners.
fn drawnShapes(ui: *ShapedUi, style: zui_widgets.Style(ShapedUi), size: [2]f32) !struct { fill: zui.CornerShape, ring: zui.CornerShape } {
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 200, 200 } }, .events = &.{} });
    ui.box(.{
        .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) } },
        .decoration = .{ .background = .white, .corner_radius = style.corner_radius, .corner_shape = style.corner_shape, .border = .{ .color = .black, .widths = .all(2), .offset = 2 } },
    });
    const frame = ui.endFrame();
    defer ui.release(frame);
    const commands = frame.commands();
    try testing.expectEqual(2, commands.len);
    return .{ .fill = commands[0].payload.rectangle.corner_shape, .ring = commands[1].payload.border.corner_shape };
}

test "every indicator and bubble part is drawn round, as a circle or a capsule, in a continuous and a chamfer design, and a part short of half its side keeps its shape" {
    var text: Text = .{};
    var ui: ShapedUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    var tokens: zui.design.Tokens(ShapedUi, void) = .{};
    for ([_]zui.CornerShape{ .continuous, .chamfer }) |shape| {
        errdefer std.debug.print("in a {t} design\n", .{shape});
        var factors = zui_design.default.factors;
        factors.corner_shape = shape;
        _ = zui_design.resolve(zui_design.default, .{ .factors = factors }, &tokens);
        try testing.expectEqual(zui_design.bubble_radius, tokens.corner_radii.get(.indicator).top_left);
        const skin: zui_widgets.DesignSkin(ShapedUi) = .{ .tokens = &tokens };
        var full_parts: usize = 0;
        for (std.enums.values(zui_widgets.Part)) |part| {
            errdefer std.debug.print("the part {t}\n", .{part});
            const style = skin.zuiStyle(part, .idle, &.{});
            const radius = style.corner_radius.top_left;
            const sized = style.size[0] > 0 and style.size[1] > 0;
            const full = radius >= zui_design.bubble_radius or (sized and radius >= @min(style.size[0], style.size[1]) / 2);
            if (!full or !std.meta.eql(style.corner_radius, zui.CornerRadius.all(radius))) continue;
            full_parts += 1;
            const sizes: []const [2]f32 = if (sized) &.{style.size} else &.{ .{ 24, 24 }, .{ 64, 20 } };
            for (sizes) |size| {
                const drawn = try drawnShapes(&ui, style, size);
                try testing.expectEqual(zui.CornerShape.round, drawn.fill);
                try testing.expectEqual(zui.CornerShape.round, drawn.ring);
            }
        }
        try testing.expect(full_parts >= 10);

        const button = skin.zuiStyle(.button, .idle, &.{});
        try testing.expect(button.corner_radius.top_left > 0 and button.corner_radius.top_left < 20);
        const kept = try drawnShapes(&ui, button, .{ 100, 40 });
        try testing.expectEqual(shape, kept.fill);
        try testing.expectEqual(shape, kept.ring);
    }
}

test "the design skin's widths keep their ratio to the border width, and none is below 1 at high contrast" {
    const thin = tokensAtBorderWidth(.thin, .normal);
    const thick = tokensAtBorderWidth(.thick, .normal);
    const thin_skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &thin };
    const thick_skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &thick };
    for (std.enums.values(zui_widgets.Part)) |part| {
        const ring_of_its_own = part == .radio_circle_selected or part == .color_swatch_selected;
        if (ring_of_its_own) continue;
        const at_thin = thin_skin.zuiStyle(part, .idle, &.{}).border orelse continue;
        const at_thick = thick_skin.zuiStyle(part, .idle, &.{}).border.?;
        try testing.expectEqual(2 * at_thin.widths.left, at_thick.widths.left);
        try testing.expectEqual(2 * at_thin.widths.top, at_thick.widths.top);
    }

    for (std.enums.values(zui.design.BorderWidth)) |border_width| {
        const tokens = tokensAtBorderWidth(border_width, .high);
        const skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &tokens };
        for (std.enums.values(zui_widgets.Part)) |part| {
            const border = skin.zuiStyle(part, .idle, &.{}).border orelse continue;
            for ([_]f32{ border.widths.left, border.widths.right, border.widths.top, border.widths.bottom }) |width| {
                try testing.expect(width == 0 or width >= 1);
            }
        }
    }
}

test "the design skin's focus ring stands apart from every focused control, filled ones too, in every scheme" {
    const SkinnedForm = EveryWidget(Widgets);
    const OnPage = struct {
        fn declare(form: *SkinnedForm, ui: *Ui) void {
            const page = form.widgets.skin.tokens.colors.get(.idle).get(.surface);
            ui.open(.{ .layout = .{ .sizing = .grow_both }, .decoration = .{ .background = page } });
            SkinnedForm.declare(form, ui);
            ui.close();
        }
    };
    const focused_controls = [_]zui.Id{ SkinnedForm.ids.expanded, SkinnedForm.ids.button } ++ SkinnedForm.ids.variants ++
        [_]zui.Id{ SkinnedForm.ids.checked, SkinnedForm.ids.unchecked, SkinnedForm.ids.slider, SkinnedForm.ids.dropdown };
    for (std.enums.values(zui_design.Scheme)) |scheme| {
        const theme: zui.Environment.Theme = if (scheme == .light or scheme == .light_high_contrast) .light else .dark;
        const tokens = TokensIn(Ui, .{ .theme = theme, .contrast = zui_design.contrastDialOf(scheme.environmentContrast()) });
        const ring_color = tokens.colors.get(.focused).get(.focus);
        var fixture: Fixture = .{};
        try fixture.init();
        defer fixture.deinit();
        var form: SkinnedForm = undefined;
        form.init(.{ .skin = .{ .tokens = &tokens } });
        fixture.driver.viewport = .{ 800, 1000 };
        _ = try fixture.driver.frame(&form, OnPage.declare, &.{});
        for (focused_controls) |control| {
            const frame = try fixture.driver.tabTo(&form, OnPage.declare, control);
            var rings: usize = 0;
            for (frame.commands()) |command| if (command.payload == .border and command.payload.border.color.eql(ring_color)) {
                rings += 1;
            };
            try testing.expectEqual(1, rings);
            var room: [16]zui_design.Finding = undefined;
            var options: zui_design.AuditOptions = .fromTokens(&tokens, scheme.environmentContrast());
            options.checks = .initOne(.focus_ring_contrast);
            const findings = zui_design.audit(frame, options, &room);
            for (findings.slice()) |finding| std.debug.print("{s}, control {x}: {any}\n", .{ scheme.name(), control.hash, finding.measured });
            try testing.expectEqual(0, findings.slice().len + findings.dropped);
        }
    }
}

const InkText = struct {
    const Fonts = struct {
        const Metrics = struct {
            ascent: f32 = 0.93,
            cap_height: f32 = 0.71,

            pub fn scaleFor(_: Metrics, size: f32) f32 {
                return size;
            }

            pub fn lineHeight(_: Metrics, size: f32) f32 {
                return size * 1.2;
            }
        };
        const Box = struct { width: u32, height: u32, offset_from_pen: [2]i32 };

        pub fn fontMetrics(_: Fonts, _: u16) ?Metrics {
            return .{};
        }

        pub fn advance(_: Fonts, _: u16, _: u21) f32 {
            return 0.5;
        }

        pub fn glyphIndex(_: Fonts, _: u16, codepoint: u21) u32 {
            return codepoint;
        }

        pub fn glyphBox(_: Fonts, _: u16, glyph: u32, size: u32) Box {
            const is_sign = glyph == '+';
            return .{
                .width = size * 3 / 10,
                .height = size * @as(u32, if (is_sign) 3 else 7) / 10,
                .offset_from_pen = .{ @intCast(size * (1 + glyph % 3) / 20), -@as(i32, @intCast(size * @as(u32, if (is_sign) 5 else 7) / 10)) },
            };
        }
    };

    pub fn zuiMeasure(_: *InkText, content: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        const glyph_count = std.unicode.utf8CountCodepoints(content) catch unreachable;
        return .{ @as(f32, @floatFromInt(glyph_count)) * (key.size / 2 + key.letter_spacing), key.size * 1.2 };
    }

    pub fn glyphFonts(_: *InkText) Fonts {
        return .{};
    }
};

test "a label centered by its ink is one element, drawn where an element padding it would draw it" {
    const InkUi = zui.Context(.{ .limits = .{ .max_elements = 64, .max_render_commands = 128 }, .Text = InkText });
    const Label = struct {
        content: []const u8,
        kind: enum { centered, beside, on_baseline },

        const lead: InkUi.TextStyle = .{ .size = 17 };
        const own: InkUi.TextStyle = .{ .size = 12.5 };

        fn declare(label: @This(), ui: *InkUi) void {
            switch (label.kind) {
                .centered => zui_widgets.centeredText(ui, label.content, own, .both),
                .beside => zui_widgets.centeredText(ui, label.content, own, .vertical),
                .on_baseline => zui_widgets.textOnBaseline(ui, label.content, own, lead),
            }
        }

        fn begin(ui: *InkUi, scale: f32) void {
            ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 200, 100 }, .scale = @splat(scale) } });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(71.3), .height = .fixed(37.4) }, .padding = .{ .left = 3.1 }, .child_alignment = .{ .x = .center, .y = .center } } });
        }
    };
    var text: InkText = .{};
    var ui: InkUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    var padded_count: u32 = 0;
    for (zui_testing.reference_scales) |scale| for ([_][]const u8{ "Save", "12", "+", "\u{e001}" }) |content| for (std.enums.values(@FieldType(Label, "kind"))) |kind| {
        errdefer std.debug.print("{s}, {t}, at {d}\n", .{ content, kind, scale });
        const label: Label = .{ .content = content, .kind = kind };
        Label.begin(&ui, scale);
        label.declare(&ui);
        ui.close();
        const drawn = ui.endFrame();
        defer ui.release(drawn);
        const text_index = 2;
        try testing.expectEqual(text_index + 1, drawn.elementCount());
        const element = drawn.inspect(text_index);
        if (!std.meta.eql(element.layout.padding, .zero)) padded_count += 1;

        Label.begin(&ui, scale);
        ui.open(.{ .layout = .{ .padding = element.layout.padding } });
        ui.text(content, element.content.text.style);
        ui.close();
        ui.close();
        const in_an_element = ui.endFrame();
        defer ui.release(in_an_element);
        try testing.expectEqual(1, drawn.commands().len);
        try testing.expectEqual(in_an_element.commands()[0].bounds, drawn.commands()[0].bounds);
    };
    try testing.expect(padded_count > zui_testing.reference_scales.len);
}
