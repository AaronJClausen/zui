const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const zui_design = @import("zui_design");
const zui_glyphs = @import("zui_glyphs");
const zui_icons = @import("zui_icons");

const terminal_cells: [2]f32 = .{ 80, 24 };
const cell_size: [2]f32 = .{ 8, 16 };
pub const size: [2]f32 = .{ terminal_cells[0] * cell_size[0], terminal_cells[1] * cell_size[1] };

/// The card in one state; each frame depends only on its scene.
pub const Scene = enum {
    rest,
    hovered,
    pressed,
    /// Tab pressed from nothing focused: the `layers` region's anchor shows
    /// its focus ring and its tooltip.
    focused,
    dialog,
    scrolled,
    /// The `text` region's lines underlined and struck.
    decorated,

    pub const count = std.enums.values(Scene).len;

    pub fn inTurn(index: u64) Scene {
        return @enumFromInt(index % count);
    }
};

/// The parts of the card, each there to make one check fail.
pub const Region = enum {
    identity,
    swatches,
    geometry,
    text,
    clip_and_scroll,
    layers,
    controls,

    pub fn id(region: Region) zui.Id {
        return switch (region) {
            inline else => |named| .of(comptime named.idName()),
        };
    }

    /// `.controls` -> `test_card.controls`
    pub fn idName(region: Region) []const u8 {
        return switch (region) {
            inline else => |named| "test_card." ++ @tagName(named),
        };
    }
};

pub const ids = zui.ids(.{ "card", "scroll_box", "scroll_rows", "tooltip_anchor", "dialog", "dialog_cancel", "dialog_confirm", "button", "checkbox", "slider", "text_field" });

/// Light and compact, whatever the environment reports.
pub const preferences: zui_design.Preferences = compact: {
    var factors = zui_design.default.factors;
    factors.spacing = .compact;
    break :compact .{ .theme = .light, .factors = factors };
};

/// What the `identity` region says the card was drawn by.
pub const Identity = struct {
    renderer_name: []const u8,
    host_name: []const u8,
    fonts_fingerprint: u64,
    placement: zui_glyphs.Placement,
};

pub const Values = struct {
    clicks: u32 = 0,
    checked: bool = true,
    level: f32 = 0.5,
};

/// Over `identity`, which takes no input.
pub const resting_pointer: [2]f32 = .{ 4, 4 };

/// Frames a held scene takes to settle: the first places what the second's
/// input aims at, the second takes that input, and the third draws what the
/// input left behind, such as the focus a closing dialog hands back to its
/// opener. Two frames leave the Escape step of the script one frame short.
pub const settling_frames = 3;

/// No motion, so every overlay lands in the frame it opens.
const pinned_environment = [_]zui.EnvironmentChange{
    .{ .theme = preferences.theme },
    .{ .contrast = if (preferences.contrast >= 1) .high else .normal },
    .{ .text_scale = preferences.text_scale },
    .{ .reduced_motion = true },
    .{ .reduced_transparency = false },
    .{ .direction = .left_to_right },
    .{ .accent = null },
};

const frame_nanoseconds = std.time.ns_per_s / 60;

