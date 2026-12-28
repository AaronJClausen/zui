//! Read-only views of data, drawn through any `zui_widgets.Widgets`.
//!
//! ```zig
//! const views = zui_widgets_views.of(widgets);
//! views.codeView(ui, .of("log"), app.log_lines, .{ .follow_tail = &app.following, .level = App.levelOf });
//! views.sparkline(ui, .of("latency"), app.latency_history[0..], .{ .label = "Latency" });
//! _ = views.chart(ui, .of("revenue"), &app.quarters, .{ .kind = .bar, .x_labels = &.{ "Q1", "Q2", "Q3", "Q4" } });
//! ```

const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const decorationOf = zui_widgets.decorationOf;
const focusShown = zui_widgets.focusShown;
const singleLine = zui_widgets.singleLine;
const centeredText = zui_widgets.centeredText;
const textOnBaseline = zui_widgets.textOnBaseline;
const actionSteps = zui_widgets.actionSteps;
const rowsBefore = zui_widgets.VisibleRows.rowsBefore;
const heightOf = zui_widgets.VisibleRows.heightOf;
const keyboard_scroll_step = zui_widgets.keyboard_scroll_step;
const LineSource = zui_widgets.ItemSource([]const u8, "line");

/// One series of a chart, named in its legend and tooltip.
pub const Series = struct {
    name: []const u8,
    values: []const f32,
};

/// The most series a chart draws; more cannot be told apart by color.
pub const most_series = 6;

pub const ChartKind = enum { bar, line };

/// A span of a timeline, in the playhead's unit.
pub const TimeRange = struct {
    start: f64,
    end: f64,
};

/// One node of a node graph, in the graph's units. Dragging it moves
/// `top_left`.
pub const GraphNode = struct {
    title: []const u8,
    top_left: [2]f32,
    /// Port names on the leading edge, one row each.
    inputs: []const []const u8 = &.{},
    /// Port names on the trailing edge, beside the inputs.
    outputs: []const []const u8 = &.{},
    width: f32 = 160,
};

pub const PortSide = enum { input, output };

/// A node's index, and the port's index among its inputs or outputs.
pub const PortRef = struct {
    node: usize,
    port: usize,
};

/// An edge from one node's output to another's input.
pub const GraphEdge = struct {
    from: PortRef,
    to: PortRef,
};

/// An edge naming a node or port the graph lacks is not drawn.
pub const Graph = struct {
    nodes: []GraphNode,
    edges: []const GraphEdge = &.{},
};

/// A node graph's pan, zoom and selected node, which the graph changes.
pub const GraphView = struct {
    /// Where the graph's origin is drawn, from the canvas's top-left.
    pan: [2]f32 = .{ 0, 0 },
    zoom: f32 = 1,
    selected: ?usize = null,
    /// As last laid out.
    canvas_size: [2]f32 = .{ 0, 0 },

    pub const least_zoom = 0.25;
    pub const greatest_zoom = 4;

    /// The part of the graph in sight, in the graph's units.
    ///
    /// ```zig
    /// var shown = app.graph_view.visible();
    /// if (views.minimap(ui, .of("map"), app.graphExtent(), &shown, .{})) app.graph_view.show(shown);
    /// ```
    pub fn visible(view: GraphView) zui.Rect {
        return .{ .x = -view.pan[0] / view.zoom, .y = -view.pan[1] / view.zoom, .width = view.canvas_size[0] / view.zoom, .height = view.canvas_size[1] / view.zoom };
    }

    /// Pans so the canvas's top-left shows `shown`'s, at the same zoom.
    pub fn show(view: *GraphView, shown: zui.Rect) void {
        view.pan = .{ -shown.x * view.zoom, -shown.y * view.zoom };
    }

    /// Zooms, to at most 1, and pans so `extent` fits the canvas, centered.
    /// Does nothing before the canvas is laid out.
    ///
    /// ```zig
    /// if (!std.meta.eql(app.view.canvas_size, app.fitted_canvas_size)) {
    ///     app.view.fit(.{ .width = 560, .height = 320 });
    ///     app.fitted_canvas_size = app.view.canvas_size;
    /// }
    /// ```
    pub fn fit(view: *GraphView, extent: zui.Rect) void {
        if (view.canvas_size[0] <= 0 or view.canvas_size[1] <= 0 or extent.width <= 0 or extent.height <= 0) return;
        view.zoom = std.math.clamp(@min(view.canvas_size[0] / extent.width, view.canvas_size[1] / extent.height, 1), least_zoom, greatest_zoom);
        view.pan = .{ (view.canvas_size[0] - extent.width * view.zoom) / 2 - extent.x * view.zoom, (view.canvas_size[1] - extent.height * view.zoom) / 2 - extent.y * view.zoom };
    }

    /// Zooms by `factor` about `pivot`, a point of the canvas that stays
    /// where it is, within `least_zoom` and `greatest_zoom`.
    pub fn zoomAbout(view: *GraphView, factor: f32, pivot: [2]f32) void {
        const zoom = std.math.clamp(view.zoom * factor, least_zoom, greatest_zoom);
        const kept = zoom / view.zoom;
        view.pan = .{ pivot[0] - (pivot[0] - view.pan[0]) * kept, pivot[1] - (pivot[1] - view.pan[1]) * kept };
        view.zoom = zoom;
    }
};

/// What a minimap shows: the extent of the content, and what to draw of
/// it, as a graph's nodes or a document's blocks, in the same units.
pub const MinimapContent = struct {
    size: [2]f32,
    items: []const zui.Rect = &.{},
};

