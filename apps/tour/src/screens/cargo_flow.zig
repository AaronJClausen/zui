const std = @import("std");
const zui = @import("zui");
const zui_widgets_views = @import("zui_widgets_views");
const port_feed = @import("../port_feed.zig");
const messages_module = @import("../messages.zig");
const Messages = messages_module.Messages;
const port = port_feed.port;
const Clock = @import("dashboard.zig").Clock;
const cargo_flow_file = @This();

/// The graph's nodes: the berths, the cranes and the yard's blocks in
/// order, then the reefer stack, the gate, rail and trucks.
pub const node_count = port.berth_count + port.crane_count + port.yard_block_count + 4;
pub const reefer_node = port.berth_count + port.crane_count + port.yard_block_count;
pub const gate_node = reefer_node + 1;
pub const rail_node = reefer_node + 2;
pub const trucks_node = reefer_node + 3;
const most_edges = port.crane_count * 2 + port.yard_block_count * 2 + 2;
const least_curve_reach = 40;
const curve_segment_length = 8;
const most_curve_segments = 32;
/// How far an edge's label reaches from the middle of its edge.
const edge_label_reach: [2]f32 = .{ 22, 10 };
const side_width = 270;
const extent: zui.Rect = .{ .x = -10, .y = -10, .width = 1060, .height = 650 };

/// A berth's, a crane's or a yard block's node in the graph.
pub fn berthNode(berth: usize) usize {
    return berth;
}

pub fn craneNode(crane: usize) usize {
    return port.berth_count + crane;
}

pub fn yardNode(block: usize) usize {
    return port.berth_count + port.crane_count + block;
}

const ids = zui.ids(.{
    "cargo_flow.canvas",
    "cargo_flow.graph",
    "cargo_flow.side",
    "cargo_flow.quay",
    "cargo_flow.road",
    "cargo_flow.rail",
    "cargo_flow.assign",
    "cargo_flow.rate",
    "cargo_flow.toasts",
});

/// The `nodeGraph` of the terminal.
pub const graph_id = ids.@"cargo_flow.graph";
/// The side panel's readouts of boxes an hour: off the quay, out by road
/// and out by rail.
pub const flow_readout_ids = [_]zui.Id{ ids.@"cargo_flow.quay", ids.@"cargo_flow.road", ids.@"cargo_flow.rail" };
/// The dropdown that reassigns the selected crane to a berth.
pub const assign_id = ids.@"cargo_flow.assign";
pub const toasts_id = ids.@"cargo_flow.toasts";

/// The graph's node at `index`, as the node graph names it.
pub fn nodeId(index: usize) zui.Id {
    return graph_id.indexedChild("node", index);
}

/// The amber glow behind a jammed node.
pub fn glowId(index: usize) zui.Id {
    return .indexed("cargo_flow.glow", index);
}

/// An edge's label of its boxes an hour.
pub fn edgeLabelId(index: usize) zui.Id {
    return .indexed("cargo_flow.edge", index);
}

const berth_title_capacity = Messages.capacity(.cargo_flow_berth_title);
const crane_title_capacity = Messages.capacity(.cargo_flow_crane_title);
const yard_title_capacity = Messages.capacity(.cargo_flow_yard_title);
const title_capacity = @max(berth_title_capacity, @max(crane_title_capacity, yard_title_capacity));

/// The labels of the graph's ports, in the order the nodes take slices of them.
const PortLabels = [9][]const u8;
const berth_names = names: {
    var names: [port.berth_count][]const u8 = undefined;
    for (&names, port.berth_plans) |*name, plan| name.* = plan.name;
    break :names names;
};

fn homeOf(index: usize) [2]f32 {
    if (index < port.berth_count) return .{ 0, 10 + @as(f32, @floatFromInt(index)) * 104 };
    if (index < yardNode(0)) return .{ 200, 10 + @as(f32, @floatFromInt(index - port.berth_count)) * 78 };
    if (index < reefer_node) return .{ 450, 10 + @as(f32, @floatFromInt(index - yardNode(0))) * 120 };
    return switch (index) {
        reefer_node => .{ 450, 500 },
        gate_node => .{ 680, 230 },
        rail_node => .{ 890, 90 },
        else => .{ 890, 360 },
    };
}

