const std = @import("std");
const shared = @import("../shared.zig");
const messages_module = @import("../messages.zig");
const zui_design = @import("zui_design");
const zui_appearance = @import("zui_appearance");
const Setting = zui_design.Setting;
const SettingGroup = zui_design.SettingGroup;
const screenWidth = @import("../tour.zig").screenWidth;

const section_list_width = 220;
const section_gap = 16;
const zoom_step_button_width = 28;
const zoom_value_button_width = 56;
const settings_slider_width = 200;
const joined_control_width = 340;
const profile_field_width = 240;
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

pub const rules_id: shared.zui.Id = .of("settings.rules");
pub const restart_banner_id: shared.zui.Id = .of("settings.simulation.restart");

pub const appearance_id: shared.zui.Id = .of("settings.appearance");

const scroll_id: shared.zui.Id = .of("settings.scroll");
pub const sections_id: shared.zui.Id = .of("settings.sections");

pub fn Using(comptime kit: type) type {
    const zui = kit.zui;
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const Units = kit.Units;
    return struct {
        pub const Section = enum {
            profile,
            appearance,
            notifications,
            units_and_time,
            port_rules,
            simulation,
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
                    .developer => shell.message(.settings_section_developer, .{}),
                    .about => shell.message(.settings_section_about, .{}),
                };
            }
        };

        fn groupTitle(shell: *const Shell, comptime group: SettingGroup) []const u8 {
            return shell.message(@field(kit.Messages.Key, "settings_group_" ++ @tagName(group)), .{});
        }

        const catalog_stems_unlike_setting_names = .{
            .color_adjustment = "settings_color_adjustments",
            .reduced_motion = "settings_animations",
            .corner_radius = "settings_corners",
        };

        const catalog_value_suffixes_unlike_tag_names = .{
            .motion_style = .{ .none = "instant" },
            .reduced_motion = .{ .none = "every", .some = "not_slow", .most = "quick_only", .all = "off" },
        };

        /// Label `<stem>`, description `<stem>_description`, value
        /// `<stem>_<value>`; a missing message stays English.
        fn appearanceWords(shell: *const Shell) zui_appearance.Words {
            var words: zui_appearance.Words = .{
                .system = shell.message(.settings_system, .{}),
                .system_says = shell.message(.settings_system_says, .{}),
                .custom = shell.message(.settings_custom, .{}),
                .on = shell.message(.settings_on, .{}),
                .off = shell.message(.settings_off, .{}),
                .more_colors = shell.message(.settings_more_colors, .{}),
                .design_own = shell.message(.settings_design_own, .{}),
                .animations_are_off = shell.message(.settings_animations_are_off, .{}),
                .motion_sample = shell.message(.settings_motion_sample, .{}),
                .motion_sample_description = shell.message(.settings_motion_sample_description, .{}),
                .reset = shell.message(.settings_reset_appearance, .{}),
            };
            inline for (comptime std.enums.values(SettingGroup)) |group| @field(words.groups, @tagName(group)) = groupTitle(shell, group);
            inline for (comptime std.enums.values(Setting)) |setting| {
                const name = @tagName(setting);
                const stem = if (@hasField(@TypeOf(catalog_stems_unlike_setting_names), name)) @field(catalog_stems_unlike_setting_names, name) else "settings_" ++ name;
                const word = &@field(words.settings, name);
                if (comptime messageNamed(stem)) |key| word.label = shell.message(key, .{});
                if (comptime messageNamed(stem ++ "_description")) |key| word.description = shell.message(key, .{});
                const Value = zui_design.ValueOf(setting);
                if (@typeInfo(Value) == .@"enum") {
                    inline for (@typeInfo(Value).@"enum".fields) |tag| {
                        if (comptime messageNamed(stem ++ "_" ++ valueSuffix(name, tag.name))) |key| @field(word.values, tag.name) = shell.message(key, .{});
                    }
                }
            }
            return words;
        }

        fn valueSuffix(comptime setting_name: []const u8, comptime tag_name: []const u8) []const u8 {
            if (!@hasField(@TypeOf(catalog_value_suffixes_unlike_tag_names), setting_name)) return tag_name;
            const suffixes = @field(catalog_value_suffixes_unlike_tag_names, setting_name);
            return if (@hasField(@TypeOf(suffixes), tag_name)) @field(suffixes, tag_name) else tag_name;
        }

        fn messageNamed(comptime name: []const u8) ?kit.Messages.Key {
            return if (@hasField(kit.Messages.Key, name)) @field(kit.Messages.Key, name) else null;
        }

        pub const SettingsPage = struct {
            section: Section = .profile,
            sent_rules: ?SentRules = null,
            last_rules_change: ?RulesChange = null,

            pub fn declare(page: *SettingsPage, ui: *Ui, shell: *const Shell, tour: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = section_gap } });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(section_list_width), .height = .grow } } });
                    defer ui.close();
                    var section_items: [std.enums.values(Section).len]kit.zui_widgets.NavigationItem = undefined;
                    for (std.enums.values(Section), &section_items) |section, *item| item.* = .{ .label = section.title(shell) };
                    var selected: usize = @intFromEnum(page.section);
                    if (widgets.navigationList(ui, sections_id, &section_items, &selected, .{ .label = shell.message(.settings_sections_label, .{}) })) page.section = @enumFromInt(selected);
                }
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                if (page.section == .appearance) groupIndex(ui, shell);
                const area = widgets.scrollArea(ui, scroll_id, .{ .padding = .{ .right = shell.scrollStripRoom(ui) }, .child_gap = 12, .label = page.section.title(shell) });
                defer area.end(ui);
                const changed = switch (page.section) {
                    .profile => profile(ui, shell, &tour.settings.profile),
                    .appearance => appearance(ui, shell, tour),
                    .notifications => notifications(ui, shell, &tour.settings.notifications, &tour.toasts),
                    .units_and_time => unitsAndTime(ui, shell, &tour.settings.units),
                    .port_rules => portRules(page, ui, shell),
                    .simulation => simulation(ui, shell, tour),
                    .developer => developer(ui, shell, tour),
                    .about => about(ui, shell, tour),
                };
                if (changed) ui.requestFrame();
            }
        };

        fn controlColumn(ui: *Ui, shell: *const Shell, id: zui.Id) kit.Widgets.ControlColumn {
            return shell.widgets.controlColumnWith(ui, id, .{ .width = rowWidth(ui, shell) });
        }

        fn rowWidth(ui: *Ui, shell: *const Shell) f32 {
            const group_padding = shell.widgets.style(ui, .group_box_body, .idle).padding.total(.x);
            const page_width = screenWidth(ui) - section_list_width - section_gap;
            return page_width - shell.scrollStripRoom(ui) - group_padding;
        }

        /// The tour's own rows in an open group, laid out as the group's:
        /// beside their labels, or under them all in a narrow window.
        const JoinedRows = struct {
            shell: *const Shell,
            room: f32,
            control_below: bool,

            fn in(ui: *Ui, shell: *const Shell) JoinedRows {
                const width = rowWidth(ui, shell);
                const label = shell.widgets.style(ui, .row_label, .idle);
                const beside = width - label.size[0] - label.gap;
                const control_below = beside < joined_control_width;
                return .{ .shell = shell, .room = if (control_below) width else beside, .control_below = control_below };
            }

            fn open(rows: JoinedRows, ui: *Ui, label: []const u8, description: []const u8) void {
                rows.shell.widgets.labeledRowWith(ui, label, .{ .description = description, .divider_above = true, .control_below = rows.control_below });
            }
        };

        /// Stays above the scrolled groups; each button brings its group to the
        /// top.
        fn groupIndex(ui: *Ui, shell: *const Shell) void {
            const index_id = appearance_id.child("index");
            ui.open(.{ .id = index_id, .semantics = .{ .role = .group, .label = shell.message(.settings_groups_label, .{}) }, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 4 } });
            defer ui.close();
            ui.wrapChildren();
            const groups = comptime std.enums.values(SettingGroup);
            inline for (groups) |group| {
                if (shell.widgets.button(ui, index_id.child(@tagName(group)), groupTitle(shell, group), .{ .variant = .tertiary, .size = .small })) {
                    const first = ui.rectOf(appearance_id.child(@tagName(groups[0])));
                    const chosen = ui.rectOf(appearance_id.child(@tagName(group)));
                    if (first != null and chosen != null) {
                        ui.setScrollOffset(scroll_id, .{ 0, chosen.?.y - first.?.y });
                        ui.requestFrame();
                    }
                }
            }
        }

        fn appearance(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            shell.appearance.words = appearanceWords(shell);
            const settings = zui_appearance.of(shell.widgets);
            var changed = false;
            inline for (comptime std.enums.values(SettingGroup)) |group| {
                const opened = settings.openGroup(ui, appearance_id, group, shell.appearance);
                defer opened.end(ui);
                const own_changed = switch (group) {
                    .text_and_layout => directionAndZoom(ui, shell, tour),
                    .motion_and_performance => performance(ui, shell, tour),
                    else => false,
                };
                if (opened.changed or own_changed) changed = true;
            }
            if (settings.resetButton(ui, appearance_id, zui_appearance.all, shell.appearance)) changed = true;
            preview(ui, shell);
            return changed;
        }

        fn directionAndZoom(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            const widgets = shell.widgets;
            const rows: JoinedRows = .in(ui, shell);
            var direction = tour.layoutDirection();
            rows.open(ui, shell.message(.settings_layout_direction, .{}), shell.message(.settings_layout_direction_description, .{}));
            if (widgets.choice(ui, .of("settings.direction"), &direction, .{ .label = shell.message(.settings_layout_direction, .{}), .labels = shell.tagLabels(@TypeOf(direction), "settings_direction_", ""), .room = rows.room })) {
                tour.settings.layout_direction = direction;
                shell.changeEnvironment(.{ .direction = direction });
            }
            ui.close();

            rows.open(ui, shell.message(.settings_zoom, .{}), shell.message(.settings_zoom_description, .{}));
            {
                ui.open(.{ .layout = .{ .child_gap = 4, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                const step_width: zui.Sizing = .fixed(zoom_step_button_width);
                if (widgets.button(ui, .of("settings.zoom_out"), "-", .{ .variant = .secondary, .size = .small, .width = step_width })) tour.setZoom(tour.zoom - 0.1);
                var zoom_bytes: [16]u8 = undefined;
                if (widgets.button(ui, .of("settings.zoom_reset"), std.fmt.bufPrint(&zoom_bytes, "{d:.0}%", .{tour.zoom * 100}) catch shell.message(.settings_zoom, .{}), .{ .variant = .secondary, .size = .small, .width = .fixed(zoom_value_button_width) })) tour.setZoom(1);
                if (widgets.button(ui, .of("settings.zoom_in"), "+", .{ .variant = .secondary, .size = .small, .width = step_width })) tour.setZoom(tour.zoom + 0.1);
            }
            ui.close();
            return false;
        }

        fn performance(ui: *Ui, shell: *const Shell, tour: anytype) bool {
            const widgets = shell.widgets;
            const rows: JoinedRows = .in(ui, shell);
            var changed = false;
            rows.open(ui, shell.message(.settings_map_rendering, .{}), shell.message(.settings_map_rendering_description, .{}));
            changed = widgets.choice(ui, map_rendering_id, &tour.screens.harbour_map.rendering, .{ .label = shell.message(.settings_map_rendering, .{}), .labels = shell.tagLabels(@TypeOf(tour.screens.harbour_map.rendering), "settings_map_rendering_", ""), .room = rows.room }) or changed;
            ui.close();
            rows.open(ui, shell.message(.settings_readout, .{}), shell.message(.settings_readout_description, .{}));
            changed = widgets.choice(ui, .of("settings.readout"), &tour.settings.performance_readout, .{ .label = shell.message(.settings_readout, .{}), .labels = shell.tagLabels(@TypeOf(tour.settings.performance_readout), "settings_readout_", ""), .room = rows.room }) or changed;
            ui.close();
            rows.open(ui, shell.message(.live_mode, .{}), shell.message(.settings_live_mode_description, .{}));
            changed = widgets.toggle(ui, .of("settings.live"), "", &tour.live, .{ .label = shell.message(.live_mode, .{}) }) or changed;
            ui.close();
            rows.open(ui, shell.message(.settings_refresh_each_second, .{}), shell.message(.settings_refresh_each_second_description, .{}));
            changed = widgets.toggle(ui, .of("settings.heartbeat"), "", &tour.heartbeat, .{ .label = shell.message(.settings_refresh_each_second, .{}) }) or changed;
            ui.close();
            rows.open(ui, shell.message(.performance_panel, .{}), shell.message(.settings_performance_description, .{}));
            if (widgets.button(ui, .of("settings.open_performance"), shell.message(.settings_open_performance, .{}), .{ .variant = .secondary, .size = .small })) {
                tour.performance_open = true;
                changed = true;
            }
            ui.close();
            return changed;
        }

        const SentRules = struct { run: u32, rules: kit.port.Rules, reefers_first: bool };
        const RulesChange = struct { run: u32, under_keel_clearance_decimetres: u16, withdrawn: i32 };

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
            const column = controlColumn(ui, shell, .of("settings.simulation.controls"));
            column.row(ui, shell.message(.settings_scenario, .{}), .{ .description = shell.message(.settings_scenario_description, .{}) });
            var scenario: usize = snapshot.scenario_index;
            const scenario_names = messages_module.scenarioNames(shell.messages);
            if (widgets.choiceIndex(ui, scenario_id, &scenario, &scenario_names, .{ .label = shell.message(.settings_scenario, .{}), .room = column.room })) {
                tour.restartPort(@intCast(scenario));
                changed = true;
            }
            column.endRow(ui);
            column.row(ui, shell.message(.settings_speed, .{}), .{ .description = shell.message(.settings_speed_description, .{}), .divider_above = true });
            var speed: usize = @intFromEnum(snapshot.speed);
            const speed_labels = [_][]const u8{ shell.message(.settings_speed_paused, .{}), shell.message(.settings_speed_real_time, .{}), "10×", "30×", "120×" };
            if (widgets.choiceIndex(ui, speed_id, &speed, &speed_labels, .{ .label = shell.message(.settings_speed, .{}), .room = column.room })) {
                tour.port_feed.setSpeed(@enumFromInt(speed));
                changed = true;
            }
            column.endRow(ui);
            var conditions = tour.port_feed.conditions;
            column.row(ui, shell.message(.settings_weather_severity, .{}), .{ .description = shell.message(.settings_weather_severity_description, .{}), .divider_above = true });
            const weather_changed = widgets.slider(ui, weather_severity_id, &conditions.weather_severity_percent, .{ .min = 0, .max = kit.port.Conditions.most_weather_severity_percent, .step = conditions_step_percent, .width = .fitPreferring(settings_slider_width), .label = shell.message(.settings_weather_severity, .{}) });
            percentValue(ui, shell, conditions.weather_severity_percent);
            column.endRow(ui);
            column.row(ui, shell.message(.settings_traffic_volume, .{}), .{ .description = shell.message(.settings_traffic_volume_description, .{}), .divider_above = true });
            const traffic_changed = widgets.slider(ui, traffic_id, &conditions.traffic_percent, .{ .min = 0, .max = kit.port.Conditions.most_traffic_percent, .step = conditions_step_percent, .width = .fitPreferring(settings_slider_width), .label = shell.message(.settings_traffic_volume, .{}) });
            percentValue(ui, shell, conditions.traffic_percent);
            column.endRow(ui);
            if (weather_changed or traffic_changed) {
                _ = tour.port_feed.setConditions(conditions);
                changed = true;
            }
            group.end(ui);
            return changed;
        }

        fn percentValue(ui: *Ui, shell: *const Shell, percent: u16) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(conditions_value_width) }, .child_alignment = .{ .x = .end } } });
            shell.beside(ui, .row_label).print(ui, .caption, "{d}%", .{percent});
            ui.close();
        }

        /// Each default is the port's own, so the grid marks a changed rule.
        const RulesForm = struct {
            under_keel_clearance: f32 = metresOf(default_rules.under_keel_clearance_decimetres),
            berthing_wind_limit: f32 = knotsOf(default_rules.berthing_wind_limit_deciknots),
            tugs_for_small_vessels: u8 = default_rules.tugs_for_small_vessels,
            tugs_for_large_vessels: u8 = default_rules.tugs_for_large_vessels,
            high_wind: f32 = knotsOf(default_rules.high_wind_threshold_deciknots),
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
                    .berthing_wind_limit = knotsOf(rules.berthing_wind_limit_deciknots),
                    .tugs_for_small_vessels = rules.tugs_for_small_vessels,
                    .tugs_for_large_vessels = rules.tugs_for_large_vessels,
                    .high_wind = knotsOf(rules.high_wind_threshold_deciknots),
                    .tugs_in_high_wind = rules.tugs_in_high_wind,
                    .grid_priority = if (reefers_first) .reefers_cold else .cranes_working,
                    .grid_soft_cap = rules.grid_soft_cap_kilowatts,
                };
            }

            fn applyTo(form: RulesForm, rules: kit.port.Rules) kit.port.Rules {
                var applied = rules;
                applied.under_keel_clearance_decimetres = @intFromFloat(std.math.clamp(@round(form.under_keel_clearance * 10), least_under_keel_clearance_decimetres, most_under_keel_clearance_decimetres));
                applied.berthing_wind_limit_deciknots = tenthsOfKnots(form.berthing_wind_limit);
                applied.tugs_for_small_vessels = @min(form.tugs_for_small_vessels, kit.port.tug_count);
                applied.tugs_for_large_vessels = @min(form.tugs_for_large_vessels, kit.port.tug_count);
                applied.high_wind_threshold_deciknots = tenthsOfKnots(form.high_wind);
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

        const map_rendering_id: zui.Id = .of("settings.map_rendering");

        fn profile(ui: *Ui, shell: *const Shell, chosen: *shared.Profile) bool {
            const widgets = shell.widgets;
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.profile"), shell.message(.settings_section_profile, .{}), .{ .description = shell.message(.settings_profile_description, .{}) });
            const column = controlColumn(ui, shell, .of("settings.profile.controls"));
            column.row(ui, shell.message(.settings_name, .{}), .{});
            changed = widgets.textField(ui, .of("settings.name"), &chosen.name, .{ .label = shell.message(.settings_name, .{}), .width = .fixed(profile_field_width) }).changed or changed;
            widgets.avatar(ui, .of("settings.avatar"), .{ .name = chosen.name.slice(), .size = .small });
            column.endRow(ui);
            column.row(ui, shell.message(.settings_email, .{}), .{ .divider_above = true });
            changed = widgets.textField(ui, .of("settings.email"), &chosen.email, .{ .label = shell.message(.settings_email, .{}), .width = .fixed(profile_field_width) }).changed or changed;
            column.endRow(ui);
            column.row(ui, shell.message(.settings_role, .{}), .{ .description = shell.message(.settings_role_description, .{}), .divider_above = true });
            changed = widgets.choice(ui, .of("settings.role"), &chosen.role, .{ .label = shell.message(.settings_role, .{}), .labels = shell.tagLabels(@TypeOf(chosen.role), "role_", ""), .room = column.room }) or changed;
            column.endRow(ui);
            group.end(ui);
            return changed;
        }

        fn notifications(ui: *Ui, shell: *const Shell, chosen: *shared.Notifications, toasts: *kit.zui_widgets.ToastQueue) bool {
            const widgets = shell.widgets;
            const data = kit.zui_widgets_data.of(widgets);
            var changed = false;
            const group = widgets.groupBox(ui, .of("settings.notifications"), shell.message(.settings_section_notifications, .{}), .{ .description = shell.message(.settings_notifications_description, .{}) });
            const column = controlColumn(ui, shell, .of("settings.notifications.controls"));
            const delivery_labels = [_][]const u8{ shell.message(.settings_delivery_in_app, .{}), shell.message(.settings_delivery_desktop, .{}), shell.message(.settings_delivery_both, .{}), shell.message(.settings_delivery_none, .{}) };
            for (std.enums.values(shared.NotificationCategory), 0..) |category, index| {
                const category_name = categoryName(shell, category);
                column.row(ui, category_name, .{ .divider_above = index != 0 });
                var delivery: usize = @intFromEnum(chosen.delivery.get(category));
                if (widgets.choiceIndex(ui, zui.Id.of("settings.delivery").indexedChild("category", index), &delivery, &delivery_labels, .{ .label = category_name, .room = column.room })) {
                    chosen.delivery.set(category, @enumFromInt(delivery));
                    changed = true;
                }
                column.endRow(ui);
            }
            column.row(ui, shell.message(.settings_quiet_hours, .{}), .{ .description = shell.message(.settings_quiet_hours_description, .{}), .divider_above = true });
            changed = data.timePicker(ui, .of("settings.quiet_from"), &chosen.quiet_from, .{ .mode = .steps, .label = shell.message(.settings_quiet_from, .{}) }) or changed;
            shell.label(ui, .caption, shell.message(.settings_quiet_to, .{}));
            changed = data.timePicker(ui, .of("settings.quiet_until"), &chosen.quiet_until, .{ .mode = .steps, .label = shell.message(.settings_quiet_until, .{}) }) or changed;
            column.endRow(ui);
            column.row(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, .of("settings.send_test"), shell.message(.settings_send_test, .{}), .{ .variant = .secondary, .size = .small })) {
                _ = toasts.push(.{ .message = shell.message(.settings_test_notification, .{}) });
                changed = true;
            }
            column.endRow(ui);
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
            const column = controlColumn(ui, shell, .of("settings.units.controls"));
            changed = unitRow(ui, column, "Speed", shell.message(.settings_speed, .{}), shell.message(.settings_units_speed_description, .{}), false, &chosen.speed, &speed_labels) or changed;
            changed = unitRow(ui, column, "Depth", shell.message(.settings_depth, .{}), shell.message(.settings_units_depth_description, .{}), true, &chosen.depth, &depth_labels) or changed;
            changed = unitRow(ui, column, "Clock", shell.message(.settings_clock, .{}), shell.message(.settings_units_clock_description, .{}), true, &chosen.clock, &clock_labels) or changed;
            changed = unitRow(ui, column, "Hours", shell.message(.settings_hours, .{}), shell.message(.settings_units_hours_description, .{}), true, &chosen.hours, &hours_labels) or changed;
            group.end(ui);
            return changed;
        }

        fn unitRow(ui: *Ui, column: kit.Widgets.ControlColumn, comptime id_name: []const u8, name: []const u8, description: []const u8, divider_above: bool, value: anytype, labels: []const []const u8) bool {
            column.row(ui, name, .{ .description = description, .divider_above = divider_above });
            defer column.endRow(ui);
            var selected: usize = @intFromEnum(value.*);
            if (!column.widgets.choiceIndex(ui, .of("settings.units." ++ id_name), &selected, labels, .{ .label = name, .room = column.room })) return false;
            value.* = @enumFromInt(selected);
            return true;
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
            const column = controlColumn(ui, shell, .of("settings.stress.controls"));
            column.row(ui, shell.message(.settings_extra_vessels, .{}), .{ .description = shell.message(.settings_extra_vessels_description, .{}) });
            changed = widgets.slider(ui, extra_vessels_id, &stress.extra_vessels, .{ .min = 0, .max = shared.Stress.most_extra_vessels, .step = extra_vessels_step, .width = .fitPreferring(settings_slider_width), .label = shell.message(.settings_extra_vessels, .{}) }) or changed;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(stress_value_width) }, .child_alignment = .{ .x = .end } } });
            shell.beside(ui, .row_label).print(ui, .caption, "{d}", .{stress.extra_vessels});
            ui.close();
            column.endRow(ui);
            column.row(ui, shell.message(.settings_range_rings, .{}), .{ .description = shell.message(.settings_range_rings_description, .{}), .divider_above = true });
            changed = widgets.slider(ui, stress_rings_id, &stress.range_rings, .{ .min = 0, .max = shared.Stress.most_range_rings, .step = stress_rings_step, .width = .fitPreferring(settings_slider_width), .label = shell.message(.settings_range_rings, .{}) }) or changed;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(stress_value_width) }, .child_alignment = .{ .x = .end } } });
            shell.beside(ui, .row_label).print(ui, .caption, "{d}", .{stress.range_rings});
            ui.close();
            column.endRow(ui);
            column.row(ui, "", .{ .divider_above = true });
            if (widgets.button(ui, open_harbour_map_id, shell.message(.settings_open_harbour_map, .{}), .{ .variant = .secondary, .size = .small })) shell.requestScreen(.harbour_map);
            if (widgets.button(ui, stress_reset_id, shell.message(.settings_back_to_normal, .{}), .{ .variant = .secondary, .size = .small, .disabled = !stress.active() })) {
                stress.* = .{};
                changed = true;
            }
            column.endRow(ui);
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
