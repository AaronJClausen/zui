const std = @import("std");
const shared = @import("../shared.zig");

const section_list_width = 220;
const zoom_step_button_width = 28;
const text_size_value_width = 48;
const preview_emphases = [_]shared.Emphasis{ .accent, .success, .warning, .danger };
const extra_vessels_step = 100;
const stress_rings_step = 500;
const stress_value_width = 64;
const extra_vessels_id: shared.zui.Id = .of("settings.stress.vessels");
const stress_rings_id: shared.zui.Id = .of("settings.stress.rings");
const stress_reset_id: shared.zui.Id = .of("settings.stress.reset");
const open_harbour_map_id: shared.zui.Id = .of("settings.stress.open_map");
const open_watch_id: shared.zui.Id = .of("settings.watch.open");

/// The Appearance section's dropdown of the designs the tour is drawn in.
pub const design_id: shared.zui.Id = .of("settings.design");

/// The `navigationList` of the Settings page's sections; its row for a
/// section is `sections_id.indexedChild("item", @intFromEnum(section))`.
pub const sections_id: shared.zui.Id = .of("settings.sections");

pub fn Using(comptime kit: type) type {
    const zui = kit.zui;
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const Units = kit.Units;
    return struct {
        /// The Settings page's sections, in the order its list shows them.
        pub const Section = enum {
            profile,
            appearance,
            notifications,
            units_and_time,
            performance,
            accessibility,
            developer,

            pub fn title(section: Section) []const u8 {
                return switch (section) {
                    .profile => "Profile",
                    .appearance => "Appearance",
                    .notifications => "Notifications",
                    .units_and_time => "Units and time",
                    .performance => "Performance",
                    .accessibility => "Accessibility",
                    .developer => "Developer",
                };
            }
        };

        const section_items = items: {
            const sections = std.enums.values(Section);
            var listed: [sections.len]kit.zui_widgets.NavigationItem = undefined;
            for (sections, &listed) |section, *item| item.* = .{ .label = section.title() };
            break :items listed;
        };

        const ContrastChoice = enum { system, normal, high };

        /// Every setting Berthline has, a section at a time: a list of the
        /// sections beside a group box of the open one's settings, each on a
        /// row with what it changes beneath its name.
        pub const SettingsPage = struct {
            section: Section = .profile,
            /// The slider's own value, kept while the system's text size is
            /// followed, so turning that off starts from where it was.
            text_scale: f32 = 1,
            accent_open: bool = false,
            accent: zui.Color = .black,

            /// `tour` is the `Tour` whose zoom, frame loop, performance panel,
            /// settings and toasts the page sets.
            pub fn declare(page: *SettingsPage, ui: *Ui, shell: *const Shell, tour: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 16 } });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(section_list_width), .height = .grow } } });
                    defer ui.close();
                    var selected: usize = @intFromEnum(page.section);
                    if (widgets.navigationList(ui, sections_id, &section_items, &selected, .{ .label = "Settings sections" })) page.section = @enumFromInt(selected);
                }
                const area = widgets.scrollArea(ui, .of("settings.scroll"), .{ .child_gap = 12, .label = page.section.title() });
                defer area.end(ui);
                const changed = switch (page.section) {
                    .profile => profile(ui, shell, &tour.settings.profile),
                    .appearance => page.appearance(ui, shell, tour),
                    .notifications => notifications(ui, shell, &tour.settings.notifications, &tour.toasts),
                    .units_and_time => unitsAndTime(ui, shell, &tour.settings.units),
                    .performance => performance(ui, shell, tour),
                    .accessibility => accessibility(ui, shell),
                    .developer => developer(ui, shell, tour),
                };
                if (changed) ui.requestFrame();
            }

            fn appearance(page: *SettingsPage, ui: *Ui, shell: *const Shell, tour: anytype) bool {
                const widgets = shell.widgets;
                const chosen = shell.preference_choices;
                var changed = false;
                const group = widgets.groupBox(ui, .of("settings.appearance"), "Appearance", .{ .description = "Every page follows these at once." });

                widgets.labeledRowWith(ui, "Design", .{ .description = "zui's own, or the design language of a desktop." });
                changed = widgets.dropdown(ui, design_id, &chosen.design, kit.designs.labels, .{ .label = "Design" }) or changed;
                ui.close();

                var theme = ui.environment().theme;
                widgets.labeledRowWith(ui, "Theme", .{ .description = "Light or dark, as the system would report it.", .divider_above = true });
                if (widgets.segmented(ui, .of("settings.theme"), &theme, .{ .label = "Theme" })) shell.changeEnvironment(.{ .theme = theme });
                ui.close();

                widgets.labeledRowWith(ui, "Accent", .{ .description = "The color of selections, links and the primary buttons.", .divider_above = true });
                var hex_bytes: [8]u8 = undefined;
                const accent = shell.colors.get(.accent);
                const opening = ui.clicked(accent_id) and !page.accent_open;
                if (opening) page.accent = accent;
                _ = widgets.button(ui, accent_id, std.fmt.bufPrint(&hex_bytes, "#{x:0>2}{x:0>2}{x:0>2}", .{ accent.r, accent.g, accent.b }) catch "Accent", .{ .variant = .secondary, .size = .small });
                if (widgets.popover(ui, accent_id.child("panel"), accent_id, &page.accent_open, .{ .label = "Accent" })) |panel| {
                    if (kit.zui_widgets_data.of(widgets).colorPicker(ui, accent_picker_id, &page.accent, .{ .alpha = false, .label = "Accent" })) {
                        chosen.accent = page.accent;
                        changed = true;
                    }
                    if (opening) ui.requestFocus(accent_picker_id.child("hue"));
                    panel.end(ui);
                }
                if (widgets.button(ui, .of("settings.accent.reset"), "System's", .{ .variant = .tertiary, .size = .small, .disabled = chosen.accent == null })) {
                    chosen.accent = null;
                    changed = true;
                }
                ui.close();

                var contrast: ContrastChoice = if (chosen.contrast) |contrast| switch (contrast) {
                    .normal => .normal,
                    .high => .high,
                } else .system;
                widgets.labeledRowWith(ui, "Contrast", .{ .description = "System follows what the system reports.", .divider_above = true });
                if (widgets.dropdownEnum(ui, .of("settings.contrast"), &contrast, .{ .label = "Contrast" })) {
                    chosen.contrast = switch (contrast) {
                        .system => null,
                        .normal => .normal,
                        .high => .high,
                    };
                    changed = true;
                }
                ui.close();

                widgets.labeledRowWith(ui, "Density", .{ .description = "How tightly controls and rows are spaced.", .divider_above = true });
                changed = widgets.segmented(ui, .of("settings.density"), &chosen.density, .{ .label = "Density" }) or changed;
                ui.close();

                var follows_system_text = chosen.text_scale == null;
                widgets.labeledRowWith(ui, "Text size", .{ .description = "Every text, and the controls around it.", .divider_above = true });
                if (widgets.slider(ui, .of("settings.text_scale"), &page.text_scale, .{ .min = kit.text_scale_range[0], .max = kit.text_scale_range[1], .step = 0.05, .disabled = follows_system_text, .label = "Text size" })) {
                    chosen.text_scale = page.text_scale;
                    changed = true;
                }
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(text_size_value_width) }, .child_alignment = .{ .x = .end } } });
                shell.print(ui, .caption, "{d:.0}%", .{shell.preferences.text_scale * 100});
                ui.close();
                ui.close();
                widgets.labeledRowWith(ui, "", .{});
                if (widgets.checkbox(ui, .of("settings.system_text"), "Use the system's text size", &follows_system_text, .{})) {
                    chosen.text_scale = if (follows_system_text) null else page.text_scale;
                    changed = true;
                }
                ui.close();

                widgets.labeledRowWith(ui, "Color vision", .{ .description = "Status colors stay apart for the color vision you choose.", .divider_above = true });
                changed = widgets.dropdownEnum(ui, .of("settings.color_vision"), &chosen.color_vision, .{ .label = "Color vision" }) or changed;
                ui.close();

                var direction = ui.environment().direction;
                widgets.labeledRowWith(ui, "Layout direction", .{ .description = "Right to left mirrors every page, as for Arabic or Hebrew.", .divider_above = true });
                if (widgets.segmented(ui, .of("settings.direction"), &direction, .{ .label = "Layout direction" })) shell.changeEnvironment(.{ .direction = direction });
                ui.close();

                widgets.labeledRowWith(ui, "Map rendering", .{ .description = "Flat draws what a renderer without effects is given; Reduced leaves out frost and glows.", .divider_above = true });
                changed = widgets.segmented(ui, map_rendering_id, &tour.screens.harbour_map.rendering, .{ .label = "Map rendering" }) or changed;
                ui.close();

                widgets.labeledRowWith(ui, "Zoom", .{ .description = "Ctrl+= and Ctrl+- do the same.", .divider_above = true });
                {
                    ui.open(.{ .layout = .{ .child_gap = 4, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    const step_width: zui.Sizing = .fixed(zoom_step_button_width);
                    if (widgets.button(ui, .of("settings.zoom_out"), "-", .{ .variant = .secondary, .size = .small, .width = step_width })) tour.setZoom(tour.zoom - 0.1);
                    var zoom_bytes: [16]u8 = undefined;
                    if (widgets.button(ui, .of("settings.zoom_reset"), std.fmt.bufPrint(&zoom_bytes, "{d:.0}%", .{tour.zoom * 100}) catch "Zoom", .{ .variant = .secondary, .size = .small })) tour.setZoom(1);
                    if (widgets.button(ui, .of("settings.zoom_in"), "+", .{ .variant = .secondary, .size = .small, .width = step_width })) tour.setZoom(tour.zoom + 0.1);
                }
                ui.close();

                widgets.labeledRowWith(ui, "", .{ .divider_above = true });
                if (widgets.button(ui, .of("settings.reset"), "Reset appearance", .{ .variant = .secondary, .size = .small, .disabled = std.meta.eql(chosen.*, kit.PreferenceChoices{}) })) {
                    chosen.* = .{};
                    changed = true;
                }
                ui.close();
                group.end(ui);

                preview(ui, shell);
                return changed;
            }
        };

        const accent_id: zui.Id = .of("settings.accent");
        const map_rendering_id: zui.Id = .of("settings.map_rendering");
        const accent_picker_id: zui.Id = .of("settings.accent.picker");

        fn profile(ui: *Ui, shell: *const Shell, chosen: *shared.Profile) bool {
            const widgets = shell.widgets;
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.profile"), "Profile", .{ .description = "Your name and initials show on the title bar." });
            widgets.labeledRowWith(ui, "Name", .{});
            changed = widgets.textField(ui, .of("settings.name"), &chosen.name, .{ .label = "Name" }).changed or changed;
            widgets.avatar(ui, .of("settings.avatar"), .{ .name = chosen.name.slice(), .size = .small });
            ui.close();
            widgets.labeledRowWith(ui, "Email", .{ .divider_above = true });
            changed = widgets.textField(ui, .of("settings.email"), &chosen.email, .{ .label = "Email" }).changed or changed;
            ui.close();
            widgets.labeledRowWith(ui, "Role", .{ .description = "The captain portal is the ship's master's view of the port.", .divider_above = true });
            changed = widgets.segmented(ui, .of("settings.role"), &chosen.role, .{ .label = "Role" }) or changed;
            ui.close();
            group.end(ui);
            return changed;
        }

        fn notifications(ui: *Ui, shell: *const Shell, chosen: *shared.Notifications, toasts: *kit.zui_widgets.ToastQueue) bool {
            const widgets = shell.widgets;
            const data = kit.zui_widgets_data.of(widgets);
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.notifications"), "Notifications", .{ .description = "In app shows a toast and the bell's count; on the desktop, the system's notification." });
            for (std.enums.values(shared.NotificationCategory), 0..) |category, index| {
                widgets.labeledRowWith(ui, category.name(), .{ .divider_above = index != 0 });
                changed = widgets.dropdownEnum(ui, zui.Id.of("settings.delivery").indexedChild("category", index), chosen.delivery.getPtr(category), .{ .label = category.name() }) or changed;
                ui.close();
            }
            widgets.labeledRowWith(ui, "Quiet hours", .{ .description = "Nothing but incidents reaches the desktop between these.", .divider_above = true });
            changed = data.timePicker(ui, .of("settings.quiet_from"), &chosen.quiet_from, .{ .label = "Quiet from" }) or changed;
            shell.label(ui, .caption, "to");
            changed = data.timePicker(ui, .of("settings.quiet_until"), &chosen.quiet_until, .{ .label = "Quiet until" }) or changed;
            ui.close();
            widgets.labeledRowWith(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, .of("settings.send_test"), "Send test", .{ .variant = .secondary, .size = .small })) {
                _ = toasts.push(.{ .message = "A test notification from Berthline" });
                changed = true;
            }
            ui.close();
            group.end(ui);
            return changed;
        }

        fn unitsAndTime(ui: *Ui, shell: *const Shell, chosen: *Units) bool {
            const widgets = shell.widgets;
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.units"), "Units and time", .{ .description = "The title bar's clock, tide and wind follow these." });
            changed = unitRow(ui, widgets, "Speed", "Wind and vessel speeds.", false, &chosen.speed, &Units.speed_labels) or changed;
            changed = unitRow(ui, widgets, "Depth", "Tide heights and drafts.", true, &chosen.depth, &Units.depth_labels) or changed;
            changed = unitRow(ui, widgets, "Clock", "Port time is UTC+1.", true, &chosen.clock, &Units.clock_labels) or changed;
            changed = unitRow(ui, widgets, "Hours", "A 24-hour clock or AM and PM.", true, &chosen.hours, &Units.hours_labels) or changed;
            group.end(ui);
            return changed;
        }

        fn unitRow(ui: *Ui, widgets: kit.Widgets, comptime name: []const u8, description: []const u8, divider_above: bool, value: anytype, labels: []const []const u8) bool {
            widgets.labeledRowWith(ui, name, .{ .description = description, .divider_above = divider_above });
            defer ui.close();
            var selected: usize = @intFromEnum(value.*);
            if (!widgets.dropdown(ui, .of("settings.units." ++ name), &selected, labels, .{ .label = name })) return false;
            value.* = @enumFromInt(selected);
            return true;
        }

        fn performance(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            const widgets = shell.widgets;
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.performance"), "Performance", .{ .description = "Ctrl+I opens the performance panel, and Ctrl+L turns live mode on and off." });
            widgets.labeledRowWith(ui, "Readout", .{ .description = "The status bar's readout of each frame, and the strip of the last frames above it." });
            changed = widgets.segmented(ui, .of("settings.readout"), &tour.settings.performance_readout, .{ .label = "Readout" }) or changed;
            ui.close();
            widgets.labeledRowWith(ui, "Live mode", .{ .description = "Declares a frame at every display refresh, to watch the costs.", .divider_above = true });
            changed = widgets.toggle(ui, .of("settings.live"), "", &tour.live, .{ .label = "Live mode" }) or changed;
            ui.close();
            widgets.labeledRowWith(ui, "Refresh once a second", .{ .description = "Keeps the readouts moving while nothing else asks for a frame.", .divider_above = true });
            changed = widgets.toggle(ui, .of("settings.heartbeat"), "", &tour.heartbeat, .{ .label = "Refresh once a second" }) or changed;
            ui.close();
            widgets.labeledRowWith(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, .of("settings.open_performance"), "Open performance panel", .{ .variant = .secondary, .size = .small })) {
                tour.performance_open = true;
                changed = true;
            }
            ui.close();
            group.end(ui);
            return changed;
        }

        fn accessibility(ui: *Ui, shell: *const Shell) bool {
            const widgets = shell.widgets;
            const chosen = shell.preference_choices;
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.accessibility"), "Accessibility", .{});
            var reduced_motion = ui.environment().reduced_motion;
            widgets.labeledRowWith(ui, "Reduce motion", .{ .description = "Animations land at once, and nothing moves on its own." });
            if (widgets.toggle(ui, .of("settings.reduced_motion"), "", &reduced_motion, .{ .label = "Reduce motion" })) shell.changeEnvironment(.{ .reduced_motion = reduced_motion });
            ui.close();
            var larger_targets = chosen.pointer == .touch;
            widgets.labeledRowWith(ui, "Larger targets", .{ .description = "Every control as large as a finger needs.", .divider_above = true });
            if (widgets.toggle(ui, .of("settings.larger_targets"), "", &larger_targets, .{ .label = "Larger targets" })) {
                chosen.pointer = if (larger_targets) .touch else .pointer;
                changed = true;
            }
            ui.close();
            widgets.labeledRowWith(ui, "Corners", .{ .description = "Sharper or rounder than the design draws them.", .divider_above = true });
            changed = widgets.segmented(ui, .of("settings.corners"), &chosen.corners, .{ .label = "Corners" }) or changed;
            ui.close();
            group.end(ui);
            return changed;
        }

        fn developer(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            const widgets = shell.widgets;
            var changed = false;
            if (kit.Inspector != void) {
                const tools = widgets.groupBox(ui, .of("settings.developer"), "Developer", .{ .description = "For those who build on zui." });
                widgets.labeledRowWith(ui, "zui_debug panel", .{ .description = "Each frame's elements, timings and limits over the page; F12 does the same." });
                changed = widgets.toggle(ui, .of("settings.zui_debug"), "", &tour.zui_debug_open, .{ .label = "zui_debug panel" }) or changed;
                ui.close();
                tools.end(ui);
            }

            const watch = widgets.groupBox(ui, .of("settings.watch"), "Watch", .{ .description = "The port clock, the tide, the wind, the next arrival and the grid, in a panel pinned above the status bar on every page. Each updates only when its value changes." });
            widgets.labeledRowWith(ui, "Watch window", .{ .description = "Its foot counts the frames of the last minute against a 60 Hz loop's." });
            if (widgets.button(ui, open_watch_id, "Watch", .{ .variant = .secondary, .size = .small, .disabled = tour.watch_open })) {
                tour.openWatch();
                changed = true;
            }
            ui.close();
            watch.end(ui);

            const stress = &tour.settings.stress;
            const group = widgets.groupBox(ui, .of("settings.stress"), "Stress scenarios", .{ .description = "Loads the Harbour map past what it draws and what a frame holds. The map draws what fits and says what it left out; the status bar's Diagnostics say what the frame dropped. Nothing else is touched." });
            widgets.labeledRowWith(ui, "Extra vessels tracked", .{ .description = "AIS targets around the port; the map draws 4,096 at most." });
            changed = widgets.slider(ui, extra_vessels_id, &stress.extra_vessels, .{ .min = 0, .max = shared.Stress.most_extra_vessels, .step = extra_vessels_step, .label = "Extra vessels tracked" }) or changed;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(stress_value_width) }, .child_alignment = .{ .x = .end } } });
            shell.print(ui, .caption, "{d}", .{stress.extra_vessels});
            ui.close();
            ui.close();
            widgets.labeledRowWith(ui, "Range rings on the map", .{ .description = "Declared after the rest of the frame, past its element limit.", .divider_above = true });
            changed = widgets.slider(ui, stress_rings_id, &stress.overlays, .{ .min = 0, .max = shared.Stress.most_overlays, .step = stress_rings_step, .label = "Range rings on the map" }) or changed;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(stress_value_width) }, .child_alignment = .{ .x = .end } } });
            shell.print(ui, .caption, "{d}", .{stress.overlays});
            ui.close();
            ui.close();
            widgets.labeledRowWith(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, open_harbour_map_id, "Open the Harbour map", .{ .variant = .secondary, .size = .small })) shell.requestScreen(.harbour_map);
            if (widgets.button(ui, stress_reset_id, "Back to normal", .{ .variant = .secondary, .size = .small, .disabled = !stress.active() })) {
                stress.* = .{};
                changed = true;
            }
            ui.close();
            group.end(ui);
            return changed;
        }

        /// A card, a button and status chips in the tokens just resolved.
        fn preview(ui: *Ui, shell: *const Shell) void {
            const widgets = shell.widgets;
            const group = widgets.groupBox(ui, .of("settings.preview"), "Preview", .{});
            defer group.end(ui);
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = .all(12), .child_gap = 12, .child_alignment = .{ .y = .center } } });
            defer ui.close();
            _ = widgets.card(ui, .of("settings.preview.card"), .{ .width = .fixed(220) });
            widgets.cardTitle(ui, "Berth 3 · Kestrel Ore");
            widgets.cardBody(ui, "Discharging, 62% done");
            ui.close();
            _ = widgets.button(ui, .of("settings.preview.button"), "Accept request", .{});
            for (preview_emphases) |emphasis| shell.chip(ui, @tagName(emphasis), emphasis);
        }
    };
}
