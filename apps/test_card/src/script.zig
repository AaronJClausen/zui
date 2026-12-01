const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const card_file = @import("card.zig");

const Scene = card_file.Scene;
const Values = card_file.Values;
const ids = card_file.ids;

/// One thing a step does to the card, one a frame.
pub const Action = union(enum) {
    point_at: Aim,
    /// The primary button down where the pointer is.
    press,
    release,
    key: zui.Key,
    type_text: []const u8,
};

/// Where the pointer goes.
pub const Aim = union(enum) {
    /// Over the `identity` region, which takes no input, where the scenes
    /// rest it.
    resting,
    /// The point at `fraction` of the element's width and height in the
    /// last frame; past 1 is beyond its end.
    element: struct { id: zui.Id, fraction: [2]f32 = .{ 0.5, 0.5 } },
};

/// What the card shows once a step's actions have settled.
pub const Expected = struct {
    values: Values = .{},
    field: []const u8 = "zui",
    focused: zui.Id = .none,
    /// The scene whose frame, drawn with these values, the card's frame is.
    scene: ?Scene = null,
};

pub const Step = struct {
    does: []const u8,
    actions: []const Action,
    expected: Expected,
};

fn pointAt(id: zui.Id) Action {
    return .{ .point_at = .{ .element = .{ .id = id } } };
}

const clicked: Values = .{ .clicks = 1 };
const unchecked: Values = .{ .clicks = 1, .checked = false };
const slid: Values = .{ .clicks = 1, .checked = false, .level = 1 };

/// The script `--script` runs, each step checked once its actions settle.
pub const steps = [_]Step{
    .{ .does = "hover the button", .actions = &.{pointAt(ids.button)}, .expected = .{ .scene = .hovered } },
    .{ .does = "press the button", .actions = &.{.press}, .expected = .{ .focused = ids.button, .scene = .pressed } },
    .{ .does = "release the button", .actions = &.{.release}, .expected = .{ .values = clicked, .focused = ids.button, .scene = .hovered } },
    .{ .does = "rest the pointer", .actions = &.{.{ .point_at = .resting }}, .expected = .{ .values = clicked, .focused = ids.button, .scene = .rest } },
    .{ .does = "click the page, which clears the focus", .actions = &.{ .press, .release }, .expected = .{ .values = clicked, .scene = .rest } },
    .{ .does = "Tab to the anchor", .actions = &.{.{ .key = .tab }}, .expected = .{ .values = clicked, .focused = ids.tooltip_anchor, .scene = .focused } },
    .{ .does = "open the dialog with Enter", .actions = &.{.{ .key = .enter }}, .expected = .{ .values = clicked, .scene = .dialog } },
    .{ .does = "close the dialog with Escape", .actions = &.{.{ .key = .escape }}, .expected = .{ .values = clicked, .focused = ids.tooltip_anchor, .scene = .focused } },
    .{ .does = "Tab to the button", .actions = &.{.{ .key = .tab }}, .expected = .{ .values = clicked, .focused = ids.button } },
    .{ .does = "Tab to the checkbox", .actions = &.{.{ .key = .tab }}, .expected = .{ .values = clicked, .focused = ids.checkbox } },
    .{ .does = "uncheck the checkbox with Space", .actions = &.{.{ .key = .space }}, .expected = .{ .values = unchecked, .focused = ids.checkbox } },
    .{ .does = "Tab to the slider", .actions = &.{.{ .key = .tab }}, .expected = .{ .values = unchecked, .focused = ids.slider } },
    .{ .does = "Tab to the text field", .actions = &.{.{ .key = .tab }}, .expected = .{ .values = unchecked, .focused = ids.text_field } },
    .{
        .does = "drag the slider past its end",
        .actions = &.{ pointAt(ids.slider), .press, .{ .point_at = .{ .element = .{ .id = ids.slider, .fraction = .{ 1.5, 0.5 } } } }, .release },
        .expected = .{ .values = slid, .focused = ids.slider },
    },
    .{ .does = "click into the text field", .actions = &.{ pointAt(ids.text_field), .press, .release }, .expected = .{ .values = slid, .focused = ids.text_field } },
    .{ .does = "type into the text field", .actions = &.{.{ .type_text = " ok" }}, .expected = .{ .values = slid, .field = "zui ok", .focused = ids.text_field } },
};

/// The step a broken button fails the script at.
pub const press_step = 1;

/// One action as a host is handed it, its positions in the card's layout
/// units.
pub const Input = union(enum) {
    pointer_move: [2]f32,
    press: [2]f32,
    release: [2]f32,
    key: zui.Key,
    text: []const u8,
};

