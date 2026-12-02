const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_truetype = @import("zui_truetype");
const viewer = @import("zui_profile_viewer");

const testing = std.testing;
const io = if (builtin.os.tag == .freestanding) std.Io.failing else testing.io;

const fixture = @import("fixture");
const fixture_trace = fixture.trace;
const fixture_report = fixture.report;

const OffscreenHost = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    closed: bool = false,

    pub fn init(_: *OffscreenHost, _: std.Io, _: zui.WindowOptions) !void {}
    pub fn deinit(_: *OffscreenHost) void {}
    pub fn close(host: *OffscreenHost) void {
        host.closed = true;
    }
    pub fn zuiPoll(_: *OffscreenHost, _: zui.WindowId, _: *zui.RecordBuilder) bool {
        return false;
    }
    pub fn zuiWaker(self: *OffscreenHost) zui.Waker {
        return .{ .context = self, .wakeFn = wake };
    }
    pub fn zuiWait(_: *OffscreenHost, _: zui.NextFrame) void {}
    pub fn zuiSurface(_: *OffscreenHost, _: zui.WindowId) zui.Surface {
        return .{ .offscreen = .{ .size = .{ 1, 1 } } };
    }
    pub fn zuiApply(_: *OffscreenHost, _: zui.WindowId, _: zui.HostRequests) void {}
    fn wake(_: *anyopaque) void {}
};

/// Draws nothing, and no optional command, so zui lowers each.
const FakeRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiSubmit(_: *FakeRenderer, _: zui.Surface, _: anytype) !void {}
};

const Viewer = viewer.App(.{ .Host = OffscreenHost, .Renderer = FakeRenderer, .Text = zui_truetype.Text, .renderer_name = "a fake renderer" });

comptime {
    _ = zui_app.Session(Viewer);
}

/// Counts every allocation, resize and remap made through it.
const CountingAllocator = struct {
    inner: std.mem.Allocator,
    calls: usize = 0,

    fn allocator(self: *CountingAllocator) std.mem.Allocator {
        return .{ .ptr = self, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    fn alloc(context: *anyopaque, length: usize, alignment: std.mem.Alignment, return_address: usize) ?[*]u8 {
        const self: *CountingAllocator = @ptrCast(@alignCast(context));
        self.calls += 1;
        return self.inner.rawAlloc(length, alignment, return_address);
    }

    fn resize(context: *anyopaque, memory: []u8, alignment: std.mem.Alignment, length: usize, return_address: usize) bool {
        const self: *CountingAllocator = @ptrCast(@alignCast(context));
        self.calls += 1;
        return self.inner.rawResize(memory, alignment, length, return_address);
    }

    fn remap(context: *anyopaque, memory: []u8, alignment: std.mem.Alignment, length: usize, return_address: usize) ?[*]u8 {
        const self: *CountingAllocator = @ptrCast(@alignCast(context));
        self.calls += 1;
        return self.inner.rawRemap(memory, alignment, length, return_address);
    }

    fn free(context: *anyopaque, memory: []u8, alignment: std.mem.Alignment, return_address: usize) void {
        const self: *CountingAllocator = @ptrCast(@alignCast(context));
        self.inner.rawFree(memory, alignment, return_address);
    }
};

/// The viewer without a window: its text measures, and nothing is drawn.
const Harness = struct {
    counting: CountingAllocator = .{ .inner = testing.allocator },
    host: OffscreenHost = .{},
    renderer: FakeRenderer = .{},
    text: Viewer.Text = .{},
    ui: Viewer.Ui = undefined,
    app: Viewer = undefined,
    frame_number: u64 = 0,

    fn init(harness: *Harness, options: viewer.Options) !void {
        const gpa = harness.counting.allocator();
        try harness.text.init();
        errdefer harness.text.deinit();
        harness.ui = try .init(gpa, io, &harness.text);
        errdefer harness.ui.deinit(gpa);
        const start: zui_app.Start(Viewer) = .{
            .gpa = gpa,
            .io = io,
            .process = null,
            .host = &harness.host,
            .renderer = &harness.renderer,
            .text = &harness.text,
            .waker = harness.host.zuiWaker(),
            .windows = {},
        };
        try harness.app.initWith(start, .{ .trace = fixture_trace, .report = fixture_report, .trace_name = "fixture.trace" }, options);
    }

    fn deinit(harness: *Harness) void {
        harness.app.deinit();
        harness.ui.deinit(harness.counting.allocator());
        harness.text.deinit();
    }

    /// Declares one frame, observes it and runs the loader; whether its
    /// diagnostics were ok.
    fn frame(harness: *Harness) bool {
        return harness.frameWith(&.{});
    }

    fn frameWith(harness: *Harness, events: []const zui.Event) bool {
        harness.frame_number += 1;
        const params: zui.FrameParams = .{ .now = harness.now(), .viewport = .{ @floatFromInt(viewer.window_size[0]), @floatFromInt(viewer.window_size[1]) } };
        harness.ui.beginFrame(&.{ .params = params, .events = events });
        harness.app.zuiDeclare(&harness.ui);
        const result = harness.ui.endFrame();
        defer harness.ui.release(result);
        harness.app.zuiObserve(&harness.ui, result);
        harness.app.zuiLoader(&harness.ui, io);
        return result.diagnostics.ok();
    }

    /// Whether the next frame draws a text run of `content`.
    fn drawsTextNow(harness: *Harness, content: []const u8) bool {
        harness.frame_number += 1;
        const params: zui.FrameParams = .{ .now = harness.now(), .viewport = .{ @floatFromInt(viewer.window_size[0]), @floatFromInt(viewer.window_size[1]) } };
        harness.ui.beginFrame(&.{ .params = params });
        harness.app.zuiDeclare(&harness.ui);
        const result = harness.ui.endFrame();
        defer harness.ui.release(result);
        for (result.commands()) |command| {
            if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return true;
        }
        return false;
    }

    fn now(harness: *const Harness) zui.Instant {
        return .fromNanoseconds(harness.frame_number * std.time.ns_per_s / 60);
    }

    /// A mouse click on the center of `element_id` as the last frame
    /// placed it.
    fn click(harness: *Harness, element_id: zui.Id) !void {
        harness.frame_number += 1;
        const params: zui.FrameParams = .{ .now = harness.now(), .viewport = .{ @floatFromInt(viewer.window_size[0]), @floatFromInt(viewer.window_size[1]) } };
        harness.ui.beginFrame(&.{ .params = params });
        harness.app.zuiDeclare(&harness.ui);
        const placed = harness.ui.endFrame();
        const rect = placed.rectOf(element_id) orelse return error.NotPlaced;
        harness.ui.release(placed);
        const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ rect.x + rect.width / 2, rect.y + rect.height / 2 }, .at = harness.now() };
        try testing.expect(harness.frameWith(&.{
            .{ .pointer_move = .{ .pointer = pointer } },
            .{ .pointer_down = .{ .pointer = pointer } },
            .{ .pointer_up = .{ .pointer = pointer } },
        }));
        try testing.expect(harness.frame());
    }
};