/// The views of the module, drawn through `widgets`.
pub fn Views(comptime UiType: type, comptime Skin: type) type {
    return struct {
        const Self = @This();
        pub const Widgets = zui_widgets.Widgets(UiType, Skin);
        pub const Ui = UiType;
        const SkinStyle = Widgets.SkinStyle;

        widgets: Widgets,

        pub const CodeViewOptions = struct {
            line_numbers: bool = true,
            /// In ascending order.
            highlighted_lines: []const usize = &.{},
            /// Tinted, as a debugger's.
            current_line: ?usize = null,
            /// While true the last line stays in sight. Scrolling up sets it
            /// false; End or the "Jump to latest" chip sets it true.
            follow_tail: ?*bool = null,
            /// Drawn as a tag before the line.
            level: ?*const fn (index: usize, line: []const u8) ?std.log.Level = null,
            label: []const u8 = "",
            width: zui.Sizing = .grow,
            height: zui.Sizing = .grow,
        };

        const CodeViewState = struct {
            offset_last_frame: f32,
            /// The widest line seen, so that neither the bar's room nor the way
            /// sideways changes as wide lines scroll out of view.
            widest_line: f32,
            line_height: f32,
            line_count: usize,
            following_last_frame: bool,
        };

        /// Lines of code or a log, declaring only those in view. `lines` is a
        /// slice of `[]const u8` or a value with `count()` and `line(index)`.
        ///
        /// ```zig
        /// views.codeView(ui, .of("log"), app.log, .{ .follow_tail = &app.following, .level = Log.levelOf, .label = "Service log" });
        /// ```
        pub fn codeView(self: Self, ui: *Ui, id: zui.Id, lines: anytype, options: CodeViewOptions) void {
            comptime checkLines(@TypeOf(lines));
            const state = ui.state(id, CodeViewState);
            const count = LineSource.count(lines);
            const body_id = id.child("body");
            const columns_id = id.child("columns");
            const latest_id = id.child("latest");
            const container = self.widgets.style(ui, .code_view, .idle);
            const line_look = self.widgets.style(ui, .code_view_line, .idle);
            const line_height = zui_widgets.wholeSteps(ui, @max(line_look.size[1], line_look.text.line_height, ui.measureText(line_sample, line_look.text)[1], 1), .y);
            const view_height = if (ui.rectOf(body_id)) |rect| rect.height else ui.viewport()[1];
            if (count < state.line_count or line_height != state.line_height) state.widest_line = 0;
            const columns_width = if (ui.rectOf(columns_id)) |rect| rect.width else std.math.inf(f32);
            const bottom_room = if (state.widest_line - columns_width >= 0.5) self.widgets.scrollbarRoom(ui) else 0;
            const content_height = heightOf(count, line_height) + bottom_room;
            const end_offset = @max(content_height - view_height, 0);

            var offset = ui.scrollOffset(body_id)[1];
            if (options.follow_tail) |follow| {
                if (follow.* and state.following_last_frame and offset < @min(state.offset_last_frame, end_offset) - scroll_away_tolerance) follow.* = false;
                if (ui.clicked(latest_id)) follow.* = true;
            }
            if (ui.focused(body_id)) offset = codeKeys(ui, body_id, columns_id, options, offset, line_height, view_height, end_offset);
            const following = if (options.follow_tail) |follow| follow.* else false;
            if (following) {
                offset = end_offset;
                ui.setScrollOffset(body_id, .{ 0, end_offset });
            }

            const visible = zui_widgets.visibleRows(count, offset, view_height, line_height);
            for (visible.first..visible.last) |index| state.widest_line = @max(state.widest_line, self.codeLineWidth(ui, index, LineSource.at(lines, index), options));
            state.offset_last_frame = offset;
            state.line_height = line_height;
            state.line_count = count;
            state.following_last_frame = following;

            ui.open(.{
                .id = id,
                .decoration = decorationOf(Ui, container, focusShown(ui, body_id)),
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width, .height = options.height }, .padding = container.padding, .mirrored = .no },
            });
            ui.open(.{
                .id = body_id,
                .focusable = count != 0,
                .scroll = .{ .vertical = true },
                .semantics = .{ .role = .scroll_area, .label = options.label },
                .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both },
            });
            const content_id = id.child("content");
            ui.open(.{ .id = content_id, .layout = .{ .sizing = .{ .width = .grow } } });
            const bar_room = self.widgets.scrollbarRoom(ui);
            ui.padWhenOverflowing(body_id, .y, bar_room);
            ui.padWhenOverflowing(columns_id, .x, bar_room);
            if (options.line_numbers) self.codeGutter(ui, visible, options);
            ui.open(.{ .id = columns_id, .scroll = .{ .horizontal = true, .vertical = false }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
            const lines_id = id.child("lines");
            ui.open(.{ .id = lines_id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
            ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(state.widest_line) } } });
            visible.spaceBefore(ui);
            for (visible.first..visible.last) |index| self.codeLine(ui, id, index, LineSource.at(lines, index), options, line_height);
            visible.spaceAfter(ui);
            ui.close();
            ui.close();
            ui.close();
            self.widgets.scrollbar(ui, body_id, content_id, .y, .{});
            ui.close();
            // The layout stops it at the end of this frame's content, which
            // the end known before it may fall short of.
            if (following) ui.setScrollOffset(body_id, .{ 0, end_offset + content_height });
            self.columnsScrollbar(ui, body_id, columns_id, lines_id);
            if (!following and options.follow_tail != null and offset < end_offset - scroll_away_tolerance) {
                ui.open(.{ .floating = .{
                    .attach_to = .{ .element = body_id },
                    .anchor = .bottom_center,
                    .attach_point = .bottom_center,
                    .offset = .{ 0, -container.padding.bottom },
                    .z = 1,
                } });
                ui.padWhenOverflowing(columns_id, .x, bar_room);
                _ = self.widgets.chip(ui, latest_id, latest_label, .{});
                ui.close();
            }
            ui.close();
        }

        /// Along the bottom of the view, beneath the columns alone, though they
        /// are as tall as every line.
        fn columnsScrollbar(self: Self, ui: *Ui, body_id: zui.Id, columns_id: zui.Id, lines_id: zui.Id) void {
            const body = ui.rectOf(body_id) orelse return;
            const columns = ui.rectOf(columns_id) orelse return;
            const lines = ui.rectOf(lines_id) orelse return;
            if (lines.width - columns.width < 0.5) return;
            ui.open(.{
                .id = columns_id.child("bar"),
                .floating = .{ .attach_to = .{ .element = body_id }, .anchor = .bottom_left, .attach_point = .bottom_left, .offset = .{ columns.x - body.x, 0 }, .z = 0, .capture = false, .clip = .target },
                .layout = .{ .sizing = .{ .width = .fixed(columns.width), .height = .fixed(self.widgets.style(ui, .scroll_track, .idle).size[0]) } },
            });
            self.widgets.scrollbar(ui, columns_id, lines_id, .x, .{});
            ui.close();
        }

        fn codeLineWidth(self: Self, ui: *Ui, index: usize, content: []const u8, options: CodeViewOptions) f32 {
            const look = self.widgets.style(ui, .code_view_line, .idle);
            const width = ui.measureText(content, singleLine(look.text))[0];
            const levelOf = options.level orelse return width;
            const level = levelOf(index, content) orelse return width;
            const tag = self.widgets.style(ui, levelPart(level), .idle);
            return width + look.gap + tag.padding.left + tag.padding.right + ui.measureText(levelTag(level), singleLine(tag.text))[0];
        }

        fn levelPart(level: std.log.Level) zui_widgets.Part {
            return switch (level) {
                .err => .code_view_level_error,
                .warn => .code_view_level_warning,
                .info, .debug => .code_view_level_info,
            };
        }

        fn codeKeys(ui: *Ui, body_id: zui.Id, columns_id: zui.Id, options: CodeViewOptions, offset: f32, line_height: f32, view_height: f32, end_offset: f32) f32 {
            const page = @max(view_height - line_height, line_height);
            var moved = offset;
            for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .down => moved += line_height,
                .up => moved -= line_height,
                .page_down => moved += page,
                .page_up => moved -= page,
                .home => moved = 0,
                .end => {
                    moved = end_offset;
                    if (options.follow_tail) |follow| follow.* = true;
                },
                .left, .right => {
                    const step: f32 = if (key_event.key == .right) keyboard_scroll_step else -keyboard_scroll_step;
                    const sideways = ui.scrollOffset(columns_id)[0] + step;
                    ui.setScrollOffset(columns_id, .{ @max(sideways, 0), 0 });
                },
                else => {},
            };
            moved = std.math.clamp(moved, 0, end_offset);
            if (moved < offset) if (options.follow_tail) |follow| {
                follow.* = false;
            };
            if (moved != offset) ui.setScrollOffset(body_id, .{ 0, moved });
            return moved;
        }

        /// A level's tag is drawn as tall as its padded line. Where that is
        /// taller than the row, the tag starts at the row's top, and so must
        /// every line and number to stand on one baseline with it.
        fn rowAlignment(self: Self, ui: *Ui, options: CodeViewOptions, row_height: f32) zui.Alignment {
            if (options.level == null) return .center;
            const line_text = self.widgets.style(ui, .code_view_line, .idle).text;
            return if (zui_widgets.heightOnBaseline(ui, line_text, line_text) > row_height) .start else .center;
        }

        fn codeGutter(self: Self, ui: *Ui, visible: zui_widgets.VisibleRows, options: CodeViewOptions) void {
            const gutter = self.widgets.style(ui, .code_view_gutter, .idle);
            const number_style = singleLine(gutter.text);
            const line_style = self.widgets.style(ui, .code_view_line, .idle).text;
            var widest_buffer: [number_capacity]u8 = undefined;
            const widest = std.fmt.bufPrint(&widest_buffer, "{d}", .{@max(visible.count, 1)}) catch "";
            const width = zui_widgets.wholeSteps(ui, ui.measureText(widest, number_style)[0], .x) + zui_widgets.wholeSteps(ui, gutter.padding.left, .x) + zui_widgets.wholeSteps(ui, gutter.padding.right, .x);
            ui.open(.{
                .decoration = .{ .border = gutter.border },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(width) }, .padding = .{ .left = gutter.padding.left, .right = gutter.padding.right } },
            });
            visible.spaceBefore(ui);
            for (visible.first..visible.last) |index| {
                var number_buffer: [number_capacity]u8 = undefined;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(visible.row_height) }, .child_alignment = .{ .x = .end, .y = self.rowAlignment(ui, options, visible.row_height) } } });
                textOnBaseline(ui, std.fmt.bufPrint(&number_buffer, "{d}", .{index + 1}) catch "", number_style, line_style);
                ui.close();
            }
            visible.spaceAfter(ui);
            ui.close();
        }

        fn codeLine(self: Self, ui: *Ui, id: zui.Id, index: usize, content: []const u8, options: CodeViewOptions, line_height: f32) void {
            const highlighted = containsSorted(options.highlighted_lines, index);
            const current = if (options.current_line) |line| line == index else false;
            const look = self.widgets.style(ui, if (highlighted) .code_view_highlight else .code_view_line, .idle);
            const background = if (highlighted) look.background else if (current) self.widgets.style(ui, .code_view_current_line, .idle).background else null;
            ui.open(.{
                .id = id.indexedChild("line", index),
                .semantics = .{ .role = .label, .label = content, .state = .{ .selected = highlighted } },
                .decoration = .{ .background = background },
                .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(line_height) }, .child_gap = look.gap, .child_alignment = .{ .y = self.rowAlignment(ui, options, line_height) } },
            });
            if (options.level) |levelOf| if (levelOf(index, content)) |level| {
                const tag = self.widgets.style(ui, levelPart(level), .idle);
                ui.open(.{
                    .decoration = .{ .background = tag.background, .corner_radius = tag.corner_radius, .corner_shape = tag.corner_shape },
                    .layout = .{ .padding = .{ .left = tag.padding.left, .right = tag.padding.right } },
                });
                centeredText(ui, levelTag(level), singleLine(tag.text), .both);
                ui.close();
            };
            centeredText(ui, content, singleLine(look.text), .vertical);
            ui.close();
        }

        pub const SparklineOptions = struct {
            shade_area: bool = true,
            /// A dashed line at this value, such as a target.
            baseline: ?f32 = null,
            /// Also announces the latest, lowest and highest values.
            label: []const u8 = "",
            width: zui.Sizing = .grow,
            height: f32 = 32,
        };

        /// `values` as a line with a dot at the last. It declares at most
        /// `most_line_columns` boxes, in a row in flow, so a renderer that
        /// starts a layer at each clip draws a line and its area in two.
        ///
        /// ```zig
        /// views.sparkline(ui, .of("p95"), app.p95_history[0..], .{ .label = "p95 latency", .baseline = app.p95_target });
        /// ```
        pub fn sparkline(self: Self, ui: *Ui, id: zui.Id, values: []const f32, options: SparklineOptions) void {
            const line = self.widgets.style(ui, .sparkline_line, .idle);
            const endpoint = self.widgets.style(ui, .sparkline_endpoint, .idle);
            const rect = ui.rectOf(id);
            const width = if (rect) |known| known.width else if (options.width.rule == .fixed) options.width.amount else fallback_sparkline_width;
            const inset = endpoint.size[0] / 2;
            var lowest: f32 = std.math.floatMax(f32);
            var highest: f32 = -std.math.floatMax(f32);
            for (values) |value| {
                lowest = @min(lowest, value);
                highest = @max(highest, value);
            }
            if (options.baseline) |baseline| {
                lowest = @min(lowest, baseline);
                highest = @max(highest, baseline);
            }
            if (values.len == 0) {
                lowest = 0;
                highest = 1;
            }
            const scale: Scale = .{
                .left = inset,
                .step = if (values.len > 1) (width - 2 * inset) / @as(f32, @floatFromInt(values.len - 1)) else 0,
                .top = inset,
                .height = @max(options.height - 2 * inset, 1),
                .lowest = lowest,
                .highest = highest,
            };

            var description_buffer: [description_capacity]u8 = undefined;
            var latest_buffer: [number_capacity]u8 = undefined;
            var lowest_buffer: [number_capacity]u8 = undefined;
            var highest_buffer: [number_capacity]u8 = undefined;
            const description = if (values.len == 0) "" else std.fmt.bufPrint(&description_buffer, "latest {s}, lowest {s}, highest {s}", .{
                numberText(&latest_buffer, values[values.len - 1], 2),
                numberText(&lowest_buffer, lowest, 2),
                numberText(&highest_buffer, highest, 2),
            }) catch "";
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .image, .label = options.label, .value = .{ .text = description } },
                .layout = .{ .sizing = .{ .width = options.width, .height = .fixed(options.height) }, .mirrored = .no },
            });
            if (values.len != 0) {
                const size: [2]f32 = .{ width, options.height };
                if (options.shade_area) lineArea(ui, values, scale, self.widgets.style(ui, .sparkline_area, .idle).background, size);
                if (options.baseline) |baseline| self.dashedLine(ui, scale.y(baseline), size);
                polyline(ui, values, scale, line.background, line.size[0], size);
                const last = values.len - 1;
                dot(ui, endpoint, endpoint.background, .{ scale.x(@floatFromInt(last)), scale.y(values[last]) }, 2);
            }
            ui.close();
        }

        /// The area beneath the line, flat in `color`, a column per box in a
        /// row of `size`.
        fn lineArea(ui: *Ui, values: []const f32, scale: Scale, color: ?Ui.Color, size: [2]f32) void {
            if (values.len < 2) return;
            const start = scale.x(0);
            const span = scale.x(@floatFromInt(values.len - 1)) - start;
            const columns = columnCount(span);
            const column_width = span / @as(f32, @floatFromInt(columns));
            columnRow(ui, size, start, 0, 0, 0);
            defer ui.close();
            for (0..columns) |column| {
                const left = start + @as(f32, @floatFromInt(column)) * column_width;
                const top = yAlong(values, scale, (left + column_width / 2 - start) / scale.step);
                columnBox(ui, column_width, top, .grow, .{ .background = color });
            }
        }

        fn dashedLine(self: Self, ui: *Ui, y: f32, size: [2]f32) void {
            const dash = self.widgets.style(ui, .sparkline_baseline, .idle);
            const length = @max(dash.size[0], 1);
            columnRow(ui, size, 0, y - dash.size[1] / 2, dash.gap, 0);
            defer ui.close();
            var x: f32 = 0;
            while (x < size[0]) : (x += length + dash.gap) {
                ui.box(.{
                    .decoration = .{ .background = dash.background },
                    .layout = .{ .sizing = .{ .width = .fixed(@min(length, size[0] - x)), .height = .fixed(dash.size[1]) } },
                });
            }
        }

        pub const ChartOptions = struct {
            kind: ChartKind = .bar,
            /// Each point's name along the bottom, as "Mar"; its number when
            /// there is none.
            x_labels: []const []const u8 = &.{},
            /// Also announces the point the keyboard is on.
            label: []const u8 = "",
            /// Shown only for more than one series.
            legend: bool = true,
            width: zui.Sizing = .grow,
            height: zui.Sizing = .fixed(240),
        };

        const ChartState = struct {
            keyboard_point: usize,
        };

        /// Bars or lines over a grid at round values, with a tooltip of the
        /// point under the pointer or the keyboard. Returns the point the
        /// tooltip shows. `series` is a pointer to an array of at most
        /// `most_series` `Series`; more fails to compile.
        ///
        /// ```zig
        /// const quarters = [_]zui_widgets_views.Series{
        ///     .{ .name = "Revenue", .values = &.{ 42, 51, 48, 60 } },
        ///     .{ .name = "Costs", .values = &.{ 30, 33, 35, 36 } },
        /// };
        /// _ = views.chart(ui, .of("quarters"), &quarters, .{ .x_labels = &.{ "Q1", "Q2", "Q3", "Q4" }, .label = "Revenue and costs" });
        /// ```
        pub fn chart(self: Self, ui: *Ui, id: zui.Id, series: anytype, options: ChartOptions) ?usize {
            comptime checkSeries(@TypeOf(series));
            const all: []const Series = series;
            const plot_id = id.child("plot");
            const state = ui.state(id, ChartState);
            const points = pointCount(all);
            const axis = self.widgets.style(ui, .chart_axis_label, .idle);
            const axis_text = singleLine(axis.text);
            const plot_look = self.widgets.style(ui, .chart_plot, .idle);
            const plot = ui.rectOf(plot_id) orelse zui.Rect{ .width = fallback_plot_size[0], .height = fallback_plot_size[1] };

            var lowest: f32 = 0;
            var highest: f32 = 0;
            for (all) |one| for (one.values) |value| {
                lowest = @min(lowest, value);
                highest = @max(highest, value);
            };
            if (highest - lowest < flat_span) highest = lowest + 1;
            const step: f32 = @floatCast(niceStep(lowest, highest, most_grid_intervals));
            const bottom_value = @floor(lowest / step) * step;
            const top_value = @ceil(highest / step) * step;
            const intervals: usize = @intFromFloat(@round((top_value - bottom_value) / step));
            const decimals = decimalsOf(step);
            const scale: Scale = .{
                .left = 0,
                .step = if (points != 0) plot.width / @as(f32, @floatFromInt(points)) else plot.width,
                .top = 0,
                .height = plot.height,
                .lowest = bottom_value,
                .highest = top_value,
            };

            var axis_width: f32 = 0;
            for (0..intervals + 1) |line| {
                var value_buffer: [number_capacity]u8 = undefined;
                const value = bottom_value + @as(f32, @floatFromInt(line)) * step;
                axis_width = @max(axis_width, ui.measureText(numberText(&value_buffer, value, decimals), axis_text)[0]);
            }

            if (points != 0) {
                if (state.keyboard_point >= points) state.keyboard_point = points - 1;
                if (ui.focused(plot_id)) chartKeys(ui, state, points);
            }
            const hovered: ?usize = if (points != 0 and ui.hovered(plot_id)) hovered: {
                const local = ui.pointerLocal(plot_id) orelse break :hovered null;
                break :hovered @min(rowsBefore(local[0], scale.step, .down), points - 1);
            } else null;
            const shown: ?usize = hovered orelse if (points != 0 and focusShown(ui, plot_id)) state.keyboard_point else null;

            var description_buffer: [description_capacity]u8 = undefined;
            const described = describePoint(&description_buffer, all, options.x_labels, if (points != 0) shown orelse state.keyboard_point else null, decimals);

            ui.open(.{
                .id = id,
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width, .height = options.height }, .child_gap = axis.gap, .mirrored = .no },
            });
            ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = axis.gap } });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(axis_width), .height = .grow } } });
            for (0..intervals + 1) |line| {
                var value_buffer: [number_capacity]u8 = undefined;
                const value = bottom_value + @as(f32, @floatFromInt(line)) * step;
                ui.open(.{ .floating = .{ .anchor = .center_right, .attach_point = .top_right, .offset = .{ 0, scale.y(value) }, .z = 0, .capture = false } });
                ui.text(numberText(&value_buffer, value, decimals), axis_text);
                ui.close();
            }
            ui.close();
            ui.open(.{
                .id = plot_id,
                .focusable = points != 0,
                .interactive = true,
                .semantics = .{ .role = .image, .label = options.label, .value = .{ .text = described } },
                .decoration = .{ .border = if (focusShown(ui, plot_id)) plot_look.focus_ring else null, .corner_radius = plot_look.corner_radius, .corner_shape = plot_look.corner_shape },
                .layout = .{ .sizing = .grow_both },
            });
            self.chartGrid(ui, scale, intervals, step, plot.width);
            switch (options.kind) {
                .bar => self.chartBars(ui, all, scale),
                .line => for (all, 0..) |one, index| {
                    const fill = self.widgets.style(ui, series_parts[index], .idle);
                    polyline(ui, one.values, centeredInBands(scale), fill.background, fill.size[0], .{ plot.width, plot.height });
                },
            }
            if (shown) |point| {
                if (options.kind == .line) self.chartPoints(ui, all, centeredInBands(scale), point);
                self.chartTooltip(ui, id, all, options.x_labels, point, scale, decimals);
            }
            ui.close();
            ui.close();
            chartLabels(ui, options.x_labels, points, axis_width + axis.gap, scale.step, axis_text);
            if (options.legend and all.len > 1) self.chartLegend(ui, all);
            ui.close();
            return shown;
        }

        fn chartKeys(ui: *Ui, state: *ChartState, points: usize) void {
            for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .right => state.keyboard_point = @min(state.keyboard_point + 1, points - 1),
                .left => state.keyboard_point -|= 1,
                .home => state.keyboard_point = 0,
                .end => state.keyboard_point = points - 1,
                else => {},
            };
        }

        fn chartGrid(self: Self, ui: *Ui, scale: Scale, intervals: usize, step: f32, width: f32) void {
            const grid = self.widgets.style(ui, .chart_grid, .idle);
            for (0..intervals + 1) |line| {
                const y = scale.y(scale.lowest + @as(f32, @floatFromInt(line)) * step);
                floatingBox(ui, .{ 0, y - grid.size[1] / 2 }, .{ width, grid.size[1] }, .{ .background = grid.background }, 0);
            }
        }

        fn chartBars(self: Self, ui: *Ui, all: []const Series, scale: Scale) void {
            const series_count: f32 = @floatFromInt(all.len);
            const bar_width = scale.step * (1 - bar_gap_share) / series_count;
            const zero = scale.y(std.math.clamp(0, scale.lowest, scale.highest));
            for (all, 0..) |one, series_index| {
                const fill = self.widgets.style(ui, series_parts[series_index], .idle).background;
                for (one.values, 0..) |value, point| {
                    const top = scale.y(value);
                    const left = scale.x(@floatFromInt(point)) + scale.step * bar_gap_share / 2 + bar_width * @as(f32, @floatFromInt(series_index));
                    floatingBox(ui, .{ left, @min(top, zero) }, .{ bar_width, @abs(zero - top) }, .{ .background = fill }, 0);
                }
            }
        }

        fn chartPoints(self: Self, ui: *Ui, all: []const Series, scale: Scale, point: usize) void {
            const look = self.widgets.style(ui, .chart_point, .idle);
            for (all, 0..) |one, series_index| {
                if (point >= one.values.len) continue;
                const fill = self.widgets.style(ui, series_parts[series_index], .idle).background;
                dot(ui, look, fill, .{ scale.x(@floatFromInt(point)), scale.y(one.values[point]) }, 2);
            }
        }

        fn chartTooltip(self: Self, ui: *Ui, id: zui.Id, all: []const Series, x_labels: []const []const u8, point: usize, scale: Scale, decimals: u8) void {
            const tip = self.widgets.style(ui, .tooltip, .idle);
            const swatch = self.widgets.style(ui, .chart_tooltip_swatch, .idle);
            const tooltip_id = id.child("tooltip");
            var top = scale.height;
            for (all) |one| {
                if (point < one.values.len) top = @min(top, scale.y(one.values[point]));
            }
            const center = scale.x(@floatFromInt(point)) + scale.step / 2;
            const effects: Ui.Effects = .{ .shadow = tip.shadow };
            var title_buffer: [number_capacity]u8 = undefined;
            const title = pointName(&title_buffer, x_labels, point);
            ui.open(.{
                .id = tooltip_id,
                .floating = .{
                    .attach_to = .parent,
                    .beside = .{ .sides = .of(&.{ .above, .below }), .alignment = .center, .at = .{ center, top }, .gap = tip.gap, .margin = zui_widgets.viewport_margin },
                    .z = tip.layer,
                    .stack = .frame,
                    .capture = false,
                },
                .semantics = .{ .role = .tooltip, .label = title },
                .decoration = .{ .background = tip.background, .border = tip.border, .corner_radius = tip.corner_radius, .corner_shape = tip.corner_shape },
                .effects = if (tip.shadow != null) &effects else null,
                .layout = .{ .direction = .top_to_bottom, .padding = tip.padding, .child_gap = tip.gap },
            });
            ui.text(title, singleLine(tip.text));
            for (all, 0..) |one, series_index| {
                if (point >= one.values.len) continue;
                var value_buffer: [number_capacity]u8 = undefined;
                var row_buffer: [description_capacity]u8 = undefined;
                ui.open(.{ .layout = .{ .child_gap = tip.gap, .child_alignment = .{ .y = .center } } });
                self.swatchBox(ui, swatch, series_index);
                centeredText(ui, std.fmt.bufPrint(&row_buffer, "{s}: {s}", .{ one.name, numberText(&value_buffer, one.values[point], decimals) }) catch one.name, singleLine(tip.text), .vertical);
                ui.close();
            }
            ui.close();
        }

        fn swatchBox(self: Self, ui: *Ui, swatch: SkinStyle, series_index: usize) void {
            const fill = self.widgets.style(ui, series_parts[series_index], .idle).background;
            ui.box(.{
                .decoration = .{ .background = fill, .corner_radius = swatch.corner_radius, .corner_shape = swatch.corner_shape },
                .layout = .{ .sizing = .{ .width = .fixed(swatch.size[0]), .height = .fixed(swatch.size[1]) } },
            });
        }

        fn chartLabels(ui: *Ui, x_labels: []const []const u8, points: usize, start: f32, band: f32, text_style: Ui.TextStyle) void {
            if (points == 0) return;
            var widest: f32 = 0;
            for (0..points) |point| {
                var name_buffer: [number_capacity]u8 = undefined;
                widest = @max(widest, ui.measureText(pointName(&name_buffer, x_labels, point), text_style)[0]);
            }
            const every: usize = @max(1, @as(usize, @intFromFloat(@ceil((widest + x_label_gap) / @max(band, 1)))));
            const height = ui.measureText(line_sample, text_style)[1];
            const row_width = start + band * @as(f32, @floatFromInt(points));
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(height) } } });
            var point: usize = 0;
            while (point < points) : (point += every) {
                var name_buffer: [number_capacity]u8 = undefined;
                const name = pointName(&name_buffer, x_labels, point);
                const half = ui.measureText(name, text_style)[0] / 2;
                const center = std.math.clamp(start + band * (@as(f32, @floatFromInt(point)) + 0.5), half, @max(row_width - half, half));
                ui.open(.{ .floating = .{ .anchor = .top_center, .attach_point = .top_left, .offset = .{ center, 0 }, .z = 0, .capture = false } });
                ui.text(name, text_style);
                ui.close();
            }
            ui.close();
        }

        fn chartLegend(self: Self, ui: *Ui, all: []const Series) void {
            const legend = self.widgets.style(ui, .chart_legend, .idle);
            const swatch = self.widgets.style(ui, .chart_tooltip_swatch, .idle);
            ui.open(.{ .layout = .{ .child_gap = legend.gap, .child_alignment = .{ .y = .center } } });
            for (all, 0..) |one, series_index| {
                ui.open(.{ .layout = .{ .child_gap = legend.gap / 2, .child_alignment = .{ .y = .center } } });
                self.swatchBox(ui, swatch, series_index);
                centeredText(ui, one.name, singleLine(legend.text), .vertical);
                ui.close();
            }
            ui.close();
        }

        pub const TimelineOptions = struct {
            /// The playhead's greatest value, in its unit, such as seconds.
            duration: f64,
            /// In the playhead's unit.
            markers: []const f64 = &.{},
            ranges: []const TimeRange = &.{},
            /// What the arrows move the playhead by; a hundredth of the
            /// duration when 0.
            step: f64 = 0,
            label: []const u8 = "Playhead",
            width: zui.Sizing = .grow,
        };

        /// A track from 0 to `duration` with its ranges, markers and a
        /// playhead to drag. Returns whether the playhead moved.
        ///
        /// ```zig
        /// if (views.timeline(ui, .of("clip"), &app.playhead, .{ .duration = app.clip.seconds, .markers = app.clip.cues, .ranges = app.clip.selections })) app.seek();
        /// ```
        pub fn timeline(self: Self, ui: *Ui, id: zui.Id, playhead: *f64, options: TimelineOptions) bool {
            const track_id = id.child("track");
            const duration = @max(options.duration, std.math.floatMin(f64));
            const step = if (options.step > 0) options.step else duration / default_timeline_steps;
            const track = self.widgets.style(ui, .timeline_track, .idle);
            const handle = self.widgets.style(ui, .timeline_playhead_handle, .idle);
            const width = if (ui.rectOf(track_id)) |rect| rect.width else fallback_plot_size[0];

            var moved = playhead.*;
            if (ui.pressed(track_id) or ui.clicked(track_id)) if (ui.pointerLocal(track_id)) |local| {
                moved = @as(f64, local[0] / @max(width, 1)) * duration;
            };
            if (ui.focused(track_id)) moved = timelineKeys(ui, options, moved, step, duration);
            if (actionSteps(ui, track_id)) |steps| moved += @as(f64, @floatFromInt(steps)) * step;
            moved = std.math.clamp(moved, 0, duration);
            const changed = moved != playhead.*;
            playhead.* = moved;

            const height = track.size[1];
            ui.open(.{
                .id = id,
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width }, .padding = .{ .top = handle.size[0] / 2 }, .mirrored = .no },
            });
            ui.open(.{
                .id = track_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{
                    .role = .slider,
                    .label = options.label,
                    .value = .{ .range = .{ .value = moved, .min = 0, .max = duration, .step = step } },
                    .actions = .initOne(.adjust),
                },
                .decoration = decorationOf(Ui, track, focusShown(ui, track_id)),
                .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(height) } },
            });
            const range = self.widgets.style(ui, .timeline_range, .idle);
            for (options.ranges, 0..) |span, range_index| {
                const start = shareOf(@min(span.start, span.end), duration);
                const end = shareOf(@max(span.start, span.end), duration);
                const before_id = id.indexedChild("before_range", range_index);
                ui.box(.{
                    .id = before_id,
                    .floating = floatingAt(.{ 0, 0 }, 0),
                    .layout = .{ .sizing = .{ .width = .percent(start), .height = .fixed(height) } },
                });
                ui.box(.{
                    .floating = .{ .attach_to = .{ .element = before_id }, .attach_point = .top_right, .z = 0, .capture = false, .clip = .target },
                    .decoration = .{ .background = range.background, .border = range.border, .corner_radius = range.corner_radius, .corner_shape = range.corner_shape },
                    .layout = .{ .sizing = .{ .width = .percent(end - start), .height = .fixed(height) } },
                });
            }
            const marker = self.widgets.style(ui, .timeline_marker, .idle);
            for (options.markers) |at| {
                openUpTo(ui, shareOf(at, duration), height);
                markAtEnd(ui, .center, .center_right, @splat(marker.size[0]), decorationOf(Ui, marker, false), 1);
                ui.close();
            }
            const line = self.widgets.style(ui, .timeline_playhead, .idle);
            openUpTo(ui, shareOf(moved, duration), height);
            markAtEnd(ui, .top_center, .top_right, .{ line.size[0], height }, .{ .background = line.background }, 2);
            markAtEnd(ui, .center, .top_right, @splat(handle.size[0]), decorationOf(Ui, handle, false), 3);
            ui.close();
            ui.close();
            self.timelineTicks(ui, duration, width);
            ui.close();
            return changed;
        }

        fn shareOf(at: f64, duration: f64) f32 {
            return @floatCast(std.math.clamp(at / duration, 0, 1));
        }

        /// A box from its parent's start to `share` of its width, drawn
        /// nowhere. The caller closes it.
        fn openUpTo(ui: *Ui, share: f32, height: f32) void {
            ui.open(.{
                .floating = floatingAt(.{ 0, 0 }, 0),
                .layout = .{ .sizing = .{ .width = .percent(share), .height = .fixed(height) } },
            });
        }

        fn markAtEnd(ui: *Ui, anchor: zui.AnchorPoint, attach_point: zui.AnchorPoint, size: [2]f32, decoration: Ui.Decoration, z: i16) void {
            ui.box(.{
                .floating = .{ .anchor = anchor, .attach_point = attach_point, .z = z, .capture = false, .clip = .target },
                .decoration = decoration,
                .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) } },
            });
        }

        fn timelineKeys(ui: *Ui, options: TimelineOptions, playhead: f64, step: f64, duration: f64) f64 {
            var moved = playhead;
            for (ui.keyEvents()) |key_event| {
                const to_marker = key_event.modifiers.control or key_event.modifiers.super;
                switch (key_event.key) {
                    .right, .up => moved = if (to_marker) markerAfter(options.markers, moved) orelse moved else moved + step,
                    .left, .down => moved = if (to_marker) markerBefore(options.markers, moved) orelse moved else moved - step,
                    .page_up => moved += step * page_steps,
                    .page_down => moved -= step * page_steps,
                    .home => moved = 0,
                    .end => moved = duration,
                    else => {},
                }
            }
            return moved;
        }

        fn timelineTicks(self: Self, ui: *Ui, duration: f64, width: f32) void {
            const tick = self.widgets.style(ui, .timeline_tick, .idle);
            const label = self.widgets.style(ui, .timeline_tick_label, .idle);
            const label_text = singleLine(label.text);
            const label_height = ui.measureText(line_sample, label_text)[1];
            const major = timeStep(duration, @max(@floor(width / timeline_label_spacing), 1));
            const minor = major / minor_ticks_per_major;
            const minor_shown = minor / duration * @as(f64, width) >= least_tick_spacing;
            const tick_step = if (minor_shown) minor else major;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(tick.size[1] + label_height) } } });
            var index: usize = 0;
            while (@as(f64, @floatFromInt(index)) * tick_step <= duration * (1 + flat_span)) : (index += 1) {
                const at = @as(f64, @floatFromInt(index)) * tick_step;
                const share = shareOf(at, duration);
                const is_major = !minor_shown or index % minor_ticks_per_major == 0;
                const length = if (is_major) tick.size[1] else tick.size[1] / 2;
                const at_the_end = (1 - share) * width < tick.size[0];
                openUpTo(ui, share, length);
                markAtEnd(ui, if (at_the_end) .top_right else .top_left, .top_right, .{ tick.size[0], length }, .{ .background = tick.background }, 0);
                ui.close();
                if (!is_major) continue;
                var time_buffer: [number_capacity]u8 = undefined;
                const time = timeText(&time_buffer, at, major);
                const half = ui.measureText(time, label_text)[0] / 2;
                const passes_the_start = share * width < half;
                const passes_the_end = !passes_the_start and (1 - share) * width < half;
                openUpTo(ui, if (passes_the_start) 0 else if (passes_the_end) 1 else share, tick.size[1]);
                ui.open(.{ .floating = .{
                    .anchor = if (passes_the_start) .top_left else if (passes_the_end) .top_right else .top_center,
                    .attach_point = .bottom_right,
                    .z = 0,
                    .capture = false,
                    .clip = .target,
                } });
                ui.text(time, label_text);
                ui.close();
                ui.close();
            }
            ui.close();
        }

        pub const NodeGraphOptions = struct {
            label: []const u8 = "",
            width: zui.Sizing = .grow,
            height: zui.Sizing = .grow,
        };

        pub const NodeGraphResult = struct {
            selection_changed: bool = false,
            /// The node dragged or moved by the keyboard.
            moved: ?usize = null,
            panned: bool = false,
            zoomed: bool = false,
        };

        const NodeGraphState = struct {
            dragged_node_plus_one: usize,
            panning: bool,
            pointer_before: [2]f32,
        };

        /// Nodes as cards on a canvas, with curved edges between their ports,
        /// to drag, select, pan and zoom. With `Config.features.gestures`,
        /// two fingers and the wheel also pan and zoom.
        ///
        /// ```zig
        /// const changed = views.nodeGraph(ui, .of("shader"), .{ .nodes = &app.nodes, .edges = &app.edges }, &app.graph_view, .{ .label = "Shader" });
        /// if (changed.selection_changed) app.inspect(app.graph_view.selected);
        /// ```
        pub fn nodeGraph(self: Self, ui: *Ui, id: zui.Id, graph: Graph, view: *GraphView, options: NodeGraphOptions) NodeGraphResult {
            var result: NodeGraphResult = .{};
            const state = ui.state(id, NodeGraphState);
            const canvas = self.widgets.style(ui, .node_graph_canvas, .idle);
            const node_look = self.widgets.style(ui, .node_graph_node, .idle);
            const row_height = @max(node_look.size[1], 1);
            const grid_step = @max(canvas.size[0], 1);
            if (ui.rectOf(id)) |rect| view.canvas_size = .{ rect.width, rect.height };
            if (view.selected) |selected| if (selected >= graph.nodes.len) {
                view.selected = null;
            };

            const pointer = ui.primaryPointer();
            if (comptime Ui.features.gestures) {
                if (ui.manipulation(id)) |moved| {
                    view.pan = .{ view.pan[0] + moved.translation[0], view.pan[1] + moved.translation[1] };
                    result.panned = true;
                    if (moved.scale != 1) if (ui.rectOf(id)) |rect| {
                        view.zoomAbout(moved.scale, .{ moved.pivot[0] - rect.x, moved.pivot[1] - rect.y });
                        result.zoomed = true;
                    };
                }
            }
            var dragged_any = false;
            for (graph.nodes, 0..) |*node, index| {
                const node_id = id.indexedChild("node", index);
                if (ui.clicked(node_id) and view.selected != index) {
                    view.selected = index;
                    result.selection_changed = true;
                }
                if (comptime Ui.features.gestures) {
                    var events = ui.pointerEvents(node_id);
                    while (events.next()) |event| switch (event) {
                        .pointer_down => |down| {
                            ui.claim(down.pointer.id);
                            state.dragged_node_plus_one = index + 1;
                            state.pointer_before = down.pointer.position;
                            if (view.selected != index) {
                                view.selected = index;
                                result.selection_changed = true;
                            }
                        },
                        .pointer_move => |moved| if (state.dragged_node_plus_one == index + 1) {
                            dragNode(node, state, moved.pointer.position, view.zoom);
                            result.moved = index;
                        },
                        .pointer_up => |lifted| if (state.dragged_node_plus_one == index + 1) {
                            dragNode(node, state, lifted.pointer.position, view.zoom);
                            state.dragged_node_plus_one = 0;
                        },
                        .pointer_cancel => if (state.dragged_node_plus_one == index + 1) {
                            state.dragged_node_plus_one = 0;
                        },
                        else => {},
                    };
                } else if (ui.pressed(node_id)) if (pointer) |held| {
                    if (state.dragged_node_plus_one == index + 1) {
                        dragNode(node, state, held.position, view.zoom);
                        result.moved = index;
                    }
                    state.dragged_node_plus_one = index + 1;
                    state.pointer_before = held.position;
                    dragged_any = true;
                };
                if (ui.focused(node_id)) nodeKeys(ui, node, index, view, grid_step, &result);
            }
            if (!Ui.features.gestures and !dragged_any) state.dragged_node_plus_one = 0;
            if (ui.clicked(id) and view.selected != null) {
                view.selected = null;
                result.selection_changed = true;
            }
            if (!Ui.features.gestures and ui.pressed(id)) {
                if (pointer) |held| {
                    if (state.panning) {
                        view.pan = .{ view.pan[0] + held.position[0] - state.pointer_before[0], view.pan[1] + held.position[1] - state.pointer_before[1] };
                        result.panned = true;
                    }
                    state.panning = true;
                    state.pointer_before = held.position;
                }
            } else state.panning = false;
            if (ui.focused(id)) canvasKeys(ui, view, grid_step, &result);

            ui.open(.{
                .id = id,
                .focusable = true,
                .cursor = .grab,
                .clip = .both,
                .gestures = .{ .pan = .both, .zoom = true },
                .semantics = .{ .role = .group, .label = options.label },
                .decoration = .{ .background = canvas.background, .border = if (focusShown(ui, id)) canvas.focus_ring else null },
                .layout = .{ .sizing = .{ .width = options.width, .height = options.height }, .mirrored = .no },
            });
            self.gridDots(ui, view, grid_step);
            const selected_edge = self.widgets.style(ui, .node_graph_edge_selected, .idle);
            const plain_edge = self.widgets.style(ui, .node_graph_edge, .idle);
            const port_radius = self.widgets.style(ui, .node_graph_port, .idle).size[0] / 2;
            for (graph.edges) |edge| {
                if (edge.from.node >= graph.nodes.len or edge.to.node >= graph.nodes.len) continue;
                const from = graph.nodes[edge.from.node];
                const to = graph.nodes[edge.to.node];
                if (edge.from.port >= from.outputs.len or edge.to.port >= to.inputs.len) continue;
                const touches_selected = if (view.selected) |selected| selected == edge.from.node or selected == edge.to.node else false;
                const look = if (touches_selected) selected_edge else plain_edge;
                const start = rowOnCanvas(ui, view, from, node_look, edge.from.port, onCanvas(view, outerRimOfPort(portAt(from, node_look, row_height, edge.from.port, .output), .output, port_radius)));
                const end = rowOnCanvas(ui, view, to, node_look, edge.to.port, onCanvas(view, outerRimOfPort(portAt(to, node_look, row_height, edge.to.port, .input), .input, port_radius)));
                curve(ui, start, end, view.zoom, look.background, look.size[0]);
            }
            for (graph.nodes, 0..) |node, index| self.graphNode(ui, id.indexedChild("node", index), node, view, view.selected == index, row_height);
            ui.close();
            return result;
        }

        fn dragNode(node: *GraphNode, state: *NodeGraphState, pointer: [2]f32, zoom: f32) void {
            node.top_left = .{ node.top_left[0] + (pointer[0] - state.pointer_before[0]) / zoom, node.top_left[1] + (pointer[1] - state.pointer_before[1]) / zoom };
            state.pointer_before = pointer;
        }

        fn nodeKeys(ui: *Ui, node: *GraphNode, index: usize, view: *GraphView, grid_step: f32, result: *NodeGraphResult) void {
            for (ui.keyEvents()) |key_event| {
                const nudge: [2]f32 = switch (key_event.key) {
                    .left => .{ -grid_step, 0 },
                    .right => .{ grid_step, 0 },
                    .up => .{ 0, -grid_step },
                    .down => .{ 0, grid_step },
                    .enter, .numpad_enter, .space => {
                        if (view.selected != index) result.selection_changed = true;
                        view.selected = index;
                        continue;
                    },
                    else => continue,
                };
                node.top_left = .{ node.top_left[0] + nudge[0], node.top_left[1] + nudge[1] };
                result.moved = index;
            }
        }

        fn canvasKeys(ui: *Ui, view: *GraphView, grid_step: f32, result: *NodeGraphResult) void {
            const middle: [2]f32 = .{ view.canvas_size[0] / 2, view.canvas_size[1] / 2 };
            for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .left, .right, .up, .down => {
                    const step = grid_step * key_pan_steps;
                    switch (key_event.key) {
                        .left => view.pan[0] += step,
                        .right => view.pan[0] -= step,
                        .up => view.pan[1] += step,
                        else => view.pan[1] -= step,
                    }
                    result.panned = true;
                },
                .equals => {
                    view.zoomAbout(key_zoom_factor, middle);
                    result.zoomed = true;
                },
                .minus => {
                    view.zoomAbout(1.0 / key_zoom_factor, middle);
                    result.zoomed = true;
                },
                .digit_0 => {
                    view.pan = .{ 0, 0 };
                    view.zoom = 1;
                    result.zoomed = true;
                },
                else => {},
            };
        }

        fn gridDots(self: Self, ui: *Ui, view: *const GraphView, grid_step: f32) void {
            const dot_look = self.widgets.style(ui, .node_graph_grid_dot, .idle);
            var spacing = grid_step * view.zoom;
            while (spacing < least_dot_spacing or dotCount(view.canvas_size, spacing) > most_grid_dots) spacing *= 2;
            const side = dot_look.size[0];
            const first: [2]f32 = .{ @mod(view.pan[0], spacing), @mod(view.pan[1], spacing) };
            var y = first[1];
            while (y < view.canvas_size[1]) : (y += spacing) {
                var x = first[0];
                while (x < view.canvas_size[0]) : (x += spacing) {
                    floatingBox(ui, .{ x - side / 2, y - side / 2 }, .{ side, side }, .{ .background = dot_look.background, .corner_radius = dot_look.corner_radius }, 0);
                }
            }
        }

        fn graphNode(self: Self, ui: *Ui, node_id: zui.Id, node: GraphNode, view: *const GraphView, selected: bool, row_height: f32) void {
            const zoom = view.zoom;
            const node_state = ui.widgetState(node_id);
            const look = self.widgets.style(ui, if (selected) .node_graph_node_selected else .node_graph_node, node_state);
            const title = self.widgets.style(ui, .node_graph_node_title, node_state);
            const port_label = self.widgets.style(ui, .node_graph_port_label, node_state);
            const port = self.widgets.style(ui, .node_graph_port, .idle);
            const effects: Ui.Effects = .{ .shadow = look.shadow };
            const width = node.width * zoom;
            const zoomed_row_height = zui_widgets.wholeSteps(ui, row_height * zoom, .y);
            ui.open(.{
                .id = node_id,
                .focusable = true,
                .cursor = .grab,
                .gestures = .{ .custom = true },
                .floating = floatingAt(onCanvas(view, node.top_left), 1),
                .semantics = .{ .role = .button, .label = node.title, .state = .{ .selected = selected } },
                .decoration = decorationOf(Ui, look, focusShown(ui, node_id)),
                .effects = if (look.shadow != null) &effects else null,
                .layout = .{
                    .direction = .top_to_bottom,
                    .sizing = .{ .width = .fixed(width) },
                    .padding = .{ .left = look.padding.left * zoom, .right = look.padding.right * zoom, .top = look.padding.top * zoom, .bottom = look.padding.bottom * zoom },
                },
            });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(zoomed_row_height) }, .child_alignment = .{ .y = .center } } });
            centeredText(ui, node.title, zoomed(title.text, zoom), .vertical);
            ui.close();
            for (0..portRows(node)) |row| {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(zoomed_row_height) }, .child_alignment = .{ .y = .center } } });
                if (row < node.inputs.len) centeredText(ui, node.inputs[row], zoomed(port_label.text, zoom), .vertical);
                ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                if (row < node.outputs.len) centeredText(ui, node.outputs[row], zoomed(port_label.text, zoom), .vertical);
                ui.close();
            }
            const scaled_port = zoomedDot(port, zoom);
            for ([_]PortSide{ .input, .output }) |side| {
                const ports = if (side == .input) node.inputs else node.outputs;
                for (0..ports.len) |row| {
                    var center = withinNode(portAt(node, look, row_height, row, side), node.top_left, zoom);
                    if (labelRowCenterInCells(ui, look, row, zoom)) |label_center| center[1] = label_center;
                    dot(ui, scaled_port, port.background, center, 2);
                }
            }
            ui.close();
        }

        pub const MinimapOptions = struct {
            label: []const u8 = "Minimap",
        };

        const MinimapState = struct { dragging: bool, grab: [2]f32 };

        /// The whole of `content` scaled into a frame, with `view` over it to
        /// drag. Returns whether `view` moved.
        ///
        /// ```zig
        /// var shown = app.graph_view.visible();
        /// if (views.minimap(ui, .of("overview"), .{ .size = app.graph_size, .items = app.node_rects }, &shown, .{})) app.graph_view.show(shown);
        /// ```
        pub fn minimap(self: Self, ui: *Ui, id: zui.Id, content: MinimapContent, view: *zui.Rect, options: MinimapOptions) bool {
            const state = ui.state(id, MinimapState);
            const frame = self.widgets.style(ui, .minimap, .idle);
            const size = frame.size;
            const extent: [2]f32 = .{ @max(content.size[0], 1), @max(content.size[1], 1) };
            const scale = @min(size[0] / extent[0], size[1] / extent[1]);
            const origin: [2]f32 = .{ (size[0] - extent[0] * scale) / 2, (size[1] - extent[1] * scale) / 2 };
            const before = view.*;

            if (ui.pressed(id) or ui.clicked(id)) {
                if (ui.pointerLocal(id)) |pointer| {
                    const at: [2]f32 = .{ (pointer[0] - origin[0]) / scale, (pointer[1] - origin[1]) / scale };
                    if (!state.dragging) {
                        const inside = at[0] >= view.x and at[1] >= view.y and at[0] < view.x + view.width and at[1] < view.y + view.height;
                        state.grab = if (inside) .{ at[0] - view.x, at[1] - view.y } else .{ view.width / 2, view.height / 2 };
                        state.dragging = true;
                    }
                    view.x = at[0] - state.grab[0];
                    view.y = at[1] - state.grab[1];
                }
            }
            if (!ui.pressed(id)) state.dragging = false;
            if (ui.focused(id)) for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .left => view.x -= extent[0] / minimap_key_steps,
                .right => view.x += extent[0] / minimap_key_steps,
                .up => view.y -= extent[1] / minimap_key_steps,
                .down => view.y += extent[1] / minimap_key_steps,
                .home => {
                    view.x = 0;
                    view.y = 0;
                },
                else => {},
            };
            if (actionSteps(ui, id)) |steps| view.y -= @as(f32, @floatFromInt(steps)) * extent[1] / minimap_key_steps;
            view.x = std.math.clamp(view.x, @min(0, extent[0] - view.width), @max(0, extent[0] - view.width));
            view.y = std.math.clamp(view.y, @min(0, extent[1] - view.height), @max(0, extent[1] - view.height));

            var description_buffer: [description_capacity]u8 = undefined;
            const description = std.fmt.bufPrint(&description_buffer, "showing {d:.0}% to {d:.0}% across, {d:.0}% to {d:.0}% down", .{
                100 * view.x / extent[0],
                100 * (view.x + view.width) / extent[0],
                100 * view.y / extent[1],
                100 * (view.y + view.height) / extent[1],
            }) catch "";
            const effects: Ui.Effects = .{ .shadow = frame.shadow };
            ui.open(.{
                .id = id,
                .focusable = true,
                .cursor = .move,
                .clip = .both,
                .semantics = .{ .role = .group, .label = options.label, .value = .{ .text = description }, .actions = .initOne(.adjust) },
                .decoration = decorationOf(Ui, frame, focusShown(ui, id)),
                .effects = if (frame.shadow != null) &effects else null,
                .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) }, .mirrored = .no },
            });
            const item = self.widgets.style(ui, .minimap_item, .idle);
            for (content.items) |shape| {
                floatingBox(ui, .{ origin[0] + shape.x * scale, origin[1] + shape.y * scale }, .{ @max(shape.width * scale, 1), @max(shape.height * scale, 1) }, .{ .background = item.background }, 0);
            }
            const viewport = self.widgets.style(ui, .minimap_viewport, .idle);
            floatingBox(ui, .{ origin[0] + view.x * scale, origin[1] + view.y * scale }, .{ view.width * scale, view.height * scale }, .{ .background = viewport.background, .border = viewport.border, .corner_radius = viewport.corner_radius }, 1);
            ui.close();
            return before.x != view.x or before.y != view.y;
        }

        fn floatingAt(offset: [2]f32, z: i16) zui.Floating {
            return .{ .attach_to = .parent, .offset = offset, .z = z, .capture = false, .clip = .target };
        }

        fn floatingBox(ui: *Ui, offset: [2]f32, size: [2]f32, decoration: Ui.Decoration, z: i16) void {
            ui.box(.{
                .floating = floatingAt(offset, z),
                .decoration = decoration,
                .layout = .{ .sizing = .{ .width = .fixed(@max(size[0], 0)), .height = .fixed(@max(size[1], 0)) } },
            });
        }

        fn dot(ui: *Ui, look: SkinStyle, fill: ?Ui.Color, center: [2]f32, z: i16) void {
            const side = look.size[0];
            floatingBox(ui, .{ center[0] - side / 2, center[1] - side / 2 }, .{ side, side }, .{ .background = fill, .border = look.border, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape }, z);
        }

        /// The row clips once, where each floating box would clip, so a
        /// renderer that starts a layer at each clip draws it in one.
        fn columnRow(ui: *Ui, size: [2]f32, left: f32, top: f32, gap: f32, z: i16) void {
            ui.open(.{
                .floating = floatingAt(.{ 0, 0 }, z),
                .layout = .{
                    .sizing = .{ .width = .fixed(@max(size[0], 0)), .height = .fixed(@max(size[1], 0)) },
                    .padding = .{ .left = left, .top = @max(top, 0) },
                    .child_gap = gap,
                    .mirrored = .no,
                },
            });
        }

        fn columnBox(ui: *Ui, width: f32, top: f32, height: zui.Sizing, decoration: Ui.Decoration) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(@max(width, 0)), .height = .grow }, .padding = .{ .top = @max(top, 0) } } });
            defer ui.close();
            ui.box(.{ .decoration = decoration, .layout = .{ .sizing = .{ .width = .grow, .height = height } } });
        }

        /// As columns, each as tall as the line across it plus `thickness`.
        fn polyline(ui: *Ui, values: []const f32, scale: Scale, color: ?Ui.Color, thickness: f32, size: [2]f32) void {
            if (values.len == 0) return;
            const decoration: Ui.Decoration = .{ .background = color };
            if (values.len == 1) {
                const y = scale.y(values[0]);
                floatingBox(ui, .{ scale.x(0) - thickness / 2, y - thickness / 2 }, .{ thickness, thickness }, decoration, 1);
                return;
            }
            const start = scale.x(0);
            const span = scale.x(@floatFromInt(values.len - 1)) - start;
            const columns = columnCount(span);
            const column_width = span / @as(f32, @floatFromInt(columns));
            columnRow(ui, size, start, 0, 0, 1);
            defer ui.close();
            for (0..columns) |column| {
                const left = start + @as(f32, @floatFromInt(column)) * column_width;
                const from = (left - start) / scale.step;
                const to = (left + column_width - start) / scale.step;
                var top = @min(yAlong(values, scale, from), yAlong(values, scale, to));
                var bottom = @max(yAlong(values, scale, from), yAlong(values, scale, to));
                var vertex: usize = @as(usize, @intFromFloat(@floor(from))) + 1;
                while (@as(f32, @floatFromInt(vertex)) < to and vertex < values.len) : (vertex += 1) {
                    top = @min(top, scale.y(values[vertex]));
                    bottom = @max(bottom, scale.y(values[vertex]));
                }
                columnBox(ui, column_width, top - thickness / 2, .fixed(bottom - top + thickness), decoration);
            }
        }

        /// A horizontal cubic from `start` to `end`, in boxes along short
        /// segments of it, since the render commands draw no curve.
        fn curve(ui: *Ui, start: [2]f32, end: [2]f32, zoom: f32, color: ?Ui.Color, width: f32) void {
            const reach = @max(@abs(end[0] - start[0]) / 2, least_curve_reach * zoom);
            const points = [4][2]f32{ start, .{ start[0] + reach, start[1] }, .{ end[0] - reach, end[1] }, end };
            const rough_length = distance(points[0], points[1]) + distance(points[1], points[2]) + distance(points[2], points[3]);
            const segments: usize = std.math.clamp(@as(usize, @intFromFloat(@ceil(rough_length / curve_segment_length))), 2, most_curve_segments);
            const stroke = width * zoom;
            var previous = start;
            for (1..segments + 1) |segment| {
                const next = cubic(points, @as(f32, @floatFromInt(segment)) / @as(f32, @floatFromInt(segments)));
                floatingBox(
                    ui,
                    .{ @min(previous[0], next[0]) - stroke / 2, @min(previous[1], next[1]) - stroke / 2 },
                    .{ @abs(next[0] - previous[0]) + stroke, @abs(next[1] - previous[1]) + stroke },
                    .{ .background = color },
                    0,
                );
                previous = next;
            }
        }

        fn zoomed(text_style: Ui.TextStyle, zoom: f32) Ui.TextStyle {
            var scaled = singleLine(text_style);
            scaled.size *= zoom;
            scaled.line_height *= zoom;
            return scaled;
        }

        fn zoomedDot(look: SkinStyle, zoom: f32) SkinStyle {
            var scaled = look;
            scaled.size = .{ look.size[0] * zoom, look.size[1] * zoom };
            if (scaled.border) |*border| {
                border.widths.left *= zoom;
                border.widths.right *= zoom;
                border.widths.top *= zoom;
                border.widths.bottom *= zoom;
            }
            return scaled;
        }

        /// Where a port's dot is centered on the canvas, for a graph that
        /// draws edges of its own.
        ///
        /// ```zig
        /// const start = views.portOnCanvas(ui, &app.graph_view, app.nodes[0], 0, .output);
        /// ```
        pub fn portOnCanvas(self: Self, ui: *Ui, view: *const GraphView, node: GraphNode, row: usize, side: PortSide) [2]f32 {
            const look = self.widgets.style(ui, .node_graph_node, .idle);
            return rowOnCanvas(ui, view, node, look, row, onCanvas(view, portAt(node, look, @max(look.size[1], 1), row, side)));
        }

        fn rowOnCanvas(ui: *Ui, view: *const GraphView, node: GraphNode, look: SkinStyle, row: usize, point: [2]f32) [2]f32 {
            const label_center = labelRowCenterInCells(ui, look, row, view.zoom) orelse return point;
            return .{ point[0], zui_widgets.wholeSteps(ui, onCanvas(view, node.top_left)[1], .y) + label_center };
        }

        /// Below the node's top. A port's label fills one cell of a row that
        /// may be several tall, so the row's own middle can lie in another.
        fn labelRowCenterInCells(ui: *Ui, look: SkinStyle, row: usize, zoom: f32) ?f32 {
            const steps_per_unit = ui.pixelsPerUnit();
            if (steps_per_unit[1] >= steps_per_unit[0]) return null;
            const padding_top = look.padding.top * zoom * steps_per_unit[1];
            const has_line_above = if (look.border) |border| border.widths.top > 0 and padding_top > 0 else false;
            const cells_above_rows = @max(@round(padding_top), @as(f32, if (has_line_above) 1 else 0));
            const cells_per_row = @round(@max(look.size[1], 1) * zoom * steps_per_unit[1]);
            const cells_above_label = @floor(@max(cells_per_row - 1, 0) / 2);
            return (cells_above_rows + cells_per_row * @as(f32, @floatFromInt(row + 1)) + cells_above_label + 0.5) / steps_per_unit[1];
        }

        /// In the graph's units.
        fn portAt(node: GraphNode, look: SkinStyle, row_height: f32, row: usize, side: PortSide) [2]f32 {
            const y = look.padding.top + row_height * (1.5 + @as(f32, @floatFromInt(row)));
            return .{ node.top_left[0] + if (side == .output) node.width else 0, node.top_left[1] + y };
        }

        /// Where an edge leaves a port: the side of its dot away from the
        /// node, so the edge ends under the dot and never runs beneath the
        /// node's border or focus ring.
        fn outerRimOfPort(port_center: [2]f32, side: PortSide, port_radius: f32) [2]f32 {
            const outward: f32 = if (side == .output) 1 else -1;
            return .{ port_center[0] + outward * port_radius, port_center[1] };
        }

        fn withinNode(point: [2]f32, origin: [2]f32, zoom: f32) [2]f32 {
            return .{ (point[0] - origin[0]) * zoom, (point[1] - origin[1]) * zoom };
        }

        fn onCanvas(view: *const GraphView, point: [2]f32) [2]f32 {
            return .{ view.pan[0] + point[0] * view.zoom, view.pan[1] + point[1] * view.zoom };
        }
    };
}

