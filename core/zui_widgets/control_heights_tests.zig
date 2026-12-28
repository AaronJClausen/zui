const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_widgets = @import("zui_widgets.zig");
const zui_design = @import("zui_design");

const testing = std.testing;
const Text = zui_testing.FixedMetricsText(u16);
const Ui = zui.Context(.{
    .limits = .{
        .max_elements = 512,
        .max_text_bytes = 8192,
        .max_depth = 24,
        .max_render_commands = 1024,
        .state_slots = 512,
        .measure_cache_entries = 1024,
    },
    .Text = Text,
});
const Tokens = zui.design.Tokens(Ui, void);
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));

const Choice = enum { first, second };

const Controls = struct {
    const ids = zui.ids(.{
        "small_button", "medium_button", "large_button", "checkbox", "radio",  "toggle", "segmented", "text_field", "errored_field", "search_field",
        "dropdown",     "stepper",       "tabs",         "pills",    "places", "path",   "chip",      "link",       "disclosure",    "menu",
    });

    widgets: Widgets,
    menu_open: bool = false,
    checked: bool = true,
    on: bool = true,
    expanded: bool = false,
    chosen: bool = false,
    count: u8 = 7,
    place: usize = 1,
    choices: [4]Choice = @splat(.second),
    quality: usize = 0,
    bytes: [3][16]u8 = undefined,
    texts: [3]zui_widgets.EditableText = undefined,

    fn init(controls: *Controls, tokens: *const Tokens) void {
        controls.* = .{ .widgets = .{ .skin = .{ .tokens = tokens } } };
        for (&controls.texts, &controls.bytes, [_][]const u8{ "typed", "wrong", "sought" }) |*text, *bytes, initial| text.* = .init(bytes, initial);
    }

    fn declare(controls: *Controls, ui: *Ui) void {
        const widgets = controls.widgets;
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(1200) }, .child_gap = 10 } });
        _ = widgets.button(ui, ids.small_button, "small", .{ .size = .small });
        _ = widgets.button(ui, ids.medium_button, "medium", .{});
        _ = widgets.button(ui, ids.large_button, "large", .{ .size = .large });
        _ = widgets.checkbox(ui, ids.checkbox, "checkbox", &controls.checked, .{});
        _ = widgets.radioGroup(ui, ids.radio, &controls.choices[0], .{ .labels = .{ .first = "radio", .second = "other radio" } });
        _ = widgets.toggle(ui, ids.toggle, "toggle", &controls.on, .{});
        _ = widgets.segmented(ui, ids.segmented, &controls.choices[1], .{ .labels = .{ .first = "segment", .second = "other segment" } });
        _ = widgets.textField(ui, ids.text_field, &controls.texts[0], .{});
        _ = widgets.textField(ui, ids.errored_field, &controls.texts[1], .{ .error_message = "message" });
        _ = widgets.searchField(ui, ids.search_field, &controls.texts[2], .{});
        _ = widgets.dropdown(ui, ids.dropdown, &controls.quality, &.{ "dropdown", "option" }, .{});
        _ = widgets.numberStepper(ui, ids.stepper, &controls.count, .{ .max = 9 });
        _ = widgets.tabs(ui, ids.tabs, &controls.choices[2], .{ .labels = .{ .first = "tab", .second = "other tab" } });
        _ = widgets.tabs(ui, ids.pills, &controls.choices[3], .{ .style = .pill, .labels = .{ .first = "pill", .second = "other pill" } });
        _ = widgets.navigationList(ui, ids.places, &.{ .{ .label = "place", .count = "12" }, .{ .label = "other place" } }, &controls.place, .{});
        _ = widgets.breadcrumbs(ui, ids.path, &.{ "crumb", "current crumb" }, .{});
        _ = widgets.chip(ui, ids.chip, "chip", .{ .selected = &controls.chosen });
        _ = widgets.link(ui, ids.link, "link", "https://example.com");
        _ = widgets.disclosure(ui, ids.disclosure, "disclosure", &controls.expanded);
        if (widgets.menu(ui, ids.menu, ids.medium_button, &controls.menu_open, .{})) |menu| {
            _ = menu.item(ui, "menu item", .{});
            menu.end(ui);
        }
        ui.close();
    }
};