test "the model reads the fixture's frames, waits and I/O as the report does" {
    var model = try viewer.Model.load(testing.allocator, fixture_trace, fixture_report);
    defer model.deinit();
    try testing.expectEqual(model.report.frames.count, model.frames.len);
    const ui = model.ui_thread orelse return error.NoUiThread;
    try testing.expect(model.threads[ui].role == .ui);

    var times: [64]u64 = undefined;
    for (model.frames, times[0..model.frames.len]) |frame, *time| time.* = frame.work_ns;
    std.mem.sort(u64, times[0..model.frames.len], {}, std.sort.asc(u64));
    const median_ms = @as(f64, @floatFromInt(times[model.frames.len / 2])) / std.time.ns_per_ms;
    try testing.expectApproxEqAbs(model.report.frames.median_ms.?, median_ms, 0.01);
    try testing.expectApproxEqAbs(model.report.frames.max_ms.?, @as(f64, @floatFromInt(times[model.frames.len - 1])) / std.time.ns_per_ms, 0.01);

    var waits: usize = 0;
    var ios: usize = 0;
    for (model.threads) |thread| {
        waits += thread.waits.len;
        ios += thread.ios.len;
    }
    try testing.expectEqual(model.report.waits[0].count, waits);
    try testing.expect(ios >= model.report.io.operations[0].count);

    const waited_frame = model.slowestFrame().?;
    try testing.expect(std.mem.indexOfScalar(u32, model.report.waits[0].frames, waited_frame) != null);
    const room = try testing.allocator.alloc(viewer.Event, model.most_events_in_a_frame);
    defer testing.allocator.free(room);
    const events = model.explainFrame(waited_frame, room);
    var kinds: std.EnumSet(viewer.EventKind) = .initEmpty();
    for (events, 0..) |event, index| {
        kinds.insert(event.kind);
        if (index > 0) try testing.expect(events[index - 1].at <= event.at);
    }
    try testing.expect(kinds.contains(.zone) and kinds.contains(.io) and kinds.contains(.wait));
}

