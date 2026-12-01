const std = @import("std");
const shared = @import("../shared.zig");
const messages_module = @import("../messages.zig");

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
const scenario_id: shared.zui.Id = .of("settings.simulation.scenario");
const speed_id: shared.zui.Id = .of("settings.simulation.speed");
const weather_severity_id: shared.zui.Id = .of("settings.simulation.weather");
const traffic_id: shared.zui.Id = .of("settings.simulation.traffic");
const conditions_value_width = 56;
const conditions_step_percent = 25;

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

            pub fn title(section: Section, shell: *const Shell) []const u8 {
                return switch (section) {
                    .profile => shell.message(.settings_section_profile, .{}),
                    .appearance => shell.message(.settings_section_appearance, .{}),
                    .notifications => shell.message(.settings_section_notifications, .{}),
                    .units_and_time => shell.message(.settings_section_units_and_time, .{}),
                    .port_rules => shell.message(.settings_section_port_rules, .{}),
                    .simulation => shell.message(.settings_section_simulation, .{}),
                    .performance => shell.message(.settings_section_performance, .{}),
                    .accessibility => shell.message(.settings_section_accessibility, .{}),
                    .developer => shell.message(.settings_section_developer, .{}),
                    .about => shell.message(.settings_section_about, .{}),
                };
            }
        };

        fn Fixed(comptime T: type) type {
            return struct { value: T, label: messages_module.Messages.Key };
        }

        const fixed_themes = [_]Fixed(zui.Environment.Theme){ .{ .value = .light, .label = .settings_light }, .{ .value = .dark, .label = .settings_dark } };
        const fixed_contrasts = [_]Fixed(zui.Environment.Contrast){ .{ .value = .normal, .label = .settings_off }, .{ .value = .high, .label = .settings_on } };
        const fixed_switches = [_]Fixed(bool){ .{ .value = false, .label = .settings_off }, .{ .value = true, .label = .settings_on } };

        fn colorAdjustmentLabels(shell: *const Shell) [std.enums.values(kit.zui_design.ColorAdjustment).len][]const u8 {
            var listed: [std.enums.values(kit.zui_design.ColorAdjustment).len][]const u8 = undefined;
            for (&listed, std.enums.values(kit.zui_design.ColorAdjustment)) |*label, adjustment| label.* = switch (adjustment) {
                .off => shell.message(.settings_off, .{}),
                .red_green_protan => shell.message(.settings_color_adjustment_protan, .{}),
                .red_green_deutan => shell.message(.settings_color_adjustment_deutan, .{}),
                .blue_yellow => shell.message(.settings_color_adjustment_tritan, .{}),
                .monochrome => shell.message(.settings_color_adjustment_monochrome, .{}),
            };
            return listed;
        }

        /// A dropdown whose first option, "System (<what the system
        /// says>)", sets `chosen` to null, and whose others fix it.
        fn systemDropdown(ui: *Ui, shell: *const Shell, id: zui.Id, comptime T: type, chosen: *?T, system: T, comptime fixed: []const Fixed(T), name: []const u8) bool {
            var labels: [fixed.len + 1][]const u8 = undefined;
            labels[0] = shell.message(.settings_system, .{});
            var selected: usize = 0;
            inline for (fixed, 1..) |option, index| {
                labels[index] = shell.message(option.label, .{});
                if (option.value == system) labels[0] = shell.message(.settings_system_with, .{ .choice = labels[index] });
                if (chosen.*) |value| if (value == option.value) {
                    selected = index;
                };
            }
            if (!shell.widgets.dropdown(ui, id, &selected, &labels, .{ .label = name })) return false;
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
                    var section_items: [std.enums.values(Section).len]kit.zui_widgets.NavigationItem = undefined;
                    for (std.enums.values(Section), &section_items) |section, *item| item.* = .{ .label = section.title(shell) };
                    var selected: usize = @intFromEnum(page.section);
                    if (widgets.navigationList(ui, sections_id, &section_items, &selected, .{ .label = shell.message(.settings_sections_label, .{}) })) page.section = @enumFromInt(selected);
                }
                const area = widgets.scrollArea(ui, .of("settings.scroll"), .{ .child_gap = 12, .label = page.section.title(shell) });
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
                const group = widgets.groupBox(ui, .of("settings.appearance"), shell.message(.settings_section_appearance, .{}), .{ .description = shell.message(.settings_appearance_description, .{}) });

                widgets.labeledRowWith(ui, shell.message(.settings_design, .{}), .{ .description = shell.message(.settings_design_description, .{}) });
                changed = widgets.dropdown(ui, design_id, &chosen.design, kit.designs.labels, .{ .label = shell.message(.settings_design, .{}) }) or changed;
                ui.close();

                const system = shell.system_environment;
                widgets.labeledRowWith(ui, shell.message(.settings_theme, .{}), .{ .description = shell.message(.settings_theme_description, .{}), .divider_above = true });
                changed = systemDropdown(ui, shell, .of("settings.theme"), zui.Environment.Theme, &chosen.theme, system.theme, &fixed_themes, shell.message(.settings_theme, .{})) or changed;
                ui.close();

                widgets.labeledRowWith(ui, shell.message(.settings_accent, .{}), .{ .description = shell.message(.settings_accent_description, .{}), .divider_above = true });
                var hex_bytes: [8]u8 = undefined;
                var system_accent_bytes: [8]u8 = undefined;
                const system_accent_label = if (system.accent) |system_accent| shell.message(.settings_system_with, .{ .choice = std.fmt.bufPrint(&system_accent_bytes, "#{x:0>2}{x:0>2}{x:0>2}", .{ system_accent.r, system_accent.g, system_accent.b }) catch "" }) else shell.message(.settings_system_none, .{});
                if (widgets.button(ui, .of("settings.accent.reset"), system_accent_label, .{ .variant = .tertiary, .size = .small, .disabled = chosen.accent == null })) {
                    chosen.accent = null;
                    changed = true;
                }
                const accent = shell.colors.get(.accent);
                const opening = ui.clicked(accent_id) and !page.accent_open;
                if (opening) page.accent = accent;
                _ = widgets.button(ui, accent_id, std.fmt.bufPrint(&hex_bytes, "#{x:0>2}{x:0>2}{x:0>2}", .{ accent.r, accent.g, accent.b }) catch shell.message(.settings_accent, .{}), .{ .variant = .secondary, .size = .small });
                if (widgets.popover(ui, accent_id.child("panel"), accent_id, &page.accent_open, .{ .label = shell.message(.settings_accent, .{}) })) |panel| {
                    if (kit.zui_widgets_data.of(widgets).colorPicker(ui, accent_picker_id, &page.accent, .{ .alpha = false, .label = shell.message(.settings_accent, .{}) })) {
                        chosen.accent = page.accent;
                        changed = true;
                    }
                    if (opening) ui.requestFocus(accent_picker_id.child("hue"));
                    panel.end(ui);
                }
                ui.close();

                widgets.labeledRowWith(ui, shell.message(.settings_high_contrast, .{}), .{ .description = shell.message(.settings_high_contrast_description, .{}), .divider_above = true });
                changed = systemDropdown(ui, shell, .of("settings.contrast"), zui.Environment.Contrast, &chosen.contrast, system.contrast, &fixed_contrasts, shell.message(.settings_high_contrast, .{})) or changed;
                ui.close();

                widgets.labeledRowWith(ui, shell.message(.settings_density, .{}), .{ .description = shell.message(.settings_density_description, .{}), .divider_above = true });
                changed = widgets.segmented(ui, .of("settings.density"), &chosen.density, .{ .label = shell.message(.settings_density, .{}), .labels = shell.tagLabels(@TypeOf(chosen.density), "settings_density_", "") }) or changed;
                ui.close();

                var follows_system_text = chosen.text_scale == null;
                widgets.labeledRowWith(ui, shell.message(.settings_text_size, .{}), .{ .description = shell.message(.settings_text_size_description, .{}), .divider_above = true });
                const system_text_label = shell.message(.settings_system_text_size, .{ .percent = std.math.lossyCast(i32, @round(system.text_scale * 100)) });
                if (widgets.checkbox(ui, .of("settings.system_text"), system_text_label, &follows_system_text, .{})) {
                    chosen.text_scale = if (follows_system_text) null else page.text_scale;
                    changed = true;
                }
                ui.close();
                widgets.labeledRowWith(ui, "", .{});
                if (widgets.slider(ui, .of("settings.text_scale"), &page.text_scale, .{ .min = kit.text_scale_range[0], .max = kit.text_scale_range[1], .step = 0.05, .disabled = follows_system_text, .label = shell.message(.settings_text_size, .{}) })) {
                    chosen.text_scale = page.text_scale;
                    changed = true;
                }
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(text_size_value_width) }, .child_alignment = .{ .x = .end } } });
                shell.print(ui, .caption, "{d:.0}%", .{shell.preferences.text_scale * 100});
                ui.close();
                ui.close();

                widgets.labeledRowWith(ui, shell.message(.settings_color_adjustments, .{}), .{ .description = shell.message(.settings_color_adjustments_description, .{}), .divider_above = true });
                var adjustment_index: usize = @intFromEnum(chosen.color_adjustment);
                const adjustment_labels = colorAdjustmentLabels(shell);
                if (widgets.dropdown(ui, .of("settings.color_adjustment"), &adjustment_index, &adjustment_labels, .{ .label = shell.message(.settings_color_adjustments, .{}) })) {
                    chosen.color_adjustment = @enumFromInt(adjustment_index);
                    changed = true;
                }
                ui.close();

                var direction = ui.environment().direction;
                widgets.labeledRowWith(ui, shell.message(.settings_layout_direction, .{}), .{ .description = shell.message(.settings_layout_direction_description, .{}), .divider_above = true });
                if (widgets.segmented(ui, .of("settings.direction"), &direction, .{ .label = shell.message(.settings_layout_direction, .{}), .labels = shell.tagLabels(@TypeOf(direction), "settings_direction_", "") })) shell.changeEnvironment(.{ .direction = direction });
                ui.close();

                widgets.labeledRowWith(ui, shell.message(.settings_map_rendering, .{}), .{ .description = shell.message(.settings_map_rendering_description, .{}), .divider_above = true });
                changed = widgets.segmented(ui, map_rendering_id, &tour.screens.harbour_map.rendering, .{ .label = shell.message(.settings_map_rendering, .{}), .labels = shell.tagLabels(@TypeOf(tour.screens.harbour_map.rendering), "settings_map_rendering_", "") }) or changed;
                ui.close();

                widgets.labeledRowWith(ui, shell.message(.settings_zoom, .{}), .{ .description = shell.message(.settings_zoom_description, .{}), .divider_above = true });
                {
                    ui.open(.{ .layout = .{ .child_gap = 4, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    const step_width: zui.Sizing = .fixed(zoom_step_button_width);
                    if (widgets.button(ui, .of("settings.zoom_out"), "-", .{ .variant = .secondary, .size = .small, .width = step_width })) tour.setZoom(tour.zoom - 0.1);
                    var zoom_bytes: [16]u8 = undefined;
                    if (widgets.button(ui, .of("settings.zoom_reset"), std.fmt.bufPrint(&zoom_bytes, "{d:.0}%", .{tour.zoom * 100}) catch shell.message(.settings_zoom, .{}), .{ .variant = .secondary, .size = .small })) tour.setZoom(1);
                    if (widgets.button(ui, .of("settings.zoom_in"), "+", .{ .variant = .secondary, .size = .small, .width = step_width })) tour.setZoom(tour.zoom + 0.1);
                }
                ui.close();

                widgets.labeledRowWith(ui, "", .{ .divider_above = true });
                if (widgets.button(ui, .of("settings.reset"), shell.message(.settings_reset_appearance, .{}), .{ .variant = .secondary, .size = .small, .disabled = std.meta.eql(chosen.*, kit.PreferenceChoices{}) })) {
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

            const group = widgets.groupBox(ui, .of("settings.port_rules"), shell.message(.settings_section_port_rules, .{}), .{ .description = shell.message(.settings_port_rules_description, .{}) });
            var form: RulesForm = .of(shown_rules, shown_reefers_first);
            const changed = kit.zui_widgets_data.of(widgets).propertyGrid(ui, rules_id, &form);
            if (changed) send(page, shell, form.applyTo(shown_rules), form.grid_priority == .reefers_cold);
            widgets.labeledRowWith(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, rules_reset_id, shell.message(.settings_rules_reset, .{}), .{ .variant = .secondary, .size = .small, .disabled = std.meta.eql(shown_rules, snapshot.scenario().rules) and !shown_reefers_first })) {
                send(page, shell, snapshot.scenario().rules, false);
            }
            ui.close();
            group.end(ui);
            if (page.last_rules_change) |last| if (last.run == snapshot.run) {
                const metres = @as(f32, @floatFromInt(last.under_keel_clearance_decimetres)) / 10;
                const emphasis: kit.Emphasis = if (last.withdrawn > 0) .warning else .neutral;
                shell.labelColored(ui, .caption, emphasis.text(shell.colors), shell.message(.settings_rules_applied, .{ .metres = metres, .count = last.withdrawn }));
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
            const shown = widgets.banner(ui, restart_banner_id, .{ .title = shell.message(.settings_restart_title, .{}), .message = shell.message(.settings_restart_message, .{}), .action = shell.message(.settings_restart_action, .{}) });
            if (shown.acted) {
                tour.restartPort(snapshot.scenario_index);
                changed = true;
            }
            const group = widgets.groupBox(ui, .of("settings.simulation"), shell.message(.settings_section_simulation, .{}), .{ .description = shell.message(.settings_simulation_description, .{}) });
            widgets.labeledRowWith(ui, shell.message(.settings_scenario, .{}), .{ .description = shell.message(.settings_scenario_description, .{}) });
            var scenario: usize = snapshot.scenario_index;
            if (widgets.dropdown(ui, scenario_id, &scenario, &scenario_names, .{ .label = shell.message(.settings_scenario, .{}) })) {
                tour.restartPort(@intCast(scenario));
                changed = true;
            }
            ui.close();
            widgets.labeledRowWith(ui, shell.message(.settings_speed, .{}), .{ .description = shell.message(.settings_speed_description, .{}), .divider_above = true });
            var speed: usize = @intFromEnum(snapshot.speed);
            const speed_labels = [_][]const u8{ shell.message(.settings_speed_paused, .{}), shell.message(.settings_speed_real_time, .{}), "10×", "30×", "120×" };
            if (widgets.dropdown(ui, speed_id, &speed, &speed_labels, .{ .label = shell.message(.settings_speed, .{}) })) {
                tour.port_feed.setSpeed(@enumFromInt(speed));
                changed = true;
            }
            ui.close();
            var conditions = tour.port_feed.conditions;
            widgets.labeledRowWith(ui, shell.message(.settings_weather_severity, .{}), .{ .description = shell.message(.settings_weather_severity_description, .{}), .divider_above = true });
            const weather_changed = widgets.slider(ui, weather_severity_id, &conditions.weather_severity_percent, .{ .min = 0, .max = kit.port.Conditions.most_weather_severity_percent, .step = conditions_step_percent, .label = shell.message(.settings_weather_severity, .{}) });
            percentValue(ui, shell, conditions.weather_severity_percent);
            ui.close();
            widgets.labeledRowWith(ui, shell.message(.settings_traffic_volume, .{}), .{ .description = shell.message(.settings_traffic_volume_description, .{}), .divider_above = true });
            const traffic_changed = widgets.slider(ui, traffic_id, &conditions.traffic_percent, .{ .min = 0, .max = kit.port.Conditions.most_traffic_percent, .step = conditions_step_percent, .label = shell.message(.settings_traffic_volume, .{}) });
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
            const group = widgets.groupBox(ui, .of("settings.profile"), shell.message(.settings_section_profile, .{}), .{ .description = shell.message(.settings_profile_description, .{}) });
            widgets.labeledRowWith(ui, shell.message(.settings_name, .{}), .{});
            changed = widgets.textField(ui, .of("settings.name"), &chosen.name, .{ .label = shell.message(.settings_name, .{}) }).changed or changed;
            widgets.avatar(ui, .of("settings.avatar"), .{ .name = chosen.name.slice(), .size = .small });
            ui.close();
            widgets.labeledRowWith(ui, shell.message(.settings_email, .{}), .{ .divider_above = true });
            changed = widgets.textField(ui, .of("settings.email"), &chosen.email, .{ .label = shell.message(.settings_email, .{}) }).changed or changed;
            ui.close();
            widgets.labeledRowWith(ui, shell.message(.settings_role, .{}), .{ .description = shell.message(.settings_role_description, .{}), .divider_above = true });
            changed = widgets.segmented(ui, .of("settings.role"), &chosen.role, .{ .label = shell.message(.settings_role, .{}), .labels = shell.tagLabels(@TypeOf(chosen.role), "role_", "") }) or changed;
            ui.close();
            group.end(ui);
            return changed;
        }

        fn notifications(ui: *Ui, shell: *const Shell, chosen: *shared.Notifications, toasts: *kit.zui_widgets.ToastQueue) bool {
            const widgets = shell.widgets;
            const data = kit.zui_widgets_data.of(widgets);
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.notifications"), shell.message(.settings_section_notifications, .{}), .{ .description = shell.message(.settings_notifications_description, .{}) });
            const delivery_labels = [_][]const u8{ shell.message(.settings_delivery_in_app, .{}), shell.message(.settings_delivery_desktop, .{}), shell.message(.settings_delivery_both, .{}), shell.message(.settings_delivery_none, .{}) };
            for (std.enums.values(shared.NotificationCategory), 0..) |category, index| {
                const category_name = categoryName(shell, category);
                widgets.labeledRowWith(ui, category_name, .{ .divider_above = index != 0 });
                var delivery: usize = @intFromEnum(chosen.delivery.get(category));
                if (widgets.dropdown(ui, zui.Id.of("settings.delivery").indexedChild("category", index), &delivery, &delivery_labels, .{ .label = category_name })) {
                    chosen.delivery.set(category, @enumFromInt(delivery));
                    changed = true;
                }
                ui.close();
            }
            widgets.labeledRowWith(ui, shell.message(.settings_quiet_hours, .{}), .{ .description = shell.message(.settings_quiet_hours_description, .{}), .divider_above = true });
            changed = data.timePicker(ui, .of("settings.quiet_from"), &chosen.quiet_from, .{ .label = shell.message(.settings_quiet_from, .{}) }) or changed;
            shell.label(ui, .caption, shell.message(.settings_quiet_to, .{}));
            changed = data.timePicker(ui, .of("settings.quiet_until"), &chosen.quiet_until, .{ .label = shell.message(.settings_quiet_until, .{}) }) or changed;
            ui.close();
            widgets.labeledRowWith(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, .of("settings.send_test"), shell.message(.settings_send_test, .{}), .{ .variant = .secondary, .size = .small })) {
                _ = toasts.push(.{ .message = shell.message(.settings_test_notification, .{}) });
                changed = true;
            }
            ui.close();
            group.end(ui);
            return changed;
        }

        fn categoryName(shell: *const Shell, category: shared.NotificationCategory) []const u8 {
            return switch (category) {
                .requests => shell.message(.settings_category_requests, .{}),
                .incidents => shell.message(.settings_category_incidents, .{}),
                .weather => shell.message(.settings_category_weather, .{}),
                .eta_changes => shell.message(.settings_category_eta_changes, .{}),
            };
        }

        fn unitsAndTime(ui: *Ui, shell: *const Shell, chosen: *Units) bool {
            const widgets = shell.widgets;
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.units"), shell.message(.settings_section_units_and_time, .{}), .{ .description = shell.message(.settings_units_description, .{}) });
            const speed_labels = [_][]const u8{ shell.message(.settings_unit_knots, .{}), shell.message(.settings_unit_kilometres_per_hour, .{}) };
            const depth_labels = [_][]const u8{ shell.message(.settings_unit_metres, .{}), shell.message(.settings_unit_feet, .{}) };
            const clock_labels = [_][]const u8{ shell.message(.settings_unit_port_time, .{}), shell.message(.settings_unit_utc, .{}) };
            const hours_labels = [_][]const u8{ shell.message(.settings_unit_twenty_four_hour, .{}), shell.message(.settings_unit_twelve_hour, .{}) };
            changed = unitRow(ui, widgets, "Speed", shell.message(.settings_speed, .{}), shell.message(.settings_units_speed_description, .{}), false, &chosen.speed, &speed_labels) or changed;
            changed = unitRow(ui, widgets, "Depth", shell.message(.settings_depth, .{}), shell.message(.settings_units_depth_description, .{}), true, &chosen.depth, &depth_labels) or changed;
            changed = unitRow(ui, widgets, "Clock", shell.message(.settings_clock, .{}), shell.message(.settings_units_clock_description, .{}), true, &chosen.clock, &clock_labels) or changed;
            changed = unitRow(ui, widgets, "Hours", shell.message(.settings_hours, .{}), shell.message(.settings_units_hours_description, .{}), true, &chosen.hours, &hours_labels) or changed;
            group.end(ui);
            return changed;
        }

        fn unitRow(ui: *Ui, widgets: kit.Widgets, comptime id_name: []const u8, name: []const u8, description: []const u8, divider_above: bool, value: anytype, labels: []const []const u8) bool {
            widgets.labeledRowWith(ui, name, .{ .description = description, .divider_above = divider_above });
            defer ui.close();
            var selected: usize = @intFromEnum(value.*);
            if (!widgets.dropdown(ui, .of("settings.units." ++ id_name), &selected, labels, .{ .label = name })) return false;
            value.* = @enumFromInt(selected);
            return true;
        }

        fn performance(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            const widgets = shell.widgets;
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.performance"), shell.message(.settings_section_performance, .{}), .{ .description = shell.message(.settings_performance_description, .{}) });
            widgets.labeledRowWith(ui, shell.message(.settings_readout, .{}), .{ .description = shell.message(.settings_readout_description, .{}) });
            changed = widgets.segmented(ui, .of("settings.readout"), &tour.settings.performance_readout, .{ .label = shell.message(.settings_readout, .{}), .labels = shell.tagLabels(@TypeOf(tour.settings.performance_readout), "settings_readout_", "") }) or changed;
            ui.close();
            widgets.labeledRowWith(ui, shell.message(.live_mode, .{}), .{ .description = shell.message(.settings_live_mode_description, .{}), .divider_above = true });
            changed = widgets.toggle(ui, .of("settings.live"), "", &tour.live, .{ .label = shell.message(.live_mode, .{}) }) or changed;
            ui.close();
            widgets.labeledRowWith(ui, shell.message(.settings_refresh_each_second, .{}), .{ .description = shell.message(.settings_refresh_each_second_description, .{}), .divider_above = true });
            changed = widgets.toggle(ui, .of("settings.heartbeat"), "", &tour.heartbeat, .{ .label = shell.message(.settings_refresh_each_second, .{}) }) or changed;
            ui.close();
            widgets.labeledRowWith(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, .of("settings.open_performance"), shell.message(.settings_open_performance, .{}), .{ .variant = .secondary, .size = .small })) {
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
            const group = widgets.groupBox(ui, .of("settings.accessibility"), shell.message(.settings_section_accessibility, .{}), .{});
            const system = shell.system_environment;
            widgets.labeledRowWith(ui, shell.message(.settings_reduce_motion, .{}), .{ .description = shell.message(.settings_reduce_motion_description, .{}) });
            if (systemDropdown(ui, shell, .of("settings.reduced_motion"), bool, &chosen.reduced_motion, system.reduced_motion, &fixed_switches, shell.message(.settings_reduce_motion, .{}))) {
                sendReducedMotion(shell);
                changed = true;
            }
            ui.close();
            widgets.labeledRowWith(ui, shell.message(.settings_reduce_transparency, .{}), .{ .description = shell.message(.settings_reduce_transparency_description, .{}), .divider_above = true });
            changed = systemDropdown(ui, shell, .of("settings.reduced_transparency"), bool, &chosen.reduced_transparency, system.reduced_transparency, &fixed_switches, shell.message(.settings_reduce_transparency, .{})) or changed;
            ui.close();
            var larger_targets = chosen.pointer == .touch;
            widgets.labeledRowWith(ui, shell.message(.settings_larger_targets, .{}), .{ .description = shell.message(.settings_larger_targets_description, .{}), .divider_above = true });
            if (widgets.toggle(ui, .of("settings.larger_targets"), "", &larger_targets, .{ .label = shell.message(.settings_larger_targets, .{}) })) {
                chosen.pointer = if (larger_targets) .touch else .pointer;
                changed = true;
            }
            ui.close();
            widgets.labeledRowWith(ui, shell.message(.settings_corners, .{}), .{ .description = shell.message(.settings_corners_description, .{}), .divider_above = true });
            changed = widgets.segmented(ui, .of("settings.corners"), &chosen.corners, .{ .label = shell.message(.settings_corners, .{}), .labels = shell.tagLabels(@TypeOf(chosen.corners), "settings_corners_", "") }) or changed;
            ui.close();
            group.end(ui);
            return changed;
        }

        fn developer(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            const widgets = shell.widgets;
            var changed = false;
            if (kit.Inspector != void) {
                const tools = widgets.groupBox(ui, .of("settings.developer"), shell.message(.settings_section_developer, .{}), .{ .description = shell.message(.settings_developer_description, .{}) });
                widgets.labeledRowWith(ui, shell.message(.settings_zui_debug_panel, .{}), .{ .description = shell.message(.settings_zui_debug_panel_description, .{}) });
                changed = widgets.toggle(ui, .of("settings.zui_debug"), "", &tour.zui_debug_open, .{ .label = shell.message(.settings_zui_debug_panel, .{}) }) or changed;
                ui.close();
                tools.end(ui);
            }

            const watch = widgets.groupBox(ui, .of("settings.watch"), shell.message(.watch_title, .{}), .{ .description = shell.message(.settings_watch_description, .{}) });
            widgets.labeledRowWith(ui, shell.message(.settings_watch_window, .{}), .{ .description = shell.message(.settings_watch_window_description, .{}) });
            if (widgets.button(ui, open_watch_id, shell.message(.watch_title, .{}), .{ .variant = .secondary, .size = .small, .disabled = tour.watch_open })) {
                tour.openWatch();
                changed = true;
            }
            ui.close();
            watch.end(ui);

            const stress = &tour.settings.stress;
            const group = widgets.groupBox(ui, .of("settings.stress"), shell.message(.settings_stress_title, .{}), .{ .description = shell.message(.settings_stress_description, .{}) });
            widgets.labeledRowWith(ui, shell.message(.settings_extra_vessels, .{}), .{ .description = shell.message(.settings_extra_vessels_description, .{}) });
            changed = widgets.slider(ui, extra_vessels_id, &stress.extra_vessels, .{ .min = 0, .max = shared.Stress.most_extra_vessels, .step = extra_vessels_step, .label = shell.message(.settings_extra_vessels, .{}) }) or changed;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(stress_value_width) }, .child_alignment = .{ .x = .end } } });
            shell.print(ui, .caption, "{d}", .{stress.extra_vessels});
            ui.close();
            ui.close();
            widgets.labeledRowWith(ui, shell.message(.settings_range_rings, .{}), .{ .description = shell.message(.settings_range_rings_description, .{}), .divider_above = true });
            changed = widgets.slider(ui, stress_rings_id, &stress.overlays, .{ .min = 0, .max = shared.Stress.most_overlays, .step = stress_rings_step, .label = shell.message(.settings_range_rings, .{}) }) or changed;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(stress_value_width) }, .child_alignment = .{ .x = .end } } });
            shell.print(ui, .caption, "{d}", .{stress.overlays});
            ui.close();
            ui.close();
            widgets.labeledRowWith(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, open_harbour_map_id, shell.message(.settings_open_harbour_map, .{}), .{ .variant = .secondary, .size = .small })) shell.requestScreen(.harbour_map);
            if (widgets.button(ui, stress_reset_id, shell.message(.settings_back_to_normal, .{}), .{ .variant = .secondary, .size = .small, .disabled = !stress.active() })) {
                stress.* = .{};
                changed = true;
            }
            ui.close();
            group.end(ui);
            return changed;
        }

        fn about(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            const widgets = shell.widgets;
            const group = widgets.groupBox(ui, .of("settings.about"), shell.message(.settings_section_about, .{}), .{ .description = shell.message(.settings_about_description, .{}) });
            defer group.end(ui);
            widgets.labeledRowWith(ui, "Berthline", .{ .description = shell.message(.settings_berthline_description, .{}) });
            shell.label(ui, .body, shell.message(.settings_version, .{}));
            ui.close();
            widgets.labeledRowWith(ui, "zui", .{ .description = shell.message(.settings_zui_description, .{}), .divider_above = true });
            const opened = widgets.button(ui, about_zui_id, shell.message(.about_title, .{}), .{ .variant = .secondary, .size = .small });
            if (opened) tour.openAbout();
            ui.close();
            return opened;
        }

        fn emphasisName(shell: *const Shell, emphasis: shared.Emphasis) []const u8 {
            return switch (emphasis) {
                .accent => shell.message(.settings_emphasis_accent, .{}),
                .success => shell.message(.settings_emphasis_success, .{}),
                .warning => shell.message(.settings_emphasis_warning, .{}),
                .danger => shell.message(.settings_emphasis_danger, .{}),
                else => @tagName(emphasis),
            };
        }

        /// A card, a button and status chips in the tokens just resolved.
        fn preview(ui: *Ui, shell: *const Shell) void {
            const widgets = shell.widgets;
            const group = widgets.groupBox(ui, .of("settings.preview"), shell.message(.settings_preview_title, .{}), .{});
            defer group.end(ui);
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = .all(12), .child_gap = 12, .child_alignment = .{ .y = .center } } });
            defer ui.close();
            ui.wrapChildren();
            _ = widgets.card(ui, .of("settings.preview.card"), .{ .width = .fixed(220) });
            widgets.cardTitle(ui, shell.message(.settings_preview_card_title, .{ .berth = 3, .vessel = "Kestrel Ore" }));
            widgets.cardBody(ui, shell.message(.settings_preview_card_body, .{ .percent = 62 }));
            ui.close();
            _ = widgets.button(ui, .of("settings.preview.button"), shell.message(.settings_preview_accept, .{}), .{});
            for (preview_emphases) |emphasis| shell.chip(ui, emphasisName(shell, emphasis), emphasis);
        }
    };
}
