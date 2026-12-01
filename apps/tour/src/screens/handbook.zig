const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const messages_module = @import("../messages.zig");

/// The handbook's sections, each a tab.
pub const Section = enum { start_here, berthing, cargo, weather, systems, for_developers };
/// What a section shows, each a tab in the groove below the sections.
const View = enum { procedures, example, settings };

const Key = messages_module.Messages.Key;

const Guide = struct { title: Key, summary: Key };
const Example = struct { title: Key, body: Key, note: Key };

const Contents = struct {
    title: Key,
    guides: []const Guide,
    example: Example,
};

/// Each section's procedures and its worked example.
const contents = std.EnumArray(Section, Contents).init(.{
    .start_here = .{
        .title = .handbook_start_here_title,
        .guides = &.{
            .{ .title = .handbook_start_here_guide_1_title, .summary = .handbook_start_here_guide_1_summary },
            .{ .title = .handbook_start_here_guide_2_title, .summary = .handbook_start_here_guide_2_summary },
            .{ .title = .handbook_start_here_guide_3_title, .summary = .handbook_start_here_guide_3_summary },
        },
        .example = .{ .title = .handbook_start_here_example_title, .body = .handbook_start_here_example_body, .note = .handbook_start_here_example_note },
    },
    .berthing = .{
        .title = .handbook_berthing_title,
        .guides = &.{
            .{ .title = .handbook_berthing_guide_1_title, .summary = .handbook_berthing_guide_1_summary },
            .{ .title = .handbook_berthing_guide_2_title, .summary = .handbook_berthing_guide_2_summary },
            .{ .title = .handbook_berthing_guide_3_title, .summary = .handbook_berthing_guide_3_summary },
            .{ .title = .handbook_berthing_guide_4_title, .summary = .handbook_berthing_guide_4_summary },
        },
        .example = .{ .title = .handbook_berthing_example_title, .body = .handbook_berthing_example_body, .note = .handbook_berthing_example_note },
    },
    .cargo = .{
        .title = .handbook_cargo_title,
        .guides = &.{
            .{ .title = .handbook_cargo_guide_1_title, .summary = .handbook_cargo_guide_1_summary },
            .{ .title = .handbook_cargo_guide_2_title, .summary = .handbook_cargo_guide_2_summary },
            .{ .title = .handbook_cargo_guide_3_title, .summary = .handbook_cargo_guide_3_summary },
            .{ .title = .handbook_cargo_guide_4_title, .summary = .handbook_cargo_guide_4_summary },
        },
        .example = .{ .title = .handbook_cargo_example_title, .body = .handbook_cargo_example_body, .note = .handbook_cargo_example_note },
    },
    .weather = .{
        .title = .handbook_weather_title,
        .guides = &.{
            .{ .title = .handbook_weather_guide_1_title, .summary = .handbook_weather_guide_1_summary },
            .{ .title = .handbook_weather_guide_2_title, .summary = .handbook_weather_guide_2_summary },
            .{ .title = .handbook_weather_guide_3_title, .summary = .handbook_weather_guide_3_summary },
        },
        .example = .{ .title = .handbook_weather_example_title, .body = .handbook_weather_example_body, .note = .handbook_weather_example_note },
    },
    .systems = .{
        .title = .handbook_systems_title,
        .guides = &.{
            .{ .title = .handbook_systems_guide_1_title, .summary = .handbook_systems_guide_1_summary },
            .{ .title = .handbook_systems_guide_2_title, .summary = .handbook_systems_guide_2_summary },
            .{ .title = .handbook_systems_guide_3_title, .summary = .handbook_systems_guide_3_summary },
            .{ .title = .handbook_systems_guide_4_title, .summary = .handbook_systems_guide_4_summary },
        },
        .example = .{ .title = .handbook_systems_example_title, .body = .handbook_systems_example_body, .note = .handbook_systems_example_note },
    },
    .for_developers = .{
        .title = .handbook_for_developers_title,
        .guides = &.{
            .{ .title = .handbook_for_developers_guide_1_title, .summary = .handbook_for_developers_guide_1_summary },
            .{ .title = .handbook_for_developers_guide_2_title, .summary = .handbook_for_developers_guide_2_summary },
            .{ .title = .handbook_for_developers_guide_3_title, .summary = .handbook_for_developers_guide_3_summary },
            .{ .title = .handbook_for_developers_guide_4_title, .summary = .handbook_for_developers_guide_4_summary },
        },
        .example = .{ .title = .handbook_for_developers_example_title, .body = .handbook_for_developers_example_body, .note = .handbook_for_developers_example_note },
    },
});