/// Where a chart or a sparkline draws its values: point `index` at
/// `left + index * step`, `highest` at `top` and `lowest` at
/// `top + height`.
const Scale = struct {
    left: f32,
    step: f32,
    top: f32,
    height: f32,
    lowest: f32,
    highest: f32,

    fn x(scale: Scale, index: f32) f32 {
        return scale.left + index * scale.step;
    }

    /// Mid-height on a flat scale, whose span would divide by zero.
    fn y(scale: Scale, value: f32) f32 {
        const span = scale.highest - scale.lowest;
        if (!(span > 0)) return scale.top + scale.height / 2;
        return scale.top + (1 - (value - scale.lowest) / span) * scale.height;
    }
};

fn centeredInBands(scale: Scale) Scale {
    var moved = scale;
    moved.left += scale.step / 2;
    return moved;
}

/// Interpolated at fractional point `at`.
fn yAlong(values: []const f32, scale: Scale, at: f32) f32 {
    const last: f32 = @floatFromInt(values.len - 1);
    const clamped = std.math.clamp(at, 0, last);
    const lower: usize = @intFromFloat(@floor(clamped));
    const upper = @min(lower + 1, values.len - 1);
    const share = clamped - @floor(clamped);
    return scale.y(values[lower]) * (1 - share) + scale.y(values[upper]) * share;
}