const LabeledControl = struct { id: zui.Id, text: []const u8 };

const closed_controls = [_]LabeledControl{
    .{ .id = Controls.ids.small_button, .text = "small" },
    .{ .id = Controls.ids.medium_button, .text = "medium" },
    .{ .id = Controls.ids.large_button, .text = "large" },
    .{ .id = Controls.ids.checkbox, .text = "checkbox" },
    .{ .id = Controls.ids.radio.indexedChild("option", 0), .text = "radio" },
    .{ .id = Controls.ids.toggle, .text = "toggle" },
    .{ .id = Controls.ids.segmented.indexedChild("segment", 0), .text = "segment" },
    .{ .id = Controls.ids.text_field, .text = "typed" },
    .{ .id = Controls.ids.errored_field, .text = "wrong" },
    .{ .id = Controls.ids.search_field, .text = "sought" },
    .{ .id = Controls.ids.dropdown, .text = "dropdown" },
    .{ .id = Controls.ids.stepper, .text = "7" },
    .{ .id = Controls.ids.stepper.child("increment"), .text = "+" },
    .{ .id = Controls.ids.tabs.indexedChild("tab", 0), .text = "tab" },
    .{ .id = Controls.ids.pills.indexedChild("tab", 0), .text = "pill" },
    .{ .id = Controls.ids.places.indexedChild("item", 0), .text = "place" },
    .{ .id = Controls.ids.places.indexedChild("item", 0), .text = "12" },
    .{ .id = Controls.ids.path.indexedChild("crumb", 0), .text = "crumb" },
    .{ .id = Controls.ids.chip, .text = "chip" },
    .{ .id = Controls.ids.link, .text = "link" },
    .{ .id = Controls.ids.disclosure, .text = "disclosure" },
};
const menu_item: LabeledControl = .{ .id = Controls.ids.menu.indexedChild("item", 0), .text = "menu item" };
const dropdown_option: LabeledControl = .{ .id = Controls.ids.dropdown.indexedChild("option", 1), .text = "option" };

fn lineOf(frame: *const Ui.Frame, content: []const u8) !zui.Rect {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return command.bounds;
    }
    return error.TextNotDrawn;
}

fn expectLineCentered(frame: *const Ui.Frame, control: LabeledControl) !void {
    errdefer std.debug.print("in the control of \"{s}\"\n", .{control.text});
    const line = try lineOf(frame, control.text);
    const bounds = frame.rectOf(control.id) orelse return error.ControlNotDeclared;
    try testing.expect(line.height <= bounds.height);
    try testing.expectApproxEqAbs(bounds.y + bounds.height / 2, line.y + line.height / 2, 0.5);
}

fn spacedAt(spacing: zui.design.Spacing) zui.design.Factors {
    var factors = zui_design.default.factors;
    factors.spacing = spacing;
    return factors;
}