fn nodeWidth(index: usize) f32 {
    if (index < port.berth_count or (index >= yardNode(0) and index <= gate_node)) return 140;
    if (index < yardNode(0)) return 190;
    return 130;
}

fn initialNodes() [node_count]zui_widgets_views.GraphNode {
    var nodes: [node_count]zui_widgets_views.GraphNode = undefined;
    for (&nodes, 0..) |*node, index| node.* = .{ .title = "", .top_left = homeOf(index), .width = nodeWidth(index) };
    return nodes;
}

/// What the port has counted of its boxes since the run began: the
/// cranes' moves, and what each part of the yard sent on.
const Counts = struct {
    crane_moves: [port.crane_count]u32 = @splat(0),
    yard_to_gate: [port.yard_block_count]u32 = @splat(0),
    yard_to_rail: [port.yard_block_count]u32 = @splat(0),
    reefers_to_gate: u32 = 0,

    fn of(snapshot: *const port_feed.Snapshot) Counts {
        var counts: Counts = .{ .crane_moves = snapshot.crane_moves, .reefers_to_gate = snapshot.yard[port.reefer_yard_part].to_gate };
        for (snapshot.yard[0..port.yard_block_count], &counts.yard_to_gate, &counts.yard_to_rail) |block, *to_gate, *to_rail| {
            to_gate.* = block.to_gate;
            to_rail.* = block.to_rail;
        }
        return counts;
    }
};

/// The port's counts, a sample a minute over the last half hour, from
/// which each edge's boxes an hour are read.
const FlowHistory = struct {
    const samples = 31;

    run: u32 = 0,
    minutes: [samples]u32 = undefined,
    counts: [samples]Counts = undefined,
    newest: usize = samples - 1,
    count: usize = 0,

    fn sample(history: *FlowHistory, snapshot: *const port_feed.Snapshot) void {
        if (snapshot.run != history.run) history.* = .{ .run = snapshot.run };
        const minute = snapshot.now / 60;
        if (history.count != 0 and history.minutes[history.newest] == minute) return;
        history.newest = (history.newest + 1) % samples;
        history.minutes[history.newest] = minute;
        history.counts[history.newest] = .of(snapshot);
        history.count = @min(history.count + 1, samples);
    }

    /// Each count's growth an hour over what the samples span.
    fn perHour(history: *const FlowHistory) Counts {
        if (history.count < 2) return .{};
        const oldest = (history.newest + samples + 1 - history.count) % samples;
        const minutes = @max(1, history.minutes[history.newest] - history.minutes[oldest]);
        const newest_counts = history.counts[history.newest];
        const oldest_counts = history.counts[oldest];
        var rates: Counts = .{ .reefers_to_gate = rateOver(newest_counts.reefers_to_gate, oldest_counts.reefers_to_gate, minutes) };
        for (&rates.crane_moves, newest_counts.crane_moves, oldest_counts.crane_moves) |*rate, newest, oldest_count| rate.* = rateOver(newest, oldest_count, minutes);
        for (&rates.yard_to_gate, newest_counts.yard_to_gate, oldest_counts.yard_to_gate) |*rate, newest, oldest_count| rate.* = rateOver(newest, oldest_count, minutes);
        for (&rates.yard_to_rail, newest_counts.yard_to_rail, oldest_counts.yard_to_rail) |*rate, newest, oldest_count| rate.* = rateOver(newest, oldest_count, minutes);
        return rates;
    }

    fn rateOver(newest: u32, oldest: u32, minutes: u32) u32 {
        return (newest -| oldest) * 60 / minutes;
    }
};

/// Why a node is jammed.
pub const Jam = enum {
    gate_shut,
    berth_closed,
    held_by_customs,
    waiting_for_release,
    shift_paused,
    breaker_open,
    shed_by_grid,
    slowed_by_grid,
    deferred_by_grid,
    warming,

    fn message(jam: Jam, messages: *Messages) []const u8 {
        return switch (jam) {
            .gate_shut => messages.text(.cargo_flow_jam_gate_shut, .{}),
            .berth_closed => messages.text(.cargo_flow_jam_berth_closed, .{}),
            .held_by_customs => messages.text(.cargo_flow_jam_held_by_customs, .{}),
            .waiting_for_release => messages.text(.cargo_flow_jam_waiting_for_release, .{}),
            .shift_paused => messages.text(.cargo_flow_jam_shift_paused, .{}),
            .breaker_open => messages.text(.cargo_flow_jam_breaker_open, .{}),
            .shed_by_grid => messages.text(.cargo_flow_jam_shed_by_grid, .{}),
            .slowed_by_grid => messages.text(.cargo_flow_jam_slowed_by_grid, .{}),
            .deferred_by_grid => messages.text(.cargo_flow_jam_deferred_by_grid, .{}),
            .warming => messages.text(.cargo_flow_jam_warming, .{}),
        };
    }
};

