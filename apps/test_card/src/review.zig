const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_widgets = @import("zui_widgets");
const card_file = @import("card.zig");
const text_file = @import("text.zig");

const Scene = card_file.Scene;
const Region = card_file.Region;

/// The window a target opens for the review.
pub const window_size: [2]u32 = .{ 1040, 760 };

const pane_size: [2]f32 = .{ 480, 288 };
const row_height = 18;
const unknown_list_height = 400;
/// Frames a new scene's list asks for the focus: it can take it only once the frame before has shown it overflow.
const focus_attempts = 8;

/// The review's elements its tests reach by id.
pub const ids = zui.ids(.{ "review", "previous", "next", "approve", "difference_toggle", "quit", "text_list", "approved_pane", "drawn_pane" });

/// The pixels of one region of the card that differ between a scene's
/// approved image and the one drawn now.
pub const RegionDifference = struct {
    /// Null for the pixels outside every region.
    region: ?Region,
    pixels: u32,
    /// The largest difference of a channel, in levels of 8 bits.
    largest_difference: u8,
};

pub const LineChange = enum {
    unchanged,
    /// Only in the approved text.
    approved_only,
    /// Only in the drawn text.
    drawn_only,
    /// Unchanged lines left out: `number` says how many.
    gap,
};

/// A line of a snapshot's difference, or a gap of unchanged lines.
pub const DifferingLine = struct {
    change: LineChange,
    /// The line's number in its own file, counted from 1; for a gap, the lines left out.
    number: u32,
    text: []const u8,
};

/// One snapshot file's lines that differ, each with its neighbours.
pub const FileDifference = struct {
    name: []const u8,
    lines: []const DifferingLine,
};

/// How the drawing of a scene is from its approved files, which the review
/// shows and approving ends.
pub const SceneDifference = struct {
    scene: Scene,
    /// The directory holds no approved image of the scene.
    image_missing: bool = false,
    differing_pixels: u32 = 0,
    regions: []const RegionDifference = &.{},
    /// The snapshots that differ, `pixels` and `cells`.
    files: []const FileDifference = &.{},
    /// The scene's cells snapshot differs, so the terminal's own snapshot of it, which approving here leaves alone, will probably differ too.
    terminal_snapshot_stale: bool = false,

    pub fn differs(difference: SceneDifference) bool {
        return difference.image_missing or difference.differing_pixels != 0 or difference.files.len != 0;
    }

    fn rowCount(difference: SceneDifference) usize {
        var rows: usize = 0;
        for (difference.files) |file| rows += 1 + file.lines.len;
        return rows;
    }
};

const context_lines = 2;
const longest_common_table = 4 << 20;