test "every control holds its line of text, centered, at every spacing, text scale and pointer" {
    for (std.enums.values(zui.design.Spacing)) |spacing| for ([_]f32{ 1, 1.25, 1.5, 2 }) |text_scale| for ([_]zui.design.Pointer{ .fine, .coarse }) |pointer| {
        errdefer std.debug.print("at {t} spacing, a text scale of {d} and a {t} pointer\n", .{ spacing, text_scale, pointer });
        var tokens: Tokens = .{};
        _ = zui_design.resolve(zui_design.default, .{ .factors = spacedAt(spacing), .text_scale = text_scale, .pointer = pointer }, &tokens);
        var text: Text = .{};
        var ui: Ui = try .init(testing.allocator, testing.io, &text);
        defer ui.deinit(testing.allocator);
        var driver: zui_testing.Driver(Ui) = .{ .ui = &ui, .viewport = .{ 1280, 3000 } };
        var controls: Controls = undefined;
        controls.init(&tokens);

        var frame = try driver.frame(&controls, Controls.declare, &.{});
        for (closed_controls) |control| try expectLineCentered(frame, control);
        controls.menu_open = true;
        frame = try driver.frame(&controls, Controls.declare, &.{});
        try expectLineCentered(frame, menu_item);
        controls.menu_open = false;
        _ = try driver.frame(&controls, Controls.declare, &.{});
        _ = try driver.click(&controls, Controls.declare, Controls.ids.dropdown);
        frame = try driver.frame(&controls, Controls.declare, &.{});
        try expectLineCentered(frame, dropdown_option);
    };
}

const RegularHeights = struct {
    small: f32,
    medium: f32,
    large: f32,
    segment: f32,
    link: f32 = 24,

    fn of(heights: RegularHeights, control: LabeledControl) f32 {
        const ids = Controls.ids;
        const is = struct {
            fn oneOf(id: zui.Id, listed: []const zui.Id) bool {
                for (listed) |other| if (id.hash == other.hash) return true;
                return false;
            }
        };
        if (is.oneOf(control.id, &.{ids.large_button})) return heights.large;
        if (is.oneOf(control.id, &.{ids.link})) return heights.link;
        if (is.oneOf(control.id, &.{ ids.segmented.indexedChild("segment", 0), ids.pills.indexedChild("tab", 0) })) return heights.segment;
        if (is.oneOf(control.id, &.{ ids.small_button, ids.checkbox, ids.radio.indexedChild("option", 0), ids.toggle, ids.path.indexedChild("crumb", 0), ids.chip })) return heights.small;
        return heights.medium;
    }
};

test "no control is taller at regular text than the height its spacing gives it" {
    const at_each_spacing: std.EnumArray(zui.design.Spacing, RegularHeights) = .init(.{
        .compact = .{ .small = 24, .medium = 28, .large = 36, .segment = 26 },
        .snug = .{ .small = 26, .medium = 32, .large = 40, .segment = 30 },
        .comfortable = .{ .small = 28, .medium = 36, .large = 44, .segment = 34 },
        .airy = .{ .small = 30, .medium = 40, .large = 48, .segment = 38 },
        .roomy = .{ .small = 32, .medium = 44, .large = 52, .segment = 40 },
    });
    for (std.enums.values(zui.design.Spacing)) |spacing| {
        var tokens: Tokens = .{};
        _ = zui_design.resolve(zui_design.default, .{ .factors = spacedAt(spacing) }, &tokens);
        var text: Text = .{};
        var ui: Ui = try .init(testing.allocator, testing.io, &text);
        defer ui.deinit(testing.allocator);
        var driver: zui_testing.Driver(Ui) = .{ .ui = &ui, .viewport = .{ 1280, 3000 } };
        var controls: Controls = undefined;
        controls.init(&tokens);
        const frame = try driver.frame(&controls, Controls.declare, &.{});
        for (closed_controls) |control| {
            errdefer std.debug.print("\"{s}\" at {t} spacing\n", .{ control.text, spacing });
            try testing.expectEqual(at_each_spacing.get(spacing).of(control), frame.rectOf(control.id).?.height);
        }
    }
}

test "a check box, a switch, a badge and a scroll thumb keep their size at large text" {
    const marks = [_]zui_widgets.Part{ .checkbox_box, .checkbox_mark, .radio_circle, .toggle_track, .toggle_thumb, .badge, .scroll_thumb };
    for (std.enums.values(zui.design.Spacing)) |spacing| {
        var regular: Tokens = .{};
        var large: Tokens = .{};
        _ = zui_design.resolve(zui_design.default, .{ .factors = spacedAt(spacing) }, &regular);
        _ = zui_design.resolve(zui_design.default, .{ .factors = spacedAt(spacing), .text_scale = 2 }, &large);
        const regular_skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &regular };
        const large_skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &large };
        for (marks) |mark| try testing.expectEqual(regular_skin.zuiStyle(mark, .idle, &.{}).size, large_skin.zuiStyle(mark, .idle, &.{}).size);
    }
}