/// What flows where, in boxes an hour, and what is jammed, from the
/// port's cranes, berths and yard over the last half hour.
pub const Flows = struct {
    crane_rates: [port.crane_count]u32 = @splat(0),
    /// Where each crane's boxes go: a yard block's node or the reefer stack's.
    crane_targets: [port.crane_count]usize = @splat(0),
    yard_in: [port.yard_block_count]u32 = @splat(0),
    reefer_in: u32 = 0,
    yard_to_gate: [port.yard_block_count]u32 = @splat(0),
    yard_to_rail: [port.yard_block_count]u32 = @splat(0),
    reefers_to_gate: u32 = 0,
    gate_open: bool = true,
    road: u32 = 0,
    rail: u32 = 0,
    quay: u32 = 0,
    jams: [node_count]?Jam = @splat(null),

    fn of(snapshot: *const port_feed.Snapshot, history: *const FlowHistory) Flows {
        const rates = history.perHour();
        var flows: Flows = .{ .gate_open = snapshot.gateOpen(), .yard_to_gate = rates.yard_to_gate, .yard_to_rail = rates.yard_to_rail, .reefers_to_gate = rates.reefers_to_gate };
        for (snapshot.crane_berths, rates.crane_moves, 0..) |berth, rate, crane| {
            flows.crane_rates[crane] = rate;
            flows.quay += rate;
            const vessel = snapshot.vesselBySerial(snapshot.berths[berth].occupant);
            const to_reefers = if (vessel) |alongside| alongside.kind == .reefer else false;
            if (to_reefers) {
                flows.crane_targets[crane] = reefer_node;
                flows.reefer_in += rate;
            } else {
                const block = port.yardBlockOfCrane(crane);
                flows.crane_targets[crane] = yardNode(block);
                flows.yard_in[block] += rate;
            }
            flows.jams[craneNode(crane)] = craneJam(snapshot, crane, berth);
        }
        flows.road = flows.reefers_to_gate;
        for (flows.yard_to_gate, flows.yard_to_rail) |to_gate, to_rail| {
            flows.road += to_gate;
            flows.rail += to_rail;
        }
        for (0..port.berth_count) |berth| flows.jams[berthNode(berth)] = berthJam(snapshot, berth);
        flows.jams[reefer_node] = reeferJam(snapshot);
        var into_yard: u32 = flows.reefer_in;
        for (flows.yard_in) |inflow| into_yard += inflow;
        if (!flows.gate_open and into_yard != 0) flows.jams[gate_node] = .gate_shut;
        return flows;
    }

    fn berthJam(snapshot: *const port_feed.Snapshot, berth: usize) ?Jam {
        if (snapshot.berths[berth].closed_until > snapshot.now) return .berth_closed;
        const vessel = snapshot.vesselBySerial(snapshot.berths[berth].occupant) orelse return null;
        if (vessel.phase != .working) return null;
        if (vessel.discharged >= vessel.moves) return if (vessel.customs_holds != 0) .held_by_customs else null;
        if (vessel.discharged >= vessel.released) return .waiting_for_release;
        return null;
    }

    fn craneJam(snapshot: *const port_feed.Snapshot, crane: usize, berth: u8) ?Jam {
        const vessel = snapshot.vesselBySerial(snapshot.berths[berth].occupant) orelse return null;
        if (vessel.phase != .working or vessel.discharged >= vessel.released) return null;
        if (snapshot.crane_shift_paused) return .shift_paused;
        if (snapshot.grid.breaker_open_until > snapshot.now) return .breaker_open;
        if (snapshot.grid.craneShed(crane)) return .shed_by_grid;
        if (snapshot.grid.cranes_throttled) return .slowed_by_grid;
        return null;
    }

    fn reeferJam(snapshot: *const port_feed.Snapshot) ?Jam {
        for (snapshot.reefers) |stack| {
            if (stack.deferred_until > snapshot.now) return .deferred_by_grid;
            if (stack.temperature_decidegrees > stack.set_point_decidegrees + @divTrunc(snapshot.rules.deferral_warming_limit_decidegrees, 2)) return .warming;
        }
        return null;
    }
};