/// The lines that differ between `approved` and `drawn`, two snapshots'
/// texts, with `context_lines` of their neighbours and a gap standing for
/// the rest; empty when they are the same. The lines point into the texts.
pub fn differingLines(gpa: std.mem.Allocator, approved: []const u8, drawn: []const u8) std.mem.Allocator.Error![]DifferingLine {
    const approved_lines = try splitLines(gpa, approved);
    defer gpa.free(approved_lines);
    const drawn_lines = try splitLines(gpa, drawn);
    defer gpa.free(drawn_lines);

    const shortest = @min(approved_lines.len, drawn_lines.len);
    var prefix: usize = 0;
    while (prefix < shortest and std.mem.eql(u8, approved_lines[prefix], drawn_lines[prefix])) prefix += 1;
    var suffix: usize = 0;
    while (suffix < shortest - prefix and std.mem.eql(u8, approved_lines[approved_lines.len - 1 - suffix], drawn_lines[drawn_lines.len - 1 - suffix])) suffix += 1;
    if (prefix == approved_lines.len and prefix == drawn_lines.len) return &.{};

    const approved_middle = approved_lines[prefix .. approved_lines.len - suffix];
    const drawn_middle = drawn_lines[prefix .. drawn_lines.len - suffix];

    const Op = struct { change: LineChange, approved_index: usize, drawn_index: usize };
    var ops: std.ArrayList(Op) = .empty;
    defer ops.deinit(gpa);
    const head = @min(context_lines, prefix);
    for (prefix - head..prefix) |index| try ops.append(gpa, .{ .change = .unchanged, .approved_index = index, .drawn_index = index });

    const columns = drawn_middle.len + 1;
    const table_size = (approved_middle.len + 1) * columns;
    if (table_size <= longest_common_table) {
        const common = try gpa.alloc(u32, table_size);
        defer gpa.free(common);
        @memset(common, 0);
        var row = approved_middle.len;
        while (row > 0) {
            row -= 1;
            var column = drawn_middle.len;
            while (column > 0) {
                column -= 1;
                common[row * columns + column] = if (std.mem.eql(u8, approved_middle[row], drawn_middle[column]))
                    common[(row + 1) * columns + column + 1] + 1
                else
                    @max(common[(row + 1) * columns + column], common[row * columns + column + 1]);
            }
        }
        var row_at: usize = 0;
        var column_at: usize = 0;
        while (row_at < approved_middle.len or column_at < drawn_middle.len) {
            if (row_at < approved_middle.len and column_at < drawn_middle.len and std.mem.eql(u8, approved_middle[row_at], drawn_middle[column_at])) {
                try ops.append(gpa, .{ .change = .unchanged, .approved_index = prefix + row_at, .drawn_index = prefix + column_at });
                row_at += 1;
                column_at += 1;
            } else if (column_at == drawn_middle.len or (row_at < approved_middle.len and common[(row_at + 1) * columns + column_at] >= common[row_at * columns + column_at + 1])) {
                try ops.append(gpa, .{ .change = .approved_only, .approved_index = prefix + row_at, .drawn_index = 0 });
                row_at += 1;
            } else {
                try ops.append(gpa, .{ .change = .drawn_only, .approved_index = 0, .drawn_index = prefix + column_at });
                column_at += 1;
            }
        }
    } else {
        for (0..approved_middle.len) |index| try ops.append(gpa, .{ .change = .approved_only, .approved_index = prefix + index, .drawn_index = 0 });
        for (0..drawn_middle.len) |index| try ops.append(gpa, .{ .change = .drawn_only, .approved_index = 0, .drawn_index = prefix + index });
    }
    const tail = @min(context_lines, suffix);
    for (0..tail) |index| {
        try ops.append(gpa, .{ .change = .unchanged, .approved_index = approved_lines.len - suffix + index, .drawn_index = drawn_lines.len - suffix + index });
    }

    const kept = try gpa.alloc(bool, ops.items.len);
    defer gpa.free(kept);
    @memset(kept, false);
    for (ops.items, 0..) |op, index| {
        if (op.change == .unchanged) continue;
        const first = index -| context_lines;
        const last = @min(index + context_lines + 1, ops.items.len);
        @memset(kept[first..last], true);
    }

    var lines: std.ArrayList(DifferingLine) = .empty;
    errdefer lines.deinit(gpa);
    var skipped: usize = prefix - head;
    for (ops.items, kept) |op, keeps| {
        if (!keeps) {
            skipped += 1;
            continue;
        }
        if (skipped > 0) try lines.append(gpa, .{ .change = .gap, .number = @intCast(skipped), .text = "" });
        skipped = 0;
        try lines.append(gpa, switch (op.change) {
            .drawn_only => .{ .change = .drawn_only, .number = @intCast(op.drawn_index + 1), .text = drawn_lines[op.drawn_index] },
            else => .{ .change = op.change, .number = @intCast(op.approved_index + 1), .text = approved_lines[op.approved_index] },
        });
    }
    skipped += suffix - tail;
    if (skipped > 0) try lines.append(gpa, .{ .change = .gap, .number = @intCast(skipped), .text = "" });
    return lines.toOwnedSlice(gpa);
}

fn splitLines(gpa: std.mem.Allocator, text: []const u8) std.mem.Allocator.Error![][]const u8 {
    var lines: std.ArrayList([]const u8) = .empty;
    errdefer lines.deinit(gpa);
    var rest = text;
    while (rest.len > 0) {
        const end = std.mem.indexOfScalar(u8, rest, '\n') orelse rest.len;
        try lines.append(gpa, rest[0..end]);
        rest = rest[@min(end + 1, rest.len)..];
    }
    return lines.toOwnedSlice(gpa);
}