const Marks = struct {
    const ids = zui.ids(.{ "checkbox", "toggle", "link" });

    widgets: Widgets,
    checked: bool = true,
    on: bool = true,
    follows: u32 = 0,

    fn declare(marks: *Marks, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .padding = .all(40), .child_gap = 40 } });
        _ = marks.widgets.checkbox(ui, ids.checkbox, "", &marks.checked, .{ .label = "Box" });
        _ = marks.widgets.toggle(ui, ids.toggle, "", &marks.on, .{ .label = "Switch" });
        if (marks.widgets.link(ui, ids.link, "?", "https://example.com")) marks.follows += 1;
        ui.close();
    }
};

const DrawnSize = struct { tag: std.meta.Tag(Ui.RenderCommand.Payload), size: [2]f32 };

fn drawnSizes(frame: *const Ui.Frame, sizes: []DrawnSize) []DrawnSize {
    var count: usize = 0;
    for (frame.commands()) |command| {
        sizes[count] = .{ .tag = command.payload, .size = .{ command.bounds.width, command.bounds.height } };
        count += 1;
    }
    return sizes[0..count];
}

fn hitRectOf(frame: *const Ui.Frame, id: zui.Id) zui.Rect {
    return frame.inspect(frame.lookup(id.hash).?).hit_rect;
}

test "with a coarse pointer a check box, a switch and a link draw at their fine size and are hit across the touch floor" {
    var fine: Tokens = .{};
    var coarse: Tokens = .{};
    _ = zui_design.resolve(zui_design.default, .{}, &fine);
    _ = zui_design.resolve(zui_design.default, .{ .pointer = .coarse }, &coarse);
    var fine_sizes: [64]DrawnSize = undefined;
    var coarse_sizes: [64]DrawnSize = undefined;
    var drawn: [2][]DrawnSize = undefined;
    var link_rects: [2]zui.Rect = undefined;
    for ([_]*const Tokens{ &fine, &coarse }, [_][]DrawnSize{ &fine_sizes, &coarse_sizes }, 0..) |tokens, sizes, index| {
        var text: Text = .{};
        var ui: Ui = try .init(testing.allocator, testing.io, &text);
        defer ui.deinit(testing.allocator);
        var driver: zui_testing.Driver(Ui) = .{ .ui = &ui };
        var marks: Marks = .{ .widgets = .{ .skin = .{ .tokens = tokens } } };
        const frame = try driver.frame(&marks, Marks.declare, &.{});
        drawn[index] = drawnSizes(frame, sizes);
        link_rects[index] = frame.rectOf(Marks.ids.link).?;
        if (tokens == &coarse) {
            for ([_]zui.Id{ Marks.ids.checkbox, Marks.ids.toggle, Marks.ids.link }) |id| {
                const hit = hitRectOf(frame, id);
                try testing.expect(hit.width >= zui_design.touch_floor and hit.height >= zui_design.touch_floor);
            }
            _ = try driver.clickAt(&marks, Marks.declare, Marks.ids.checkbox, .{ -0.3, 0.5 });
            try testing.expect(!marks.checked);
            _ = try driver.clickAt(&marks, Marks.declare, Marks.ids.link, .{ 0.5, -0.3 });
            try testing.expectEqual(1, marks.follows);
        }
    }
    try testing.expectEqualSlices(DrawnSize, drawn[0], drawn[1]);
    try testing.expectEqual(link_rects[0].width, link_rects[1].width);
    try testing.expectEqual(link_rects[0].height, link_rects[1].height);
}

