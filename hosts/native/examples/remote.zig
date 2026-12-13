const std = @import("std");
const zui_host = @import("zui_host");
const zui_app = @import("zui_app");
const zui_wire = @import("zui_wire");
const zui_truetype = @import("zui_truetype");
const zui_tour = @import("zui_tour");
const capture = @import("capture.zig");
const zui = @import("zui");
const window_renderer = @import("window_renderer.zig");

const kit = zui_tour.Kit(.{ .Renderer = window_renderer.WindowRenderer, .FontSystem = zui_truetype.Text, .inspector = false, .renderer_name = window_renderer.name ++ ", over zui_wire" });
const Ui = kit.Ui;

const Mode = union(enum) {
    serve_and_view: ?[]const u8,
    serve: u16,
    connect: u16,
};

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    switch (try parseMode(arguments)) {
        .serve => |port| {
            serve_port = port;
            try zui_app.run(TourOverWire, init, .{ .title = "zui tour over the wire" });
        },
        .connect => |port| try view(init.gpa, init.io, port, null),
        .serve_and_view => |check_path| {
            var child = try std.process.spawn(init.io, .{ .argv = &.{ arguments[0], "--serve", "0" }, .stdout = .pipe });
            defer child.kill(init.io);
            var line_buffer: [64]u8 = undefined;
            var child_output = child.stdout.?.reader(init.io, &line_buffer);
            const line = try child_output.interface.takeDelimiterExclusive('\n');
            const port = try std.fmt.parseInt(u16, std.mem.trim(u8, line, " \r"), 10);
            try view(init.gpa, init.io, port, check_path);
            const ended = try child.wait(init.io);
            std.debug.print("the tour's process ended: {any}\n", .{ended});
            if (ended != .exited or ended.exited != 0) return error.TourProcessFailed;
        },
    }
}

var serve_port: u16 = 0;

const TourOverWire = struct {
    pub const Host = zui_wire.Host(Ui);
    pub const Renderer = zui_wire.Renderer(Ui);
    pub const Text = kit.Text;

    tour: zui_tour.Tour(kit),
    sources: *zui_tour.Sources,

    pub fn init(app: *TourOverWire, start: zui_app.Start(TourOverWire)) !void {
        var address: std.Io.net.IpAddress = .{ .ip4 = .loopback(serve_port) };
        var server = try address.listen(start.io, .{});
        defer server.deinit(start.io);
        var stdout_buffer: [64]u8 = undefined;
        var stdout = std.Io.File.stdout().writer(start.io, &stdout_buffer);
        try stdout.interface.print("{d}\n", .{server.socket.address.getPort()});
        try stdout.interface.flush();
        try start.host.attach(start.gpa, try server.accept(start.io));

        app.* = .{ .tour = undefined, .sources = &app.tour.sources };
        app.tour.init(start.io, start.host.now(), start.text.fonts);
        app.tour.host_waker = start.waker;
    }

    pub fn deinit(app: *TourOverWire) void {
        app.tour.deinit();
    }

    pub fn zuiRecord(app: *TourOverWire, record: *zui.RecordBuilder) void {
        record.params.zoom = app.tour.zoom;
        for (app.tour.environment_changes.drain()) |change| record.append(.{ .environment = change });
    }

    pub fn zuiDeclare(app: *TourOverWire, ui: *Ui) void {
        app.tour.declare(ui);
    }

    pub fn zuiObserve(app: *TourOverWire, ui: *const Ui, frame: *const Ui.Frame) void {
        app.tour.observe(ui, frame);
    }

    pub fn zuiLoader(app: *TourOverWire, ui: *const Ui, _: std.Io) void {
        app.tour.afterFrame(ui);
    }
};