fn columnCount(span: f32) usize {
    const columns: usize = @intFromFloat(@ceil(@max(span, 0) / least_column_width));
    return std.math.clamp(columns, 1, most_line_columns);
}

fn cubic(points: [4][2]f32, t: f32) [2]f32 {
    const u = 1 - t;
    const weights = [4]f32{ u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t };
    var point: [2]f32 = .{ 0, 0 };
    for (points, weights) |control, weight| {
        point[0] += control[0] * weight;
        point[1] += control[1] * weight;
    }
    return point;
}

fn distance(a: [2]f32, b: [2]f32) f32 {
    return @sqrt((b[0] - a[0]) * (b[0] - a[0]) + (b[1] - a[1]) * (b[1] - a[1]));
}

fn dotCount(canvas: [2]f32, spacing: f32) f32 {
    return @ceil(canvas[0] / spacing) * @ceil(canvas[1] / spacing);
}

fn portRows(node: GraphNode) usize {
    return @max(node.inputs.len, node.outputs.len);
}

/// The least of 1, 2, 2.5 and 5 times a power of ten that parts `lowest`
/// to `highest` into at most `most_intervals` steps at its multiples.
fn niceStep(lowest: f64, highest: f64, most_intervals: f64) f64 {
    const span = highest - lowest;
    if (!(span > 0)) return 1;
    var magnitude = std.math.pow(f64, 10, @floor(std.math.log10(span / most_intervals)) - 1);
    while (true) : (magnitude *= 10) {
        for ([_]f64{ 1, 2, 2.5, 5 }) |multiple| {
            const step = multiple * magnitude;
            if (@ceil(highest / step - flat_span) - @floor(lowest / step + flat_span) <= most_intervals) return step;
        }
    }
}