/// The review drawn through `Ui`, a `zui.Context`: one scene at a time, its
/// images side by side, the pixels that differ marked over them on request,
/// where they differ by region, and the snapshots' differing lines.
///
/// ```zig
/// var screen: review.Screen(Ui) = undefined;
/// screen.init(&tokens);
/// screen.setDifferences(differences);
/// screen.declare(ui);
/// if (screen.takeApprovalRequest()) |scene| approve(scene);
/// ```
pub fn Screen(comptime Ui: type) type {
    return struct {
        const Self = @This();

        pub const Tokens = zui.design.Tokens(Ui, void);
        pub const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
        /// The type of the images the renderer shows; `void` for one with none.
        pub const ImageHandle = if (Ui.has_image) @FieldType(Ui.Image, "handle") else void;

        /// A scene's three images, made by the target: its approved image,
        /// the one drawn now, and the marks over the pixels that differ.
        pub const Pictures = struct {
            approved: ?ImageHandle = null,
            drawn: ?ImageHandle = null,
            difference: ?ImageHandle = null,
        };

        tokens: *const Tokens,
        widgets: Widgets,
        differences: []const SceneDifference = &.{},
        pictures: [Scene.count]Pictures = @splat(.{}),
        selected: usize = 0,
        showing_difference: bool = false,
        approval_requested: ?Scene = null,
        quit_requested: bool = false,
        approved_count: u32 = 0,
        notice_buffer: [192]u8 = undefined,
        notice_length: usize = 0,
        list_needs_reset: bool = true,
        list_focus_attempts: u8 = 0,

        /// The screen styled by `tokens`, which outlive it, in place: it
        /// keeps pointers into itself.
        pub fn init(screen: *Self, tokens: *const Tokens) void {
            screen.* = .{ .tokens = tokens, .widgets = .{ .skin = .{ .tokens = tokens } } };
        }

        /// The scenes to review, which the caller keeps until it sets others.
        /// The selection stays on its scene when that scene is still there.
        pub fn setDifferences(screen: *Self, differences: []const SceneDifference) void {
            const before = screen.selectedScene();
            screen.differences = differences;
            screen.selected = if (differences.len == 0) 0 else @min(screen.selected, differences.len - 1);
            if (before) |scene| for (differences, 0..) |difference, index| {
                if (difference.scene == scene) screen.selected = index;
            };
            screen.list_needs_reset = true;
        }

        pub fn setPictures(screen: *Self, scene: Scene, pictures: Pictures) void {
            screen.pictures[@intFromEnum(scene)] = pictures;
        }

        /// Shows `format`, filled in, under the scene until the next notice.
        pub fn showNotice(screen: *Self, comptime format: []const u8, arguments: anytype) void {
            const written: []const u8 = std.fmt.bufPrint(&screen.notice_buffer, format, arguments) catch screen.notice_buffer[0..];
            screen.notice_length = written.len;
        }

        pub fn notice(screen: *const Self) []const u8 {
            return screen.notice_buffer[0..screen.notice_length];
        }

        /// The scene whose approval was asked for, once: the target approves
        /// it between frames and sets the differences that remain.
        pub fn takeApprovalRequest(screen: *Self) ?Scene {
            defer screen.approval_requested = null;
            return screen.approval_requested;
        }

        pub fn selectedScene(screen: *const Self) ?Scene {
            if (screen.selected >= screen.differences.len) return null;
            return screen.differences[screen.selected].scene;
        }

        /// Moves to the scene `steps` after the selected one, or before for a
        /// negative count, stopping at either end.
        pub fn move(screen: *Self, steps: isize) void {
            if (screen.differences.len == 0) return;
            const last: isize = @intCast(screen.differences.len - 1);
            const moved = std.math.clamp(@as(isize, @intCast(screen.selected)) + steps, 0, last);
            if (moved == screen.selected) return;
            screen.selected = @intCast(moved);
            screen.list_needs_reset = true;
        }

        fn color(screen: *const Self, role: zui.design.ColorRole) Ui.Color {
            return screen.tokens.colors.get(.idle).get(role);
        }

        fn textStyle(screen: *const Self, role: zui.design.TypeRole, color_role: zui.design.ColorRole) Ui.TextStyle {
            var text_style = screen.tokens.text_styles.get(role);
            text_style.color = screen.color(color_role);
            text_style.wrap = .none;
            return text_style;
        }

        fn print(screen: *const Self, ui: *Ui, role: zui.design.TypeRole, color_role: zui.design.ColorRole, comptime format: []const u8, arguments: anytype) void {
            var buffer: [192]u8 = undefined;
            ui.text(std.fmt.bufPrint(&buffer, format, arguments) catch format, screen.textStyle(role, color_role));
        }

        fn readKeys(screen: *Self, ui: *Ui) void {
            if (ui.keyPressed(.q) or ui.keyPressed(.escape)) screen.quit_requested = true;
            if (screen.differences.len == 0) return;
            if (ui.keyPressed(.right) or ui.keyPressed(.n)) screen.move(1);
            if (ui.keyPressed(.left) or ui.keyPressed(.p)) screen.move(-1);
            if (ui.keyPressed(.d)) screen.showing_difference = !screen.showing_difference;
            if (ui.keyPressed(.a)) screen.requestApproval();
        }

        fn requestApproval(screen: *Self) void {
            if (screen.selectedScene()) |scene| screen.approval_requested = scene;
        }

        /// Declares the review of the selected scene, or says there is
        /// nothing to review.
        pub fn declare(screen: *Self, ui: *Ui) void {
            screen.readKeys(ui);
            if (screen.approval_requested != null) ui.requestFrame();
            if (screen.list_needs_reset) {
                ui.setScrollOffset(ids.text_list, .{ 0, 0 });
                screen.list_needs_reset = false;
                screen.list_focus_attempts = focus_attempts;
            }
            if (screen.list_focus_attempts > 0) {
                screen.list_focus_attempts -= 1;
                ui.requestFocus(ids.text_list);
                ui.requestFrame();
            }
            ui.open(.{
                .id = ids.review,
                .layout = .{
                    .direction = .top_to_bottom,
                    .padding = .all(12),
                    .child_gap = 8,
                    .sizing = .{ .width = .fixed(@floatFromInt(window_size[0])), .height = .fixed(@floatFromInt(window_size[1])) },
                },
                .decoration = .{ .background = screen.color(.background) },
                .clip = .both,
            });
            defer ui.close();
            if (screen.selectedScene() == null) return screen.declareNothingToReview(ui);
            const difference = screen.differences[screen.selected];
            screen.declareHeader(ui, difference);
            screen.declareButtons(ui);
            screen.declarePanes(ui, difference.scene);
            screen.declareDetails(ui, difference);
            screen.declareFooter(ui, difference);
        }

        fn declareNothingToReview(screen: *Self, ui: *Ui) void {
            ui.text("Test card review", screen.textStyle(.headline, .on_surface));
            ui.text("Nothing to review: every scene is drawn as its approved image and snapshots say.", screen.textStyle(.body, .on_surface));
            if (screen.approved_count > 0) screen.print(ui, .body, .on_surface_muted, "Approved in this review: {d}.", .{screen.approved_count});
            if (screen.notice().len > 0) ui.text(screen.notice(), screen.textStyle(.body, .on_surface_muted));
            if (screen.widgets.button(ui, ids.quit, "Quit (q)", .{ .variant = .secondary })) screen.quit_requested = true;
        }

        fn declareHeader(screen: *const Self, ui: *Ui, difference: SceneDifference) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 16, .child_alignment = .{ .y = .center } } });
            defer ui.close();
            screen.print(ui, .headline, .on_surface, "Scene {t}", .{difference.scene});
            screen.print(ui, .body, .on_surface_muted, "{d} of {d} to review", .{ screen.selected + 1, screen.differences.len });
            if (difference.image_missing) {
                ui.text("no approved image", screen.textStyle(.body, .danger));
            } else if (difference.differing_pixels != 0) {
                screen.print(ui, .body, .on_surface, "{d} pixels differ", .{difference.differing_pixels});
            } else {
                ui.text("the image is unchanged", screen.textStyle(.body, .on_surface_muted));
            }
        }

        fn declareButtons(screen: *Self, ui: *Ui) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
            defer ui.close();
            if (screen.widgets.button(ui, ids.previous, "Previous (left)", .{ .variant = .secondary, .disabled = screen.selected == 0 })) screen.move(-1);
            if (screen.widgets.button(ui, ids.next, "Next (right)", .{ .variant = .secondary, .disabled = screen.selected + 1 >= screen.differences.len })) screen.move(1);
            if (screen.widgets.button(ui, ids.approve, "Approve (a)", .{})) screen.requestApproval();
            const toggle_label = if (screen.showing_difference) "Hide the difference (d)" else "Show the difference (d)";
            if (screen.widgets.button(ui, ids.difference_toggle, toggle_label, .{ .variant = .secondary })) screen.showing_difference = !screen.showing_difference;
            if (screen.widgets.button(ui, ids.quit, "Quit (q)", .{ .variant = .secondary })) screen.quit_requested = true;
        }

        fn declarePanes(screen: *const Self, ui: *Ui, scene: Scene) void {
            const pictures = screen.pictures[@intFromEnum(scene)];
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 16 } });
            defer ui.close();
            screen.declarePane(ui, ids.approved_pane, "approved", pictures.approved, pictures.difference);
            screen.declarePane(ui, ids.drawn_pane, "drawn now", pictures.drawn, pictures.difference);
        }

        fn declarePane(screen: *const Self, ui: *Ui, id: zui.Id, caption: []const u8, picture: ?ImageHandle, marks: ?ImageHandle) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = 4 } });
            defer ui.close();
            ui.text(caption, screen.textStyle(.label_strong, .on_surface));
            const fixed_size: zui.Sizing2 = .{ .width = .fixed(pane_size[0]), .height = .fixed(pane_size[1]) };
            ui.open(.{
                .id = id,
                .layout = .{ .sizing = fixed_size, .child_alignment = .{ .x = .center, .y = .center } },
                .decoration = .{ .background = screen.color(.surface_sunken), .border = .{ .color = screen.color(.outline), .widths = .all(1) } },
            });
            defer ui.close();
            if (comptime !Ui.has_image) return ui.text("this renderer shows no images", screen.textStyle(.caption, .on_surface_muted));
            const shown = picture orelse return ui.text("no image", screen.textStyle(.caption, .on_surface_muted));
            ui.image(.{ .handle = shown, .natural_size = card_file.size }, .{ .layout = .{ .sizing = fixed_size } });
            const over = marks orelse return;
            if (!screen.showing_difference) return;
            ui.open(.{ .layout = .{ .sizing = fixed_size }, .floating = .{ .attach_to = .parent, .z = 1, .capture = false } });
            defer ui.close();
            ui.image(.{ .handle = over, .natural_size = card_file.size }, .{ .layout = .{ .sizing = fixed_size } });
        }

        fn declareDetails(screen: *Self, ui: *Ui, difference: SceneDifference) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .grow }, .child_gap = 16 } });
            defer ui.close();
            screen.declareRegions(ui, difference);
            screen.declareTextDifference(ui, difference);
        }

        fn declareRegions(screen: *const Self, ui: *Ui, difference: SceneDifference) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(300), .height = .grow }, .child_gap = 2 } });
            defer ui.close();
            ui.text("What differs, by region", screen.textStyle(.label_strong, .on_surface));
            for (difference.regions) |region| {
                const name = if (region.region) |named| @tagName(named) else "outside the regions";
                screen.print(ui, .caption, .on_surface, "{s}: {d} pixels, up to {d} levels", .{ name, region.pixels, region.largest_difference });
            }
            if (difference.regions.len == 0) ui.text("no pixel", screen.textStyle(.caption, .on_surface_muted));
        }

        fn declareTextDifference(screen: *Self, ui: *Ui, difference: SceneDifference) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .grow }, .child_gap = 4 } });
            defer ui.close();
            const total_rows = difference.rowCount();
            if (total_rows == 0) return ui.text("The snapshots are unchanged.", screen.textStyle(.label_strong, .on_surface));
            ui.text("What differs in the snapshots, - approved, + drawn", screen.textStyle(.label_strong, .on_surface));
            const area = screen.widgets.scrollArea(ui, ids.text_list, .{ .label = "The snapshots' differing lines" });
            defer area.end(ui);
            const view_height = if (ui.rectOf(ids.text_list)) |rect| rect.height else unknown_list_height;
            const first_row: usize = @min(@as(usize, @intFromFloat(@max(ui.scrollOffset(ids.text_list)[1], 0) / row_height)), total_rows);
            const visible_rows: usize = @as(usize, @intFromFloat(view_height / row_height)) + 2;
            const last_row = @min(first_row + visible_rows, total_rows);
            if (first_row > 0) ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(@floatFromInt(first_row * row_height)) } } });
            var row_index: usize = 0;
            for (difference.files) |file| {
                if (row_index >= first_row and row_index < last_row) screen.declareFileName(ui, file.name);
                row_index += 1;
                for (file.lines) |line| {
                    if (row_index >= first_row and row_index < last_row) screen.declareLine(ui, line);
                    row_index += 1;
                }
            }
            if (last_row < total_rows) ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(@floatFromInt((total_rows - last_row) * row_height)) } } });
        }

        fn declareFileName(screen: *const Self, ui: *Ui, name: []const u8) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(row_height) }, .child_alignment = .{ .y = .center } }, .decoration = .{ .background = screen.color(.surface_raised) } });
            defer ui.close();
            ui.text(name, screen.textStyle(.code, .on_surface));
        }

        fn declareLine(screen: *const Self, ui: *Ui, line: DifferingLine) void {
            const background: ?zui.design.ColorRole, const ink: zui.design.ColorRole = switch (line.change) {
                .approved_only => .{ .danger_container, .on_danger_container },
                .drawn_only => .{ .success_container, .on_success_container },
                .unchanged, .gap => .{ null, .on_surface_muted },
            };
            ui.open(.{
                .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(row_height) }, .child_gap = 8, .child_alignment = .{ .y = .center } },
                .decoration = .{ .background = if (background) |role| screen.color(role) else null },
                .clip = .horizontal,
            });
            defer ui.close();
            var number_buffer: [16]u8 = undefined;
            const marker = switch (line.change) {
                .approved_only => "-",
                .drawn_only => "+",
                .unchanged => " ",
                .gap => "~",
            };
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(56) } } });
            ui.text(std.fmt.bufPrint(&number_buffer, "{s}{d}", .{ marker, line.number }) catch marker, screen.textStyle(.code, ink));
            ui.close();
            if (line.change == .gap) return ui.text("unchanged lines", screen.textStyle(.code, ink));
            ui.text(line.text, screen.textStyle(.code, ink));
        }

        fn declareFooter(screen: *const Self, ui: *Ui, difference: SceneDifference) void {
            if (difference.terminal_snapshot_stale) {
                var wrapping = screen.textStyle(.label, .on_surface);
                wrapping.wrap = .words;
                ui.text("The terminal's snapshot of this scene will need `zig build test-card -- --dump --approve` in renderers/terminal/; approving here leaves it alone.", wrapping);
            }
            if (screen.notice().len > 0) ui.text(screen.notice(), screen.textStyle(.label, .on_surface_muted));
        }
    };
}