/// The test card, which makes each scene's input itself.
///
/// ```zig
/// var card: Card(Ui) = undefined;
/// card.init(&tokens, identity);
/// const frame = card.declareWithoutHost(&ui, &builder, .focused, .dialog);
/// defer ui.release(frame);
/// ```
pub fn Card(comptime Ui: type) type {
    return struct {
        const Self = @This();

        pub const Tokens = zui.design.Tokens(Ui, void);
        pub const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));

        tokens: *const Tokens,
        widgets: Widgets,
        identity: Identity,
        values: Values = .{},
        field_buffer: [32]u8 = undefined,
        field: zui_widgets.EditableText,

        /// Takes the host's input instead of making its scene's.
        scripted: bool = false,
        scene_caption: ?[]const u8 = null,
        /// A broken button, for the check that the script catches one.
        button_ignores_press: bool = false,
        dialog_open: bool = false,

        /// A display's pixels, unless set to a terminal's cells.
        scale_without_host: [2]f32 = .{ 1, 1 },
        frames_recorded: u64 = 0,
        environment_pinned: bool = false,
        pointer_position: ?[2]f32 = null,
        pointer_down: bool = false,
        button_rect: ?zui.Rect = null,
        anchor_focused: bool = false,

        /// `tokens` outlive the card, which keeps pointers into itself.
        pub fn init(card: *Self, tokens: *const Tokens, identity: Identity) void {
            card.* = .{ .tokens = tokens, .widgets = .{ .skin = .{ .tokens = tokens } }, .identity = identity, .field = undefined };
            card.field = .init(&card.field_buffer, "zui");
        }

        /// `fonts` is a `Text`'s `fonts`.
        pub fn resolveTokens(tokens: *Tokens, fonts: anytype) void {
            var design = zui_design.default;
            design.type.fonts = .{
                .regular = fontIndex(fonts.regular),
                .strong = fontIndex(fonts.bold),
                .monospace = fontIndex(fonts.mono),
                .icons = fontIndex(fonts.tabler_icons),
            };
            design.icons = zui_icons.tabler;
            _ = zui_design.resolve(design, preferences, tokens);
        }

        fn fontIndex(font: Ui.FontId) u32 {
            return switch (@typeInfo(Ui.FontId)) {
                .@"enum" => @intFromEnum(font),
                else => font,
            };
        }

        pub fn background(card: *const Self) zui.Color {
            return encoded(card.color(.background));
        }

        fn encoded(color_value: Ui.Color) zui.Color {
            return if (Ui.Color == zui.Color) color_value else color_value.toColor();
        }

        fn color(card: *const Self, role: zui.design.ColorRole) Ui.Color {
            return card.tokens.colors.get(.idle).get(role);
        }

        /// Replaces the host's measurements and input with the card's: its
        /// size, a clock of 60 frames a second, the pinned environment and
        /// `scene`'s input. A lifecycle event is kept. A `scripted` card
        /// keeps the host's input instead, its pointer, key and wheel events
        /// at the card's clock.
        pub fn prepareRecord(card: *Self, scene: Scene, record: *zui.RecordBuilder) void {
            const at: zui.Instant = .fromNanoseconds(card.frames_recorded * frame_nanoseconds);
            card.frames_recorded += 1;
            record.params.now = at;
            record.params.viewport = size;
            record.params.zoom = 1;
            if (card.scripted) card.keepScriptedInput(record, at) else keepOnlyLifecycle(record);
            if (!card.environment_pinned) {
                for (pinned_environment) |change| record.append(.{ .environment = change });
                card.environment_pinned = true;
            }
            if (card.scripted) return;

            const over_button = scene == .hovered or scene == .pressed;
            const button_center: ?[2]f32 = if (card.button_rect) |rect| centerOf(rect) else null;
            const position = if (over_button) button_center orelse resting_pointer else resting_pointer;
            const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = position, .at = at };
            if (card.pointer_position == null or !std.meta.eql(card.pointer_position.?, position)) {
                record.append(.{ .pointer_move = .{ .pointer = pointer } });
                card.pointer_position = position;
            }
            const wants_down = scene == .pressed and button_center != null;
            if (wants_down != card.pointer_down) {
                record.append(if (wants_down) .{ .pointer_down = .{ .pointer = pointer } } else .{ .pointer_up = .{ .pointer = pointer } });
                card.pointer_down = wants_down;
            }
            if (scene == .focused and !card.anchor_focused) {
                record.append(.{ .key_down = .{ .key = .tab, .at = at } });
                record.append(.{ .key_up = .{ .key = .tab, .at = at } });
            }
        }

        fn keepScriptedInput(card: *const Self, record: *zui.RecordBuilder, at: zui.Instant) void {
            var kept: usize = 0;
            for (record.event_buffer[0..record.event_count]) |event| {
                var restamped = event;
                switch (restamped) {
                    .pointer_move => |*move| move.pointer.at = at,
                    .pointer_down => |*press| {
                        if (card.button_ignores_press and card.landsOnButton(press.pointer.position)) continue;
                        press.pointer.at = at;
                    },
                    .pointer_up => |*release| release.pointer.at = at,
                    .key_down, .key_up => |*key| key.at = at,
                    .wheel => |*wheel| wheel.at = at,
                    .text, .composition, .text_edit, .lifecycle, .pointer_cancel, .pointer_leave, .redraw => {},
                    .environment, .data_dropped, .drag_over, .os_gesture, .gamepad, .popup_placed, .popup_closed, .action => continue,
                }
                record.event_buffer[kept] = restamped;
                kept += 1;
            }
            record.event_count = kept;
        }

        fn landsOnButton(card: *const Self, position: [2]f32) bool {
            const rect = card.button_rect orelse return false;
            return position[0] >= rect.x and position[0] < rect.x + rect.width and position[1] >= rect.y and position[1] < rect.y + rect.height;
        }

        fn centerOf(rect: zui.Rect) [2]f32 {
            return .{ rect.x + rect.width / 2, rect.y + rect.height / 2 };
        }

        fn keepOnlyLifecycle(record: *zui.RecordBuilder) void {
            var kept: usize = 0;
            for (record.event_buffer[0..record.event_count]) |event| {
                if (event != .lifecycle) continue;
                record.event_buffer[kept] = event;
                kept += 1;
            }
            record.event_count = kept;
        }

        /// A `scripted` card's dialog follows its input, not `scene`.
        pub fn declare(card: *Self, ui: *Ui, scene: Scene, next_scene_differs: bool) void {
            if (!card.scripted) card.dialog_open = scene == .dialog;
            {
                ui.open(.{
                    .id = ids.card,
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) } },
                    .decoration = .{ .background = card.color(.background) },
                    .clip = .both,
                });
                defer ui.close();
                card.declareIdentity(ui, scene);
                card.declareSwatches(ui);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .grow } } });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(size[0] / 2), .height = .grow } } });
                    defer ui.close();
                    if (scene == .decorated) card.declareDecoratedText(ui) else card.declareText(ui);
                    card.declareGeometry(ui);
                }
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(size[0] / 2), .height = .grow } } });
                defer ui.close();
                card.declareClipAndScroll(ui, scene);
                card.declareLayers(ui);
                card.declareControls(ui);
            }
            if (next_scene_differs) ui.requestFocus(.none);
        }

        pub fn observe(card: *Self, ui: *const Ui, frame: *const Ui.Frame) void {
            card.button_rect = frame.rectOf(ids.button);
            card.anchor_focused = ui.focused(ids.tooltip_anchor);
        }

        /// The caller releases it.
        pub fn declareWithoutHost(card: *Self, ui: *Ui, builder: *zui.RecordBuilder, scene: Scene, next: Scene) *const Ui.Frame {
            builder.begin(.{ .now = .zero, .viewport = size, .scale = card.scale_without_host });
            card.prepareRecord(scene, builder);
            ui.beginFrame(&builder.record());
            card.declare(ui, scene, next != scene);
            const frame = ui.endFrame();
            card.observe(ui, frame);
            return frame;
        }

        /// The caller releases it.
        pub fn declareScriptedWithoutHost(card: *Self, ui: *Ui, builder: *zui.RecordBuilder, events: []const zui.Event) *const Ui.Frame {
            std.debug.assert(card.scripted);
            builder.begin(.{ .now = .zero, .viewport = size, .scale = card.scale_without_host });
            for (events) |event| builder.append(event);
            card.prepareRecord(.rest, builder);
            ui.beginFrame(&builder.record());
            card.declare(ui, .rest, false);
            const frame = ui.endFrame();
            card.observe(ui, frame);
            return frame;
        }

        fn textStyle(card: *const Self, role: zui.design.TypeRole, color_role: zui.design.ColorRole) Ui.TextStyle {
            var text_style = card.tokens.text_styles.get(role);
            text_style.color = card.color(color_role);
            text_style.wrap = .none;
            // A cell holds one glyph, so tracking would add up to a skipped
            // cell within a line.
            if (card.identity.placement == .cells) text_style.letter_spacing = 0;
            return text_style;
        }

        fn print(card: *const Self, ui: *Ui, role: zui.design.TypeRole, color_role: zui.design.ColorRole, comptime format: []const u8, arguments: anytype) void {
            var buffer: [128]u8 = undefined;
            ui.text(std.fmt.bufPrint(&buffer, format, arguments) catch format, card.textStyle(role, color_role));
        }

        fn openRegion(card: *const Self, ui: *Ui, region: Region, extent: [2]f32, layout: zui.Layout, background_role: zui.design.ColorRole) void {
            var region_layout = layout;
            region_layout.sizing = .{ .width = .fixed(extent[0]), .height = .fixed(extent[1]) };
            ui.open(.{ .id = region.id(), .layout = region_layout, .decoration = .{ .background = card.color(background_role) }, .clip = .both });
        }

        fn declareIdentity(card: *const Self, ui: *Ui, scene: Scene) void {
            card.openRegion(ui, .identity, .{ size[0], 32 }, .{ .direction = .top_to_bottom, .padding = .symmetric(8, 0) }, .surface_inverse);
            defer ui.close();
            const identity = card.identity;
            card.print(ui, .caption, .on_surface_inverse, "zui test card   scene: {s}   renderer: {s}   host: {s}", .{ card.scene_caption orelse @tagName(scene), identity.renderer_name, identity.host_name });
            const viewport = ui.viewport();
            switch (identity.placement) {
                .pixel_grid => card.print(ui, .caption, .on_surface_inverse, "viewport: {d:.0}x{d:.0}   placement: pixel grid   fonts: {x:0>16}", .{ viewport[0], viewport[1], identity.fonts_fingerprint }),
                .cells => |cell| card.print(ui, .caption, .on_surface_inverse, "viewport: {d:.0}x{d:.0}   placement: cells {d:.0}x{d:.0}   fonts: {x:0>16}", .{ viewport[0], viewport[1], cell[0], cell[1], identity.fonts_fingerprint }),
            }
        }

        const swatches_per_row = 11;
        const grey_count = 16;

        fn declareSwatches(card: *const Self, ui: *Ui) void {
            card.openRegion(ui, .swatches, .{ size[0], 64 }, .{ .direction = .top_to_bottom, .padding = .symmetric(8, 0) }, .surface);
            defer ui.close();
            const roles = &roles_on_the_card;
            var first: usize = 0;
            while (first < roles.len) : (first += swatches_per_row) {
                const row = roles[first..@min(first + swatches_per_row, roles.len)];
                ui.open(.{ .layout = .{ .sizing = .{ .height = .fixed(16) }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                for (row) |role| card.declareSwatch(ui, card.color(role), swatchCode(role));
                if (row.len < swatches_per_row) card.declareGreys(ui);
            }
        }

        fn declareSwatch(card: *const Self, ui: *Ui, fill: Ui.Color, code: []const u8) void {
            ui.open(.{ .layout = .{ .child_alignment = .{ .y = .center } } });
            defer ui.close();
            ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(16), .height = .fixed(16) } }, .decoration = .{ .background = fill } });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(32) } } });
            ui.text(code, card.textStyle(.caption, .on_surface));
            ui.close();
        }

        fn declareGreys(card: *const Self, ui: *Ui) void {
            ui.open(.{ .layout = .{ .child_alignment = .{ .y = .center } } });
            defer ui.close();
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(40) } } });
            ui.text("grey", card.textStyle(.caption, .on_surface));
            ui.close();
            for (0..grey_count) |step| {
                const level: u8 = @intCast(step * 255 / (grey_count - 1));
                const grey: zui.Color = .{ .r = level, .g = level, .b = level };
                ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(16), .height = .fixed(16) } }, .decoration = .{ .background = if (Ui.Color == zui.Color) grey else .fromColor(grey) } });
            }
        }

        fn openTextRegion(card: *const Self, ui: *Ui) void {
            card.openRegion(ui, .text, .{ size[0] / 2, 208 }, .{ .direction = .top_to_bottom, .padding = .symmetric(8, 0) }, .surface_sunken);
        }

        fn declareDecoratedText(card: *const Self, ui: *Ui) void {
            card.openTextRegion(ui);
            defer ui.close();
            const Line = struct { []const u8, zui.design.TypeRole, zui.design.ColorRole, @FieldType(Ui.TextStyle, "decoration") };
            for ([_]Line{
                .{ "Underlined", .display, .on_surface, .underline },
                .{ "Underlined Hxgjpqy", .body, .on_surface, .underline },
                .{ "Struck Hxgjpqy", .body, .on_surface, .strike },
                .{ "Struck and strong", .body_strong, .on_surface_muted, .strike },
                .{ "Underlined, 2 units, its own color", .label, .on_surface, .{ .line = .underline, .color = card.color(.danger), .thickness = 2 } },
            }) |line| {
                const content, const role, const color_role, const decoration = line;
                var text_style = card.textStyle(role, color_role);
                text_style.decoration = decoration;
                ui.text(content, text_style);
            }
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(192) } } });
            defer ui.close();
            var wrapped_style = card.textStyle(.body, .on_surface_accent);
            wrapped_style.wrap = .words;
            wrapped_style.decoration = .underline;
            ui.text("A line that wraps is underlined on each line", wrapped_style);
        }

        fn declareText(card: *const Self, ui: *Ui) void {
            card.openTextRegion(ui);
            defer ui.close();
            {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                defer ui.close();
                const columns = [_][]const zui.design.TypeRole{
                    &.{ .display, .headline, .title, .body, .body_strong },
                    &.{ .code, .numeric, .label, .label_strong, .caption },
                };
                for (columns) |column| {
                    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
                    defer ui.close();
                    for (column) |role| ui.text(@tagName(role), card.textStyle(role, .on_surface));
                }
            }
            ui.text("Hxgjpqy WMW 0123456789", card.textStyle(.body, .on_surface));
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(192) } }, .clip = .horizontal });
            ui.text("This line is longer than the clip that cuts it short", card.textStyle(.body, .on_surface));
            ui.close();
        }

        fn declareGeometry(card: *const Self, ui: *Ui) void {
            card.openRegion(ui, .geometry, .{ size[0] / 2, 80 }, .{ .direction = .top_to_bottom, .padding = .{ .left = 8, .right = 8, .top = 16 }, .child_gap = 16 }, .background);
            defer ui.close();
            const ink = card.color(.on_surface);
            const fill = card.color(.accent);
            const square: zui.Sizing2 = .{ .width = .fixed(32), .height = .fixed(32) };
            {
                ui.open(.{ .layout = .{ .child_gap = 8 } });
                defer ui.close();
                for ([_]f32{ 1, 2, 3 }) |width| {
                    ui.box(.{ .layout = .{ .sizing = square }, .decoration = .{ .border = .{ .color = ink, .widths = .all(width) } } });
                }
                for ([_]f32{ 0, 4, 12 }) |radius| {
                    ui.box(.{ .layout = .{ .sizing = square }, .decoration = .{ .background = fill, .corner_radius = .all(radius) } });
                }
                ui.open(.{ .layout = .{ .sizing = square, .padding = .{ .left = 0.5, .top = 0.5 } } });
                ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(31), .height = .fixed(31) } }, .decoration = .{ .background = card.color(.on_surface_muted) } });
                ui.close();
            }
            ui.open(.{ .layout = .{ .sizing = .{ .height = .fixed(16) }, .child_gap = 3 } });
            defer ui.close();
            const hairline: Ui.Border = .{ .color = ink, .between_children = 1 };
            {
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(120), .height = .grow }, .child_gap = 1 }, .decoration = .{ .border = hairline } });
                defer ui.close();
                for (0..2) |_| ui.box(.{ .layout = .{ .sizing = .grow_both } });
            }
            ui.open(.{ .layout = .{ .sizing = .{ .height = .grow }, .child_gap = 1 }, .decoration = .{ .border = hairline } });
            defer ui.close();
            const upright_hairlines = 8;
            for (0..upright_hairlines + 1) |index| {
                const outermost = index == 0 or index == upright_hairlines;
                ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(if (outermost) 0 else 3), .height = .grow } } });
            }
        }

        const scroll_rows = 10;
        const wide_row = 3;

        fn scrollOffsetOf(scene: Scene) f32 {
            return if (scene == .scrolled) 52 else 20;
        }

        fn declareClipAndScroll(card: *const Self, ui: *Ui, scene: Scene) void {
            card.openRegion(ui, .clip_and_scroll, .{ size[0] / 2, 96 }, .{ .padding = .{ .left = 8, .right = 8, .top = 16 } }, .background);
            defer ui.close();
            ui.setScrollOffset(ids.scroll_box, .{ 0, scrollOffsetOf(scene) });
            ui.open(.{
                .id = ids.scroll_box,
                .scroll = .{},
                .clip = .both,
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(size[0] / 2 - 16), .height = .fixed(64) } },
                .decoration = .{ .background = card.color(.surface) },
            });
            defer ui.close();
            {
                ui.open(.{ .id = ids.scroll_rows, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(size[0] / 2 - 16) } } });
                defer ui.close();
                for (0..scroll_rows) |row| {
                    ui.open(.{
                        .layout = .{ .sizing = .{ .width = .grow }, .padding = .symmetric(8, 0), .child_gap = 8, .child_alignment = .{ .y = .center } },
                        .decoration = .{ .background = card.color(if (row % 2 == 0) .surface else .surface_sunken) },
                    });
                    defer ui.close();
                    card.print(ui, .body, .on_surface, "row {d}", .{row + 1});
                    if (row + 1 == wide_row) ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(400), .height = .fixed(8) } }, .decoration = .{ .background = card.color(.accent) } });
                }
            }
            card.widgets.scrollbar(ui, ids.scroll_box, ids.scroll_rows, .y, .{ .shown = .always });
        }

        fn declareLayers(card: *Self, ui: *Ui) void {
            card.openRegion(ui, .layers, .{ size[0] / 2, 96 }, .{ .direction = .top_to_bottom, .padding = .{ .left = 8, .right = 8, .top = 16 }, .child_gap = 8 }, .surface);
            defer ui.close();
            ui.text("Tab: a tooltip over the page", card.textStyle(.caption, .on_surface));
            if (card.widgets.button(ui, ids.tooltip_anchor, "Anchor", .{ .variant = .secondary })) card.dialog_open = true;
            card.widgets.tooltip(ui, ids.tooltip_anchor, "A tooltip over the page", .{ .placement = .above });

            if (card.dialog_open and ui.keyPressed(.escape)) card.dialog_open = false;
            const options: Widgets.DialogOptions = .{ .title = "A modal dialog", .description = "Over the page, behind its scrim.", .dismissible = false };
            if (card.widgets.dialog(ui, ids.dialog, &card.dialog_open, options)) |opened| {
                opened.actions(ui);
                if (card.widgets.button(ui, ids.dialog_cancel, "Cancel", .{ .variant = .secondary })) card.dialog_open = false;
                if (card.widgets.button(ui, ids.dialog_confirm, "Confirm", .{})) card.dialog_open = false;
                ui.close();
                opened.end(ui);
            }
        }

        fn declareControls(card: *Self, ui: *Ui) void {
            card.openRegion(ui, .controls, .{ size[0] / 2, 96 }, .{ .direction = .top_to_bottom, .padding = .{ .left = 8, .right = 8, .top = 16 }, .child_gap = 8 }, .background);
            defer ui.close();
            const row: zui.Layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } };
            {
                ui.open(.{ .layout = row });
                defer ui.close();
                if (card.widgets.button(ui, ids.button, "Button", .{})) card.values.clicks += 1;
                card.print(ui, .body, .on_surface, "clicks {d}", .{card.values.clicks});
                _ = card.widgets.checkbox(ui, ids.checkbox, "Checkbox", &card.values.checked, .{});
                ui.text(if (card.values.checked) "on" else "off", card.textStyle(.body, .on_surface));
            }
            ui.open(.{ .layout = row });
            defer ui.close();
            _ = card.widgets.slider(ui, ids.slider, &card.values.level, .{ .width = .fixed(96), .label = "Level" });
            card.print(ui, .body, .on_surface, "{d:.2}", .{card.values.level});
            _ = card.widgets.textField(ui, ids.text_field, &card.field, .{ .width = .fixed(112), .label = "Text" });
            ui.text(card.field.slice(), card.textStyle(.body, .on_surface));
        }
    };
}

