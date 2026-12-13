const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_design = @import("zui_design");
const messages_module = @import("../messages.zig");
const Messages = messages_module.Messages;

/// What the Harbour map draws of the effects a renderer may offer, as
/// Settings › Appearance › Map rendering chooses.
pub const MapRendering = enum {
    /// Every effect the renderer draws.
    full,
    /// Without the costliest of them: frost and glows.
    reduced,
    /// What a renderer offered none of the optional commands is given: a
    /// gradient's middle color, a frost's tint, a material's fallback, no
    /// shadows, round corners and vessels as eight-way glyphs.
    flat,
};

/// The chart's layers, which the chips above the map turn on and off.
pub const Layer = enum {
    traffic,
    tide,
    weather,
    cranes,
    grid,

    pub fn title(layer: Layer, messages: *const Messages) []const u8 {
        return switch (layer) {
            inline else => |named| messages_module.plainText(messages, @field(Messages.Key, "harbour_map_layer_" ++ @tagName(named))),
        };
    }
};

/// The sea as a chart, or as the renderer's material.
pub const MapStyle = enum { chart, satellite };

/// The chart: pans, zooms, lassos and opens its menu.
pub const map_id: zui.Id = .of("harbour_map.map");
/// The `splitPane` of the map and the side panel.
pub const split_id: zui.Id = .of("harbour_map.split");
/// The side panel's `scrollArea`, which shows the selected vessels.
pub const side_panel_id: zui.Id = .of("harbour_map.panel");
pub const minimap_id: zui.Id = .of("harbour_map.minimap");
/// The chart's context menu, opened by a right click or a long press.
pub const chart_menu_id: zui.Id = .of("harbour_map.menu");
pub const hold_id: zui.Id = .of("harbour_map.hold");
pub const hold_all_id: zui.Id = .of("harbour_map.hold_all");
pub const open_schedule_id: zui.Id = .of("harbour_map.open_schedule");
pub const fit_id: zui.Id = .of("harbour_map.fit");
pub const zoom_in_id: zui.Id = .of("harbour_map.zoom_in");
pub const zoom_out_id: zui.Id = .of("harbour_map.zoom_out");
pub const lasso_tool_id: zui.Id = .of("harbour_map.lasso_tool");
pub const map_style_id: zui.Id = .of("harbour_map.map_style");
/// The readouts of what the map left out this frame; the count of each
/// row is `left_out_id.indexedChild("count", row)`.
pub const left_out_id: zui.Id = .of("harbour_map.left_out");
/// The line under the toolbar saying what a stress scenario left out.
pub const stress_notice_id: zui.Id = .of("harbour_map.stress_notice");

/// The chip that turns `layer` on and off.
pub fn layerId(layer: Layer) zui.Id {
    return .indexed("harbour_map.layer", @intFromEnum(layer));
}

/// The vessel the model numbers `serial`, a button on the chart.
pub fn vesselId(serial: u32) zui.Id {
    return .indexed("harbour_map.vessel", serial);
}

/// The berth `index` into `port.berth_plans`, west to east.
pub fn berthId(index: usize) zui.Id {
    return .indexed("harbour_map.berth", index);
}

/// The world in metres, east and south of the quay's middle: the model's
/// decimetres, with north turned up the screen.
const chart_world: zui.Rect = .{ .x = -8000, .y = -9000, .width = 16000, .height = 10000 };
/// What Fit shows: the quay, the channel, the pilot station and the anchorage.
const fit_world: zui.Rect = .{ .x = -2500, .y = -7700, .width = 7500, .height = 8300 };
const most_zoom = 1.5;
const zoom_step = 1.25;
const double_tap_zoom = 2;
const default_map_rect: zui.Rect = .{ .width = 820, .height = 560 };
const default_panel_width = 400;
const least_pane_width = 240;

/// Every vessel the model can hold.
const most_vessels_drawn = 96;
/// The stress scenarios' AIS targets the map draws at most: its display limit.
pub const most_stress_targets_drawn = 4096;
const stress_target_side = 4;
const stress_ring_side = 28;
const most_vessel_labels = 12;
const most_selected_vessels = 16;
const most_minimap_items = most_vessels_drawn + 8;
const speed_history_length = 32;
const lasso_capacity = 256;
/// A dot of the lasso's path is drawn for every this many of its points.
const lasso_dot_stride = 4;
const most_measure_dots = 24;
const most_lane_dots = 12;
const most_wave_rows = 24;

/// Vessels' names show from this zoom, in layout units per metre.
const label_zoom = 0.2;
const vessel_marker_side = 12;
const vessel_target_side = 24;
const berth_reach_metres = 80;
const berth_least_height = 18;
const crane_reach_metres = 55;
const crane_boom_width = 4;
const channel_half_width_metres = 150;
const channel_inner_metres = 400;
const channel_outer_metres = 6000;
const buoy_spacing_metres = 800;
const buoy_side = 6;
const anchorage_radius_metres = 1500;
const turning_basin_radius_metres = 400;
const lane_dot_spacing_metres = 1000;
/// The safe band is the channel's whole width with this much water to spare.
const full_band_margin_millimetres = 3000;
const reference_draft_decimetres = 120;
/// A berthing vessel closing faster than this is in trouble.
const trouble_closing_millimetres_per_second = 150;
const centimetres_per_second_per_knot = 51.444;

const glide: zui.motion.SpringOptions = .{ .angular_frequency = 6, .rest_distance = 0.25 };

const port_time_ahead_of_utc = std.time.s_per_hour;
const seconds_per_day = std.time.s_per_day;

const vessel_layer: i16 = 2;
const overlay_layer: i16 = 4;

const sea_deep_day: zui.Color = .rgb(0x2b6c94);
const sea_shallow_day: zui.Color = .rgb(0x7fc1d9);
const sea_deep_night: zui.Color = .rgb(0x071a2c);
const sea_shallow_night: zui.Color = .rgb(0x163e5c);
const sea_dawn: zui.Color = .rgb(0xf0a868);
const land_day: zui.Color = .rgb(0xc9c2ae);
const land_night: zui.Color = .rgb(0x2b2a26);
const berth_light: zui.Color = .rgba(0xffd27ae0);
const port_buoy: zui.Color = .rgb(0xe5484d);
const starboard_buoy: zui.Color = .rgb(0x3fb950);
const boom_shadow: zui.Color = .rgba(0x00000060);

/// The port's light at a time of day: how much daylight, and how warm the
/// low sun makes it.
const Light = struct {
    daylight: f32,
    warmth: f32,
    word: Messages.Key,

    const words = [_]Messages.Key{ .harbour_map_light_night, .harbour_map_light_dawn, .harbour_map_light_day, .harbour_map_light_dusk };

    fn at(seconds_of_day: u32) Light {
        const hour = @as(f32, @floatFromInt(seconds_of_day)) / std.time.s_per_hour;
        if (hour >= 5 and hour < 7) return .{ .daylight = (hour - 5) / 2, .warmth = 1 - @abs(hour - 6), .word = words[1] };
        if (hour >= 7 and hour < 19) return .{ .daylight = 1, .warmth = 0, .word = words[2] };
        if (hour >= 19 and hour < 21) return .{ .daylight = 1 - (hour - 19) / 2, .warmth = 1 - @abs(hour - 20), .word = words[3] };
        return .{ .daylight = 0, .warmth = 0, .word = words[0] };
    }

    fn isDark(light: Light) bool {
        return light.daylight < 0.35;
    }

    fn sunCastsShadows(light: Light) bool {
        return light.daylight > 0.15;
    }

    fn sea(light: Light, deep: bool) zui.Color {
        const lit = if (deep) sea_deep_night.mix(sea_deep_day, light.daylight) else sea_shallow_night.mix(sea_shallow_day, light.daylight);
        return lit.mix(sea_dawn, light.warmth * @as(f32, if (deep) 0.2 else 0.4));
    }

    fn land(light: Light) zui.Color {
        return land_night.mix(land_day, light.daylight);
    }
};

/// Where the map shows the world: its center in metres, and layout units
/// per metre.
const Camera = struct {
    center: [2]f32 = .{ fit_world.x + fit_world.width / 2, fit_world.y + fit_world.height / 2 },
    /// 0 until the first frame fits the view to the map.
    zoom: f32 = 0,

    fn fit(map: zui.Rect) Camera {
        return .{
            .center = .{ fit_world.x + fit_world.width / 2, fit_world.y + fit_world.height / 2 },
            .zoom = @max(@min(map.width / fit_world.width, map.height / fit_world.height), leastZoom(map)),
        };
    }

    fn leastZoom(map: zui.Rect) f32 {
        return 0.9 * @min(map.width / chart_world.width, map.height / chart_world.height);
    }

    /// From the map's top-left, in layout units.
    fn toLocal(camera: Camera, map: zui.Rect, world: [2]f32) [2]f32 {
        return .{ (world[0] - camera.center[0]) * camera.zoom + map.width / 2, (world[1] - camera.center[1]) * camera.zoom + map.height / 2 };
    }

    fn toWorld(camera: Camera, map: zui.Rect, local: [2]f32) [2]f32 {
        return .{ (local[0] - map.width / 2) / camera.zoom + camera.center[0], (local[1] - map.height / 2) / camera.zoom + camera.center[1] };
    }

    fn rectToLocal(camera: Camera, map: zui.Rect, world: zui.Rect) zui.Rect {
        const top_left = camera.toLocal(map, .{ world.x, world.y });
        return .{ .x = top_left[0], .y = top_left[1], .width = world.width * camera.zoom, .height = world.height * camera.zoom };
    }

    /// The part of the world in view.
    fn visible(camera: Camera, map: zui.Rect) zui.Rect {
        const top_left = camera.toWorld(map, .{ 0, 0 });
        return .{ .x = top_left[0], .y = top_left[1], .width = map.width / camera.zoom, .height = map.height / camera.zoom };
    }

    fn zoomAbout(camera: *Camera, map: zui.Rect, local_point: [2]f32, factor: f32) void {
        const world = camera.toWorld(map, local_point);
        camera.zoom = std.math.clamp(camera.zoom * factor, leastZoom(map), most_zoom);
        camera.center = .{ world[0] - (local_point[0] - map.width / 2) / camera.zoom, world[1] - (local_point[1] - map.height / 2) / camera.zoom };
        camera.keepOnChart();
    }

    fn keepOnChart(camera: *Camera) void {
        camera.center = .{
            std.math.clamp(camera.center[0], chart_world.x, chart_world.x + chart_world.width),
            std.math.clamp(camera.center[1], chart_world.y, chart_world.y + chart_world.height),
        };
    }
};