const Edge = struct { from: usize, from_port: usize, to: usize, to_port: usize, rate: u32 };

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const views_of = kit.zui_widgets_views.of;
    return struct {
        /// Where cargo moves right now, quay to yard to gate: a node graph
        /// of the berths, the cranes, the yard's blocks, the reefer stack,
        /// the gate, rail and trucks, each edge as thick as its boxes an
        /// hour and labelled with them, a jammed node glowing amber.
        /// Dragging a crane onto another berth reassigns it in the port.
        pub const CargoFlow = struct {
            /// The page's ids and its graph's nodes, for a test that
            /// reaches into Cargo flow.
            pub const parts = cargo_flow_file;

            nodes: [node_count]zui_widgets_views.GraphNode = initialNodes(),
            title_bytes: [node_count][title_capacity]u8 = undefined,
            port_labels: PortLabels = undefined,
            view: zui_widgets_views.GraphView = .{},
            fitted_canvas_size: [2]f32 = .{ 0, 0 },
            /// The crane a pointer is dragging, to reassign where it drops.
            dragging_crane: ?usize = null,
            history: FlowHistory = .{},
            assign_choice: usize = 0,
            toast_storage: [4]kit.zui_widgets.ToastEntry = undefined,
            toasts: kit.zui_widgets.ToastQueue = undefined,

            pub fn init(page: *CargoFlow) void {
                page.toasts = .init(&page.toast_storage);
            }

            pub fn declare(page: *CargoFlow, ui: *Ui, shell: *const Shell) void {
                page.relabelNodes(shell.messages);
                const snapshot = shell.port.snapshot;
                page.history.sample(snapshot);
                const flows: Flows = .of(snapshot, &page.history);
                page.dropDraggedCrane(ui, shell);
                for (&page.nodes, 0..) |*node, index| {
                    if (!ui.pressed(nodeId(index))) node.top_left = homeOf(index);
                }
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                page.canvas(ui, shell, snapshot, &flows);
                page.sidePanel(ui, shell, snapshot, &flows);
                _ = shell.widgets.toasts(ui, toasts_id, &page.toasts);
            }

            /// Keeps the cranes' history while another page is shown.
            pub fn afterFrame(page: *CargoFlow, _: *const Ui, shell: *const Shell) void {
                page.history.sample(shell.port.snapshot);
            }

            fn relabelNodes(page: *CargoFlow, messages: *Messages) void {
                page.port_labels = .{
                    messages.text(.cargo_flow_port_cargo, .{}),
                    messages.text(.cargo_flow_port_ship, .{}),
                    messages.text(.cargo_flow_port_boxes, .{}),
                    messages.text(.cargo_flow_port_quay, .{}),
                    messages.text(.cargo_flow_port_gate, .{}),
                    messages.text(.cargo_flow_port_rail, .{}),
                    messages.text(.cargo_flow_port_yard, .{}),
                    messages.text(.cargo_flow_port_reefers, .{}),
                    messages.text(.cargo_flow_port_out, .{}),
                };
                const labels = &page.port_labels;
                for (&page.nodes, &page.title_bytes, 0..) |*node, *title_bytes, index| {
                    if (index < port.berth_count) {
                        node.title = messages.textInto(.cargo_flow_berth_title, .{ .berth = berth_names[index] }, title_bytes[0..berth_title_capacity]);
                        node.outputs = labels[0..1];
                    } else if (index < yardNode(0)) {
                        node.title = messages.textInto(.cargo_flow_crane_title, .{ .number = @as(u32, @intCast(index - port.berth_count + 1)) }, title_bytes[0..crane_title_capacity]);
                        node.inputs = labels[1..2];
                        node.outputs = labels[2..3];
                    } else if (index < reefer_node) {
                        node.title = messages.textInto(.cargo_flow_yard_title, .{ .block = port.yard_block_names[index - yardNode(0)] }, title_bytes[0..yard_title_capacity]);
                        node.inputs = labels[3..4];
                        node.outputs = labels[4..6];
                    } else switch (index) {
                        reefer_node => {
                            node.title = messages.text(.cargo_flow_node_reefer_stack, .{});
                            node.inputs = labels[3..4];
                            node.outputs = labels[4..5];
                        },
                        gate_node => {
                            node.title = messages.text(.cargo_flow_node_gate, .{});
                            node.inputs = labels[6..8];
                            node.outputs = labels[8..9];
                        },
                        rail_node => {
                            node.title = messages.text(.cargo_flow_node_rail, .{});
                            node.inputs = labels[6..7];
                        },
                        else => {
                            node.title = messages.text(.cargo_flow_node_trucks, .{});
                            node.inputs = labels[4..5];
                        },
                    }
                }
            }

            fn dropDraggedCrane(page: *CargoFlow, ui: *Ui, shell: *const Shell) void {
                const crane = page.dragging_crane orelse return;
                if (ui.pressed(nodeId(craneNode(crane)))) return;
                page.dragging_crane = null;
                const look = shell.widgets.style(ui, .node_graph_node, .idle);
                const dropped = page.nodes[craneNode(crane)];
                const centre: [2]f32 = .{ dropped.top_left[0] + dropped.width / 2, dropped.top_left[1] + heightWith(look, dropped) / 2 };
                for (0..port.berth_count) |berth| {
                    const target = page.nodes[berthNode(berth)];
                    const inside = centre[0] >= target.top_left[0] and centre[0] <= target.top_left[0] + target.width and centre[1] >= target.top_left[1] and centre[1] <= target.top_left[1] + heightWith(look, target);
                    if (inside) return page.assign(shell, crane, berth);
                }
            }

            fn assign(page: *CargoFlow, shell: *const Shell, crane: usize, berth: usize) void {
                if (shell.port.snapshot.crane_berths[crane] == berth) return;
                if (!shell.port.submit(.{ .assign_crane = .{ .crane = @intCast(crane), .berth = @intCast(berth) } })) {
                    _ = page.toasts.push(.{ .tone = .danger, .message = shell.message(.cargo_flow_port_busy, .{}) });
                    return;
                }
                _ = page.toasts.push(.{ .tone = .success, .message = shell.message(.cargo_flow_crane_assigned, .{ .crane = page.nodes[craneNode(crane)].title, .berth = berth_names[berth] }) });
            }

            fn canvas(page: *CargoFlow, ui: *Ui, shell: *const Shell, snapshot: *const port_feed.Snapshot, flows: *const Flows) void {
                const views = views_of(shell.widgets);
                ui.open(.{ .id = ids.@"cargo_flow.canvas", .layout = .{ .sizing = .grow_both }, .clip = .both });
                defer ui.close();
                if (!std.meta.eql(page.view.canvas_size, page.fitted_canvas_size)) {
                    page.view.fit(extent);
                    page.fitted_canvas_size = page.view.canvas_size;
                }
                _ = views.nodeGraph(ui, graph_id, .{ .nodes = &page.nodes }, &page.view, .{ .label = shell.message(.cargo_flow_title, .{}) });
                for (0..port.crane_count) |crane| {
                    if (ui.pressed(nodeId(craneNode(crane)))) page.dragging_crane = crane;
                }
                const look = shell.widgets.style(ui, .node_graph_node, .idle);
                for (flows.jams, 0..) |jam, index| if (jam != null) page.drawGlow(ui, shell, index, look);
                var edges: [most_edges]Edge = undefined;
                const edge_count = edgesOf(snapshot, flows, &edges);
                for (edges[0..edge_count], 0..) |flow, index| page.drawEdge(ui, shell, index, flow, look);
            }

            fn drawGlow(page: *const CargoFlow, ui: *Ui, shell: *const Shell, index: usize, look: anytype) void {
                const node = page.nodes[index];
                const zoom = page.view.zoom;
                const at = onCanvas(&page.view, node.top_left);
                const halo = 6 * zoom;
                const warning = shell.colors.get(.warning);
                var fill = warning;
                fill.a = 90;
                const shown = withinCanvas(page.view.canvas_size, .{ at[0] - halo, at[1] - halo }, .{ node.width * zoom + 2 * halo, heightWith(look, node) * zoom + 2 * halo }) orelse return;
                ui.box(.{
                    .id = glowId(index),
                    .floating = .{ .attach_to = .parent, .offset = shown.offset, .z = 0, .capture = false },
                    .layout = .{ .sizing = .{ .width = .fixed(shown.size[0]), .height = .fixed(shown.size[1]) } },
                    .decoration = .{ .background = fill, .border = .{ .color = warning, .widths = .all(2) }, .corner_radius = .all(look.corner_radius.top_left + halo) },
                });
            }

            fn drawEdge(page: *const CargoFlow, ui: *Ui, shell: *const Shell, index: usize, flow: Edge, look: anytype) void {
                const view = &page.view;
                const from = page.nodes[flow.from];
                const to = page.nodes[flow.to];
                const start = onCanvas(view, portAt(look, from, flow.from_port, .output));
                const end = onCanvas(view, portAt(look, to, flow.to_port, .input));
                const touches_selected = if (view.selected) |selected| selected == flow.from or selected == flow.to else false;
                const color = if (touches_selected) shell.colors.get(.accent) else if (flow.rate == 0) shell.colors.get(.outline_muted) else shell.colors.get(.on_surface_accent);
                const thickness = (2 + @min(10, @as(f32, @floatFromInt(flow.rate)) / 8)) * view.zoom;
                const reach = @max(@abs(end[0] - start[0]) / 2, least_curve_reach * view.zoom);
                const points = [4][2]f32{ start, .{ start[0] + reach, start[1] }, .{ end[0] - reach, end[1] }, end };
                const rough_length = distance(points[0], points[1]) + distance(points[1], points[2]) + distance(points[2], points[3]);
                const segments: usize = std.math.clamp(@as(usize, @intFromFloat(@ceil(rough_length / curve_segment_length))), 2, most_curve_segments);
                var previous = start;
                for (1..segments + 1) |segment| {
                    const next = cubic(points, @as(f32, @floatFromInt(segment)) / @as(f32, @floatFromInt(segments)));
                    defer previous = next;
                    const shown = withinCanvas(view.canvas_size, .{ @min(previous[0], next[0]) - thickness / 2, @min(previous[1], next[1]) - thickness / 2 }, .{ @abs(next[0] - previous[0]) + thickness, @abs(next[1] - previous[1]) + thickness }) orelse continue;
                    ui.box(.{
                        .floating = .{ .attach_to = .parent, .offset = shown.offset, .z = 0, .capture = false },
                        .layout = .{ .sizing = .{ .width = .fixed(shown.size[0]), .height = .fixed(shown.size[1]) } },
                        .decoration = .{ .background = color },
                    });
                }
                if (flow.rate == 0) return;
                const middle = cubic(points, 0.5);
                const label_corner: [2]f32 = .{ middle[0] - edge_label_reach[0], middle[1] - edge_label_reach[1] };
                const label_inside = label_corner[0] >= 0 and label_corner[1] >= 0 and label_corner[0] + 2 * edge_label_reach[0] <= view.canvas_size[0] and label_corner[1] + 2 * edge_label_reach[1] <= view.canvas_size[1];
                if (!label_inside) return;
                ui.open(.{
                    .id = edgeLabelId(index),
                    .floating = .{ .attach_to = .parent, .offset = label_corner, .z = 2, .capture = false },
                    .layout = .{ .padding = .symmetric(6, 1) },
                    .decoration = .{ .background = shell.colors.get(.surface_raised), .border = .{ .color = color, .widths = .all(1) }, .corner_radius = .all(8) },
                });
                shell.printColored(ui, .caption, shell.colors.get(.on_surface), "{d}/h", .{flow.rate});
                ui.close();
            }

            fn sidePanel(page: *CargoFlow, ui: *Ui, shell: *const Shell, snapshot: *const port_feed.Snapshot, flows: *const Flows) void {
                const widgets = shell.widgets;
                const colors = shell.colors;
                ui.open(.{ .id = ids.@"cargo_flow.side", .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(side_width), .height = .grow }, .child_gap = 10 }, .scroll = .{} });
                defer ui.close();
                {
                    shell.openCard(ui, shell.message(.cargo_flow_boxes_an_hour, .{}), .{ .width = .grow });
                    defer ui.close();
                    flowRow(ui, shell, flow_readout_ids[0], shell.message(.cargo_flow_off_the_quay, .{}), flows.quay);
                    flowRow(ui, shell, flow_readout_ids[1], if (flows.gate_open) shell.message(.cargo_flow_out_by_road, .{}) else shell.message(.cargo_flow_out_by_road_gate_shut, .{}), flows.road);
                    flowRow(ui, shell, flow_readout_ids[2], shell.message(.cargo_flow_out_by_rail, .{}), flows.rail);
                }
                {
                    shell.openCard(ui, "", .{ .width = .grow });
                    defer ui.close();
                    page.selectedNode(ui, shell, snapshot, flows);
                }
                shell.label(ui, .heading, shell.message(.cargo_flow_jammed, .{}));
                var jammed: usize = 0;
                for (flows.jams, 0..) |jam, index| {
                    const reason = jam orelse continue;
                    shell.labelColored(ui, .caption, colors.get(.on_warning_container), shell.message(.cargo_flow_jam_line, .{ .node = page.nodes[index].title, .reason = reason.message(shell.messages) }));
                    jammed += 1;
                }
                if (jammed == 0) shell.labelColored(ui, .caption, colors.get(.on_surface_muted), shell.message(.cargo_flow_nothing_jammed, .{}));
                widgets.labelWith(ui, shell.message(.cargo_flow_legend, .{}), .{ .role = .caption, .tone = .muted, .wrap = .words });
            }

            fn selectedNode(page: *CargoFlow, ui: *Ui, shell: *const Shell, snapshot: *const port_feed.Snapshot, flows: *const Flows) void {
                const widgets = shell.widgets;
                const selected = page.view.selected orelse {
                    widgets.labelWith(ui, shell.message(.cargo_flow_select_a_node, .{}), .{ .role = .caption, .tone = .muted, .wrap = .words });
                    return;
                };
                shell.label(ui, .heading, page.nodes[selected].title);
                if (selected >= craneNode(0) and selected < yardNode(0)) {
                    const crane = selected - craneNode(0);
                    const berth = snapshot.crane_berths[crane];
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 6, .child_alignment = .{ .y = .center } } });
                    widgets.readout(ui, ids.@"cargo_flow.rate", .{ .widest = "888", .unit = "/h", .label = shell.message(.cargo_flow_moves_an_hour_label, .{}) }, "{d}", .{flows.crane_rates[crane]});
                    shell.label(ui, .caption, shell.message(.cargo_flow_moves_an_hour, .{}));
                    ui.close();
                    widgets.labeledRow(ui, shell.message(.cargo_flow_berth, .{}));
                    page.assign_choice = berth;
                    if (widgets.dropdown(ui, assign_id, &page.assign_choice, &berth_names, .{ .label = shell.message(.cargo_flow_assign_to_berth, .{}) })) page.assign(shell, crane, page.assign_choice);
                    ui.close();
                    return;
                }
                if (selected < port.berth_count) {
                    if (snapshot.vesselBySerial(snapshot.berths[selected].occupant)) |vessel| {
                        var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                        shell.label(ui, .caption, shell.message(.cargo_flow_vessel_moves, .{ .vessel = messages_module.textOf(vessel.name, &name_bytes), .discharged = vessel.discharged, .moves = vessel.moves }));
                    } else shell.label(ui, .caption, shell.message(.cargo_flow_berth_free, .{}));
                } else if (selected >= yardNode(0) and selected < reefer_node) {
                    shell.label(ui, .caption, shell.message(.cargo_flow_boxes_stacked, .{ .count = snapshot.yard[selected - yardNode(0)].boxes }));
                } else if (selected == reefer_node) {
                    shell.label(ui, .caption, shell.message(.cargo_flow_boxes_plugged_in, .{ .count = snapshot.yard[port.reefer_yard_part].boxes }));
                } else if (selected == gate_node) {
                    const rules = snapshot.rules;
                    var opens_bytes: [16]u8 = undefined;
                    var closes_bytes: [16]u8 = undefined;
                    const hours = .{ .opens = messages_module.textOf(Clock.of(rules.gate_opens_at, shell.units), &opens_bytes), .closes = messages_module.textOf(Clock.of(rules.gate_closes_at, shell.units), &closes_bytes) };
                    shell.label(ui, .caption, if (flows.gate_open) shell.message(.cargo_flow_gate_open, hours) else shell.message(.cargo_flow_gate_shut, hours));
                }
                if (flows.jams[selected]) |reason| shell.labelColored(ui, .caption, shell.colors.get(.on_warning_container), reason.message(shell.messages));
            }

            fn flowRow(ui: *Ui, shell: *const Shell, id: zui.Id, name: []const u8, rate: u32) void {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 6, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                shell.label(ui, .caption, name);
                shell.spacer(ui);
                shell.widgets.readout(ui, id, .{ .widest = "8888", .unit = "/h", .overflow = "9999+", .label = name }, "{d}", .{rate});
            }
        };

        fn heightWith(look: anytype, node: zui_widgets_views.GraphNode) f32 {
            const row_height = @max(look.size[1], 1);
            const rows: f32 = @floatFromInt(@max(node.inputs.len, node.outputs.len));
            return look.padding.top + look.padding.bottom + row_height * (1 + rows);
        }

        const Side = enum { input, output };

        fn portAt(look: anytype, node: zui_widgets_views.GraphNode, row: usize, side: Side) [2]f32 {
            const row_height = @max(look.size[1], 1);
            const y = look.padding.top + row_height * (1.5 + @as(f32, @floatFromInt(row)));
            return .{ node.top_left[0] + if (side == .output) node.width else 0, node.top_left[1] + y };
        }
    };
}