/// Leaves out the roles added after approval, so the card draws as it was
/// approved.
const roles_on_the_card = roles: {
    const added_with_the_kinds = [_]zui.design.ColorRole{ .surface_chrome, .surface_alternate };
    var roles: []const zui.design.ColorRole = &.{};
    for (std.enums.values(zui.design.ColorRole)) |role| {
        if (std.mem.indexOfScalar(zui.design.ColorRole, &added_with_the_kinds, role) == null) roles = roles ++ .{role};
    }
    break :roles roles[0..roles.len].*;
};

pub fn swatchCode(role: zui.design.ColorRole) []const u8 {
    return switch (role) {
        .background => "bg",
        .surface => "sf",
        .surface_raised => "sfr",
        .surface_sunken => "sfs",
        .surface_overlay => "sfo",
        .surface_inverse => "sfi",
        .surface_chrome => "sfc",
        .surface_alternate => "sfa",
        .on_surface => "on",
        .on_surface_muted => "onm",
        .on_surface_inverse => "oni",
        .on_surface_accent => "ona",
        .accent => "ac",
        .on_accent => "oac",
        .accent_container => "acc",
        .on_accent_container => "oacc",
        .secondary_container => "sec",
        .on_secondary_container => "osec",
        .danger => "dg",
        .on_danger => "odg",
        .danger_container => "dgc",
        .on_danger_container => "odgc",
        .warning => "wn",
        .on_warning => "own",
        .warning_container => "wnc",
        .on_warning_container => "ownc",
        .success => "ok",
        .on_success => "ook",
        .success_container => "okc",
        .on_success_container => "ookc",
        .selection => "sel",
        .on_selection => "osel",
        .outline => "ol",
        .outline_muted => "olm",
        .focus => "fo",
        .scrim => "scr",
        .shadow => "sh",
        .rim => "rim",
    };
}