/// What a host delivers before the card's next frame: the next input, if
/// the script has one, and the pointer as the script holds it, which a host
/// that samples its input's state reports every frame.
pub const Delivery = struct {
    input: ?Input = null,
    pointer: [2]f32,
    primary_down: bool,
};

/// What the identity region names the scene in a scripted run, in the
/// card's frame and in the scene's it is compared with.
pub const scene_caption = "script";

/// Why a step failed.
pub const Failure = struct {
    step_index: usize = 0,
    buffer: [2048]u8 = undefined,
    length: usize = 0,

    pub fn message(failure: *const Failure) []const u8 {
        return failure.buffer[0..failure.length];
    }
};

/// How a scripted run ended.
pub const Outcome = union(enum) {
    /// No `--script`.
    not_asked,
    /// The host has no way to deliver the script's input.
    unsupported,
    /// The run ended before the last step settled.
    unfinished: usize,
    passed,
    failed: Failure,

    /// Whether the run fails the process.
    pub fn fails(outcome: Outcome) bool {
        return outcome == .unfinished or outcome == .failed;
    }

    pub fn log(outcome: *const Outcome) void {
        switch (outcome.*) {
            .not_asked => {},
            .unsupported => std.log.warn("zui_test_card: this host cannot deliver the script's input, so the script did not run", .{}),
            .unfinished => |step_index| std.log.err("zui_test_card: the run ended at step {d} of {d}, \"{s}\", before the script did", .{ step_index + 1, steps.len, steps[step_index].does }),
            .passed => std.log.info("zui_test_card: the script passed: {d} steps, each one's values, focus and scene as expected", .{steps.len}),
            .failed => |*failure| std.log.err("zui_test_card: the script failed at {s}", .{failure.message()}),
        }
    }
};