const ids = zui.ids(.{
    "handbook.path",
    "handbook.sections",
    "handbook.views",
    "handbook.guides",
    "handbook.example",
    "handbook.settings",
    "handbook.compact",
    "handbook.counts",
    "handbook.more",
    "handbook.more.menu",
    "handbook.display",
    "handbook.display.panel",
    "handbook.display.compact",
    "handbook.display.counts",
    "handbook.notices",
    "handbook.pages",
    "handbook.gestures",
    "handbook.gesture_log",
});

/// The section tabs; a section's is `sections_id.indexedChild("tab", @intFromEnum(section))`.
pub const sections_id = ids.@"handbook.sections";
/// The tabs of a section's views: its procedures, its example and its settings.
pub const views_id = ids.@"handbook.views";
pub const trail_id = ids.@"handbook.path";
/// A section's worked example, in its Example view.
pub const example_id = ids.@"handbook.example";
/// The pad For developers logs each gesture on, and the log beneath it.
pub const gesture_pad_id = ids.@"handbook.gestures";
pub const gesture_log_id = ids.@"handbook.gesture_log";

/// The card of a section's guide at `index`.
pub fn guideId(index: usize) zui.Id {
    return .indexed("handbook.guide", index);
}

/// The most guides a section holds, each with its context menu.
const most_guides = 5;
const gesture_log_capacity = 6;
const gesture_pad_height = 120;