/// The least of the steps a clock reads well, from a tenth of a second
/// to hours, that parts `duration` seconds into at most `most_intervals`.
fn timeStep(duration: f64, most_intervals: f64) f64 {
    for (clock_steps) |step| {
        if (duration / step <= most_intervals) return step;
    }
    return niceStep(0, duration / clock_steps[clock_steps.len - 1], most_intervals) * clock_steps[clock_steps.len - 1];
}

const clock_steps = [_]f64{ 0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600 };

fn decimalsOf(step: f32) u8 {
    if (step >= 1) return 0;
    if (step >= 0.1) return 1;
    if (step >= 0.01) return 2;
    return 3;
}

fn numberText(buffer: *[number_capacity]u8, value: f64, decimals: u8) []const u8 {
    const shown = if (@abs(value) < 0.5 * std.math.pow(f64, 10, -@as(f64, @floatFromInt(decimals)))) 0 else value;
    return switch (decimals) {
        0 => std.fmt.bufPrint(buffer, "{d:.0}", .{shown}),
        1 => std.fmt.bufPrint(buffer, "{d:.1}", .{shown}),
        2 => std.fmt.bufPrint(buffer, "{d:.2}", .{shown}),
        else => std.fmt.bufPrint(buffer, "{d:.3}", .{shown}),
    } catch "";
}

