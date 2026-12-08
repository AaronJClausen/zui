const std = @import("std");
const zui = @import("zui");
const zui_appearance = @import("zui_appearance");
const zui_wire = @import("zui_wire");
const ui_types = @import("ui.zig");

const Ui = ui_types.Ui;

/// The window of a served application: the application's frames while it
/// draws them, and a screen of its own for every other state of the
/// connection. It points into itself and into its host, so it stays where
/// `start` found it.
///
/// ```zig
/// try viewer.start(gpa, io, &text, address, host.zuiWaker());
/// defer viewer.stop();
/// while (try viewer.turn(host, &renderer)) {}
/// ```
pub const Viewer = struct {
    pub const State = enum {
        connecting,
        waiting_for_first_frame,
        live,
        closed,
        failed,
    };

    gpa: std.mem.Allocator,
    io: std.Io,
    text: *ui_types.Text,
    address: std.Io.net.IpAddress,
    waker: zui.Waker,
    state: State,
    problem: ?anyerror,
    reaching: struct {
        finished: std.atomic.Value(bool) = .init(false),
        stream: ?std.Io.net.Stream = null,
        failure: ?anyerror = null,
    },
    tasks: std.Io.Group,
    client: zui_wire.Client(Ui),
    client_started: bool,
    local: Ui,
    events: []zui.Event,
    text_bytes: []u8,
    builder: zui.RecordBuilder,
    designs: [1]zui.design.Design,
    appearance: zui_appearance.State(ui_types.Tokens),

    pub fn start(viewer: *Viewer, gpa: std.mem.Allocator, io: std.Io, text: *ui_types.Text, address: std.Io.net.IpAddress, waker: zui.Waker) !void {
        viewer.* = .{
            .gpa = gpa,
            .io = io,
            .text = text,
            .address = address,
            .waker = waker,
            .state = .connecting,
            .problem = null,
            .reaching = .{},
            .tasks = .init,
            .client = undefined,
            .client_started = false,
            .local = undefined,
            .events = undefined,
            .text_bytes = undefined,
            .builder = undefined,
            .designs = undefined,
            .appearance = undefined,
        };
        viewer.events = try gpa.alloc(zui.Event, Ui.limits.max_events_per_frame);
        errdefer gpa.free(viewer.events);
        viewer.text_bytes = try gpa.alloc(u8, @as(u32, Ui.limits.max_text_input_bytes) + Ui.limits.max_dropped_path_bytes);
        errdefer gpa.free(viewer.text_bytes);
        viewer.builder = .init(viewer.events, viewer.text_bytes);
        viewer.local = try .init(gpa, io, text);
        errdefer viewer.local.deinit(gpa);
        viewer.designs = .{try ui_types.design(text)};
        viewer.appearance = .{ .designs = &viewer.designs };
        try viewer.tasks.concurrent(io, reach, .{viewer});
    }

    pub fn stop(viewer: *Viewer) void {
        viewer.tasks.cancel(viewer.io);
        if (viewer.client_started) {
            viewer.client.deinit();
        } else if (viewer.reaching.stream) |stream| stream.close(viewer.io);
        viewer.local.deinit(viewer.gpa);
        viewer.gpa.free(viewer.text_bytes);
        viewer.gpa.free(viewer.events);
    }

    /// One turn of the window's loop: false once the window has closed.
    pub fn turn(viewer: *Viewer, host: anytype, renderer: anytype) !bool {
        if (!host.zuiPoll(.main, viewer.activeBuilder())) return false;
        viewer.advance();
        if (viewer.client_started and (viewer.state == .waiting_for_first_frame or viewer.state == .live)) {
            viewer.client.send();
            if (viewer.client.present(host, renderer)) |presented| {
                if (presented) viewer.state = .live;
            } else |failure| viewer.fail(failure);
            if (viewer.state != .failed and viewer.client.isClosed()) viewer.state = .closed;
        }
        if (viewer.state != .live) try viewer.drawOwnScreen(host, renderer);
        host.zuiWait(.on_event);
        return true;
    }

    fn activeBuilder(viewer: *Viewer) *zui.RecordBuilder {
        return if (viewer.client_started) &viewer.client.builder else &viewer.builder;
    }

    /// Off the UI thread, so a host that does not answer never freezes the window.
    fn reach(viewer: *Viewer) std.Io.Cancelable!void {
        if (viewer.address.connect(viewer.io, .{ .mode = .stream })) |stream| {
            viewer.reaching.stream = stream;
        } else |failure| switch (failure) {
            error.Canceled => return error.Canceled,
            else => viewer.reaching.failure = failure,
        }
        viewer.reaching.finished.store(true, .release);
        viewer.waker.wake();
    }

    fn advance(viewer: *Viewer) void {
        if (viewer.state != .connecting or !viewer.reaching.finished.load(.acquire)) return;
        const stream = viewer.reaching.stream orelse return viewer.fail(viewer.reaching.failure.?);
        viewer.reaching.stream = null;
        viewer.client.init(viewer.gpa, viewer.io, stream, .{ .waker = viewer.waker, .fingerprint = zui_wire.fingerprintOf(viewer.text) }) catch |failure| return viewer.fail(failure);
        viewer.client_started = true;
        viewer.state = .waiting_for_first_frame;
    }

    fn fail(viewer: *Viewer, failure: anyerror) void {
        viewer.state = .failed;
        viewer.problem = failure;
    }

    fn drawOwnScreen(viewer: *Viewer, host: anytype, renderer: anytype) !void {
        const record = viewer.activeBuilder().record();
        viewer.local.beginFrame(&record);
        viewer.declare(&viewer.local);
        const frame = viewer.local.endFrame();
        defer viewer.local.release(frame);
        try renderer.zuiSubmit(host.zuiSurface(.main), frame);
        host.zuiApply(.main, frame.requests());
    }

    fn declare(viewer: *Viewer, ui: *Ui) void {
        _ = viewer.appearance.follow(ui.environment());
        const tokens = &viewer.appearance.tokens;
        const widgets: ui_types.Widgets = .{ .skin = .{ .tokens = tokens } };
        ui.open(.{
            .id = .of("window"),
            .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(tokens.space(.l)), .child_alignment = .{ .x = .center, .y = .center } },
            .decoration = .{ .background = tokens.colors.get(.idle).get(.background) },
        });
        defer ui.close();
        var message: [160]u8 = undefined;
        var address: [64]u8 = undefined;
        const where = std.fmt.bufPrint(&address, "{f}", .{viewer.address}) catch unreachable;
        const screen: Screen = switch (viewer.state) {
            .connecting => .{ .icon = .info, .title = "Connecting", .message = std.fmt.bufPrint(&message, "Reaching {s}.", .{where}) catch unreachable },
            .waiting_for_first_frame => .{ .icon = .info, .title = "Waiting for the first frame", .message = std.fmt.bufPrint(&message, "Connected to {s}; the application has not drawn yet.", .{where}) catch unreachable },
            .closed => .{ .icon = .alert, .title = "Connection closed", .message = "The application closed the connection." },
            .failed => failureScreen(viewer.problem.?, where, &message),
            .live => unreachable,
        };
        _ = widgets.emptyState(ui, .of("viewer.state"), .{ .icon = screen.icon, .title = screen.title, .message = screen.message });
    }

    const Screen = struct { icon: zui.design.Icon, title: []const u8, message: []const u8 };

    fn failureScreen(failure: anyerror, where: []const u8, buffer: []u8) Screen {
        if (failure == error.FontsDiffer) return .{ .icon = .danger, .title = "The fonts differ", .message = "The application measured its text with other fonts than this window draws with." };
        if (failure == error.ConnectionRefused) return .{ .icon = .danger, .title = "Could not connect", .message = std.fmt.bufPrint(buffer, "Nothing is listening at {s}.", .{where}) catch unreachable };
        return .{ .icon = .danger, .title = "The connection failed", .message = std.fmt.bufPrint(buffer, "{s}.", .{@errorName(failure)}) catch unreachable };
    }
};