test "every screen declares with its diagnostics ok, and nothing is allocated after init" {
    var harness: Harness = .{};
    try harness.init(.{ .frames_per_screen = 3 });
    defer harness.deinit();
    const allocations_at_init = harness.counting.calls;
    for (std.enums.values(viewer.Screen)) |screen| {
        harness.app.show(screen);
        for (0..3) |_| try testing.expect(harness.frame());
    }
    for (std.enums.values(viewer.Screen)) |screen| {
        try testing.expect(harness.app.screens_shown.contains(screen));
        try testing.expect(harness.app.screens_ok.get(screen));
    }
    try testing.expectEqual(allocations_at_init, harness.counting.calls);
}

test "visiting every screen steps through them and closes the host" {
    var harness: Harness = .{};
    try harness.init(.{ .frames_per_screen = 2 });
    defer harness.deinit();
    var frames: usize = 0;
    while (!harness.host.closed and frames < 100) : (frames += 1) try testing.expect(harness.frame());
    try testing.expect(harness.host.closed);
    try testing.expectEqual(2 * std.enums.values(viewer.Screen).len, frames);
    try testing.expect(harness.app.diagnosticsOk());
}

test "a finding's frame button opens that frame's detail" {
    var harness: Harness = .{};
    try harness.init(.{});
    defer harness.deinit();
    harness.app.selectFrame(0);
    try testing.expect(harness.frame());
    const finding = harness.app.model.report.findings[0];
    try harness.click(.indexed("finding.frame", 0));
    try testing.expectEqual(viewer.Screen.frame, harness.app.screen);
    try testing.expectEqual(finding.frames[0], harness.app.selected_frame);
    try testing.expect(harness.app.events.len > 0);
    try testing.expect(harness.drawsTextNow("waited in awaitTideReport for fileReadPositional"));
}

test "the Limits screen lists the text caches' high-water marks the core reported" {
    var harness: Harness = .{};
    try harness.init(.{ .screen = .limits });
    defer harness.deinit();
    const measure_cache = for (harness.app.model.report.limits) |limit| {
        if (std.mem.eql(u8, limit.name, "measure_cache_entries")) break limit;
    } else return error.TestExpectedLimit;
    try testing.expect(measure_cache.high_water > 0);
    try testing.expect(harness.drawsTextNow("measure_cache_entries"));
    try testing.expect(harness.drawsTextNow("string_cache_entries"));
}

test "the timeline zooms about its middle, within the run" {
    var harness: Harness = .{};
    try harness.init(.{ .screen = .timeline });
    defer harness.deinit();
    try testing.expect(harness.frame());
    const span = harness.app.view_span_ns;
    harness.app.zoomBy(0.5);
    try testing.expectEqual(span / 2, harness.app.view_span_ns);
    for (0..64) |_| harness.app.zoomBy(2);
    try testing.expectEqual(harness.app.model.duration_ns, harness.app.view_span_ns);
    try testing.expect(harness.frame());
}

test "the zones sort by count, by time and by misses" {
    var model = try viewer.Model.load(testing.allocator, fixture_trace, fixture_report);
    defer model.deinit();
    const zones = model.report.zones;
    var order: [64]u16 = undefined;
    for (order[0..zones.len], 0..) |*slot, index| slot.* = @intCast(index);
    viewer.sortZones(zones, order[0..zones.len], .{ .column = 2, .descending = true });
    for (order[1..zones.len], order[0 .. zones.len - 1]) |later, earlier| try testing.expect(zones[earlier].count >= zones[later].count);
    viewer.sortZones(zones, order[0..zones.len], .{});
    for (order[1..zones.len], order[0 .. zones.len - 1]) |later, earlier| try testing.expect(zones[earlier].total_ms >= zones[later].total_ms);
}

test "a file that is not a trace, or a report of another schema, is refused" {
    try testing.expectError(error.NotATrace, viewer.Model.load(testing.allocator, "not a trace at all", fixture_report));
    try testing.expectError(error.UnknownSchema, viewer.Model.load(testing.allocator, fixture_trace, "{\"schema\": 1}"));
    try testing.expectError(error.NotAReport, viewer.Model.load(testing.allocator, fixture_trace, "not json"));
}

test "the options name the trace, its report and the screens" {
    const options = try viewer.Options.parse(&.{ "zui-profile-viewer", "run.trace", "out/report.json", "--screen", "timeline", "--visit-every-screen", "30" });
    try testing.expectEqualStrings("run.trace", options.trace_path.?);
    try testing.expectEqualStrings("out/report.json", options.report_path.?);
    try testing.expectEqual(viewer.Screen.timeline, options.screen);
    try testing.expectEqual(30, options.frames_per_screen.?);
    try testing.expectError(error.UnknownScreen, viewer.Options.parse(&.{ "zui-profile-viewer", "--screen", "flames" }));
    try testing.expectError(error.UnknownArgument, viewer.Options.parse(&.{ "zui-profile-viewer", "--fast" }));
}
