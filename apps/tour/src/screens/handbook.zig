const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const messages_module = @import("../messages.zig");

/// The handbook's sections, each a tab.
pub const Section = enum { start_here, berthing, cargo, weather, systems, for_developers };
/// What a section shows, each a tab in the groove below the sections.
const View = enum { procedures, example, settings };

const Guide = struct { title: []const u8, summary: []const u8 };
const Example = struct { title: []const u8, body: []const u8, note: []const u8 };

const Contents = struct {
    title: []const u8,
    guides: []const Guide,
    example: Example,
    follow: []const u8,
};

/// Each section's procedures, its worked example and the update it can be
/// followed for.
const contents = std.EnumArray(Section, Contents).init(.{
    .start_here = .{
        .title = "Start here",
        .guides = &.{
            .{ .title = "Your shift", .summary = "The Dashboard says what the shift needs to know: the arrivals, the berths, the grid and the weather." },
            .{ .title = "Finding a vessel", .summary = "Ctrl+K searches the pages and commands; the Vessels register holds every ship the regional AIS knows." },
            .{ .title = "The training environment", .summary = "Everything here is simulated, and a scenario restarts the same each time, from Settings' Simulation." },
        },
        .example = .{ .title = "A morning at Saltmere", .body = "Spring tides: four vessels in, Aster Meridian due at the afternoon's high water and a front from 11:00.", .note = "The banner's Scenario starts another day." },
        .follow = "Email me when Start here changes",
    },
    .berthing = .{
        .title = "Berthing",
        .guides = &.{
            .{ .title = "Clear to approach", .summary = "Drag a card to the Approach queue; the dialog checks the berth, the tide window, the tugs and the pilot." },
            .{ .title = "Tide windows", .summary = "A deep-draft vessel crosses the bar near high water alone, with the under-keel clearance the rules ask." },
            .{ .title = "Tugs and wind", .summary = "In high wind every vessel takes the tugs the rules ask, and over the berthing limit none berths." },
            .{ .title = "Holding a vessel", .summary = "Until her pilot boards, Hold on the Harbour map keeps a cleared vessel at anchor." },
        },
        .example = .{ .title = "Hollis Bay on a falling tide", .body = "Her 13.9 m draft and the 0.8 m clearance need 14.7 m of water: the channel's 11 m and 3.7 m of tide.", .note = "Raise the clearance in Settings' Port rules and her window closes on every page." },
        .follow = "Email me when Berthing changes",
    },
    .cargo = .{
        .title = "Cargo",
        .guides = &.{
            .{ .title = "Manifests", .summary = "Every box on each ship, with its papers in a property grid and its customs holds." },
            .{ .title = "Inspections", .summary = "The gate's cameras flag boxes; judge each from its photos, by keyboard alone if you like." },
            .{ .title = "Reefers", .summary = "A reefer box plugs into one of the yard's four stacks, whose set point the controller holds." },
            .{ .title = "Cargo flow", .summary = "Quay to yard, then gate and rail, each edge's rate from the port's own counts." },
        },
        .example = .{ .title = "A damaged box", .body = "Judged Damage in Inspections, the claim reaches her History on the Vessels page.", .note = "The gate shuts at 22:00; trains run all night." },
        .follow = "Email me when Cargo changes",
    },
    .weather = .{
        .title = "Weather",
        .guides = &.{
            .{ .title = "Fronts", .summary = "A front's wind rises, holds and eases; the port warns three hours before it arrives." },
            .{ .title = "Wind limits", .summary = "The Schedule refuses a clearance whose window the forecast wind would close." },
            .{ .title = "The tide", .summary = "Two high waters a day, 12 h 25 min apart; the Harbour map's safe band narrows as it falls." },
        },
        .example = .{ .title = "Night gale", .body = "Kestrel Ore struck berth 4 at 03:15 with one of her two tugs cast off; the Incidents page replays it.", .note = "Branch the replay with both tugs kept fast and she comes alongside." },
        .follow = "Email me when Weather changes",
    },
    .systems = .{
        .title = "Systems",
        .guides = &.{
            .{ .title = "Telemetry", .summary = "Every feed the port's systems publish, in the waves the tide and the grid make; a feed nobody reads stops." },
            .{ .title = "The grid", .summary = "Cranes and reefers share the shore-power grid; over its soft cap the controller sheds one or defers the other." },
            .{ .title = "Incidents", .summary = "An incident replays exactly as it happened, because the port is deterministic." },
            .{ .title = "Diagnostics", .summary = "The status bar turns amber when a frame dropped something, and its panel says what." },
        },
        .example = .{ .title = "A pause on the quay", .body = "Pause the crane shift on Telemetry: the grid's load falls and discharge stops.", .note = "Restore reefers puts them before the cranes." },
        .follow = "Email me when Systems changes",
    },
    .for_developers = .{
        .title = "For developers",
        .guides = &.{
            .{ .title = "How Berthline is built", .summary = "One zui application, generic over host, renderer and font system, that declares its whole interface every frame." },
            .{ .title = "The port model", .summary = "Pure Zig with no zui in it, stepped on a producer task; the pages read its snapshot and send it commands." },
            .{ .title = "Sleeping", .summary = "A frame comes only when input, a timer or a source wakes it; the status bar's readout says which." },
            .{ .title = "The inspector", .summary = "F12 opens zui_debug's panel: each frame's elements, timings and limits." },
        },
        .example = .{ .title = "This page", .body = "Its sections are tabs, its views a groove, and the trail above it follows both.", .note = "Below its procedures: what each page leans on, and a log of the gestures made on its pad." },
        .follow = "Email me when For developers changes",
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

    fn describe(gesture: Gesture, buffer: []u8) []const u8 {
        return switch (gesture) {
            .tap => "tap",
            .double_tap => "double tap",
            .context => "long press, or a right click",
            .drag => |moved| std.fmt.bufPrint(buffer, "drag by {d:.0}, {d:.0}", .{ moved[0], moved[1] }) catch "drag",
            .pinch => |scale| std.fmt.bufPrint(buffer, "pinch to {d:.2}×", .{scale}) catch "pinch",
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
                _ = shell.widgets.checkbox(ui, .of("menu.handbook.compact"), "Compact cards", &self.compact, .{});
                _ = shell.widgets.checkbox(ui, .of("menu.handbook.counts"), "Show how many procedures a section holds", &self.show_counts, .{});
            }

            pub fn declare(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                if (self.notices.entries.len == 0) self.notices = .init(&self.notice_storage);
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                self.trail(ui, shell);
                if (widgets.tabs(ui, ids.@"handbook.sections", &self.section, .{ .label = "Sections" })) self.opened = null;
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    const guide_count = contents.get(self.section).guides.len;
                    if (self.show_counts) shell.printColored(ui, .caption, shell.colors.get(.on_surface_muted), "{d} {s} in {s}", .{ guide_count, if (guide_count == 1) "procedure" else "procedures", contents.get(self.section).title });
                    shell.spacer(ui);
                    _ = widgets.tabs(ui, ids.@"handbook.views", &self.view, .{ .style = .pill, .label = "View" });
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
                _ = widgets.button(ui, ids.@"handbook.display", "Display", .{ .variant = .secondary, .size = .small });
                const panel = widgets.popover(ui, ids.@"handbook.display.panel", ids.@"handbook.display", &self.display_open, .{ .label = "Display" }) orelse return;
                defer panel.end(ui);
                widgets.labelWith(ui, "Display", .{ .role = .title });
                _ = widgets.checkbox(ui, ids.@"handbook.display.compact", "Compact cards", &self.compact, .{});
                _ = widgets.checkbox(ui, ids.@"handbook.display.counts", "Show how many procedures a section holds", &self.show_counts, .{});
            }

            fn more(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                _ = widgets.button(ui, ids.@"handbook.more", "More", .{ .variant = .tertiary, .size = .small });
                const actions = widgets.menu(ui, ids.@"handbook.more.menu", ids.@"handbook.more", &self.more_open, .{ .label = "Section actions", .placement = .below }) orelse return;
                defer actions.end(ui);
                actions.section(ui, contents.get(self.section).title);
                if (actions.item(ui, "Copy a link to this section", .{})) self.notify("Link copied.");
                const following = self.following.getPtr(self.section);
                if (actions.item(ui, "Follow this section", .{ .checked = following.* })) {
                    following.* = !following.*;
                    self.notify(if (following.*) "Following this section." else "No longer following this section.");
                }
                _ = actions.item(ui, "Print", .{ .shortcut = "Ctrl+P", .disabled = true });
                actions.separator(ui);
                if (actions.item(ui, "Back to the start", .{ .danger = true })) {
                    self.section = .start_here;
                    self.view = .procedures;
                    self.opened = null;
                }
            }

            fn notify(self: *Handbook, message: []const u8) void {
                _ = self.notices.push(.{ .message = message });
            }

            fn trail(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const crumbs = [_][]const u8{ "Help", "Handbook", contents.get(self.section).title, viewTitle(self.view) };
                const chosen = shell.widgets.breadcrumbs(ui, ids.@"handbook.path", &crumbs, .{ .label = "Location" }) orelse return;
                if (chosen < 2) self.section = .start_here;
                self.view = .procedures;
                self.opened = null;
            }

            fn viewTitle(view: View) []const u8 {
                return switch (view) {
                    .procedures => "Procedures",
                    .example => "Example",
                    .settings => "Settings",
                };
            }

            fn procedures(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const guides = contents.get(self.section).guides;
                const area = widgets.scrollArea(ui, ids.@"handbook.guides", .{ .child_gap = 12, .label = "Procedures" });
                defer area.end(ui);
                if (self.opened) |index| {
                    ui.open(.{ .layout = .{ .child_gap = 6 } });
                    defer ui.close();
                    shell.labelColored(ui, .body, shell.colors.get(.on_surface_muted), "Opened:");
                    shell.label(ui, .body, guides[index].title);
                }
                var index: usize = 0;
                while (index < guides.len) : (index += 2) {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12 } });
                    defer ui.close();
                    for (guides[index..@min(index + 2, guides.len)], index..) |guide, guide_index| {
                        const card_id = guideId(guide_index);
                        if (widgets.card(ui, card_id, .{ .interactive = true, .label = guide.title, .width = .grow_equal })) self.opened = guide_index;
                        widgets.cardTitle(ui, guide.title);
                        if (!self.compact) widgets.cardBody(ui, guide.summary);
                        ui.close();
                        self.guideMenu(ui, shell, card_id, guide_index, guide.title);
                    }
                    if (index + 1 == guides.len) ui.box(.{ .layout = .{ .sizing = .{ .width = .grow_equal } } });
                }
                if (self.section == .for_developers) {
                    self.gesturePad(ui, shell);
                    pagesAndFeatures(ui, shell);
                }
                widgets.divider(ui, .{ .label = "end of the section" });
            }

            /// A right click on a procedure, or the menu key while it is
            /// focused, opens its menu.
            fn guideMenu(self: *Handbook, ui: *Ui, shell: *const Shell, card_id: zui.Id, guide_index: usize, title: []const u8) void {
                if (guide_index >= most_guides) return;
                const guide = shell.widgets.contextMenu(ui, card_id.child("menu"), card_id, &self.guide_menus_open[guide_index], .{ .label = title }) orelse return;
                defer guide.end(ui);
                if (guide.item(ui, "Open", .{ .shortcut = "Enter" })) self.opened = guide_index;
                if (guide.item(ui, "Copy a link to this procedure", .{})) self.notify("Link copied.");
                const following = self.following.getPtr(self.section);
                if (guide.item(ui, "Follow this section", .{ .checked = following.* })) {
                    following.* = !following.*;
                    self.notify(if (following.*) "Following this section." else "No longer following this section.");
                }
            }

            /// Every page and the zui features it leans on most.
            fn pagesAndFeatures(ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const group = widgets.groupBox(ui, ids.@"handbook.pages", "What each page leans on", .{ .description = "The zui features each of Berthline's pages is built on, as this renderer is offered them." });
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
                    .semantics = .{ .role = .group, .label = "Gesture pad" },
                    .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(gesture_pad_height) }, .padding = .all(12), .child_alignment = .{ .x = .center, .y = .center } },
                    .decoration = .{ .background = colors.get(.surface_sunken), .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = kit.panel_corner_shape },
                });
                shell.label(ui, .body, "Tap, drag, pinch or hold here");
                ui.close();
                ui.open(.{ .id = gesture_log_id, .semantics = .{ .role = .group, .label = "Gesture log" }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = 2 } });
                defer ui.close();
                shell.label(ui, .caption, "GESTURE LOG");
                if (self.gesture_count == 0) return shell.label(ui, .caption, "Nothing yet.");
                for (0..self.gesture_count) |age| {
                    var bytes: [48]u8 = undefined;
                    shell.label(ui, .body, self.gestures[self.gesture_count - 1 - age].describe(&bytes));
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
                widgets.cardTitle(ui, shown.title);
                widgets.cardBody(ui, shown.body);
                widgets.divider(ui, .{ .inset = .both });
                widgets.cardBody(ui, shown.note);
                ui.close();
            }

            fn settings(self: *Handbook, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const area = widgets.scrollArea(ui, ids.@"handbook.settings", .{ .child_gap = 16, .label = "Settings" });
                defer area.end(ui);
                {
                    const reading = widgets.groupBox(ui, .of("handbook.reading"), "Reading", .{ .description = "Compact cards show their titles alone." });
                    defer reading.end(ui);
                    _ = widgets.checkbox(ui, ids.@"handbook.compact", "Compact cards", &self.compact, .{});
                    widgets.divider(ui, .{});
                    _ = widgets.checkbox(ui, ids.@"handbook.counts", "Show how many procedures a section holds", &self.show_counts, .{});
                }
                {
                    const updates = widgets.groupBox(ui, .of("handbook.updates"), "Updates", .{ .description = "A weekly digest, for the sections you follow." });
                    defer updates.end(ui);
                    const section = self.section;
                    _ = widgets.checkbox(ui, .indexed("handbook.follow", @intFromEnum(section)), contents.get(section).follow, self.following.getPtr(section), .{});
                }
            }
        };
    };
}