const CanvasBox = struct { offset: [2]f32, size: [2]f32 };

/// The part of a box that lies on the canvas; null for none. The overlay's
/// boxes are cut to the canvas here rather than clipped, since each clip
/// costs a renderer a layer and an edge is drawn in dozens of boxes.
fn withinCanvas(canvas: [2]f32, offset: [2]f32, size: [2]f32) ?CanvasBox {
    const left = @max(0, offset[0]);
    const top = @max(0, offset[1]);
    const right = @min(canvas[0], offset[0] + size[0]);
    const bottom = @min(canvas[1], offset[1] + size[1]);
    if (right <= left or bottom <= top) return null;
    return .{ .offset = .{ left, top }, .size = .{ right - left, bottom - top } };
}

fn onCanvas(view: *const zui_widgets_views.GraphView, point: [2]f32) [2]f32 {
    return .{ view.pan[0] + point[0] * view.zoom, view.pan[1] + point[1] * view.zoom };
}

fn distance(from: [2]f32, to: [2]f32) f32 {
    return std.math.hypot(to[0] - from[0], to[1] - from[1]);
}

fn cubic(points: [4][2]f32, t: f32) [2]f32 {
    const u = 1 - t;
    const a = u * u * u;
    const b = 3 * u * u * t;
    const c = 3 * u * t * t;
    const d = t * t * t;
    return .{ a * points[0][0] + b * points[1][0] + c * points[2][0] + d * points[3][0], a * points[0][1] + b * points[1][1] + c * points[2][1] + d * points[3][1] };
}