/// What a target names for the review: its host, renderer and font system.
pub const Config = struct {
    Host: type,
    Renderer: type,
    /// A font system, such as `zui_truetype.Text`.
    Text: type,
};

/// The review as `zui_app` runs an application on `config.Host`, drawn by
/// `config.Renderer`. A target holds an `App`, hands its `screen` the
/// differences and the pictures, and approves what the screen asks to be
/// approved between frames:
///
/// ```zig
/// pub fn zuiLoader(app: *Target, ui: *const Ui, io: std.Io) void {
///     app.review.zuiLoader(ui, io);
///     if (app.review.screen.takeApprovalRequest()) |scene| app.approve(scene);
/// }
/// ```
pub fn App(comptime config: Config) type {
    return struct {
        const Self = @This();

        pub const Host = config.Host;
        pub const Renderer = config.Renderer;
        pub const Text = text_file.Text(config.Text, Renderer);
        pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = Self.Text }));
        pub const ScreenOnUi = Screen(Ui);
        const CardOnUi = card_file.Card(Ui);

        screen: ScreenOnUi,
        tokens: ScreenOnUi.Tokens,
        host: *Host,
        /// Frames drawn so far.
        frames: u64 = 0,
        diagnostics_ok: bool = true,

        pub fn init(app: *Self, start: zui_app.Start(Self)) !void {
            app.* = .{ .screen = undefined, .tokens = .{}, .host = start.host };
            CardOnUi.resolveTokens(&app.tokens, start.text.fonts);
            app.screen.init(&app.tokens);
            const background = app.screen.color(.background);
            if (@hasField(Renderer, "clear_color")) start.renderer.clear_color = if (Ui.Color == zui.Color) background else background.toColor();
            if (@hasField(Renderer, "background")) start.renderer.background = if (Ui.Color == zui.Color) background else background.toColor();
        }

        /// `start`, a `zui_app.Start` of a target's application around this
        /// one, as this one's.
        pub fn startOf(start: anytype) zui_app.Start(Self) {
            return .{ .gpa = start.gpa, .io = start.io, .process = start.process, .host = start.host, .renderer = start.renderer, .text = start.text, .waker = start.waker, .windows = {} };
        }

        pub fn zuiDeclare(app: *Self, ui: *Ui) void {
            app.screen.declare(ui);
        }

        pub fn zuiObserve(app: *Self, _: *const Ui, frame: *const Ui.Frame) void {
            app.diagnostics_ok = app.diagnostics_ok and frame.diagnostics.ok();
        }

        /// Counts the frame and closes the host once the screen asked to quit.
        pub fn zuiLoader(app: *Self, _: *const Ui, _: std.Io) void {
            app.frames += 1;
            if (app.screen.quit_requested) app.closeHost();
        }

        pub fn closeHost(app: *Self) void {
            if (@hasDecl(Host, "close")) app.host.close() else std.log.err("zui_test_card: {s} cannot close its window, so the review goes on", .{@typeName(Host)});
        }
    };
}