/// Minutes and seconds, with tenths when ticks are closer than a second.
fn timeText(buffer: *[number_capacity]u8, seconds: f64, tick: f64) []const u8 {
    const minutes: u64 = @intFromFloat(@floor(seconds / 60));
    const rest = seconds - @as(f64, @floatFromInt(minutes)) * 60;
    if (tick < 1) return std.fmt.bufPrint(buffer, "{d}:{d:0>4.1}", .{ minutes, rest }) catch "";
    return std.fmt.bufPrint(buffer, "{d}:{d:0>2}", .{ minutes, @as(u64, @intFromFloat(@round(rest))) }) catch "";
}

fn pointCount(all: []const Series) usize {
    var count: usize = 0;
    for (all) |one| count = @max(count, one.values.len);
    return count;
}

fn pointName(buffer: *[number_capacity]u8, x_labels: []const []const u8, point: usize) []const u8 {
    if (point < x_labels.len) return x_labels[point];
    return std.fmt.bufPrint(buffer, "{d}", .{point + 1}) catch "";
}

fn describePoint(buffer: *[description_capacity]u8, all: []const Series, x_labels: []const []const u8, point: ?usize, decimals: u8) []const u8 {
    const at = point orelse return "";
    var name_buffer: [number_capacity]u8 = undefined;
    var written = std.fmt.bufPrint(buffer, "{s}:", .{pointName(&name_buffer, x_labels, at)}) catch return "";
    for (all, 0..) |one, index| {
        if (at >= one.values.len) continue;
        var value_buffer: [number_capacity]u8 = undefined;
        const part = std.fmt.bufPrint(buffer[written.len..], "{s} {s} {s}", .{ if (index == 0) "" else ",", one.name, numberText(&value_buffer, one.values[at], decimals) }) catch break;
        written = buffer[0 .. written.len + part.len];
    }
    return written;
}