test "with a coarse pointer the marks keep their fine size" {
    const marks = [_]zui_widgets.Part{ .checkbox_box, .checkbox_mark, .radio_circle, .toggle_track, .toggle_thumb, .badge, .link, .chip_close, .banner_close };
    for (std.enums.values(zui.design.Spacing)) |spacing| {
        var fine: Tokens = .{};
        var coarse: Tokens = .{};
        _ = zui_design.resolve(zui_design.default, .{ .factors = spacedAt(spacing) }, &fine);
        _ = zui_design.resolve(zui_design.default, .{ .factors = spacedAt(spacing), .pointer = .coarse }, &coarse);
        const fine_skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &fine };
        const coarse_skin: zui_widgets.DesignSkin(Ui) = .{ .tokens = &coarse };
        for (marks) |mark| try testing.expectEqual(fine_skin.zuiStyle(mark, .idle, &.{}).size, coarse_skin.zuiStyle(mark, .idle, &.{}).size);
        try testing.expectEqual([2]f32{ zui_design.touch_floor, zui_design.touch_floor }, coarse_skin.zuiStyle(.link, .idle, &.{}).hit_size);
    }
}

const stepper_icon_font = 7;
const stepper_signs: zui.design.IconSet = signs: {
    var set: zui.design.IconSet = .{ .codepoints = .initFill(0xe000) };
    set.codepoints.set(.minus, 0xe001);
    set.codepoints.set(.plus, 0xe002);
    break :signs set;
};

const SteppedCount = struct {
    widgets: Widgets,
    count: u8 = 5,

    fn declare(app: *SteppedCount, ui: *Ui) void {
        _ = app.widgets.numberStepper(ui, Controls.ids.stepper, &app.count, .{ .max = 9 });
    }
};

fn expectInkBoxCentered(frame: *const Ui.Frame, button: zui.Id, sign: []const u8) !void {
    const sign_bounds = try lineOf(frame, sign);
    const button_bounds = frame.rectOf(button) orelse return error.ControlNotDeclared;
    try testing.expectApproxEqAbs(button_bounds.x + button_bounds.width / 2, sign_bounds.x + sign_bounds.width / 2, 0.5);
    try testing.expectApproxEqAbs(button_bounds.y + button_bounds.height / 2, sign_bounds.y + sign_bounds.height / 2, 0.5);
}

test "a number stepper's signs are icons centered in their buttons at every spacing, text scale and direction" {
    var design = zui_design.default;
    design.icons = stepper_signs;
    design.type.fonts.icons = stepper_icon_font;
    for (std.enums.values(zui.design.Spacing)) |spacing| for ([_]f32{ 0.75, 1, 1.5, 2 }) |text_scale| for ([_]zui.ReadingDirection{ .left_to_right, .right_to_left }) |direction| {
        errdefer std.debug.print("at {t} spacing, a text scale of {d}, {t}\n", .{ spacing, text_scale, direction });
        var tokens: Tokens = .{};
        _ = zui_design.resolve(design, .{ .factors = spacedAt(spacing), .text_scale = text_scale }, &tokens);
        var text: Text = .{};
        var ui: Ui = try .init(testing.allocator, testing.io, &text);
        defer ui.deinit(testing.allocator);
        var driver: zui_testing.Driver(Ui) = .{ .ui = &ui };
        var app: SteppedCount = .{ .widgets = .{ .skin = .{ .tokens = &tokens } } };

        const frame = try driver.frame(&app, SteppedCount.declare, &.{.{ .environment = .{ .direction = direction } }});
        try expectInkBoxCentered(frame, Controls.ids.stepper.child("decrement"), "\u{e001}");
        try expectInkBoxCentered(frame, Controls.ids.stepper.child("increment"), "\u{e002}");
        try testing.expectEqual(0, frame.diagnostics.missing_icons);
    };
}
