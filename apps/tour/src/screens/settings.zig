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
const rules_reset_id: shared.zui.Id = .of("settings.rules.reset");
const about_zui_id: shared.zui.Id = .of("settings.about.zui");
const berthline_version = "Version 1.0, training environment";
const scenario_id: shared.zui.Id = .of("settings.simulation.scenario");
const speed_id: shared.zui.Id = .of("settings.simulation.speed");
const weather_severity_id: shared.zui.Id = .of("settings.simulation.weather");
const traffic_id: shared.zui.Id = .of("settings.simulation.traffic");
const conditions_value_width = 56;
const conditions_step_percent = 25;
const speed_labels = [_][]const u8{ "Paused", "Real time", "10×", "30×", "120×" };

/// The Port rules section's `propertyGrid` of the port's rules; a rule's
/// row is `rules_id.child("<field of RulesForm>")`.
pub const rules_id: shared.zui.Id = .of("settings.rules");
/// The Simulation section's banner, whose action restarts the scenario.
pub const restart_banner_id: shared.zui.Id = .of("settings.simulation.restart");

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
            port_rules,
            simulation,
            performance,
            accessibility,
            developer,
            about,

            pub fn title(section: Section) []const u8 {
                return switch (section) {
                    .profile => "Profile",
                    .appearance => "Appearance",
                    .notifications => "Notifications",
                    .units_and_time => "Units and time",
                    .port_rules => "Port rules",
                    .simulation => "Simulation",
                    .performance => "Performance",
                    .accessibility => "Accessibility",
                    .developer => "Developer",
                    .about => "About",
                };
            }
        };

        const section_items = items: {
            const sections = std.enums.values(Section);
            var listed: [sections.len]kit.zui_widgets.NavigationItem = undefined;
            for (sections, &listed) |section, *item| item.* = .{ .label = section.title() };
            break :items listed;
        };

        fn Fixed(comptime T: type) type {
            return struct { value: T, label: []const u8 };
        }

        const fixed_themes = [_]Fixed(zui.Environment.Theme){ .{ .value = .light, .label = "Light" }, .{ .value = .dark, .label = "Dark" } };
        const fixed_contrasts = [_]Fixed(zui.Environment.Contrast){ .{ .value = .normal, .label = "Off" }, .{ .value = .high, .label = "On" } };
        const color_adjustment_labels = labels: {
            var listed: [std.enums.values(kit.zui_design.ColorAdjustment).len][]const u8 = undefined;
            for (&listed, std.enums.values(kit.zui_design.ColorAdjustment)) |*label, adjustment| label.* = switch (adjustment) {
                .off => "Off",
                .red_green_protan => "Red–green (protan)",
                .red_green_deutan => "Red–green (deutan)",
                .blue_yellow => "Blue–yellow (tritan)",
                .monochrome => "Monochrome",
            };
            break :labels listed;
        };
        const fixed_switches = [_]Fixed(bool){ .{ .value = false, .label = "Off" }, .{ .value = true, .label = "On" } };

        /// A dropdown whose first option, "System (<what the system
        /// says>)", sets `chosen` to null, and whose others fix it.
        fn systemDropdown(ui: *Ui, widgets: kit.Widgets, id: zui.Id, comptime T: type, chosen: *?T, system: T, comptime fixed: []const Fixed(T), name: []const u8) bool {
            var labels: [fixed.len + 1][]const u8 = undefined;
            var system_label_bytes: [32]u8 = undefined;
            labels[0] = "System";
            var selected: usize = 0;
            inline for (fixed, 1..) |option, index| {
                labels[index] = option.label;
                if (option.value == system) labels[0] = std.fmt.bufPrint(&system_label_bytes, "System ({s})", .{option.label}) catch "System";
                if (chosen.*) |value| if (value == option.value) {
                    selected = index;
                };
            }
            if (!widgets.dropdown(ui, id, &selected, &labels, .{ .label = name })) return false;
            chosen.* = if (selected == 0) null else fixed[selected - 1].value;
            return true;
        }

        fn sendReducedMotion(shell: *const Shell) void {
            shell.changeEnvironment(.{ .reduced_motion = shell.preference_choices.reduced_motion orelse shell.system_environment.reduced_motion });
        }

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
            /// Rules sent to the port that its snapshot does not show yet,
            /// in the run they were sent in.
            sent_rules: ?SentRules = null,
            /// What the last change of the rules withdrew, as the port
            /// answered it.
            last_rules_change: ?RulesChange = null,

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
                    .port_rules => portRules(page, ui, shell),
                    .simulation => simulation(ui, shell, tour),
                    .performance => performance(ui, shell, tour),
                    .accessibility => accessibility(ui, shell),
                    .developer => developer(ui, shell, tour),
                    .about => about(ui, shell, tour),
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

                const system = shell.system_environment;
                widgets.labeledRowWith(ui, "Theme", .{ .description = "Light or dark; System follows the system's.", .divider_above = true });
                changed = systemDropdown(ui, widgets, .of("settings.theme"), zui.Environment.Theme, &chosen.theme, system.theme, &fixed_themes, "Theme") or changed;
                ui.close();

                widgets.labeledRowWith(ui, "Accent", .{ .description = "The color of selections, links and the primary buttons.", .divider_above = true });
                var hex_bytes: [8]u8 = undefined;
                var system_accent_bytes: [24]u8 = undefined;
                const system_accent_label = if (system.accent) |system_accent| std.fmt.bufPrint(&system_accent_bytes, "System (#{x:0>2}{x:0>2}{x:0>2})", .{ system_accent.r, system_accent.g, system_accent.b }) catch "System" else "System (none)";
                if (widgets.button(ui, .of("settings.accent.reset"), system_accent_label, .{ .variant = .tertiary, .size = .small, .disabled = chosen.accent == null })) {
                    chosen.accent = null;
                    changed = true;
                }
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
                ui.close();

                widgets.labeledRowWith(ui, "High contrast", .{ .description = "System follows what the system reports.", .divider_above = true });
                changed = systemDropdown(ui, widgets, .of("settings.contrast"), zui.Environment.Contrast, &chosen.contrast, system.contrast, &fixed_contrasts, "High contrast") or changed;
                ui.close();

                widgets.labeledRowWith(ui, "Density", .{ .description = "How tightly controls and rows are spaced.", .divider_above = true });
                changed = widgets.segmented(ui, .of("settings.density"), &chosen.density, .{ .label = "Density" }) or changed;
                ui.close();

                var follows_system_text = chosen.text_scale == null;
                widgets.labeledRowWith(ui, "Text size", .{ .description = "Every text, and the controls around it.", .divider_above = true });
                var system_text_bytes: [24]u8 = undefined;
                const system_text_label = std.fmt.bufPrint(&system_text_bytes, "System ({d:.0}%)", .{system.text_scale * 100}) catch "System";
                if (widgets.checkbox(ui, .of("settings.system_text"), system_text_label, &follows_system_text, .{})) {
                    chosen.text_scale = if (follows_system_text) null else page.text_scale;
                    changed = true;
                }
                ui.close();
                widgets.labeledRowWith(ui, "", .{});
                if (widgets.slider(ui, .of("settings.text_scale"), &page.text_scale, .{ .min = kit.text_scale_range[0], .max = kit.text_scale_range[1], .step = 0.05, .disabled = follows_system_text, .label = "Text size" })) {
                    chosen.text_scale = page.text_scale;
                    changed = true;
                }
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(text_size_value_width) }, .child_alignment = .{ .x = .end } } });
                shell.print(ui, .caption, "{d:.0}%", .{shell.preferences.text_scale * 100});
                ui.close();
                ui.close();

                widgets.labeledRowWith(ui, "Color adjustments", .{ .description = "Hold the colors that carry meaning apart, for the colors you tell apart least", .divider_above = true });
                var adjustment_index: usize = @intFromEnum(chosen.color_adjustment);
                if (widgets.dropdown(ui, .of("settings.color_adjustment"), &adjustment_index, &color_adjustment_labels, .{ .label = "Color adjustments" })) {
                    chosen.color_adjustment = @enumFromInt(adjustment_index);
                    changed = true;
                }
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
                    const motion_was_fixed = chosen.reduced_motion != null;
                    chosen.* = .{};
                    if (motion_was_fixed) sendReducedMotion(shell);
                    changed = true;
                }
                ui.close();
                group.end(ui);

                preview(ui, shell);
                return changed;
            }
        };

        const SentRules = struct { run: u32, rules: kit.port.Rules, reefers_first: bool };
        const RulesChange = struct { run: u32, under_keel_clearance_decimetres: u16, withdrawn: i32 };

        /// The port's rules in a property grid, each change sent to the
        /// model, which every page reads them from; until the snapshot
        /// shows a change, the grid shows what was sent.
        fn portRules(page: *SettingsPage, ui: *Ui, shell: *const Shell) bool {
            const widgets = shell.widgets;
            const snapshot = shell.port.snapshot;
            for (shell.port.events) |event| {
                if (event.kind == .rules_changed) page.last_rules_change = .{ .run = snapshot.run, .under_keel_clearance_decimetres = snapshot.rules.under_keel_clearance_decimetres, .withdrawn = event.value };
            }
            if (page.sent_rules) |sent| {
                const arrived = std.meta.eql(sent.rules, snapshot.rules) and sent.reefers_first == snapshot.grid.reefers_first;
                if (arrived or sent.run != snapshot.run) page.sent_rules = null;
            }
            const shown_rules = if (page.sent_rules) |sent| sent.rules else snapshot.rules;
            const shown_reefers_first = if (page.sent_rules) |sent| sent.reefers_first else snapshot.grid.reefers_first;

            const group = widgets.groupBox(ui, .of("settings.port_rules"), "Port rules", .{ .description = "The port follows these, so every page shows what they change: the Schedule's tide windows, the Harbour map's safe band, the captain portal's earliest arrival and the grid. A dot marks a rule changed from the port's default." });
            var form: RulesForm = .of(shown_rules, shown_reefers_first);
            const changed = kit.zui_widgets_data.of(widgets).propertyGrid(ui, rules_id, &form);
            if (changed) send(page, shell, form.applyTo(shown_rules), form.grid_priority == .reefers_cold);
            widgets.labeledRowWith(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, rules_reset_id, "Back to the scenario's rules", .{ .variant = .secondary, .size = .small, .disabled = std.meta.eql(shown_rules, snapshot.scenario().rules) and !shown_reefers_first })) {
                send(page, shell, snapshot.scenario().rules, false);
            }
            ui.close();
            group.end(ui);
            if (page.last_rules_change) |last| if (last.run == snapshot.run) {
                const metres = @as(f32, @floatFromInt(last.under_keel_clearance_decimetres)) / 10;
                const emphasis: kit.Emphasis = if (last.withdrawn > 0) .warning else .neutral;
                shell.printColored(ui, .caption, emphasis.text(shell.colors), "Applied: under-keel clearance {d:.1} m, {d} tide {s} withdrawn.", .{ metres, last.withdrawn, if (last.withdrawn == 1) "window" else "windows" });
            };
            return changed;
        }

        fn send(page: *SettingsPage, shell: *const Shell, rules: kit.port.Rules, reefers_first: bool) void {
            const snapshot = shell.port.snapshot;
            if (!std.meta.eql(rules, snapshot.rules)) if (!shell.port.submit(.{ .set_rules = rules })) return;
            if (reefers_first != snapshot.grid.reefers_first) _ = shell.port.submit(.{ .put_reefers_first = .{ .first = reefers_first } });
            page.sent_rules = .{ .run = snapshot.run, .rules = rules, .reefers_first = reefers_first };
        }

        /// The scenario, how fast it runs, how hard its weather blows and
        /// how many ships it sends, and a restart that runs it again the same.
        fn simulation(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            const widgets = shell.widgets;
            const snapshot = shell.port.snapshot;
            var changed = false;
            const shown = widgets.banner(ui, restart_banner_id, .{ .title = "A restart is the same every time", .message = "The port is a pure function of its scenario, its seed and the commands it is given, so the scenario runs again exactly as it did.", .action = "Restart scenario" });
            if (shown.acted) {
                tour.restartPort(snapshot.scenario_index);
                changed = true;
            }
            const group = widgets.groupBox(ui, .of("settings.simulation"), "Simulation", .{ .description = "The training environment's world: what it runs, and how fast and how hard." });
            widgets.labeledRowWith(ui, "Scenario", .{ .description = "Starts the port again on another day." });
            var scenario: usize = snapshot.scenario_index;
            if (widgets.dropdown(ui, scenario_id, &scenario, &scenario_names, .{ .label = "Scenario" })) {
                tour.restartPort(@intCast(scenario));
                changed = true;
            }
            ui.close();
            widgets.labeledRowWith(ui, "Speed", .{ .description = "Simulated time against the clock on the wall.", .divider_above = true });
            var speed: usize = @intFromEnum(snapshot.speed);
            if (widgets.dropdown(ui, speed_id, &speed, &speed_labels, .{ .label = "Speed" })) {
                tour.port_feed.setSpeed(@enumFromInt(speed));
                changed = true;
            }
            ui.close();
            var conditions = tour.port_feed.conditions;
            widgets.labeledRowWith(ui, "Weather severity", .{ .description = "How hard the scenario's fronts blow, against the forecast as written.", .divider_above = true });
            const weather_changed = widgets.slider(ui, weather_severity_id, &conditions.weather_severity_percent, .{ .min = 0, .max = kit.port.Conditions.most_weather_severity_percent, .step = conditions_step_percent, .label = "Weather severity" });
            percentValue(ui, shell, conditions.weather_severity_percent);
            ui.close();
            widgets.labeledRowWith(ui, "Traffic volume", .{ .description = "How many ships the scenario sends a day, against its own.", .divider_above = true });
            const traffic_changed = widgets.slider(ui, traffic_id, &conditions.traffic_percent, .{ .min = 0, .max = kit.port.Conditions.most_traffic_percent, .step = conditions_step_percent, .label = "Traffic volume" });
            percentValue(ui, shell, conditions.traffic_percent);
            ui.close();
            if (weather_changed or traffic_changed) {
                _ = tour.port_feed.setConditions(conditions);
                changed = true;
            }
            group.end(ui);
            return changed;
        }

        fn percentValue(ui: *Ui, shell: *const Shell, percent: u16) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(conditions_value_width) }, .child_alignment = .{ .x = .end } } });
            shell.print(ui, .caption, "{d}%", .{percent});
            ui.close();
        }

        const scenario_names = names: {
            var names: [kit.port.scenarios.all.len][]const u8 = undefined;
            for (kit.port.scenarios.all, &names) |scenario, *name| name.* = scenario.name;
            break :names names;
        };

        /// What the Port rules grid edits of `port.Rules`, in metres, knots
        /// and kilowatts. Each field's default is the port's own, so the
        /// grid marks a rule changed from it.
        const RulesForm = struct {
            under_keel_clearance: f32 = metresOf(default_rules.under_keel_clearance_decimetres),
            berthing_wind_limit: f32 = knotsOf(default_rules.berthing_wind_limit),
            tugs_for_small_vessels: u8 = default_rules.tugs_for_small_vessels,
            tugs_for_large_vessels: u8 = default_rules.tugs_for_large_vessels,
            high_wind: f32 = knotsOf(default_rules.high_wind),
            tugs_in_high_wind: u8 = default_rules.tugs_in_high_wind,
            grid_priority: GridPriority = .cranes_working,
            grid_soft_cap: u32 = default_rules.grid_soft_cap_kilowatts,

            const default_rules: kit.port.Rules = .{};
            const most_under_keel_clearance_decimetres = 30;
            const least_under_keel_clearance_decimetres = 3;
            const least_wind_tenths = 100;
            const most_wind_tenths = 600;
            const most_grid_soft_cap_kilowatts = 6_500;
            const least_grid_soft_cap_kilowatts = 2_500;

            pub const zui_inspector = .{ .fields = .{
                .under_keel_clearance = .{ .label = "Under-keel clearance, m", .min = 0.3, .step = 0.1 },
                .berthing_wind_limit = .{ .label = "Berthing wind limit at every berth, kn", .min = 10, .step = 1 },
                .tugs_for_small_vessels = .{ .label = "Tugs for a small vessel", .min = 0 },
                .tugs_for_large_vessels = .{ .label = "Tugs for a large vessel", .min = 0 },
                .high_wind = .{ .label = "High wind from, kn", .min = 10, .step = 1 },
                .tugs_in_high_wind = .{ .label = "Tugs for every vessel in high wind", .min = 0 },
                .grid_priority = .{ .label = "On a full grid, keep" },
                .grid_soft_cap = .{ .label = "Grid soft cap, kW", .min = least_grid_soft_cap_kilowatts, .step = 250 },
            } };

            const GridPriority = enum { cranes_working, reefers_cold };

            fn of(rules: kit.port.Rules, reefers_first: bool) RulesForm {
                return .{
                    .under_keel_clearance = metresOf(rules.under_keel_clearance_decimetres),
                    .berthing_wind_limit = knotsOf(rules.berthing_wind_limit),
                    .tugs_for_small_vessels = rules.tugs_for_small_vessels,
                    .tugs_for_large_vessels = rules.tugs_for_large_vessels,
                    .high_wind = knotsOf(rules.high_wind),
                    .tugs_in_high_wind = rules.tugs_in_high_wind,
                    .grid_priority = if (reefers_first) .reefers_cold else .cranes_working,
                    .grid_soft_cap = rules.grid_soft_cap_kilowatts,
                };
            }

            /// `rules` with the form's values, each held to what the port
            /// takes.
            fn applyTo(form: RulesForm, rules: kit.port.Rules) kit.port.Rules {
                var applied = rules;
                applied.under_keel_clearance_decimetres = @intFromFloat(std.math.clamp(@round(form.under_keel_clearance * 10), least_under_keel_clearance_decimetres, most_under_keel_clearance_decimetres));
                applied.berthing_wind_limit = tenthsOfKnots(form.berthing_wind_limit);
                applied.tugs_for_small_vessels = @min(form.tugs_for_small_vessels, kit.port.tug_count);
                applied.tugs_for_large_vessels = @min(form.tugs_for_large_vessels, kit.port.tug_count);
                applied.high_wind = tenthsOfKnots(form.high_wind);
                applied.tugs_in_high_wind = @min(form.tugs_in_high_wind, kit.port.tug_count);
                applied.grid_soft_cap_kilowatts = std.math.clamp(form.grid_soft_cap, least_grid_soft_cap_kilowatts, most_grid_soft_cap_kilowatts);
                return applied;
            }

            fn metresOf(decimetres: u16) f32 {
                return @as(f32, @floatFromInt(decimetres)) / 10;
            }

            fn knotsOf(tenths: u16) f32 {
                return @as(f32, @floatFromInt(tenths)) / 10;
            }

            fn tenthsOfKnots(knots: f32) u16 {
                return @intFromFloat(std.math.clamp(@round(knots * 10), least_wind_tenths, most_wind_tenths));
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
            const system = shell.system_environment;
            widgets.labeledRowWith(ui, "Reduce motion", .{ .description = "Animations land at once, and nothing moves on its own." });
            if (systemDropdown(ui, widgets, .of("settings.reduced_motion"), bool, &chosen.reduced_motion, system.reduced_motion, &fixed_switches, "Reduce motion")) {
                sendReducedMotion(shell);
                changed = true;
            }
            ui.close();
            widgets.labeledRowWith(ui, "Reduce transparency", .{ .description = "Translucent surfaces become nearly opaque.", .divider_above = true });
            changed = systemDropdown(ui, widgets, .of("settings.reduced_transparency"), bool, &chosen.reduced_transparency, system.reduced_transparency, &fixed_switches, "Reduce transparency") or changed;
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

        fn about(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            const widgets = shell.widgets;
            const group = widgets.groupBox(ui, .of("settings.about"), "About", .{ .description = "Berthline is the Port of Saltmere's operations platform, here in its training environment." });
            defer group.end(ui);
            widgets.labeledRowWith(ui, "Berthline", .{ .description = "The training environment's simulator and every page of the platform." });
            shell.label(ui, .body, berthline_version);
            ui.close();
            widgets.labeledRowWith(ui, "zui", .{ .description = "The UI engine Berthline is built with.", .divider_above = true });
            const opened = widgets.button(ui, about_zui_id, "About zui", .{ .variant = .secondary, .size = .small });
            if (opened) tour.openAbout();
            ui.close();
            return opened;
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