fn view(gpa: std.mem.Allocator, io: std.Io, port: u16, check_path: ?[]const u8) !void {
    const host = try gpa.create(zui_host.Host);
    defer gpa.destroy(host);
    host.setFieldsToDefaults();
    try host.init(io, .{ .title = "zui tour, drawn here, running elsewhere", .size = .{ 1440, 900 }, .title_bar = .custom });
    defer host.deinit();
    var text: kit.Text = undefined;
    try text.init();
    defer text.deinit();
    var renderer: window_renderer.WindowRenderer = .{};
    try renderer.init(.{ .gpa = gpa, .io = io, .surface = host.zuiSurface(.main) }, &text);
    defer renderer.deinit();
    renderer.clear_color = kit.backgroundOf(&.{});

    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(port) };
    const client = try gpa.create(zui_wire.Client(Ui));
    defer gpa.destroy(client);
    try client.init(gpa, io, try address.connect(io, .{ .mode = .stream }), .{ .waker = host.zuiWaker(), .fingerprint = zui_wire.fingerprintOf(&text) });
    defer client.deinit();

    const path = check_path orelse {
        while (try client.frame(host, &renderer)) {}
        return;
    };
    var script: Script = .{ .started_at = host.now() };
    while (client.poll(host)) {
        const now = client.builder.params.now;
        if (script.done) {
            try capture.saveClientArea(gpa, io, host.main_hwnd, path);
            std.debug.print("saved {s}\n", .{path});
            host.close();
        } else if (now.secondsSince(script.started_at) > Script.patience_seconds) {
            std.debug.print("the tour never showed {t}; {d} frames came back\n", .{ Script.steps[script.step].screen, client.framesReceived() });
            return error.CheckFailed;
        }
        script.post(&client.builder, now);
        client.send();
        if (try client.present(host, &renderer)) script.saw(client.shownFrame(), now);
        if (client.isClosed()) return error.TourClosedEarly;
        host.zuiWait(.{ .at = now.addNanoseconds(Script.poll_interval_ns) });
    }
}

const Script = struct {
    started_at: zui.Instant,
    step: usize = 0,
    pressed: bool = false,
    done: bool = false,
    messages_memory: [zui_tour.messages.memory_bytes]u8 = undefined,
    messages: ?zui_tour.messages.Messages = null,

    const patience_seconds = 20;
    const poll_interval_ns = 50 * std.time.ns_per_ms;

    const Step = struct { screen: zui_tour.Screen, key: ?zui.Key };
    const steps = [_]Step{
        .{ .screen = .dashboard, .key = null },
        shortcut(.digit_2),
        shortcut(.digit_4),
        shortcut(.digit_9),
    };

    fn shortcut(comptime key: zui.Key) Step {
        const digit = @intFromEnum(key) - @intFromEnum(zui.Key.digit_0);
        for (kit.offered_screens) |screen| {
            if (kit.shortcutDigit(screen) == digit) return .{ .screen = screen, .key = key };
        }
        @compileError("no screen of the tour answers Ctrl+" ++ @tagName(key));
    }

    fn post(self: *Script, record: *zui.RecordBuilder, now: zui.Instant) void {
        if (self.done or self.pressed) return;
        const key = steps[self.step].key orelse return;
        const control: zui.Modifiers = .{ .control = true };
        record.append(.{ .key_down = .{ .key = key, .modifiers = control, .at = now } });
        record.append(.{ .key_up = .{ .key = key, .modifiers = control, .at = now } });
        self.pressed = true;
    }

    fn saw(self: *Script, frame: anytype, now: zui.Instant) void {
        if (self.done or !showsTagline(frame, self.taglineOf(steps[self.step].screen))) return;
        std.debug.print("{t}: frame {d}, {d} commands, {d:.0} ms into the run\n", .{ steps[self.step].screen, frame.number, frame.commands().len, now.secondsSince(self.started_at) * 1000 });
        self.step += 1;
        self.pressed = false;
        self.done = self.step == steps.len;
    }

    fn taglineOf(self: *Script, screen: zui_tour.Screen) []const u8 {
        if (self.messages == null) self.messages = zui_tour.messages.initIn(&self.messages_memory);
        return zui_tour.messages.taglineOf(&self.messages.?, screen);
    }

    /// Looks for the tagline's first line, because the rail shows every screen's title.
    fn showsTagline(frame: anytype, tagline: []const u8) bool {
        for (frame.commands()) |command| switch (command.payload) {
            .text => |text| if (text.content.len >= 8 and std.mem.startsWith(u8, tagline, text.content)) return true,
            else => {},
        };
        return false;
    }
};

fn parseMode(arguments: []const [:0]const u8) !Mode {
    if (arguments.len == 1) return .{ .serve_and_view = null };
    if (arguments.len == 3) {
        const value = arguments[2];
        if (std.mem.eql(u8, arguments[1], "--check")) return .{ .serve_and_view = value };
        if (std.mem.eql(u8, arguments[1], "--serve")) return .{ .serve = try std.fmt.parseInt(u16, value, 10) };
        if (std.mem.eql(u8, arguments[1], "--connect")) return .{ .connect = try std.fmt.parseInt(u16, value, 10) };
    }
    std.debug.print("expected no arguments, --check <path.bmp>, --serve <port> or --connect <port>\n", .{});
    return error.UnknownArgument;
}