/// The model's decimetres, north up the screen, in metres.
fn worldOf(position_decimetres: [2]i32) [2]f32 {
    return .{ @as(f32, @floatFromInt(position_decimetres[0])) / 10, -@as(f32, @floatFromInt(position_decimetres[1])) / 10 };
}

fn insideLocal(map: zui.Rect, point: [2]f32, margin: f32) bool {
    return point[0] >= -margin and point[1] >= -margin and point[0] <= map.width + margin and point[1] <= map.height + margin;
}

fn overlapsLocal(map: zui.Rect, rect: zui.Rect) bool {
    return rect.x < map.width and rect.y < map.height and rect.x + rect.width > 0 and rect.y + rect.height > 0;
}

fn insidePolygon(point: [2]f32, polygon: []const [2]f32) bool {
    if (polygon.len < 3) return false;
    var inside = false;
    var previous = polygon[polygon.len - 1];
    for (polygon) |current| {
        const crosses = (current[1] > point[1]) != (previous[1] > point[1]);
        if (crosses) {
            const crossing_x = current[0] + (point[1] - current[1]) * (previous[0] - current[0]) / (previous[1] - current[1]);
            if (point[0] < crossing_x) inside = !inside;
        }
        previous = current;
    }
    return inside;
}

/// The one of eight ways, clockwise from north, nearest a heading in
/// thousandths with north positive.
/// Where the stress scenario's target `index` lies on the chart: the same
/// place in every frame and every run.
fn stressTargetWorld(index: u32) [2]f32 {
    var mixed = index *% 0x9E37_79B1 +% 0x7F4A_7C15;
    mixed ^= mixed >> 15;
    mixed *%= 0x85EB_CA77;
    mixed ^= mixed >> 13;
    const across: f32 = @floatFromInt(mixed & 0xffff);
    const down: f32 = @floatFromInt(mixed >> 16);
    return .{ chart_world.x + chart_world.width * across / 0x10000, chart_world.y + chart_world.height * down / 0x10000 };
}

fn eighthOf(heading: [2]i16) u3 {
    const angle = std.math.atan2(@as(f32, @floatFromInt(heading[0])), @as(f32, @floatFromInt(heading[1])));
    const turns = angle / (2 * std.math.pi) + 1;
    return @intFromFloat(@mod(@round(turns * 8), 8));
}

/// The rotation, clockwise from pointing up the screen, of a heading in
/// thousandths with north positive.
fn rotationOf(heading: [2]i16) f32 {
    return std.math.atan2(@as(f32, @floatFromInt(heading[0])), @as(f32, @floatFromInt(heading[1])));
}