fn edgesOf(snapshot: *const port_feed.Snapshot, flows: *const Flows, edges: *[most_edges]Edge) usize {
    var count: usize = 0;
    for (snapshot.crane_berths, 0..) |berth, crane| {
        edges[count] = .{ .from = berthNode(berth), .from_port = 0, .to = craneNode(crane), .to_port = 0, .rate = flows.crane_rates[crane] };
        count += 1;
        edges[count] = .{ .from = craneNode(crane), .from_port = 0, .to = flows.crane_targets[crane], .to_port = 0, .rate = flows.crane_rates[crane] };
        count += 1;
    }
    for (flows.yard_to_gate, flows.yard_to_rail, 0..) |to_gate, to_rail, block| {
        edges[count] = .{ .from = yardNode(block), .from_port = 0, .to = gate_node, .to_port = 0, .rate = to_gate };
        count += 1;
        edges[count] = .{ .from = yardNode(block), .from_port = 1, .to = rail_node, .to_port = 0, .rate = to_rail };
        count += 1;
    }
    edges[count] = .{ .from = reefer_node, .from_port = 0, .to = gate_node, .to_port = 1, .rate = flows.reefers_to_gate };
    count += 1;
    edges[count] = .{ .from = gate_node, .from_port = 0, .to = trucks_node, .to_port = 0, .rate = flows.road };
    count += 1;
    return count;
}