fn markerAfter(markers: []const f64, at: f64) ?f64 {
    var nearest: ?f64 = null;
    for (markers) |marker| {
        if (marker > at + marker_tolerance and (nearest == null or marker < nearest.?)) nearest = marker;
    }
    return nearest;
}

fn markerBefore(markers: []const f64, at: f64) ?f64 {
    var nearest: ?f64 = null;
    for (markers) |marker| {
        if (marker < at - marker_tolerance and (nearest == null or marker > nearest.?)) nearest = marker;
    }
    return nearest;
}

fn levelTag(level: std.log.Level) []const u8 {
    return switch (level) {
        .err => "ERROR",
        .warn => "WARN",
        .info => "INFO",
        .debug => "DEBUG",
    };
}

fn containsSorted(sorted: []const usize, wanted: usize) bool {
    var low: usize = 0;
    var high = sorted.len;
    while (low < high) {
        const middle = low + (high - low) / 2;
        if (sorted[middle] < wanted) low = middle + 1 else high = middle;
    }
    return low < sorted.len and sorted[low] == wanted;
}

fn checkLines(comptime Lines: type) void {
    if (LineSource.isList(Lines)) return;
    const info = @typeInfo(Lines);
    const Source = if (info == .pointer and info.pointer.size == .one) info.pointer.child else Lines;
    if (@typeInfo(Source) == .@"struct" and @hasDecl(Source, "count") and @hasDecl(Source, "line")) return;
    @compileError("zui_widgets_views: codeView needs its lines as a slice of []const u8 or a value with `count()` and `line(index)`, got " ++ @typeName(Lines));
}