/// A gesture made on For developers' pad, as its log shows it.
const Gesture = union(enum) {
    tap,
    double_tap,
    context,
    drag: [2]f32,
    pinch: f32,

    fn sameKind(gesture: Gesture, other: Gesture) bool {
        return std.meta.activeTag(gesture) == std.meta.activeTag(other);
    }

    fn describe(gesture: Gesture, messages: *messages_module.Messages) []const u8 {
        return switch (gesture) {
            .tap => messages.text(.handbook_gesture_tap, .{}),
            .double_tap => messages.text(.handbook_gesture_double_tap, .{}),
            .context => messages.text(.handbook_gesture_context, .{}),
            .drag => |moved| messages.text(.handbook_gesture_drag, .{ .across = std.math.lossyCast(i32, @round(moved[0])), .down = std.math.lossyCast(i32, @round(moved[1])) }),
            .pinch => |scale| messages.text(.handbook_gesture_pinch, .{ .scale = scale }),
        };
    }
};

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    return struct {
        /// The port's operator handbook: its procedures by section on tabs,
        /// a worked example and the section's settings in a groove, a trail
        /// back, interactive cards with their own menus, and, For
        /// developers, how Berthline is built, what each page leans on and
        /// a log of the gestures made on a pad.
        pub const Handbook = struct {
            section: Section = .start_here,
            view: View = .procedures,
            opened: ?usize = null,
            compact: bool = false,
            show_counts: bool = true,
            following: std.EnumArray(Section, bool) = .initFill(false),
            more_open: bool = false,
            display_open: bool = false,
            guide_menus_open: [most_guides]bool = @splat(false),
            notice_storage: [3]zui_widgets.ToastEntry = undefined,
            notices: zui_widgets.ToastQueue = .{ .entries = &.{} },
            gestures: [gesture_log_capacity]Gesture = undefined,
            gesture_count: usize = 0,

            /// The toggles the page header's View options offers while this page is open.
            pub fn declareMenuToggles(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                _ = shell.widgets.checkbox(ui, .of("menu.handbook.compact"), shell.message(.handbook_compact_cards, .{}), &self.compact, .{});
                _ = shell.widgets.checkbox(ui, .of("menu.handbook.counts"), shell.message(.handbook_show_counts, .{}), &self.show_counts, .{});
            }

            pub fn declare(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                if (self.notices.entries.len == 0) self.notices = .init(&self.notice_storage);
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                self.trail(ui, shell);
                if (widgets.tabs(ui, ids.@"handbook.sections", &self.section, .{ .label = shell.message(.handbook_sections_label, .{}), .labels = shell.tagLabels(Section, "handbook_", "_title") })) self.opened = null;
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    const guide_count = contents.get(self.section).guides.len;
                    if (self.show_counts) shell.labelColored(ui, .caption, shell.colors.get(.on_surface_muted), shell.message(.handbook_procedure_count, .{ .count = @as(u32, @intCast(guide_count)), .section = messages_module.plainText(shell.messages, contents.get(self.section).title) }));
                    shell.spacer(ui);
                    _ = widgets.tabs(ui, ids.@"handbook.views", &self.view, .{ .style = .pill, .label = shell.message(.handbook_views_label, .{}), .labels = shell.tagLabels(View, "handbook_view_", "") });
                    self.display(ui, shell);
                    self.more(ui, shell);
                }
                switch (self.view) {
                    .procedures => self.procedures(ui, shell),
                    .example => self.example(ui, shell),
                    .settings => self.settings(ui, shell),
                }
                _ = widgets.toasts(ui, ids.@"handbook.notices", &self.notices);
            }

            fn display(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                _ = widgets.button(ui, ids.@"handbook.display", shell.message(.handbook_display, .{}), .{ .variant = .secondary, .size = .small });
                const panel = widgets.popover(ui, ids.@"handbook.display.panel", ids.@"handbook.display", &self.display_open, .{ .label = shell.message(.handbook_display, .{}) }) orelse return;
                defer panel.end(ui);
                widgets.labelWith(ui, shell.message(.handbook_display, .{}), .{ .role = .title });
                _ = widgets.checkbox(ui, ids.@"handbook.display.compact", shell.message(.handbook_compact_cards, .{}), &self.compact, .{});
                _ = widgets.checkbox(ui, ids.@"handbook.display.counts", shell.message(.handbook_show_counts, .{}), &self.show_counts, .{});
            }

            fn more(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                _ = widgets.button(ui, ids.@"handbook.more", shell.message(.handbook_more, .{}), .{ .variant = .tertiary, .size = .small });
                const actions = widgets.menu(ui, ids.@"handbook.more.menu", ids.@"handbook.more", &self.more_open, .{ .label = shell.message(.handbook_section_actions_label, .{}), .placement = .below }) orelse return;
                defer actions.end(ui);
                actions.section(ui, messages_module.plainText(shell.messages, contents.get(self.section).title));
                if (actions.item(ui, shell.message(.handbook_copy_section_link, .{}), .{})) self.notify(shell.message(.handbook_link_copied, .{}));
                const following = self.following.getPtr(self.section);
                if (actions.item(ui, shell.message(.handbook_follow_section, .{}), .{ .checked = following.* })) {
                    following.* = !following.*;
                    self.notify(if (following.*) shell.message(.handbook_now_following, .{}) else shell.message(.handbook_no_longer_following, .{}));
                }
                _ = actions.item(ui, shell.message(.handbook_print, .{}), .{ .shortcut = "Ctrl+P", .disabled = true });
                actions.separator(ui);
                if (actions.item(ui, shell.message(.handbook_back_to_start, .{}), .{ .danger = true })) {
                    self.section = .start_here;
                    self.view = .procedures;
                    self.opened = null;
                }
            }

            fn notify(self: *Handbook, message: []const u8) void {
                _ = self.notices.push(.{ .message = message });
            }

            fn trail(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const crumbs = [_][]const u8{ shell.message(.handbook_help, .{}), messages_module.titleOf(shell.messages, .handbook), messages_module.plainText(shell.messages, contents.get(self.section).title), viewTitle(shell, self.view) };
                const chosen = shell.widgets.breadcrumbs(ui, ids.@"handbook.path", &crumbs, .{ .label = shell.message(.handbook_location_label, .{}) }) orelse return;
                if (chosen < 2) self.section = .start_here;
                self.view = .procedures;
                self.opened = null;
            }

            fn viewTitle(shell: *const Shell, view: View) []const u8 {
                return switch (view) {
                    .procedures => shell.message(.handbook_view_procedures, .{}),
                    .example => shell.message(.handbook_view_example, .{}),
                    .settings => shell.message(.handbook_view_settings, .{}),
                };
            }

            fn procedures(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const guides = contents.get(self.section).guides;
                const area = widgets.scrollArea(ui, ids.@"handbook.guides", .{ .child_gap = 12, .label = shell.message(.handbook_view_procedures, .{}) });
                defer area.end(ui);
                if (self.opened) |index| {
                    ui.open(.{ .layout = .{ .child_gap = 6 } });
                    defer ui.close();
                    shell.labelColored(ui, .body, shell.colors.get(.on_surface_muted), shell.message(.handbook_opened, .{}));
                    shell.label(ui, .body, messages_module.plainText(shell.messages, guides[index].title));
                }
                var index: usize = 0;
                while (index < guides.len) : (index += 2) {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12 } });
                    defer ui.close();
                    for (guides[index..@min(index + 2, guides.len)], index..) |guide, guide_index| {
                        const card_id = guideId(guide_index);
                        const guide_title = messages_module.plainText(shell.messages, guide.title);
                        if (widgets.card(ui, card_id, .{ .interactive = true, .label = guide_title, .width = .grow_equal })) self.opened = guide_index;
                        widgets.cardTitle(ui, guide_title);
                        if (!self.compact) widgets.cardBody(ui, messages_module.plainText(shell.messages, guide.summary));
                        ui.close();
                        self.guideMenu(ui, shell, card_id, guide_index, guide_title);
                    }
                    if (index + 1 == guides.len) ui.box(.{ .layout = .{ .sizing = .{ .width = .grow_equal } } });
                }
                if (self.section == .for_developers) {
                    self.gesturePad(ui, shell);
                    pagesAndFeatures(ui, shell);
                }
                widgets.divider(ui, .{ .label = shell.message(.handbook_end_of_section, .{}) });
            }

            /// A right click on a procedure, or the menu key while it is
            /// focused, opens its menu.
            fn guideMenu(self: *Handbook, ui: *Ui, shell: *const Shell, card_id: zui.Id, guide_index: usize, title: []const u8) void {
                if (guide_index >= most_guides) return;
                const guide = shell.widgets.contextMenu(ui, card_id.child("menu"), card_id, &self.guide_menus_open[guide_index], .{ .label = title }) orelse return;
                defer guide.end(ui);
                if (guide.item(ui, shell.message(.handbook_open, .{}), .{ .shortcut = "Enter" })) self.opened = guide_index;
                if (guide.item(ui, shell.message(.handbook_copy_procedure_link, .{}), .{})) self.notify(shell.message(.handbook_link_copied, .{}));
                const following = self.following.getPtr(self.section);
                if (guide.item(ui, shell.message(.handbook_follow_section, .{}), .{ .checked = following.* })) {
                    following.* = !following.*;
                    self.notify(if (following.*) shell.message(.handbook_now_following, .{}) else shell.message(.handbook_no_longer_following, .{}));
                }
            }

            /// Every page and the zui features it leans on most.
            fn pagesAndFeatures(ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const group = widgets.groupBox(ui, ids.@"handbook.pages", shell.message(.handbook_pages_title, .{}), .{ .description = shell.message(.handbook_pages_description, .{}) });
                defer group.end(ui);
                for (kit.offered_screens, 0..) |screen, row| {
                    const info = kit.info(screen);
                    if (info.section == .easter_egg) continue;
                    var feature_bytes: [96]u8 = undefined;
                    var written: usize = 0;
                    for (info.features, 0..) |feature, index| {
                        const separated = std.fmt.bufPrint(feature_bytes[written..], "{s}{s}", .{ if (index == 0) "" else ", ", feature }) catch break;
                        written += separated.len;
                    }
                    widgets.labeledRowWith(ui, messages_module.titleOf(shell.messages, screen), .{ .divider_above = row != 0 });
                    shell.label(ui, .caption, feature_bytes[0..written]);
                    ui.close();
                }
            }

            /// A pad that takes every gesture zui recognizes, and the last
            /// few made on it, newest first.
            fn gesturePad(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const colors = shell.colors;
                self.recordGestures(ui);
                ui.open(.{
                    .id = gesture_pad_id,
                    .interactive = true,
                    .gestures = .{ .pan = .both, .zoom = true, .double_tap = true, .long_press = true },
                    .cursor = .grab,
                    .semantics = .{ .role = .group, .label = shell.message(.handbook_gesture_pad_label, .{}) },
                    .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(gesture_pad_height) }, .padding = .all(12), .child_alignment = .{ .x = .center, .y = .center } },
                    .decoration = .{ .background = colors.get(.surface_sunken), .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = kit.panel_corner_shape },
                });
                shell.label(ui, .body, shell.message(.handbook_gesture_pad_hint, .{}));
                ui.close();
                ui.open(.{ .id = gesture_log_id, .semantics = .{ .role = .group, .label = shell.message(.handbook_gesture_log_label, .{}) }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = 2 } });
                defer ui.close();
                shell.label(ui, .caption, shell.message(.handbook_gesture_log_heading, .{}));
                if (self.gesture_count == 0) return shell.label(ui, .caption, shell.message(.handbook_gesture_log_empty, .{}));
                for (0..self.gesture_count) |age| {
                    shell.label(ui, .body, self.gestures[self.gesture_count - 1 - age].describe(shell.messages));
                }
            }

            fn recordGestures(self: *Handbook, ui: *Ui) void {
                if (ui.manipulation(gesture_pad_id)) |moved| {
                    if (moved.scale != 1) self.log(.{ .pinch = moved.scale }) else self.log(.{ .drag = moved.translation });
                }
                if (ui.doubleTapped(gesture_pad_id)) self.log(.double_tap) else if (ui.clicked(gesture_pad_id)) self.log(.tap);
                if (ui.contextRequested(gesture_pad_id)) self.log(.context);
            }

            /// A drag or a pinch that goes on adds to its line rather than
            /// starting another.
            fn log(self: *Handbook, gesture: Gesture) void {
                if (self.gesture_count != 0) {
                    const last = &self.gestures[self.gesture_count - 1];
                    switch (gesture) {
                        .drag => |moved| if (last.* == .drag) {
                            last.drag = .{ last.drag[0] + moved[0], last.drag[1] + moved[1] };
                            return;
                        },
                        .pinch => |scale| if (last.* == .pinch) {
                            last.pinch *= scale;
                            return;
                        },
                        else => if (gesture.sameKind(last.*) and gesture != .tap) return,
                    }
                }
                if (self.gesture_count == gesture_log_capacity) {
                    std.mem.copyForwards(Gesture, self.gestures[0 .. gesture_log_capacity - 1], self.gestures[1..]);
                    self.gesture_count -= 1;
                }
                self.gestures[self.gesture_count] = gesture;
                self.gesture_count += 1;
            }

            fn example(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const shown = contents.get(self.section).example;
                _ = widgets.card(ui, example_id, .{});
                widgets.cardTitle(ui, messages_module.plainText(shell.messages, shown.title));
                widgets.cardBody(ui, messages_module.plainText(shell.messages, shown.body));
                widgets.divider(ui, .{ .inset = .both });
                widgets.cardBody(ui, messages_module.plainText(shell.messages, shown.note));
                ui.close();
            }

            fn settings(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const area = widgets.scrollArea(ui, ids.@"handbook.settings", .{ .child_gap = 16, .label = shell.message(.handbook_view_settings, .{}) });
                defer area.end(ui);
                {
                    const reading = widgets.groupBox(ui, .of("handbook.reading"), shell.message(.handbook_reading_title, .{}), .{ .description = shell.message(.handbook_reading_description, .{}) });
                    defer reading.end(ui);
                    _ = widgets.checkbox(ui, ids.@"handbook.compact", shell.message(.handbook_compact_cards, .{}), &self.compact, .{});
                    widgets.divider(ui, .{});
                    _ = widgets.checkbox(ui, ids.@"handbook.counts", shell.message(.handbook_show_counts, .{}), &self.show_counts, .{});
                }
                {
                    const updates = widgets.groupBox(ui, .of("handbook.updates"), shell.message(.handbook_updates_title, .{}), .{ .description = shell.message(.handbook_updates_description, .{}) });
                    defer updates.end(ui);
                    const section = self.section;
                    const follow_label = shell.message(.handbook_follow_updates, .{ .section = messages_module.plainText(shell.messages, contents.get(section).title) });
                    _ = widgets.checkbox(ui, .indexed("handbook.follow", @intFromEnum(section)), follow_label, self.following.getPtr(section), .{});
                }
            }
        };
    };
}