/// The script run against `Card(Ui)`, in a scripted card's frames: each
/// step's actions handed out one a frame for the host to deliver, then,
/// once they settle, the values the `controls` region prints, the focus,
/// and the step's scene, drawn with those values by a reference card in a
/// context of its own, compared command by command with the card's frame.
pub fn Run(comptime Ui: type) type {
    return struct {
        const Self = @This();
        const CardOnUi = card_file.Card(Ui);

        reference: Reference,
        step_index: usize = 0,
        action_index: usize = 0,
        frames_to_wait: u32 = card_file.settling_frames,
        pointer: [2]f32 = card_file.resting_pointer,
        primary_down: bool = false,
        outcome: Outcome = .{ .unfinished = 0 },

        const Reference = struct {
            ui: Ui,
            card: CardOnUi,
            builder: zui.RecordBuilder,
            events: [64]zui.Event,
            text_bytes: [256]u8,
        };

        /// A run of the script on `scripted`, which it makes scripted, its
        /// reference card in `gpa` measuring with `text`.
        pub fn create(gpa: std.mem.Allocator, io: std.Io, text: anytype, scripted: *CardOnUi) !*Self {
            const run = try gpa.create(Self);
            errdefer gpa.destroy(run);
            run.* = .{ .reference = undefined };
            const reference = &run.reference;
            reference.ui = try .init(gpa, io, text);
            reference.card.init(scripted.tokens, scripted.identity);
            reference.card.scene_caption = scene_caption;
            reference.builder = .init(&reference.events, &reference.text_bytes);
            scripted.scripted = true;
            scripted.scene_caption = scene_caption;
            return run;
        }

        pub fn destroy(run: *Self, gpa: std.mem.Allocator) void {
            run.reference.ui.deinit(gpa);
            gpa.destroy(run);
        }

        pub fn finished(run: *const Self) bool {
            return run.outcome != .unfinished;
        }

        /// After each of the scripted card's frames: checks the step whose
        /// actions have settled, and returns what the host delivers before
        /// the next frame, or null once the script has passed or failed.
        pub fn afterFrame(run: *Self, card: *const CardOnUi, ui: *const Ui, frame: *const Ui.Frame) ?Delivery {
            if (run.finished()) return null;
            if (run.frames_to_wait > 1) {
                run.frames_to_wait -= 1;
                return run.holding(null);
            }
            if (run.action_index == steps[run.step_index].actions.len) {
                if (!run.passes(card, ui, frame)) return null;
                run.step_index += 1;
                run.action_index = 0;
                run.outcome = .{ .unfinished = run.step_index };
                if (run.step_index == steps.len) {
                    run.outcome = .passed;
                    return null;
                }
            }
            return run.act(frame);
        }

        fn holding(run: *const Self, input: ?Input) Delivery {
            return .{ .input = input, .pointer = run.pointer, .primary_down = run.primary_down };
        }

        fn act(run: *Self, frame: *const Ui.Frame) ?Delivery {
            const step = steps[run.step_index];
            const action = step.actions[run.action_index];
            run.action_index += 1;
            run.frames_to_wait = if (run.action_index == step.actions.len) card_file.settling_frames else 1;
            const input: Input = switch (action) {
                .point_at => |aim| moved: {
                    run.pointer = positionOf(aim, frame) orelse {
                        run.fail("it aims at {s}, which the last frame did not place", .{nameOf(aim.element.id)});
                        return null;
                    };
                    break :moved .{ .pointer_move = run.pointer };
                },
                .press => pressed: {
                    run.primary_down = true;
                    break :pressed .{ .press = run.pointer };
                },
                .release => released: {
                    run.primary_down = false;
                    break :released .{ .release = run.pointer };
                },
                .key => |key| .{ .key = key },
                .type_text => |typed| .{ .text = typed },
            };
            return run.holding(input);
        }

        fn positionOf(aim: Aim, frame: *const Ui.Frame) ?[2]f32 {
            return switch (aim) {
                .resting => card_file.resting_pointer,
                .element => |element| if (frame.rectOf(element.id)) |rect| .{ rect.x + rect.width * element.fraction[0], rect.y + rect.height * element.fraction[1] } else null,
            };
        }

        fn passes(run: *Self, card: *const CardOnUi, ui: *const Ui, frame: *const Ui.Frame) bool {
            const expected = steps[run.step_index].expected;
            var found_buffer: [96]u8 = undefined;
            var expected_buffer: [96]u8 = undefined;
            const found_values = printedValues(&found_buffer, card.values, card.field.slice());
            const expected_values = printedValues(&expected_buffer, expected.values, expected.field);
            if (!std.mem.eql(u8, found_values, expected_values)) {
                run.fail("the controls print {s}, expected {s}", .{ found_values, expected_values });
                return false;
            }
            const focused = ui.focusedId();
            if (focused.hash != expected.focused.hash) {
                run.fail("{s} has focus, expected {s}", .{ nameOf(focused), nameOf(expected.focused) });
                return false;
            }
            const scene = expected.scene orelse return true;
            return run.matchesScene(scene, expected, frame);
        }

        fn matchesScene(run: *Self, scene: Scene, expected: Expected, frame: *const Ui.Frame) bool {
            const reference = &run.reference;
            reference.card.scale_without_host = frame.params.scale;
            for (1..card_file.settling_frames) |_| {
                reference.card.values = expected.values;
                reference.card.field.set(expected.field);
                reference.ui.release(reference.card.declareWithoutHost(&reference.ui, &reference.builder, scene, scene));
            }
            reference.card.values = expected.values;
            reference.card.field.set(expected.field);
            const drawn = reference.card.declareWithoutHost(&reference.ui, &reference.builder, scene, if (scene == .rest) .hovered else .rest);
            defer reference.ui.release(drawn);

            const expected_commands = drawn.commands();
            const found_commands = frame.commands();
            const compared = @min(expected_commands.len, found_commands.len);
            for (expected_commands[0..compared], found_commands[0..compared], 0..) |expected_command, found_command, index| {
                const expected_one: [1]@TypeOf(expected_command) = .{expected_command};
                const found_one: [1]@TypeOf(found_command) = .{found_command};
                if (zui_design.hashCommands(&expected_one) == zui_design.hashCommands(&found_one)) continue;
                run.fail("its frame differs from the `{t}` scene's at command {d} of {d}:\n  expected: {any}\n  found:    {any}", .{ scene, index, expected_commands.len, expected_command, found_command });
                return false;
            }
            if (expected_commands.len != found_commands.len) {
                run.fail("its frame has {d} commands, and the `{t}` scene's {d}", .{ found_commands.len, scene, expected_commands.len });
                return false;
            }
            return true;
        }

        fn fail(run: *Self, comptime format: []const u8, arguments: anytype) void {
            var failure: Failure = .{ .step_index = run.step_index };
            var writer: std.Io.Writer = .fixed(&failure.buffer);
            writer.print("step {d} of {d}, \"{s}\": " ++ format, .{ run.step_index + 1, steps.len, steps[run.step_index].does } ++ arguments) catch {};
            failure.length = writer.end;
            run.outcome = .{ .failed = failure };
        }
    };
}

/// The values as the `controls` region prints them.
fn printedValues(buffer: []u8, values: Values, field: []const u8) []const u8 {
    return std.fmt.bufPrint(buffer, "clicks {d}, {s}, {d:.2}, \"{s}\"", .{ values.clicks, if (values.checked) "on" else "off", values.level, field }) catch buffer;
}

fn nameOf(id: zui.Id) []const u8 {
    if (id.isNone()) return "nothing";
    inline for (@typeInfo(@TypeOf(ids)).@"struct".fields) |field| {
        if (@field(ids, field.name).hash == id.hash) return "`" ++ field.name ++ "`";
    }
    return "another element";
}
