const std = @import("std");
const zui = @import("zui");
const zui_widgets_views = @import("zui_widgets_views");

const ids = zui.ids(.{
    "bridge.log",
    "bridge.log_more",
    "bridge.speed",
    "bridge.fuel",
    "bridge.wind",
    "bridge.cargo",
    "bridge.sonar",
    "bridge.routing",
    "bridge.routing_map",
});

/// What the engine room reports, line after line; a few are warnings and
/// failures.
const log_entries = [_][]const u8{
    "engine room: shaft at 92 rpm, steady",
    "bridge: course 271, speed 18.4 knots",
    "engine room: lube oil pressure 4.1 bar",
    "ballast: tank 3 trimmed by 40 tonnes",
    "engine room: exhaust 412 C on cylinder 5, high",
    "reefer deck: 312 containers at -18 C",
    "radio: weather routing updated",
    "engine room: purifier 2 failed to start, retrying",
    "bridge: radar contact 6 nm off the port bow",
    "engine room: purifier 2 running",
};

const Log = struct {
    lines: usize,

    pub fn count(log: Log) usize {
        return log.lines;
    }

    pub fn line(_: Log, index: usize) []const u8 {
        return log_entries[index % log_entries.len];
    }

    fn levelOf(index: usize, _: []const u8) ?std.log.Level {
        return switch (index % log_entries.len) {
            4 => .warn,
            7 => .err,
            else => .info,
        };
    }
};

const speed_knots = [_]f32{ 17.2, 17.6, 18.1, 18.4, 18.2, 17.9, 18.6, 19.0, 18.8, 18.4, 18.5, 18.4 };
const fuel_tonnes_per_hour = [_]f32{ 4.1, 4.2, 4.4, 4.6, 4.5, 4.3, 4.7, 5.0, 4.9, 4.6, 4.6, 4.5 };
const wind_metres_per_second = [_]f32{ 6, 7, 9, 12, 14, 13, 11, 10, 12, 15, 13, 11 };

const ports = [_][]const u8{ "Lisbon", "Antwerp", "Rotterdam", "Hamburg", "Gdansk" };
const cargo = [_]zui_widgets_views.Series{
    .{ .name = "Containers", .values = &.{ 420, 610, 880, 540, 300 } },
    .{ .name = "Bulk", .values = &.{ 210, 340, 260, 410, 380 } },
    .{ .name = "Reefer", .values = &.{ 90, 120, 160, 140, 60 } },
};

const sonar_seconds = 360;

const routing_edges = [_]zui_widgets_views.GraphEdge{
    .{ .from = .{ .node = 0, .port = 0 }, .to = .{ .node = 1, .port = 0 } },
    .{ .from = .{ .node = 1, .port = 0 }, .to = .{ .node = 2, .port = 0 } },
    .{ .from = .{ .node = 1, .port = 1 }, .to = .{ .node = 3, .port = 0 } },
    .{ .from = .{ .node = 3, .port = 0 }, .to = .{ .node = 2, .port = 1 } },
};

const routing_extent: [2]f32 = .{ 512, 216 };

pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    return struct {
        /// A ship's bridge, built from `zui_widgets_views`: the engine
        /// room's log in a code view that follows its tail, gauges of
        /// speed, fuel and wind as sparklines, the cargo by port in a bar
        /// chart, a sonar recording on a timeline, and the cargo's routing
        /// in a node graph beside its minimap.
        pub const Bridge = struct {
            log: Log = .{ .lines = 100_000 },
            following: bool = true,
            sonar_playhead: f64 = 95,
            routing_nodes: [4]zui_widgets_views.GraphNode = .{
                .{ .title = "Quay", .position = .{ 0, 40 }, .outputs = &.{"Boxes"}, .width = 96 },
                .{ .title = "Customs", .position = .{ 128, 40 }, .inputs = &.{"In"}, .outputs = &.{ "Cleared", "Held" }, .width = 112 },
                .{ .title = "Rail", .position = .{ 416, 0 }, .inputs = &.{ "Cars", "Late" }, .width = 96 },
                .{ .title = "Inspection", .position = .{ 272, 120 }, .inputs = &.{"Boxes"}, .outputs = &.{"Passed"}, .width = 112 },
            },
            routing_view: zui_widgets_views.GraphView = .{},
            fitted_canvas: [2]f32 = .{ 0, 0 },

            pub fn declare(self: *Bridge, ui: *Ui, shell: *const Shell) void {
                const views = zui_widgets_views.of(shell.widgets);
                shell.pageHeading(ui, "BRIDGE", "Views", "The engine room's log following its tail, gauges, cargo by port, a sonar recording and the cargo's routing: views that show data rather than edit it.");
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 20 } });
                defer ui.close();
                self.logAndSonar(ui, shell, views);
                self.gaugesAndRouting(ui, shell, views);
            }

            fn logAndSonar(self: *Bridge, ui: *Ui, shell: *const Shell, views: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow_equal, .height = .grow }, .child_gap = 10 } });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 12, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    widgets.labelWith(ui, "Engine log", .{ .role = .title });
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                    if (widgets.button(ui, ids.@"bridge.log_more", "Log 1,000 more", .{ .variant = .secondary, .size = .small })) self.log.lines += 1000;
                }
                views.codeView(ui, ids.@"bridge.log", self.log, .{ .follow_tail = &self.following, .level = Log.levelOf, .label = "Engine log" });
                shell.print(ui, .caption, "{d} lines, {s}", .{ self.log.lines, if (self.following) "following the latest" else "scrolled back" });
                widgets.labelWith(ui, "Sonar recording", .{ .role = .title });
                _ = views.timeline(ui, ids.@"bridge.sonar", &self.sonar_playhead, .{
                    .duration = sonar_seconds,
                    .markers = &.{ 48, 131, 287 },
                    .ranges = &.{ .{ .start = 60, .end = 110 }, .{ .start = 240, .end = 300 } },
                    .label = "Sonar recording",
                });
                const minutes: u32 = @intFromFloat(@floor(self.sonar_playhead / 60));
                const seconds: u32 = @intFromFloat(@floor(@mod(self.sonar_playhead, 60)));
                shell.print(ui, .caption, "At {d}:{d:0>2} of 6:00; Ctrl and the arrows jump between the marked echoes.", .{ minutes, seconds });
            }

            fn gaugesAndRouting(self: *Bridge, ui: *Ui, shell: *const Shell, views: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow_equal, .height = .grow }, .child_gap = 10 } });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 16 } });
                    defer ui.close();
                    gauge(ui, shell, views, ids.@"bridge.speed", "Speed", "knots", &speed_knots);
                    gauge(ui, shell, views, ids.@"bridge.fuel", "Fuel", "t/h", &fuel_tonnes_per_hour);
                    gauge(ui, shell, views, ids.@"bridge.wind", "Wind", "m/s", &wind_metres_per_second);
                }
                widgets.labelWith(ui, "Cargo by port", .{ .role = .title });
                _ = views.chart(ui, ids.@"bridge.cargo", &cargo, .{ .x_labels = &ports, .label = "Cargo by port, in tonnes", .height = .fixed(180) });
                widgets.labelWith(ui, "Routing", .{ .role = .title });
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                if (!std.meta.eql(self.routing_view.canvas, self.fitted_canvas)) {
                    self.routing_view.fit(.{ .width = routing_extent[0], .height = routing_extent[1] });
                    self.fitted_canvas = self.routing_view.canvas;
                }
                _ = views.nodeGraph(ui, ids.@"bridge.routing", .{ .nodes = &self.routing_nodes, .edges = &routing_edges }, &self.routing_view, .{ .label = "Cargo routing" });
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = 8 } });
                defer ui.close();
                var shown = self.routing_view.visible();
                var blocks: [4]zui.Rect = undefined;
                for (self.routing_nodes, &blocks) |node, *block| block.* = .{ .x = node.position[0], .y = node.position[1], .width = node.width, .height = 96 };
                if (views.minimap(ui, ids.@"bridge.routing_map", .{ .size = routing_extent, .items = &blocks }, &shown, .{ .label = "Routing overview" })) self.routing_view.show(shown);
                widgets.labelWith(ui, "Drag the canvas or a node;", .{ .role = .caption, .tone = .muted });
                widgets.labelWith(ui, "+ and - zoom, 0 resets.", .{ .role = .caption, .tone = .muted });
            }

            fn gauge(ui: *Ui, shell: *const Shell, views: anytype, id: zui.Id, title: []const u8, unit: []const u8, readings: []const f32) void {
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow_equal }, .child_gap = 4 } });
                defer ui.close();
                shell.print(ui, .caption, "{s}: {d:.1} {s}", .{ title, readings[readings.len - 1], unit });
                views.sparkline(ui, id, readings, .{ .label = title, .height = 32 });
            }
        };
    };
}