const eighth_arrows = [8][]const u8{ "↑", "↗", "→", "↘", "↓", "↙", "←", "↖" };
const eighth_directions = [8][2]f32{ .{ 0, -1 }, .{ 0.707, -0.707 }, .{ 1, 0 }, .{ 0.707, 0.707 }, .{ 0, 1 }, .{ -0.707, 0.707 }, .{ -1, 0 }, .{ -0.707, -0.707 } };

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const port = kit.port;
    const Vessel = port.Vessel;
    const Snapshot = kit.port_feed.Snapshot;
    const in_cells = switch (comptime zui_glyphs.placementOf(kit.Renderer)) {
        .cells => true,
        else => false,
    };
    const offered = kit.config.commands;

    return struct {
        /// What this frame draws of the effects, from the renderer's
        /// commands and Map rendering.
        const Look = struct {
            gradient: bool,
            shadows: bool,
            glows: bool,
            frost: bool,
            transforms: bool,
            material: bool,
            panel_corners: zui.CornerShape,
            label_corners: zui.CornerShape,

            fn of(rendering: MapRendering) Look {
                const flat = rendering == .flat;
                return .{
                    .gradient = offered.contains(.gradient) and !flat,
                    .shadows = offered.contains(.shadow) and !flat,
                    .glows = offered.contains(.shadow) and rendering == .full,
                    .frost = kit.draws_frost and rendering == .full,
                    .transforms = kit.draws_transforms and !in_cells and !flat,
                    .material = kit.draws_material_patterns and !flat,
                    .panel_corners = if (flat) .round else kit.panel_corner_shape,
                    .label_corners = if (flat) .round else .chamfer,
                };
            }
        };

        const Selection = struct {
            serials: [most_selected_vessels]u32 = undefined,
            count: u8 = 0,
            /// Vessels a lasso closed around past `most_selected_vessels`.
            left_out: u32 = 0,

            fn slice(selection: *const Selection) []const u32 {
                return selection.serials[0..selection.count];
            }

            fn contains(selection: *const Selection, serial: u32) bool {
                return std.mem.indexOfScalar(u32, selection.slice(), serial) != null;
            }

            fn add(selection: *Selection, serial: u32) void {
                if (selection.contains(serial)) return;
                if (selection.count == most_selected_vessels) {
                    selection.left_out += 1;
                    return;
                }
                selection.serials[selection.count] = serial;
                selection.count += 1;
            }

            fn only(serial: u32) Selection {
                var selection: Selection = .{};
                selection.add(serial);
                return selection;
            }
        };

        const LassoPath = struct {
            points: [lasso_capacity][2]f32 = undefined,
            len: u16 = 0,
            pointer: ?zui.PointerId = null,

            fn add(path: *LassoPath, point: [2]f32) void {
                if (path.len == lasso_capacity) return;
                path.points[path.len] = point;
                path.len += 1;
            }

            fn slice(path: *const LassoPath) []const [2]f32 {
                return path.points[0..path.len];
            }
        };

        /// The vessels as this frame drew them, for the next frame's clicks
        /// and lassos.
        const Placed = struct {
            serials: [most_vessels_drawn]u32 = undefined,
            /// From the window's top-left.
            points: [most_vessels_drawn][2]f32 = undefined,
            count: usize = 0,

            fn slice(placed: *const Placed) []const u32 {
                return placed.serials[0..placed.count];
            }
        };

        /// What the map drew and left out of the last frame, each bounded by
        /// a named limit.
        pub const Counts = struct {
            vessels_drawn: u32 = 0,
            /// At sea beyond the chart.
            vessels_off_chart: u32 = 0,
            /// On the chart but outside the view.
            vessels_out_of_view: u32 = 0,
            /// Past `most_vessels_drawn`.
            vessels_over_the_limit: u32 = 0,
            labels_drawn: u32 = 0,
            /// Past `most_vessel_labels`, or with no room in the view.
            labels_left_out: u32 = 0,
            /// The stress scenarios' AIS targets, inside the view.
            stress_targets_drawn: u32 = 0,
            stress_targets_out_of_view: u32 = 0,
            /// Past `most_stress_targets_drawn`.
            stress_targets_over_the_limit: u32 = 0,
        };

        const SpeedHistory = struct {
            knots: [speed_history_length]f32 = undefined,
            count: usize = 0,
            serial: u32 = 0,
            sampled_at: u32 = 0,

            fn push(history: *SpeedHistory, value: f32) void {
                if (history.count == speed_history_length) {
                    std.mem.copyForwards(f32, history.knots[0 .. speed_history_length - 1], history.knots[1..]);
                    history.count -= 1;
                }
                history.knots[history.count] = value;
                history.count += 1;
            }

            fn slice(history: *const SpeedHistory) []const f32 {
                return history.knots[0..history.count];
            }
        };

        /// From the chart's menu to the next click on the water, in metres.
        const Measure = struct {
            from: ?[2]f32 = null,
            to: ?[2]f32 = null,
        };

        /// Harbour, the live map: the port from the model's snapshots, the
        /// vessels gliding between them, beside a panel of the selected ones.
        pub const HarbourMap = struct {
            /// The page's ids, as a test reaches them through the tour's screens.
            pub const map = map_id;
            pub const split = split_id;
            pub const side_panel = side_panel_id;
            pub const minimap = minimap_id;
            pub const chart_menu = chart_menu_id;
            pub const hold = hold_id;
            pub const hold_all = hold_all_id;
            pub const open_schedule = open_schedule_id;
            pub const fit = fit_id;
            pub const zoom_in = zoom_in_id;
            pub const zoom_out = zoom_out_id;
            pub const lasso_tool = lasso_tool_id;
            pub const map_style_control = map_style_id;
            pub const left_out = left_out_id;
            pub const stress_notice = stress_notice_id;
            pub const stress_targets_drawn_most = most_stress_targets_drawn;
            pub const vessel_id = vesselId;
            pub const berth_id = berthId;
            pub const layer_id = layerId;

            camera: Camera = .{},
            layers: std.EnumArray(Layer, bool) = .init(.{ .traffic = true, .tide = true, .weather = true, .cranes = false, .grid = false }),
            map_style: MapStyle = .chart,
            /// Settings › Appearance › Map rendering sets it.
            rendering: MapRendering = .full,
            /// The first pane's width: the map's.
            split_width: f32 = default_map_rect.width,
            /// The side panel's width with the divider's, which dragging the
            /// divider changes.
            panel_width: f32 = default_panel_width,
            selection: Selection = .{},
            speed: SpeedHistory = .{},
            lasso: LassoPath = .{},
            /// A press with the mouse lassos instead of panning.
            lasso_by_mouse: bool = false,
            /// Shift was pressed, so the next press lassos.
            lasso_armed: bool = false,
            chart_menu_open: bool = false,
            /// Where the chart's menu was asked for, in metres.
            chart_menu_at: [2]f32 = .{ 0, 0 },
            measure: Measure = .{},
            placed: Placed = .{},
            counts: Counts = .{},
            wind_tenths: u16 = 0,
            gust_tenths: u16 = 0,
            weather_readings: u32 = 0,

            /// Declares the page into the tour's stage.
            pub fn declare(self: *HarbourMap, ui: *Ui, shell: *const Shell) void {
                const map_rect = ui.rectOf(map_id) orelse default_map_rect;
                if (self.camera.zoom == 0) self.camera = .fit(map_rect);
                const snapshot = shell.port.snapshot;
                const look: Look = .of(self.rendering);
                const light: Light = .at(snapshot.timeOfDay());
                self.handleInput(ui, shell, map_rect);
                if (self.layers.get(.weather)) self.readWeather(ui, shell);
                self.sampleSpeed(snapshot);

                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                self.toolbar(ui, shell, light);
                if (shell.stress.active()) self.stressNotice(ui, shell);

                if (ui.rectOf(split_id)) |container| self.split_width = container.width - self.panel_width;
                const data = kit.zui_widgets_data.of(shell.widgets);
                const panes = data.splitPane(ui, split_id, &self.split_width, .{ .least_pane_size = least_pane_width, .label = shell.message(.harbour_map_split_label, .{}) });
                if (panes.resized) if (ui.rectOf(split_id)) |container| {
                    self.panel_width = container.width - self.split_width;
                };
                self.chart(ui, shell, map_rect, look, light);
                panes.second(ui);
                self.sidePanel(ui, shell, look);
                panes.end(ui);
                self.chartMenu(ui, shell);
            }

            fn handleInput(self: *HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect) void {
                for (ui.keyEvents()) |key_event| {
                    self.lasso_armed = key_event.key == .shift or key_event.modifiers.shift;
                    if (key_event.key == .escape) self.measure = .{};
                }
                self.recognizeLasso(ui);
                if (ui.manipulation(map_id)) |moved| {
                    self.camera.center[0] -= moved.translation[0] / self.camera.zoom;
                    self.camera.center[1] -= moved.translation[1] / self.camera.zoom;
                    if (moved.scale != 1) self.camera.zoomAbout(map_rect, .{ moved.pivot[0] - map_rect.x, moved.pivot[1] - map_rect.y }, moved.scale);
                    self.camera.keepOnChart();
                }
                const middle: [2]f32 = .{ map_rect.width / 2, map_rect.height / 2 };
                if (ui.doubleTapped(map_id)) self.camera.zoomAbout(map_rect, pointerOn(ui, map_rect) orelse middle, double_tap_zoom);
                if (ui.clicked(zoom_in_id)) self.camera.zoomAbout(map_rect, middle, zoom_step);
                if (ui.clicked(zoom_out_id)) self.camera.zoomAbout(map_rect, middle, 1.0 / zoom_step);
                if (ui.clicked(fit_id)) self.camera = .fit(map_rect);
                if (ui.contextRequested(map_id)) self.chart_menu_at = self.camera.toWorld(map_rect, pointerOn(ui, map_rect) orelse middle);
                for (self.placed.slice()) |serial| {
                    if (ui.clicked(vesselId(serial))) self.select(.only(serial));
                }
                if (ui.clicked(map_id)) {
                    if (self.measure.from != null and self.measure.to == null) {
                        if (pointerOn(ui, map_rect)) |at| self.measure.to = self.camera.toWorld(map_rect, at);
                    } else self.select(.{});
                }
                const snapshot = shell.port.snapshot;
                if (ui.clicked(hold_id)) if (self.primary(snapshot)) |held| {
                    if (holdable(held)) _ = shell.port.submit(.{ .hold = .{ .vessel = held.serial } });
                };
                if (ui.clicked(hold_all_id)) for (self.selection.slice()) |serial| {
                    const held = snapshot.vesselBySerial(serial) orelse continue;
                    if (holdable(held)) _ = shell.port.submit(.{ .hold = .{ .vessel = serial } });
                };
                if (ui.clicked(open_schedule_id)) shell.requestScreen(.schedule);
            }

            fn select(self: *HarbourMap, selection: Selection) void {
                self.selection = selection;
                self.speed = .{};
            }

            /// Selects the vessel `serial` alone, so the side panel shows her
            /// when the map is next declared.
            ///
            /// ```zig
            /// tour.screens.harbour_map.showVessel(berth.occupant);
            /// shell.requestScreen(.harbour_map);
            /// ```
            pub fn showVessel(self: *HarbourMap, serial: u32) void {
                self.select(.only(serial));
            }

            /// The one vessel selected, while the snapshot still has it.
            fn primary(self: *const HarbourMap, snapshot: *const Snapshot) ?*const Vessel {
                if (self.selection.count != 1) return null;
                return snapshot.vesselBySerial(self.selection.serials[0]);
            }

            /// A pen, or the mouse after Shift or with the lasso chip, draws
            /// a lasso; every other press is declined, so it pans, zooms,
            /// taps or asks for the menu as it would without one.
            fn recognizeLasso(self: *HarbourMap, ui: *Ui) void {
                var events = ui.pointerEvents(map_id);
                while (events.next()) |event| switch (event) {
                    .pointer_down => |down| {
                        const lassos = down.button == .primary and self.lasso.pointer == null and
                            (down.pointer.kind == .pen or self.lasso_armed or self.lasso_by_mouse);
                        if (!lassos) {
                            ui.decline(down.pointer.id);
                            continue;
                        }
                        ui.claim(down.pointer.id);
                        self.lasso = .{ .pointer = down.pointer.id };
                        self.lasso.add(down.pointer.position);
                        self.lasso_armed = false;
                    },
                    .pointer_move => |moved| if (self.lasso.pointer == moved.pointer.id) self.lasso.add(moved.pointer.position),
                    .pointer_up => |lifted| if (self.lasso.pointer == lifted.pointer.id) {
                        self.lasso.add(lifted.pointer.position);
                        self.selectInsideLasso();
                        self.lasso = .{};
                    },
                    .pointer_cancel => |pointer_id| if (self.lasso.pointer == pointer_id) {
                        self.lasso = .{};
                    },
                    else => {},
                };
            }

            fn selectInsideLasso(self: *HarbourMap) void {
                var selection: Selection = .{};
                for (self.placed.slice(), self.placed.points[0..self.placed.count]) |serial, point| {
                    if (insidePolygon(point, self.lasso.slice())) selection.add(serial);
                }
                self.select(selection);
            }

            fn readWeather(self: *HarbourMap, ui: *Ui, shell: *const Shell) void {
                var readings = shell.port.readingsOf(ui, .initOne(.weather));
                while (readings.next()) |reading| {
                    self.wind_tenths = @intCast(std.math.clamp(reading.value, 0, std.math.maxInt(u16)));
                    self.gust_tenths = @intCast(std.math.clamp(reading.detail, 0, std.math.maxInt(u16)));
                    self.weather_readings +%= 1;
                }
            }

            fn sampleSpeed(self: *HarbourMap, snapshot: *const Snapshot) void {
                const sampled = self.primary(snapshot) orelse return;
                if (self.speed.serial != sampled.serial) self.speed = .{ .serial = sampled.serial };
                if (self.speed.count != 0 and self.speed.sampled_at == snapshot.now) return;
                self.speed.sampled_at = snapshot.now;
                self.speed.push(@as(f32, @floatFromInt(sampled.speed_centimetres_per_second)) / centimetres_per_second_per_knot);
            }

            fn toolbar(self: *HarbourMap, ui: *Ui, shell: *const Shell, light: Light) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                ui.wrapChildren();
                for (std.enums.values(Layer)) |layer| {
                    _ = widgets.chip(ui, layerId(layer), layer.title(shell.messages), .{ .selected = self.layers.getPtr(layer) });
                }
                if (kit.draws_material_patterns and self.rendering != .flat) {
                    shell.label(ui, .caption, shell.message(.harbour_map_map, .{}));
                    _ = widgets.segmented(ui, map_style_id, &self.map_style, .{ .label = shell.message(.harbour_map_map, .{}), .labels = shell.tagLabels(MapStyle, "harbour_map_style_", "") });
                }
                _ = widgets.chip(ui, lasso_tool_id, shell.message(.harbour_map_lasso, .{}), .{ .selected = &self.lasso_by_mouse, .label = shell.message(.harbour_map_lasso_label, .{}) });
                _ = widgets.button(ui, fit_id, shell.message(.harbour_map_fit, .{}), .{ .variant = .secondary, .size = .small });
                shell.spacer(ui);
                const clock = clockOf(shell.port.snapshot.timeOfDay(), shell.units);
                shell.label(ui, .caption, shell.message(.harbour_map_lit_for, .{}));
                const light_words = wordsOf(Light.words.len, shell.messages, &Light.words);
                widgets.readout(ui, .of("harbour_map.light"), .{ .widest = widestOf(ui, widgets, &light_words), .label = shell.message(.harbour_map_lit_label, .{}) }, "{s}", .{messages_module.plainText(shell.messages, light.word)});
                switch (shell.units.hours) {
                    .twenty_four => widgets.readout(ui, .of("harbour_map.clock"), .{ .widest = "88:88", .label = shell.message(.harbour_map_port_time, .{}) }, "{d:0>2}:{d:0>2}", .{ clock.hour, clock.minute }),
                    .twelve => widgets.readout(ui, .of("harbour_map.clock"), .{ .widest = "88:88 PM", .label = shell.message(.harbour_map_port_time, .{}) }, "{d}:{d:0>2} {s}", .{ if (clock.hour % 12 == 0) 12 else clock.hour % 12, clock.minute, if (clock.hour < 12) "AM" else "PM" }),
                }
            }

            fn chart(self: *HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look, light: Light) void {
                const lassoing = self.lasso_by_mouse or self.lasso_armed or self.lasso.pointer != null;
                ui.open(.{
                    .id = map_id,
                    .gestures = .{ .pan = .both, .zoom = true, .double_tap = true, .long_press = true, .custom = true },
                    .cursor = if (lassoing or self.measure.from != null) .crosshair else .grab,
                    .semantics = .{ .role = .group, .label = shell.message(.harbour_map_chart_label, .{}) },
                    .layout = .{ .sizing = .grow_both },
                    .decoration = .{ .background = light.sea(true), .corner_radius = .all(8), .corner_shape = look.panel_corners },
                    .clip = .both,
                });
                defer ui.close();
                const snapshot = shell.port.snapshot;
                self.water(ui, map_rect, look, light);
                if (in_cells) self.waveGlyphs(ui, shell, map_rect, light);
                self.land(ui, shell, map_rect, look, light);
                self.channel(ui, shell, map_rect, look, light, snapshot);
                self.anchorage(ui, shell, map_rect, look);
                self.berths(ui, shell, map_rect, look, light, snapshot);
                if (self.layers.get(.cranes)) self.cranes(ui, shell, map_rect, look, light, snapshot);
                if (self.layers.get(.grid)) self.shorePower(ui, shell, map_rect, look, snapshot);
                if (self.layers.get(.traffic)) {
                    self.lanes(ui, shell, map_rect);
                    self.vessels(ui, shell, map_rect, look);
                } else {
                    self.placed.count = 0;
                    self.counts = .{};
                }
                self.lassoPath(ui, shell, map_rect);
                self.measureLine(ui, shell, map_rect, look);
                self.legend(ui, shell, look, snapshot);
                self.minimapOverlay(ui, shell, map_rect);
                zoomButtons(ui, shell);
            }

            /// In cells the sea is its deep color alone, since no text color keeps
            /// its contrast along a whole gradient.
            fn water(self: *const HarbourMap, ui: *Ui, map_rect: zui.Rect, look: Look, light: Light) void {
                const at = self.camera.rectToLocal(map_rect, .{ .x = chart_world.x, .y = chart_world.y, .width = chart_world.width, .height = -chart_world.y });
                const gradient: Ui.Gradient = .{ .from = light.sea(true), .to = light.sea(false), .angle = std.math.pi / 2.0 };
                var decoration: Ui.Decoration = .{ .background = if (look.gradient or in_cells) gradient.from else gradient.meanColor() };
                var effects: Ui.Effects = .{};
                if (look.gradient and !in_cells) effects.gradient = gradient;
                if (comptime kit.draws_material_patterns) {
                    if (self.map_style == .satellite and look.material) {
                        decoration.background = gradient.meanColor();
                        const patterns = std.enums.values(kit.PatternMaterial.Pattern);
                        decoration.material = kit.materialOfPattern(.{ .pattern = patterns[patterns.len - 1], .first = gradient.from, .second = gradient.to, .phase = 0, .scale = 64 });
                        effects.gradient = null;
                    }
                }
                placeBox(ui, at, decoration, if (effects.gradient != null) &effects else null, 1);
            }

            /// In cells, the sea as a coarse chart: rows of waves.
            fn waveGlyphs(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, light: Light) void {
                const glyph = cellSize();
                const quay = self.camera.toLocal(map_rect, .{ 0, 0 })[1];
                var row_bytes: [256]u8 = undefined;
                const columns: usize = @min(row_bytes.len, @as(usize, @intFromFloat(@max(0, @floor(map_rect.width / glyph[0])))));
                if (columns == 0) return;
                for (row_bytes[0..columns], 0..) |*byte, column| byte.* = if (column % 4 == 1) '~' else ' ';
                const style = withoutWrap(shell.style(.body, mostLegibleOn(light.sea(true), &.{ shell.colors.get(.surface), shell.colors.get(.on_surface) })));
                for (0..most_wave_rows) |row| {
                    const y = glyph[1] * (2 * @as(f32, @floatFromInt(row)) + 1);
                    if (y + glyph[1] > @min(quay, map_rect.height)) break;
                    ui.open(.{ .floating = .{ .offset = .{ 0, y }, .z = 1, .capture = false, .clip = .target } });
                    ui.text(row_bytes[0..columns], style);
                    ui.close();
                }
            }

            fn land(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look, light: Light) void {
                const colors = shell.colors;
                const ground = light.land();
                placeBox(ui, self.camera.rectToLocal(map_rect, .{ .x = chart_world.x, .y = 0, .width = chart_world.width, .height = chart_world.y + chart_world.height }), .{ .background = ground }, null, 1);
                const quay_line = self.camera.rectToLocal(map_rect, .{ .x = chart_world.x, .y = 0, .width = chart_world.width, .height = 0 });
                placeBox(ui, .{ .x = quay_line.x, .y = quay_line.y, .width = quay_line.width, .height = 2 }, .{ .background = colors.get(.outline) }, null, 1);
                const block = ground.mix(.black, 0.18);
                for (0..2) |row| for (0..4) |column| {
                    const world: zui.Rect = .{ .x = -760 + @as(f32, @floatFromInt(column)) * 400, .y = 200 + @as(f32, @floatFromInt(row)) * 220, .width = 320, .height = 160 };
                    const at = self.camera.rectToLocal(map_rect, world);
                    if (overlapsLocal(map_rect, at)) placeBox(ui, at, .{ .background = block, .corner_radius = .all(2) }, null, 1);
                };
                const gate = self.camera.rectToLocal(map_rect, .{ .x = 1000, .y = 680, .width = 120, .height = 60 });
                if (overlapsLocal(map_rect, gate)) placeBox(ui, gate, .{ .background = colors.get(.outline), .corner_radius = .all(2) }, null, 1);
                _ = plate(ui, shell, map_rect, self.camera.toLocal(map_rect, .{ -760, 640 }), shell.message(.harbour_map_yard, .{}), look.label_corners, false);
                _ = plate(ui, shell, map_rect, .{ gate.x + gate.width + 4, gate.y }, shell.message(.harbour_map_gate, .{}), look.label_corners, false);
            }

            fn channel(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look, light: Light, snapshot: *const Snapshot) void {
                const colors = shell.colors;
                const reach: zui.Rect = .{ .x = -channel_half_width_metres, .y = -channel_outer_metres, .width = 2 * channel_half_width_metres, .height = channel_outer_metres - channel_inner_metres };
                const at = self.camera.rectToLocal(map_rect, reach);
                const shown_width = @max(at.width, 2);
                const middle = at.x + at.width / 2;
                placeBox(ui, .{ .x = middle - shown_width / 2, .y = at.y, .width = shown_width, .height = at.height }, .{ .background = light.sea(true).mix(.black, 0.15) }, null, 1);
                if (self.layers.get(.tide)) {
                    const band = safeBand(snapshot, self.referenceDraft(snapshot));
                    if (band.open) {
                        var color = colors.get(.success);
                        color.a = 0x70;
                        const band_width = @max(at.width * band.share, 2);
                        placeBox(ui, .{ .x = middle - band_width / 2, .y = at.y, .width = band_width, .height = at.height }, .{ .background = color }, null, 1);
                    } else {
                        const bar_width = @max(at.width, 12);
                        placeBox(ui, .{ .x = middle - bar_width / 2, .y = at.y - 2, .width = bar_width, .height = 4 }, .{ .background = colors.get(.danger) }, null, 2);
                    }
                }
                var offset: f32 = buoy_spacing_metres;
                while (offset < channel_outer_metres) : (offset += buoy_spacing_metres) {
                    for ([_]f32{ -1, 1 }) |side| {
                        const point = self.camera.toLocal(map_rect, .{ side * (channel_half_width_metres + 20), -offset });
                        if (!insideLocal(map_rect, point, buoy_side)) continue;
                        const color = if (side < 0) port_buoy else starboard_buoy;
                        const effects: Ui.Effects = .{ .shadow = .glow(color, 8) };
                        const lit = look.glows and light.isDark();
                        placeBox(ui, .{ .x = point[0] - buoy_side / 2, .y = point[1] - buoy_side / 2, .width = buoy_side, .height = buoy_side }, .{ .background = color, .corner_radius = .all(buoy_side / 2) }, if (lit) &effects else null, 2);
                    }
                }
            }

            /// The draft the safe band is drawn for: the selected vessel's,
            /// or that of the deepest bound in.
            fn referenceDraft(self: *const HarbourMap, snapshot: *const Snapshot) u16 {
                if (self.primary(snapshot)) |selected| return selected.draft_decimetres;
                var deepest: u16 = 0;
                for (snapshot.vesselList()) |listed| {
                    if (listed.motion == .at_sea or listed.phase == .working or listed.phase == .departing) continue;
                    deepest = @max(deepest, listed.draft_decimetres);
                }
                return if (deepest == 0) reference_draft_decimetres else deepest;
            }

            fn anchorage(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look) void {
                const colors = shell.colors;
                const anchor_at = worldOf(port.anchorage_decimetres);
                const ring = self.camera.rectToLocal(map_rect, .{ .x = anchor_at[0] - anchorage_radius_metres, .y = anchor_at[1] - anchorage_radius_metres, .width = 2 * anchorage_radius_metres, .height = 2 * anchorage_radius_metres });
                if (overlapsLocal(map_rect, ring)) placeBox(ui, ring, .{ .border = .{ .color = colors.get(.warning), .widths = .all(1) }, .corner_radius = .all(ring.width / 2) }, null, 1);
                const anchor_local = self.camera.toLocal(map_rect, anchor_at);
                _ = plate(ui, shell, map_rect, .{ anchor_local[0] - 40, anchor_local[1] - 10 }, shell.message(.harbour_map_anchorage, .{}), look.label_corners, false);

                const basin_at = worldOf(port.turning_basin_decimetres);
                const basin = self.camera.rectToLocal(map_rect, .{ .x = basin_at[0] - turning_basin_radius_metres, .y = basin_at[1] - turning_basin_radius_metres, .width = 2 * turning_basin_radius_metres, .height = 2 * turning_basin_radius_metres });
                if (overlapsLocal(map_rect, basin)) placeBox(ui, basin, .{ .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(basin.width / 2) }, null, 1);

                const pilot = self.camera.toLocal(map_rect, worldOf(port.pilot_station_decimetres));
                if (insideLocal(map_rect, pilot, 10)) {
                    const side: f32 = 10;
                    const effects: Ui.Effects = .{ .transform = .{ .rotation = std.math.pi / 4.0 } };
                    placeBox(ui, .{ .x = pilot[0] - side / 2, .y = pilot[1] - side / 2, .width = side, .height = side }, .{ .background = colors.get(.accent) }, if (look.transforms) &effects else null, 2);
                }
                _ = plate(ui, shell, map_rect, .{ pilot[0] + 10, pilot[1] - 10 }, shell.message(.harbour_map_pilot_station, .{}), look.label_corners, false);
            }

            fn berths(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look, light: Light, snapshot: *const Snapshot) void {
                const colors = shell.colors;
                for (port.berth_plans, snapshot.berths, 0..) |plan, state, index| {
                    const at = berthRect(self.camera, map_rect, plan);
                    const closed = state.closed_until > snapshot.now;
                    var occupant_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                    const occupant = if (snapshot.vesselBySerial(state.occupant)) |held| messages_module.textOf(held.name, &occupant_bytes) else null;
                    const number: u32 = @intCast(index + 1);
                    const length = plan.length_metres;
                    const depth = @as(f32, @floatFromInt(plan.depth_decimetres)) / 10;
                    const label = if (occupant) |name|
                        (if (closed) shell.message(.harbour_map_berth_label_closed_held, .{ .number = number, .length = length, .depth = depth, .vessel = name }) else shell.message(.harbour_map_berth_label_held, .{ .number = number, .length = length, .depth = depth, .vessel = name }))
                    else if (closed) shell.message(.harbour_map_berth_label_closed, .{ .number = number, .length = length, .depth = depth }) else shell.message(.harbour_map_berth_label, .{ .number = number, .length = length, .depth = depth });
                    const effects: Ui.Effects = .{ .shadow = .glow(berth_light, 10) };
                    const lit = look.glows and light.isDark();
                    ui.box(.{
                        .id = berthId(index),
                        .semantics = .{ .role = .label, .label = label },
                        .floating = .{ .offset = .{ at.x, at.y }, .z = 1, .capture = false, .clip = .target },
                        .layout = .{ .sizing = .{ .width = .fixed(at.width), .height = .fixed(at.height) } },
                        .decoration = .{
                            .background = if (closed) colors.get(.danger_container) else if (state.occupant != 0) colors.get(.success_container) else colors.get(.surface_sunken),
                            .border = .{ .color = colors.get(.outline), .widths = .all(1) },
                            .corner_radius = .all(2),
                        },
                        .effects = if (lit) &effects else null,
                    });
                    _ = plate(ui, shell, map_rect, .{ at.x, at.y + at.height + 2 }, plan.name, look.label_corners, false);
                }
            }

            fn cranes(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look, light: Light, snapshot: *const Snapshot) void {
                const colors = shell.colors;
                const working = !snapshot.crane_shift_paused and snapshot.grid.breaker_open_until <= snapshot.now;
                const reach = @max(crane_reach_metres * self.camera.zoom, 10);
                const effects: Ui.Effects = .{ .shadow = .{ .color = boom_shadow, .offset = .{ 3, 4 }, .blur = 5 } };
                const casts = look.shadows and light.sunCastsShadows();
                for (snapshot.crane_berths, 0..) |berth_index, crane| {
                    var before: f32 = 0;
                    var sharing: f32 = 0;
                    for (snapshot.crane_berths, 0..) |other, other_crane| {
                        if (other != berth_index) continue;
                        if (other_crane < crane) before += 1;
                        sharing += 1;
                    }
                    const plan = port.berth_plans[berth_index];
                    const length: f32 = @floatFromInt(plan.length_metres);
                    const x = worldOf(plan.centre_decimetres)[0] - length / 2 + (before + 1) * length / (sharing + 1);
                    const root = self.camera.toLocal(map_rect, .{ x, 0 });
                    if (!insideLocal(map_rect, root, reach)) continue;
                    const occupant = snapshot.vesselBySerial(snapshot.berths[berth_index].occupant);
                    const active = working and occupant != null and occupant.?.phase == .working;
                    placeBox(ui, .{ .x = root[0] - crane_boom_width / 2, .y = root[1] - reach, .width = crane_boom_width, .height = reach + 4 }, .{ .background = if (active) colors.get(.accent) else colors.get(.outline) }, if (casts) &effects else null, 2);
                }
            }

            fn shorePower(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look, snapshot: *const Snapshot) void {
                const colors = shell.colors;
                const station = self.camera.toLocal(map_rect, .{ -1300, 300 });
                const side: f32 = 12;
                const state_color = if (snapshot.grid.breaker_open_until > snapshot.now) colors.get(.danger) else if (snapshot.grid.cranes_throttled) colors.get(.warning) else colors.get(.success);
                if (insideLocal(map_rect, station, side)) placeBox(ui, .{ .x = station[0] - side / 2, .y = station[1] - side / 2, .width = side, .height = side }, .{ .background = state_color, .corner_radius = .all(2) }, null, 2);
                const text = if (snapshot.grid.cranes_throttled) shell.message(.harbour_map_shore_power_slowed, .{ .percent = snapshot.gridPercent() }) else shell.message(.harbour_map_shore_power, .{ .percent = snapshot.gridPercent() });
                _ = plate(ui, shell, map_rect, .{ station[0] + side, station[1] - side / 2 }, text, look.label_corners, false);
            }

            fn lanes(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect) void {
                const pilot = worldOf(port.pilot_station_decimetres);
                const color = shell.colors.get(.outline_muted);
                for (port.lane_directions) |direction| {
                    for (1..most_lane_dots + 1) |step| {
                        const along = @as(f32, @floatFromInt(step)) * lane_dot_spacing_metres;
                        const world: [2]f32 = .{ pilot[0] + @as(f32, @floatFromInt(direction[0])) / 1000 * along, pilot[1] - @as(f32, @floatFromInt(direction[1])) / 1000 * along };
                        const point = self.camera.toLocal(map_rect, world);
                        if (!insideLocal(map_rect, point, 0)) continue;
                        placeBox(ui, .{ .x = point[0] - 1.5, .y = point[1] - 1.5, .width = 3, .height = 3 }, .{ .background = color, .corner_radius = .all(1.5) }, null, 1);
                    }
                }
            }

            fn vessels(self: *HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look) void {
                self.placed.count = 0;
                self.counts = .{};
                var moving = false;
                var pulsing = false;
                for (shell.port.snapshot.vesselList()) |*listed| {
                    const target = worldOf(listed.position_decimetres);
                    if (listed.motion == .at_sea or !chart_world.contains(target)) {
                        self.counts.vessels_off_chart += 1;
                        continue;
                    }
                    const glided = zui.motion.spring(ui, vesselId(listed.serial).child("glide"), [2]f32, target, glide);
                    const local = self.camera.toLocal(map_rect, glided);
                    if (!insideLocal(map_rect, local, 0)) {
                        self.counts.vessels_out_of_view += 1;
                        continue;
                    }
                    if (self.placed.count == most_vessels_drawn) {
                        self.counts.vessels_over_the_limit += 1;
                        continue;
                    }
                    if (listed.motion == .underway or listed.phase == .berthing) moving = true;
                    const trouble = inTrouble(listed);
                    if (trouble) pulsing = true;
                    self.declareVessel(ui, shell, map_rect, look, listed, local, trouble);
                    self.placed.serials[self.placed.count] = listed.serial;
                    self.placed.points[self.placed.count] = .{ map_rect.x + local[0], map_rect.y + local[1] };
                    self.placed.count += 1;
                }
                self.counts.vessels_drawn = @intCast(self.placed.count);
                self.stressTargets(ui, shell, map_rect);
                if (moving) shell.port.followMotion();
                if (pulsing and look.glows and !shell.reduced_motion) ui.requestFrame();
            }

            /// The stress scenario's AIS targets, each where its number scatters
            /// it on the chart, unclipped so that thousands of them start no
            /// layer of their own on a renderer that starts one at each clip.
            fn stressTargets(self: *HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect) void {
                const color = shell.colors.get(.on_surface_muted);
                const inset = stress_target_side;
                for (0..shell.stress.extra_vessels) |index| {
                    const local = self.camera.toLocal(map_rect, stressTargetWorld(@intCast(index)));
                    if (local[0] < inset or local[1] < inset or local[0] > map_rect.width - inset or local[1] > map_rect.height - inset) {
                        self.counts.stress_targets_out_of_view += 1;
                        continue;
                    }
                    if (self.counts.stress_targets_drawn == most_stress_targets_drawn) {
                        self.counts.stress_targets_over_the_limit += 1;
                        continue;
                    }
                    ui.box(.{
                        .floating = .{ .offset = .{ local[0] - stress_target_side / 2, local[1] - stress_target_side / 2 }, .z = vessel_layer, .capture = false },
                        .layout = .{ .sizing = .{ .width = .fixed(stress_target_side), .height = .fixed(stress_target_side) } },
                        .decoration = .{ .background = color },
                    });
                    self.counts.stress_targets_drawn += 1;
                }
            }

            /// The vessels the map tracks against those it draws, and the
            /// stress scenario's rings against those the frame kept.
            fn stressNotice(self: *const HarbourMap, ui: *Ui, shell: *const Shell) void {
                const colors = shell.colors;
                const counts = self.counts;
                ui.open(.{ .id = stress_notice_id, .semantics = .{ .role = .status, .label = shell.message(.harbour_map_stress_label, .{}) }, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 16 } });
                defer ui.close();
                const tracked = shell.port.snapshot.vessel_count + shell.stress.extra_vessels;
                const drawn = counts.vessels_drawn + counts.stress_targets_drawn;
                if (counts.stress_targets_over_the_limit != 0) {
                    shell.labelColored(ui, .caption, colors.get(.on_warning_container), shell.message(.harbour_map_showing_vessels_limit, .{ .shown = drawn, .total = tracked }));
                } else if (shell.stress.extra_vessels != 0) {
                    shell.label(ui, .caption, shell.message(.harbour_map_showing_vessels, .{ .shown = drawn, .total = tracked }));
                }
                if (shell.stress.range_rings == 0) return;
                const dropped = stressRingsDropped(shell);
                const kept = shell.stress.range_rings - dropped;
                const asked = shell.stress.range_rings;
                if (dropped != 0) {
                    shell.labelColored(ui, .caption, colors.get(.on_warning_container), shell.message(.harbour_map_showing_rings_limit, .{ .shown = kept, .total = asked }));
                } else {
                    shell.label(ui, .caption, shell.message(.harbour_map_showing_rings, .{ .shown = kept, .total = asked }));
                }
            }

            /// The stress scenario's range rings over the chart, which the
            /// tour declares after the rest of its frame, so that the frame's
            /// element limit drops them and nothing else.
            pub fn declareStressRings(_: *const HarbourMap, ui: *Ui, shell: *const Shell) void {
                if (shell.stress.range_rings == 0) return;
                const map_rect = ui.rectOf(map_id) orelse return;
                const color = shell.colors.get(.outline);
                const rows = @max(1, @as(u32, @intFromFloat(map_rect.height / stress_ring_side)));
                const columns = @max(1, @as(u32, @intFromFloat(map_rect.width / stress_ring_side)));
                for (0..shell.stress.range_rings) |index| {
                    const cell: u32 = @intCast(index % (rows * columns));
                    ui.box(.{
                        .floating = .{ .attach_to = .{ .element = map_id }, .offset = .{ @as(f32, @floatFromInt(cell % columns)) * stress_ring_side, @as(f32, @floatFromInt(cell / columns)) * stress_ring_side }, .z = overlay_layer, .capture = false },
                        .layout = .{ .sizing = .{ .width = .fixed(stress_ring_side), .height = .fixed(stress_ring_side) } },
                        .decoration = .{ .border = .{ .color = color, .widths = .all(1) }, .corner_radius = .all(stress_ring_side / 2) },
                    });
                }
            }

            fn declareVessel(self: *HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look, listed: *const Vessel, local: [2]f32, trouble: bool) void {
                const colors = shell.colors;
                const id = vesselId(listed.serial);
                const selected = self.selection.contains(listed.serial);
                const target_side = @max(vessel_target_side, shell.tokens.target_floors.get(.pointer));
                const label = describe(shell.messages, listed);
                var effects: Ui.Effects = .{};
                if (trouble and look.glows) {
                    var glow_color = colors.get(.danger);
                    glow_color.a = 0xc0;
                    const pulse = if (shell.reduced_motion) 0.5 else 0.5 + 0.5 * @sin(shell.motionSeconds() * 4);
                    effects.shadow = .glow(glow_color, 6 + 8 * pulse);
                }
                const focus_shown = ui.focused(id) and ui.focusVisible();
                ui.open(.{
                    .id = id,
                    .focusable = true,
                    .cursor = .pointer,
                    .semantics = .{ .role = .button, .label = label, .state = .{ .selected = selected } },
                    .floating = .{ .offset = .{ local[0] - target_side / 2, local[1] - target_side / 2 }, .z = vessel_layer, .clip = .target },
                    .layout = .{ .sizing = .{ .width = .fixed(target_side), .height = .fixed(target_side) }, .child_alignment = .{ .x = .center, .y = .center } },
                    .decoration = .{
                        .border = if (focus_shown) .{ .color = shell.tokens.colors.get(.focused).get(.focus), .widths = .all(2) } else if (selected) .{ .color = colors.get(.on_surface), .widths = .all(2) } else null,
                        .corner_radius = .all(target_side / 2),
                    },
                    .effects = if (effects.shadow != null) &effects else null,
                });
                marker(ui, shell, look, listed);
                ui.close();
                shell.widgets.tooltip(ui, id, label, .{});
                if (!selected and self.camera.zoom < label_zoom) return;
                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                const name = messages_module.textOf(listed.name, &name_bytes);
                if (self.counts.labels_drawn == most_vessel_labels or !plate(ui, shell, map_rect, .{ local[0] + target_side / 2, local[1] - 8 }, name, look.label_corners, true)) {
                    self.counts.labels_left_out += 1;
                    return;
                }
                self.counts.labels_drawn += 1;
            }

            fn lassoPath(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect) void {
                const points = self.lasso.slice();
                var index: usize = 0;
                while (index < points.len) : (index += lasso_dot_stride) {
                    const point = points[index];
                    placeBox(ui, .{ .x = point[0] - map_rect.x - 2, .y = point[1] - map_rect.y - 2, .width = 4, .height = 4 }, .{ .background = shell.colors.get(.accent), .corner_radius = .all(2) }, null, 3);
                }
            }

            fn measureLine(self: *const HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect, look: Look) void {
                const from = self.measure.from orelse return;
                const to = self.measure.to orelse self.camera.toWorld(map_rect, pointerOn(ui, map_rect) orelse return);
                const start = self.camera.toLocal(map_rect, from);
                const end = self.camera.toLocal(map_rect, to);
                for (0..most_measure_dots + 1) |step| {
                    const along = @as(f32, @floatFromInt(step)) / most_measure_dots;
                    const point: [2]f32 = .{ start[0] + (end[0] - start[0]) * along, start[1] + (end[1] - start[1]) * along };
                    if (!insideLocal(map_rect, point, 0)) continue;
                    placeBox(ui, .{ .x = point[0] - 2, .y = point[1] - 2, .width = 4, .height = 4 }, .{ .background = shell.colors.get(.on_surface), .corner_radius = .all(2) }, null, 3);
                }
                const metres = std.math.hypot(to[0] - from[0], to[1] - from[1]);
                var text_bytes: [32]u8 = undefined;
                const text = switch (shell.units.speed) {
                    .knots => std.fmt.bufPrint(&text_bytes, "{d:.2} nm", .{metres / 1852}) catch "",
                    .kilometres_per_hour => std.fmt.bufPrint(&text_bytes, "{d:.2} km", .{metres / 1000}) catch "",
                };
                _ = plate(ui, shell, map_rect, .{ end[0] + 6, end[1] + 6 }, text, look.label_corners, true);
            }

            /// The tide, the safe band and the wind, frosted over the water. Its
            /// captions and units are in the strongest text color, since the
            /// water beneath shows through the frost.
            fn legend(self: *const HarbourMap, ui: *Ui, shell: *const Shell, look: Look, snapshot: *const Snapshot) void {
                const colors = shell.colors;
                const widgets = shell.widgets;
                const units = shell.units;
                var tint = colors.get(.surface);
                if (!in_cells) tint.a = 0xd8;
                const effects: Ui.Effects = .{ .backdrop_blur = .{ .radius = 12, .tint = tint } };
                ui.open(.{
                    .floating = .{ .offset = .{ 12, 12 }, .z = overlay_layer, .capture = false, .clip = .target },
                    .layout = .{ .direction = .top_to_bottom, .padding = .all(10), .child_gap = 4 },
                    .decoration = .{ .background = if (look.frost) null else tint, .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = look.panel_corners },
                    .effects = if (look.frost) &effects else null,
                });
                defer ui.close();
                legendLabel(ui, shell, shell.message(.harbour_map_legend_title, .{}));
                if (self.layers.get(.tide)) {
                    const draft = self.referenceDraft(snapshot);
                    const band = safeBand(snapshot, draft);
                    const metres = @as(f32, @floatFromInt(snapshot.tide_millimetres)) / 1000;
                    legendRow(ui, shell, shell.message(.harbour_map_tide, .{}));
                    var flood_bytes: [Messages.capacity(.harbour_map_flood)]u8 = undefined;
                    var ebb_bytes: [Messages.capacity(.harbour_map_ebb)]u8 = undefined;
                    const widest_tide = longerOf(shell.messages.textInto(.harbour_map_flood, .{ .height = -88.8 }, &flood_bytes), shell.messages.textInto(.harbour_map_ebb, .{ .height = -88.8 }, &ebb_bytes));
                    widgets.readout(ui, .of("harbour_map.tide"), .{ .widest = widest_tide, .label = shell.message(.harbour_map_tide, .{}) }, "{s}", .{if (snapshot.tide_rising) shell.message(.harbour_map_flood, .{ .height = depthIn(units, metres) }) else shell.message(.harbour_map_ebb, .{ .height = depthIn(units, metres) })});
                    legendLabel(ui, shell, depthUnit(units));
                    ui.close();
                    legendRow(ui, shell, shell.message(.harbour_map_channel_at, .{}));
                    widgets.readout(ui, .of("harbour_map.draft"), .{ .widest = "88.8", .overflow = "99+", .label = shell.message(.harbour_map_draft_label, .{}) }, "{d:.1}", .{depthIn(units, @as(f32, @floatFromInt(draft)) / 10)});
                    legendLabel(ui, shell, depthUnit(units));
                    const widest_band = longerOf(messages_module.plainText(shell.messages, .harbour_map_band_open), messages_module.plainText(shell.messages, .harbour_map_band_closed));
                    widgets.readout(ui, .of("harbour_map.band"), .{ .widest = widest_band, .label = shell.message(.harbour_map_band_label, .{}) }, "{s}", .{if (band.open) shell.message(.harbour_map_band_open, .{}) else shell.message(.harbour_map_band_closed, .{})});
                    ui.close();
                }
                if (self.layers.get(.weather)) {
                    const wind = if (self.weather_readings == 0) snapshot.weather.wind_deciknots else self.wind_tenths;
                    const gust = if (self.weather_readings == 0) snapshot.weather.gusting_wind_deciknots else self.gust_tenths;
                    legendRow(ui, shell, shell.message(.harbour_map_wind, .{}));
                    widgets.readout(ui, .of("harbour_map.wind"), .{ .widest = "888", .overflow = "high", .label = shell.message(.harbour_map_wind, .{}) }, "{d:.0}", .{speedIn(units, @as(f32, @floatFromInt(wind)) / 10)});
                    legendLabel(ui, shell, speedUnit(units));
                    legendLabel(ui, shell, shell.message(.harbour_map_gusts, .{}));
                    widgets.readout(ui, .of("harbour_map.gust"), .{ .widest = "888", .overflow = "high", .label = shell.message(.harbour_map_gusts_label, .{}) }, "{d:.0}", .{speedIn(units, @as(f32, @floatFromInt(gust)) / 10)});
                    legendLabel(ui, shell, speedUnit(units));
                    ui.close();
                }
            }

            fn minimapOverlay(self: *HarbourMap, ui: *Ui, shell: *const Shell, map_rect: zui.Rect) void {
                var items: [most_minimap_items]zui.Rect = undefined;
                items[0] = .{ .x = 0, .y = -chart_world.y, .width = chart_world.width, .height = chart_world.y + chart_world.height };
                items[1] = .{ .x = -channel_half_width_metres - chart_world.x, .y = -channel_outer_metres - chart_world.y, .width = 2 * channel_half_width_metres, .height = channel_outer_metres };
                var count: usize = 2;
                for (port.berth_plans) |plan| {
                    const centre = worldOf(plan.centre_decimetres);
                    const length: f32 = @floatFromInt(plan.length_metres);
                    items[count] = .{ .x = centre[0] - length / 2 - chart_world.x, .y = -berth_reach_metres / 2 - chart_world.y, .width = length, .height = berth_reach_metres };
                    count += 1;
                }
                for (self.placed.points[0..self.placed.count]) |point| {
                    if (count == items.len) break;
                    const at = self.camera.toWorld(map_rect, .{ point[0] - map_rect.x, point[1] - map_rect.y });
                    items[count] = .{ .x = at[0] - 100 - chart_world.x, .y = at[1] - 100 - chart_world.y, .width = 200, .height = 200 };
                    count += 1;
                }
                const visible = self.camera.visible(map_rect);
                var view: zui.Rect = .{ .x = visible.x - chart_world.x, .y = visible.y - chart_world.y, .width = visible.width, .height = visible.height };
                ui.open(.{ .floating = .{ .anchor = .bottom_left, .attach_point = .bottom_left, .offset = .{ 12, -12 }, .z = overlay_layer, .clip = .target } });
                defer ui.close();
                const views = kit.zui_widgets_views.of(shell.widgets);
                const moved = views.minimap(ui, minimap_id, .{ .size = .{ chart_world.width, chart_world.height }, .items = items[0..count] }, &view, .{ .label = shell.message(.harbour_map_chart_overview, .{}) });
                const moved_by_user = ui.pressed(minimap_id) or ui.focused(minimap_id) or ui.adjusted(minimap_id) != null;
                if (moved and moved_by_user) self.camera.center = .{ view.x + chart_world.x + view.width / 2, view.y + chart_world.y + view.height / 2 };
            }

            fn sidePanel(self: *HarbourMap, ui: *Ui, shell: *const Shell, look: Look) void {
                const colors = shell.colors;
                ui.open(.{
                    .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both },
                    .decoration = .{ .background = colors.get(.surface), .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = look.panel_corners },
                });
                defer ui.close();
                const area = shell.widgets.scrollArea(ui, side_panel_id, .{ .padding = .all(14), .child_gap = 8, .label = shell.message(.harbour_map_selected_vessels, .{}) });
                defer area.end(ui);
                const snapshot = shell.port.snapshot;
                if (self.primary(snapshot)) |selected| {
                    self.vesselPanel(ui, shell, selected);
                } else if (self.selection.count > 1) {
                    self.selectionPanel(ui, shell, snapshot);
                } else {
                    shell.label(ui, .heading, shell.message(.harbour_map_none_selected, .{}));
                    shell.label(ui, .caption, shell.message(.harbour_map_select_help, .{}));
                    shell.label(ui, .caption, shell.message(.harbour_map_menu_help, .{}));
                }
                shell.divider(ui);
                self.leftOut(ui, shell);
            }

            fn vesselPanel(self: *const HarbourMap, ui: *Ui, shell: *const Shell, selected: *const Vessel) void {
                const widgets = shell.widgets;
                const units = shell.units;
                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                shell.label(ui, .heading, shell.message(.vessel_with_prefix, .{ .vessel = messages_module.textOf(selected.name, &name_bytes) }));
                shell.label(ui, .caption, shell.message(.harbour_map_vessel_particulars, .{ .kind = kindName(shell.messages, selected.kind), .length = selected.length_metres, .draft = @as(f32, @floatFromInt(selected.draft_decimetres)) / 10 }));
                const eta = clockOf(selected.estimated_eta % seconds_per_day, units);
                const late = selected.minutesLate();
                panelRow(ui, shell, shell.message(.harbour_map_eta, .{}));
                widgets.readout(ui, .of("harbour_map.eta"), .{ .widest = "88:88", .label = shell.message(.harbour_map_eta_label, .{}) }, "{d:0>2}:{d:0>2}", .{ eta.hour, eta.minute });
                widgets.readout(ui, .of("harbour_map.late"), .{ .widest = "+8888", .unit = "min", .overflow = "9999+", .label = shell.message(.harbour_map_late_label, .{}) }, "{s}{d}", .{ if (late < 0) "-" else "+", @abs(late) });
                ui.close();
                panelRow(ui, shell, shell.message(.harbour_map_berth, .{}));
                widgets.readout(ui, .of("harbour_map.berth"), .{ .widest = "B8", .label = shell.message(.harbour_map_berth, .{}) }, "{s}", .{if (selected.berth) |berth_index| port.berth_plans[berth_index].name else "-"});
                ui.close();
                panelRow(ui, shell, shell.message(.harbour_map_phase, .{}));
                const phase_words = wordsOf(phase_keys.len, shell.messages, &phase_keys);
                widgets.readout(ui, .of("harbour_map.phase"), .{ .widest = widestOf(ui, widgets, &phase_words), .label = shell.message(.harbour_map_phase, .{}) }, "{s}", .{phaseWord(shell.messages, selected)});
                ui.close();
                panelRow(ui, shell, shell.message(.harbour_map_speed, .{}));
                widgets.readout(ui, .of("harbour_map.speed"), .{ .widest = "88.8", .unit = speedUnit(units), .overflow = "99+", .label = shell.message(.harbour_map_speed, .{}) }, "{d:.1}", .{speedIn(units, @as(f32, @floatFromInt(selected.speed_centimetres_per_second)) / centimetres_per_second_per_knot)});
                ui.close();
                kit.zui_widgets_views.of(widgets).sparkline(ui, .of("harbour_map.speed_history"), self.speed.slice(), .{ .label = shell.message(.harbour_map_speed_history, .{}), .height = 28 });
                const can_hold = holdable(selected);
                _ = widgets.button(ui, hold_id, shell.message(.harbour_map_hold, .{}), .{ .variant = .secondary, .disabled = !can_hold, .width = .grow });
                if (!can_hold) shell.label(ui, .caption, holdReason(shell.messages, selected));
                _ = widgets.button(ui, open_schedule_id, shell.message(.harbour_map_open_schedule, .{}), .{ .variant = .tertiary, .width = .grow });
            }

            fn selectionPanel(self: *const HarbourMap, ui: *Ui, shell: *const Shell, snapshot: *const Snapshot) void {
                shell.label(ui, .heading, shell.message(.harbour_map_vessels_selected, .{ .count = @as(u32, @intCast(self.selection.count)) }));
                var any_holdable = false;
                for (self.selection.slice()) |serial| {
                    const listed = snapshot.vesselBySerial(serial) orelse continue;
                    if (holdable(listed)) any_holdable = true;
                    var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                    shell.label(ui, .caption, shell.message(.harbour_map_selected_line, .{ .vessel = messages_module.textOf(listed.name, &name_bytes), .phase = phaseWord(shell.messages, listed) }));
                }
                if (self.selection.left_out != 0) shell.label(ui, .caption, shell.message(.harbour_map_more_in_lasso, .{ .count = @as(u32, @intCast(self.selection.left_out)) }));
                _ = shell.widgets.button(ui, hold_all_id, shell.message(.harbour_map_hold_all, .{}), .{ .variant = .secondary, .disabled = !any_holdable, .width = .grow });
                if (!any_holdable) shell.label(ui, .caption, shell.message(.harbour_map_none_holdable, .{}));
            }

            fn leftOut(self: *const HarbourMap, ui: *Ui, shell: *const Shell) void {
                const counts = self.counts;
                shell.label(ui, .caption, shell.message(.harbour_map_last_frame, .{}));
                const rows = [_]struct { []const u8, u32 }{
                    .{ messages_module.plainText(shell.messages, .harbour_map_row_drawn), counts.vessels_drawn },
                    .{ messages_module.plainText(shell.messages, .harbour_map_row_off_chart), counts.vessels_off_chart },
                    .{ messages_module.plainText(shell.messages, .harbour_map_row_out_of_view), counts.vessels_out_of_view },
                    .{ messages_module.plainText(shell.messages, .harbour_map_row_past_limit), counts.vessels_over_the_limit + counts.stress_targets_over_the_limit },
                    .{ messages_module.plainText(shell.messages, .harbour_map_row_names_left_out), counts.labels_left_out },
                };
                for (rows, 0..) |row, index| {
                    panelRow(ui, shell, row[0]);
                    shell.widgets.readout(ui, left_out_id.indexedChild("count", index), .{ .widest = "888", .overflow = "999+", .label = row[0] }, "{d}", .{row[1]});
                    ui.close();
                }
            }

            fn chartMenu(self: *HarbourMap, ui: *Ui, shell: *const Shell) void {
                const opened = shell.widgets.contextMenu(ui, chart_menu_id, map_id, &self.chart_menu_open, .{ .label = shell.message(.harbour_map_menu, .{}) }) orelse return;
                defer opened.end(ui);
                _ = opened.item(ui, shell.message(.harbour_map_mark_hazard, .{}), .{ .disabled = true });
                shell.widgets.tooltip(ui, chart_menu_id.indexedChild("item", 0), shell.message(.harbour_map_no_hazards_tip, .{}), .{ .placement = .trailing });
                _ = opened.item(ui, shell.message(.harbour_map_restrict_area, .{}), .{ .disabled = true });
                shell.widgets.tooltip(ui, chart_menu_id.indexedChild("item", 1), shell.message(.harbour_map_no_restricted_tip, .{}), .{ .placement = .trailing });
                if (opened.item(ui, shell.message(.harbour_map_measure, .{}), .{})) self.measure = .{ .from = self.chart_menu_at };
                opened.separator(ui);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = .symmetric(12, 6) } });
                shell.widgets.labelWith(ui, shell.message(.harbour_map_menu_note, .{}), .{ .role = .caption, .tone = .muted, .wrap = .words });
                ui.close();
            }
        };

        /// The range rings the last frame's element limit dropped: those
        /// past it, since the rings are the frame's last elements.
        fn stressRingsDropped(shell: *const Shell) u32 {
            const diagnostics = shell.perf.diagnostics;
            if (!diagnostics.exceeded.contains(.max_elements)) return 0;
            return @min(shell.stress.range_rings, diagnostics.needed.get(.max_elements) -| @as(u32, @intCast(Ui.limits.max_elements)));
        }

        /// AIS's triangle turned to the heading where transforms are drawn;
        /// otherwise an eight-way glyph: a hull and its bow, or an arrow in
        /// cells, on a fill of its own.
        fn marker(ui: *Ui, shell: *const Shell, look: Look, listed: *const Vessel) void {
            const eighth = eighthOf(listed.heading);
            if (in_cells) {
                const arrow_colors = cellMarkerColors(shell.colors, listed);
                ui.open(.{ .decoration = .{ .background = arrow_colors.fill } });
                ui.text(eighth_arrows[eighth], withoutWrap(shell.style(.body, arrow_colors.arrow)));
                ui.close();
                return;
            }
            const color = markerColor(shell.colors, listed);
            if (look.transforms) {
                const effects: Ui.Effects = .{ .transform = .{ .rotation = rotationOf(listed.heading) } };
                ui.open(.{
                    .effects = &effects,
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(vessel_marker_side), .height = .fixed(vessel_marker_side) }, .child_alignment = .{ .x = .center } },
                });
                for (1..vessel_marker_side / 2 + 1) |row| {
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(@floatFromInt(row * 2)), .height = .fixed(2) } }, .decoration = .{ .background = color } });
                }
                ui.close();
                return;
            }
            const hull = vessel_marker_side - 2;
            const bow_side = 5;
            const bow = eighth_directions[eighth];
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(hull), .height = .fixed(hull) } }, .decoration = .{ .background = color, .corner_radius = .all(hull / 2) } });
            ui.box(.{
                .floating = .{ .attach_point = .center, .anchor = .center, .offset = .{ bow[0] * hull * 0.6, bow[1] * hull * 0.6 }, .capture = false },
                .layout = .{ .sizing = .{ .width = .fixed(bow_side), .height = .fixed(bow_side) } },
                .decoration = .{ .background = color, .corner_radius = .all(1) },
            });
            ui.close();
        }

        fn zoomButtons(ui: *Ui, shell: *const Shell) void {
            ui.open(.{
                .floating = .{ .anchor = .top_right, .attach_point = .top_right, .offset = .{ -12, 12 }, .z = overlay_layer, .clip = .target },
                .layout = .{ .direction = .top_to_bottom, .child_gap = 6 },
            });
            defer ui.close();
            _ = shell.widgets.button(ui, zoom_in_id, "+", .{ .width = .fixed(34), .variant = .secondary });
            _ = shell.widgets.button(ui, zoom_out_id, "-", .{ .width = .fixed(34), .variant = .secondary });
        }

        /// A label on a plate at `at`, from the map's top-left, when it fits
        /// inside the map; false, with nothing declared, when it does not.
        fn plate(ui: *Ui, shell: *const Shell, map_rect: zui.Rect, at: [2]f32, content: []const u8, corners: zui.CornerShape, strong: bool) bool {
            const style = withoutWrap(shell.style(if (strong) .caption else .tiny, shell.colors.get(.on_surface)));
            const padding: [2]f32 = if (in_cells) .{ 0, 0 } else .{ 4, 1 };
            const size = ui.measureText(content, style);
            const width = size[0] + 2 * padding[0];
            const height = size[1] + 2 * padding[1];
            if (at[0] < 0 or at[1] < 0 or at[0] + width > map_rect.width or at[1] + height > map_rect.height) return false;
            ui.open(.{
                .floating = .{ .offset = at, .z = 3, .capture = false, .clip = .target },
                .layout = .{ .padding = .symmetric(padding[0], padding[1]) },
                .decoration = .{ .background = shell.colors.get(.surface), .corner_radius = .all(if (in_cells) 0 else 3), .corner_shape = corners },
            });
            ui.text(content, style);
            ui.close();
            return true;
        }

        /// A caption, then whatever the caller declares at the row's end,
        /// then `ui.close()`.
        fn panelRow(ui: *Ui, shell: *const Shell, name: []const u8) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 6, .child_alignment = .{ .y = .center } } });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
            shell.label(ui, .caption, name);
            ui.close();
        }

        /// A caption, then whatever the caller declares beside it, then
        /// `ui.close()`.
        fn legendRow(ui: *Ui, shell: *const Shell, name: []const u8) void {
            ui.open(.{ .layout = .{ .child_gap = 6, .child_alignment = .{ .y = .center } } });
            legendLabel(ui, shell, name);
        }

        fn legendLabel(ui: *Ui, shell: *const Shell, content: []const u8) void {
            shell.labelColored(ui, .caption, shell.colors.get(.on_surface), content);
        }

        fn pointerOn(ui: *const Ui, map_rect: zui.Rect) ?[2]f32 {
            const pointer = ui.primaryPointer() orelse return null;
            return .{ pointer.position[0] - map_rect.x, pointer.position[1] - map_rect.y };
        }

        fn placeBox(ui: *Ui, at: zui.Rect, decoration: Ui.Decoration, effects: ?*const Ui.Effects, z: i16) void {
            ui.box(.{
                .floating = .{ .offset = .{ at.x, at.y }, .z = z, .capture = false, .clip = .target },
                .layout = .{ .sizing = .{ .width = .fixed(@max(at.width, 0)), .height = .fixed(@max(at.height, 0)) } },
                .decoration = decoration,
                .effects = effects,
            });
        }

        /// A berth on the map, from its top-left: its length along the quay,
        /// across the quay's line, so a vessel alongside lies inside it.
        fn berthRect(camera: Camera, map_rect: zui.Rect, plan: port.BerthPlan) zui.Rect {
            const local = camera.toLocal(map_rect, worldOf(plan.centre_decimetres));
            const height = @max(berth_reach_metres * camera.zoom, berth_least_height);
            const width = @max(@as(f32, @floatFromInt(plan.length_metres)) * camera.zoom, 2);
            return .{ .x = local[0] - width / 2, .y = local[1] - height / 2, .width = width, .height = height };
        }

        fn cellSize() [2]f32 {
            return switch (comptime zui_glyphs.placementOf(kit.Renderer)) {
                .cells => |cell| cell,
                else => .{ 8, 16 },
            };
        }

        fn withoutWrap(style: Ui.TextStyle) Ui.TextStyle {
            var single = style;
            single.wrap = .none;
            return single;
        }

        fn widestOf(ui: *Ui, widgets: kit.Widgets, candidates: []const []const u8) []const u8 {
            const value_style = widgets.style(ui, .readout, .idle).text;
            var widest = candidates[0];
            var widest_width = ui.measureText(widest, value_style)[0];
            for (candidates[1..]) |candidate| {
                const width = ui.measureText(candidate, value_style)[0];
                if (width > widest_width) {
                    widest = candidate;
                    widest_width = width;
                }
            }
            return widest;
        }

        const Clock = struct { hour: u32, minute: u32 };

        fn clockOf(seconds_of_day: u32, units: kit.Units) Clock {
            const shown = switch (units.clock) {
                .port_time => seconds_of_day,
                .utc => seconds_of_day + seconds_per_day - port_time_ahead_of_utc,
            } % seconds_per_day;
            return .{ .hour = shown / std.time.s_per_hour, .minute = shown / std.time.s_per_min % 60 };
        }

        fn speedUnit(units: kit.Units) []const u8 {
            return if (units.speed == .knots) "kn" else "km/h";
        }

        fn speedIn(units: kit.Units, knots: f32) f32 {
            return if (units.speed == .knots) knots else knots * 1.852;
        }

        fn depthUnit(units: kit.Units) []const u8 {
            return if (units.depth == .metres) "m" else "ft";
        }

        fn depthIn(units: kit.Units, metres: f32) f32 {
            return if (units.depth == .metres) metres else metres / 0.3048;
        }

        const SafeBand = struct { open: bool, share: f32 };

        /// The share of the channel's width a vessel of `draft_decimetres`
        /// may use now: all of it with water to spare, narrowing as the tide
        /// falls, and none without water.
        fn safeBand(snapshot: *const Snapshot, draft_decimetres: u16) SafeBand {
            if (!snapshot.hasWater(draft_decimetres, snapshot.now)) return .{ .open = false, .share = 0 };
            const depth: i64 = @as(i64, port.channel_depth_decimetres) * 100 + snapshot.tide_millimetres;
            const spare = depth - @as(i64, snapshot.rules.requiredDepthDecimetres(draft_decimetres)) * 100;
            return .{ .open = true, .share = std.math.clamp(@as(f32, @floatFromInt(spare)) / full_band_margin_millimetres, 0.15, 1) };
        }

        fn holdable(listed: *const Vessel) bool {
            return listed.phase == .cleared and !listed.pilot_aboard;
        }

        fn holdReason(messages: *Messages, listed: *const Vessel) []const u8 {
            if (listed.phase == .cleared) return messages.text(.harbour_map_hold_reason_pilot_aboard, .{});
            if (listed.phase.isPlanned()) return messages.text(.harbour_map_hold_reason_not_cleared, .{});
            return messages.text(.harbour_map_hold_reason_past_approach, .{});
        }

        fn inTrouble(listed: *const Vessel) bool {
            return listed.damaged or (listed.phase == .berthing and listed.closing_speed_millimetres_per_second > trouble_closing_millimetres_per_second);
        }

        fn markerColor(colors: kit.Colors, listed: *const Vessel) zui.Color {
            return switch (listed.phase) {
                .announced, .requested, .accepted, .queued => colors.get(.warning),
                .cleared, .berthing => colors.get(.accent),
                .working => colors.get(.success),
                .departing, .departed => colors.get(.outline),
            };
        }

        const CellMarkerColors = struct { fill: zui.Color, arrow: zui.Color };

        fn cellMarkerColors(colors: kit.Colors, listed: *const Vessel) CellMarkerColors {
            return switch (listed.phase) {
                .announced, .requested, .accepted, .queued => .{ .fill = colors.get(.warning), .arrow = colors.get(.on_warning) },
                .cleared, .berthing => .{ .fill = colors.get(.accent), .arrow = colors.get(.on_accent) },
                .working => .{ .fill = colors.get(.success), .arrow = colors.get(.on_success) },
                .departing, .departed => .{ .fill = colors.get(.secondary_container), .arrow = colors.get(.on_secondary_container) },
            };
        }

        fn mostLegibleOn(background: zui.Color, candidates: []const zui.Color) zui.Color {
            var best = candidates[0];
            for (candidates[1..]) |candidate| {
                if (zui_design.Contrast.of(candidate, background).ratio > zui_design.Contrast.of(best, background).ratio) best = candidate;
            }
            return best;
        }

        fn kindName(messages: *const Messages, kind: port.Kind) []const u8 {
            return switch (kind) {
                inline else => |named| messages_module.plainText(messages, @field(Messages.Key, "vessels_kind_" ++ @tagName(named))),
            };
        }

        fn kindNoun(messages: *const Messages, kind: port.Kind) []const u8 {
            return switch (kind) {
                inline else => |named| messages_module.plainText(messages, @field(Messages.Key, "harbour_map_noun_" ++ @tagName(named))),
            };
        }

        const phase_keys = [_]Messages.Key{ .harbour_map_phase_announced, .harbour_map_phase_requested, .harbour_map_phase_accepted, .harbour_map_phase_approach_queue, .harbour_map_phase_at_anchor, .harbour_map_phase_approach, .harbour_map_phase_awaiting_pilot, .harbour_map_phase_awaiting_water, .harbour_map_phase_berthing, .harbour_map_phase_working_cargo, .harbour_map_phase_departing, .harbour_map_phase_departed };

        fn wordsOf(comptime count: usize, messages: *const Messages, keys: *const [count]Messages.Key) [count][]const u8 {
            var words: [count][]const u8 = undefined;
            for (&words, keys) |*word, key| word.* = messages_module.plainText(messages, key);
            return words;
        }

        fn longerOf(first: []const u8, second: []const u8) []const u8 {
            return if (second.len > first.len) second else first;
        }

        fn phaseWord(messages: *const Messages, listed: *const Vessel) []const u8 {
            const key = switch (listed.phase) {
                .announced => phase_keys[0],
                .requested => phase_keys[1],
                .accepted => phase_keys[2],
                .queued => if (listed.motion == .anchored) phase_keys[4] else phase_keys[3],
                .cleared => switch (listed.motion) {
                    .waiting_for_pilot => phase_keys[6],
                    .waiting_for_water => phase_keys[7],
                    else => phase_keys[5],
                },
                .berthing => phase_keys[8],
                .working => phase_keys[9],
                .departing => phase_keys[10],
                .departed => phase_keys[11],
            };
            return messages_module.plainText(messages, key);
        }

        /// "MV Aster Meridian, container ship, approaching berth 3".
        fn describe(messages: *Messages, listed: *const Vessel) []const u8 {
            const doing = messages_module.plainText(messages, switch (listed.phase) {
                .announced, .requested, .accepted => Messages.Key.harbour_map_doing_inbound,
                .queued => if (listed.motion == .anchored) .harbour_map_doing_anchored_queued else .harbour_map_doing_queued,
                .cleared => switch (listed.motion) {
                    .waiting_for_pilot => .harbour_map_doing_waiting_for_pilot,
                    .waiting_for_water => .harbour_map_doing_waiting_for_water,
                    else => .harbour_map_doing_approaching,
                },
                .berthing => .harbour_map_doing_berthing,
                .working => .harbour_map_doing_working,
                .departing, .departed => .harbour_map_doing_departing,
            });
            const names_berth = switch (listed.phase) {
                .announced, .requested, .accepted, .departing, .departed => false,
                else => listed.berth != null,
            };
            var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
            const vessel = messages_module.textOf(listed.name, &name_bytes);
            const kind = kindNoun(messages, listed.kind);
            if (!names_berth) return messages.text(.harbour_map_describe, .{ .vessel = vessel, .kind = kind, .doing = doing });
            return messages.text(.harbour_map_describe_berth, .{ .vessel = vessel, .kind = kind, .doing = doing, .berth = @as(u32, listed.berth.?) + 1 });
        }
    };
}