fn checkSeries(comptime SeriesList: type) void {
    const info = @typeInfo(SeriesList);
    const is_array = info == .pointer and info.pointer.size == .one and @typeInfo(info.pointer.child) == .array and @typeInfo(info.pointer.child).array.child == Series;
    if (!is_array) @compileError("zui_widgets_views: chart needs its series as a pointer to an array of zui_widgets_views.Series, got " ++ @typeName(SeriesList));
    const count = @typeInfo(info.pointer.child).array.len;
    if (count > most_series) @compileError(std.fmt.comptimePrint("zui_widgets_views: a chart draws at most {d} series, got {d}; show the rest in a table", .{ most_series, count }));
}

const series_parts = [most_series]zui_widgets.Part{ .chart_series_1, .chart_series_2, .chart_series_3, .chart_series_4, .chart_series_5, .chart_series_6 };

/// `widgets`' views.
///
/// ```zig
/// const views = zui_widgets_views.of(widgets);
/// ```
pub fn of(widgets: anytype) ViewsOf(@TypeOf(widgets)) {
    return .{ .widgets = widgets };
}

fn ViewsOf(comptime WidgetsType: type) type {
    if (@typeInfo(WidgetsType) == .@"struct" and @hasDecl(WidgetsType, "Ui") and @hasDecl(WidgetsType, "Skin")) {
        if (WidgetsType == zui_widgets.Widgets(WidgetsType.Ui, WidgetsType.Skin)) return Views(WidgetsType.Ui, WidgetsType.Skin);
    }
    @compileError("zui_widgets_views: of needs a zui_widgets.Widgets(Ui, Skin), got " ++ @typeName(WidgetsType));
}

/// Each view as review shows it: its `zuiPreviews`, the content it is seen
/// with, and `declare`, which declares it with one of them through any
/// `zui_widgets.Widgets`.
///
/// ```zig
/// const Glance = zui_design.Permutations(zui_widgets_views.previews.Chart, .glance);
/// zui_widgets_views.previews.Chart.declare(widgets, ui, Glance.preview(Glance.at(index)));
/// ```
pub const previews = struct {
    pub const CodeView = struct {
        pub const Content = struct { highlighted: bool = false, log: bool = false };

        pub const zuiPreviews = .{
            .code = Content{},
            .highlighted = Content{ .highlighted = true },
            .log = Content{ .log = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var following = false;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(preview_height) } } });
            if (content.log) {
                of(widgets).codeView(ui, .of("preview.log"), &preview_log, .{ .follow_tail = &following, .level = previewLevel, .label = "Service log" });
            } else {
                of(widgets).codeView(ui, .of("preview.code"), &preview_code, .{
                    .highlighted_lines = if (content.highlighted) &.{ 2, 3 } else &.{},
                    .current_line = if (content.highlighted) 5 else null,
                    .label = "main.zig",
                });
            }
            ui.close();
        }

        fn previewLevel(_: usize, line: []const u8) ?std.log.Level {
            if (std.mem.indexOf(u8, line, "failed") != null) return .err;
            if (std.mem.indexOf(u8, line, "slow") != null) return .warn;
            return .info;
        }
    };

    pub const Sparkline = struct {
        pub const Content = struct { shade_area: bool = true, baseline: bool = false };

        pub const zuiPreviews = .{
            .shade_area = Content{},
            .line = Content{ .shade_area = false },
            .baseline = Content{ .baseline = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            of(widgets).sparkline(ui, .of("preview.sparkline"), &preview_latency, .{
                .shade_area = content.shade_area,
                .baseline = if (content.baseline) 40 else null,
                .label = "p95 latency",
                .width = .fixed(preview_narrow_width),
            });
        }
    };

    pub const Chart = struct {
        pub const Content = struct { kind: ChartKind = .bar, series: enum { one, three, six } = .six };

        pub const zuiPreviews = .{
            .bars = Content{},
            .lines = Content{ .kind = .line, .series = .three },
            .single = Content{ .series = .one },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const views = of(widgets);
            switch (content.series) {
                .one => _ = views.chart(ui, .of("preview.chart"), preview_series[0..1], .{ .kind = content.kind, .x_labels = &preview_months, .label = "Revenue", .height = .fixed(preview_height) }),
                .three => _ = views.chart(ui, .of("preview.chart"), preview_series[0..3], .{ .kind = content.kind, .x_labels = &preview_months, .label = "Revenue, costs and margin", .height = .fixed(preview_height) }),
                .six => _ = views.chart(ui, .of("preview.chart"), &preview_series, .{ .kind = content.kind, .x_labels = &preview_months, .label = "Revenue by region", .height = .fixed(preview_height) }),
            }
        }
    };

    pub const Timeline = struct {
        pub const Content = struct { marked: bool = false };

        pub const zuiPreviews = .{
            .plain = Content{},
            .marked = Content{ .marked = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var playhead: f64 = 42;
            _ = of(widgets).timeline(ui, .of("preview.timeline"), &playhead, .{
                .duration = 150,
                .markers = if (content.marked) &.{ 20, 95 } else &.{},
                .ranges = if (content.marked) &.{.{ .start = 30, .end = 70 }} else &.{},
                .label = "Clip",
            });
        }
    };

    pub const NodeGraph = struct {
        pub const Content = struct { selected: bool = false };

        pub const zuiPreviews = .{
            .graph = Content{},
            .selected = Content{ .selected = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var nodes = preview_nodes;
            var view: GraphView = .{ .pan = .{ 16, 16 }, .selected = if (content.selected) 1 else null };
            _ = of(widgets).nodeGraph(ui, .of("preview.node_graph"), .{ .nodes = &nodes, .edges = &preview_edges }, &view, .{ .label = "Shader", .height = .fixed(preview_height) });
        }
    };

    pub const Minimap = struct {
        pub const Content = struct { items: bool = true };

        pub const zuiPreviews = .{
            .items = Content{},
            .empty = Content{ .items = false },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var view: zui.Rect = .{ .x = 120, .y = 60, .width = 400, .height = 240 };
            _ = of(widgets).minimap(ui, .of("preview.minimap"), .{ .size = .{ 960, 600 }, .items = if (content.items) &preview_blocks else &.{} }, &view, .{});
        }
    };

    pub const all = .{ CodeView, Sparkline, Chart, Timeline, NodeGraph, Minimap };

    const preview_height = 200;
    const preview_narrow_width = 240;

    const preview_code = [_][]const u8{
        "const std = @import(\"std\");",
        "",
        "pub fn main() !void {",
        "    const greeting = \"hello\";",
        "    std.debug.print(\"{s}\\n\", .{greeting});",
        "    try run();",
        "}",
        "",
        "fn run() !void {}",
    };

    const preview_log = [_][]const u8{
        "09:41:02 harbor started on port 8080",
        "09:41:03 connected to the fleet database",
        "09:41:05 request /status took 12 ms",
        "09:41:07 request /ships was slow: 840 ms",
        "09:41:08 request /ships took 31 ms",
        "09:41:09 sync with berth 4 failed: timeout",
        "09:41:10 retrying berth 4",
        "09:41:12 request /status took 9 ms",
        "09:41:13 request /manifest took 22 ms",
        "09:41:15 request /ships took 28 ms",
        "09:41:16 berth 4 back online",
        "09:41:18 request /status took 11 ms",
        "09:41:21 request /manifest was slow: 610 ms",
        "09:41:23 request /status took 10 ms",
    };

    const preview_latency = [_]f32{ 32, 35, 31, 44, 52, 47, 39, 36, 41, 38, 45, 49, 43, 37, 33, 36 };

    const preview_months = [_][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun" };

    const preview_series = [_]Series{
        .{ .name = "Revenue", .values = &.{ 42, 51, 48, 60, 64, 58 } },
        .{ .name = "Costs", .values = &.{ 30, 33, 35, 36, 41, 39 } },
        .{ .name = "Margin", .values = &.{ 12, 18, 13, 24, 23, 19 } },
        .{ .name = "North", .values = &.{ 8, 11, 9, 14, 16, 12 } },
        .{ .name = "South", .values = &.{ 21, 19, 24, 22, 27, 25 } },
        .{ .name = "Online", .values = &.{ 5, 9, 14, 18, 22, 29 } },
    };

    const preview_nodes = [_]GraphNode{
        .{ .title = "Texture", .top_left = .{ 0, 0 }, .outputs = &.{ "Color", "Alpha" }, .width = 128 },
        .{ .title = "Mix", .top_left = .{ 176, 24 }, .inputs = &.{ "A", "B" }, .outputs = &.{"Out"}, .width = 112 },
        .{ .title = "Output", .top_left = .{ 336, 8 }, .inputs = &.{"Color"}, .width = 112 },
    };

    const preview_edges = [_]GraphEdge{
        .{ .from = .{ .node = 0, .port = 0 }, .to = .{ .node = 1, .port = 0 } },
        .{ .from = .{ .node = 0, .port = 1 }, .to = .{ .node = 1, .port = 1 } },
        .{ .from = .{ .node = 1, .port = 0 }, .to = .{ .node = 2, .port = 0 } },
    };

    const preview_blocks = [_]zui.Rect{
        .{ .x = 40, .y = 40, .width = 240, .height = 120 },
        .{ .x = 360, .y = 80, .width = 200, .height = 160 },
        .{ .x = 640, .y = 40, .width = 280, .height = 100 },
        .{ .x = 160, .y = 320, .width = 320, .height = 200 },
        .{ .x = 600, .y = 360, .width = 240, .height = 180 },
    };
};

/// Measured for a line's height, which no text of the line may outgrow.
const line_sample = "Ag";
const latest_label = "Jump to latest";
const number_capacity = 32;
const description_capacity = 256;
const scroll_away_tolerance = 0.5;
const page_steps = 10;
/// A share of a span too small to draw apart from none.
const flat_span = 1e-6;
const fallback_sparkline_width = 120;
const fallback_plot_size: [2]f32 = .{ 400, 200 };
const most_line_columns = 240;
const least_column_width = 2;
const most_grid_intervals = 5;
/// The share of each point's band between its bars and the next point's.
const bar_gap_share = 0.25;
const x_label_gap = 8;
const default_timeline_steps = 100;
const timeline_label_spacing = 80;
const minor_ticks_per_major = 5;
const least_tick_spacing = 6;
const marker_tolerance = 1e-9;
const key_pan_steps = 2;
const key_zoom_factor = 1.25;
const least_dot_spacing = 12;
const most_grid_dots = 1024;
/// Horizontal, from each port, at a zoom of 1.
const least_curve_reach = 40;
const curve_segment_length = 4;
const most_curve_segments = 64;
const minimap_key_steps = 10;

test {
    _ = @import("tests.zig");
}
