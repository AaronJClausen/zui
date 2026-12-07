const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_wire = @import("zui_wire");
const zui_tour = @import("zui_tour");
const zui_truetype = @import("zui_truetype");
const zui_webgl = @import("zui_webgl");

pub const SteppedIo = @import("stepped_io.zig").SteppedIo;
pub const Stopwatch = zui_tour.Stopwatch;

pub const kit = zui_tour.Kit(.{ .Renderer = zui_webgl.Renderer, .FontSystem = zui_truetype.Text, .inspector = false, .renderer_name = "the browser" });
pub const Ui = kit.Ui;
pub const Tour = zui_tour.Tour(kit);

pub const App = zui_tour.App(.{ .Host = PageHost, .Renderer = PageRenderer, .Text = zui_truetype.Text, .inspector = false, .renderer_name = "the browser" });

/// Given the same instants, records and draw times, and a `.steady` stopwatch,
/// it writes the same bytes in a worker as natively.
pub const TourSession = struct {
    /// The same wherever the tour runs, since it changes what is drawn: a photo
    /// tile waits to start loading while sixteen tasks hold a thread.
    pub const thread_count = 16;

    gpa: std.mem.Allocator,
    stepped: *SteppedIo,
    session: *zui_app.Session(App),
    decoder: zui_wire.Decoder(App.Ui),
    encoder: zui_wire.Encoder(App.Ui),
    received: zui.RecordBuilder,
    pending_records: []u8,
    pending_end: usize = 0,
    read_start: usize = 0,
    records_header_read: bool = false,
    measured: ?struct { viewport: [2]f32, scale: [2]f32 } = null,
    frame_bytes: []u8,
    written: ?[]const u8 = null,
    fingerprint: ?u64 = null,
    header_written: bool = false,
    /// After a frame that did not fit, the next cannot be changes from one the
    /// page never received.
    key_frame_next: bool = false,
    next: zui.NextFrame = .on_event,

    pub const Options = struct {
        max_pending_record_bytes: usize = 256 * 1024,
        /// The most bytes one frame is written in: at least a key frame of
        /// every command.
        max_frame_bytes: usize = 4 << 20,
        stopwatch: Stopwatch = .{ .steady = .{} },
    };

    pub const FrameError = zui_wire.HeaderError || error{
        UnexpectedFrame,
        RecordsExceedCapacity,
        FrameTooLarge,
    };

    pub fn init(self: *TourSession, gpa: std.mem.Allocator, stepped: *SteppedIo, options: Options) !void {
        self.* = .{
            .gpa = gpa,
            .stepped = stepped,
            .session = undefined,
            .decoder = undefined,
            .encoder = undefined,
            .received = undefined,
            .pending_records = &.{},
            .frame_bytes = &.{},
        };
        self.decoder = try .init(gpa, .of(App.Ui));
        errdefer self.decoder.deinit(gpa);
        self.encoder = try .init(gpa);
        errdefer self.encoder.deinit(gpa);
        const event_buffer = try gpa.alloc(zui.Event, App.Ui.limits.max_events_per_frame);
        errdefer gpa.free(event_buffer);
        const text_buffer = try gpa.alloc(u8, @as(usize, App.Ui.limits.max_text_input_bytes) + App.Ui.limits.max_dropped_path_bytes);
        errdefer gpa.free(text_buffer);
        self.received = .init(event_buffer, text_buffer);
        self.pending_records = try gpa.alloc(u8, options.max_pending_record_bytes);
        errdefer gpa.free(self.pending_records);
        self.frame_bytes = try gpa.alloc(u8, options.max_frame_bytes);
        errdefer gpa.free(self.frame_bytes);

        self.session = try gpa.create(zui_app.Session(App));
        errdefer gpa.destroy(self.session);
        self.session.host.page = self;
        try self.session.start(.{ .gpa = gpa, .io = stepped.io() }, .{ .notify = ignoreNotice });
        self.session.app.stopwatch = options.stopwatch;
    }

    pub fn deinit(self: *TourSession) void {
        const gpa = self.gpa;
        self.session.stop();
        gpa.destroy(self.session);
        gpa.free(self.frame_bytes);
        gpa.free(self.pending_records);
        gpa.free(self.received.text_buffer);
        gpa.free(self.received.event_buffer);
        self.encoder.deinit(gpa);
        self.decoder.deinit(gpa);
    }

    pub fn perf(self: *const TourSession) *const zui_tour.Perf {
        return &self.session.app.tour.perf;
    }

    pub fn roomForRecords(self: *TourSession, count: usize) error{RecordsExceedCapacity}![]u8 {
        if (self.read_start != 0) {
            const unread_count = self.pending_end - self.read_start;
            std.mem.copyForwards(u8, self.pending_records[0..unread_count], self.pending_records[self.read_start..self.pending_end]);
            self.pending_end = unread_count;
            self.read_start = 0;
        }
        if (count > self.pending_records.len - self.pending_end) return error.RecordsExceedCapacity;
        return self.pending_records[self.pending_end..][0..count];
    }

    pub fn receivedRecords(self: *TourSession, count: usize) void {
        std.debug.assert(count <= self.pending_records.len - self.pending_end);
        self.pending_end += count;
    }

    /// The bytes returned are valid until the next call.
    pub fn frame(self: *TourSession, now_milliseconds: f64, previous_draw_milliseconds: f64) anyerror!?[]const u8 {
        const now: zui.Instant = .fromNanoseconds(@intFromFloat(@max(0, now_milliseconds) * std.time.ns_per_ms));
        self.stepped.step(now.nanoseconds);
        self.received.begin(.{ .now = now, .viewport = .{ 0, 0 } });
        try self.takeRecords();
        if (self.measured == null) return null;

        self.session.renderer.drew(previous_draw_milliseconds);
        self.written = null;
        self.next = (try self.session.step()) orelse .on_event;
        return self.written;
    }

    /// Tasks run only inside a frame, so the page wakes them by calling `frame`.
    pub fn nextWake(self: *const TourSession) zui.NextFrame {
        const task_nanoseconds = self.stepped.nextWakeNanoseconds() orelse return self.next;
        return self.next.sooner(.{ .at = .fromNanoseconds(@intCast(@max(0, task_nanoseconds))) });
    }

    fn pollInto(self: *TourSession, record: *zui.RecordBuilder) void {
        const measured = self.measured.?;
        const zoom = record.params.zoom;
        record.begin(.{ .now = self.received.params.now, .viewport = .{ measured.viewport[0] / zoom, measured.viewport[1] / zoom }, .scale = measured.scale });
        for (self.received.events()) |event| switch (event) {
            .text => |text| record.appendText(text),
            .files_dropped => |drop| record.appendFilesDropped(drop),
            else => record.append(event),
        };
        record.dropped_events +|= self.received.dropped_events;
        record.dropped_text_bytes +|= self.received.dropped_text_bytes;
    }

    fn writeFrame(self: *TourSession, declared: *const App.Ui.Frame) error{FrameTooLarge}!void {
        var writer: std.Io.Writer = .fixed(self.frame_bytes);
        self.writeFrameTo(&writer, declared) catch {
            self.key_frame_next = true;
            return error.FrameTooLarge;
        };
        self.written = writer.buffered();
    }

    fn writeFrameTo(self: *TourSession, writer: *std.Io.Writer, declared: *const App.Ui.Frame) zui_wire.WriteError!void {
        if (!self.header_written) try zui_wire.writeHeader(writer, self.fingerprint);
        if (self.key_frame_next) try self.encoder.writeKeyFrame(writer, declared) else try self.encoder.writeFrame(writer, declared);
        self.header_written = true;
        self.key_frame_next = false;
    }

    fn takeRecords(self: *TourSession) FrameError!void {
        while (true) {
            var reader: std.Io.Reader = .fixed(self.pending_records[self.read_start..self.pending_end]);
            if (!self.records_header_read) {
                zui_wire.readHeader(&reader, null) catch |err| return self.waitingFor(err);
                self.read_start += reader.seek;
                self.records_header_read = true;
                continue;
            }
            const message = (self.decoder.next(&reader) catch |err| return self.waitingFor(err)) orelse return;
            self.read_start += reader.seek;
            const record = switch (message) {
                .record => |record| record,
                .frame => return error.UnexpectedFrame,
            };
            self.measured = .{ .viewport = record.params.viewport, .scale = record.params.scale };
            for (record.events) |event| switch (event) {
                .text => |text| self.received.appendText(text),
                .files_dropped => |drop| self.received.appendFilesDropped(drop),
                else => self.received.append(event),
            };
        }
    }

    /// A partial record is read again once the rest has arrived.
    fn waitingFor(self: *const TourSession, err: zui_wire.HeaderError) FrameError!void {
        if (err != error.EndOfStream) return err;
        const record_fills_every_byte_held = self.pending_end - self.read_start == self.pending_records.len;
        if (record_fills_every_byte_held) return error.RecordsExceedCapacity;
    }

    fn ignoreNotice(_: zui_app.Notice) void {}
};

pub const PageHost = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.wire);

    page: *TourSession,

    pub fn init(_: *PageHost, _: std.Io, _: zui.WindowOptions) !void {}

    pub fn deinit(_: *PageHost) void {}

    pub fn zuiPoll(self: *PageHost, _: zui.WindowId, record: *zui.RecordBuilder) bool {
        self.page.pollInto(record);
        return true;
    }

    /// The page asks `nextWake` after each step, so a wake has nothing to end.
    pub fn zuiWaker(self: *PageHost) zui.Waker {
        return .{ .context = self, .wakeFn = ignoreWake };
    }

    pub fn zuiSurface(self: *PageHost, window: zui.WindowId) zui.Surface {
        const measured = self.page.measured orelse return .{ .window = window, .pixel_size = .{ 0, 0 }, .scale = 1, .path = .{ .wire = .{ .connection = self.page } } };
        var pixel_size: [2]u32 = undefined;
        for (&pixel_size, measured.viewport, measured.scale) |*pixels, units, scale| pixels.* = std.math.lossyCast(u32, @round(units * scale));
        return .{ .window = window, .pixel_size = pixel_size, .scale = measured.scale[0], .path = .{ .wire = .{ .connection = self.page } } };
    }

    /// A frame's requests reach the page inside its wire bytes.
    pub fn zuiApply(_: *PageHost, _: zui.WindowId, _: zui.HostRequests) void {}

    fn ignoreWake(_: *anyopaque) void {}
};

pub const PageRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.wire);
    pub const zui_commands = zui_webgl.Renderer.zui_commands;
    pub const zui_corner_shapes = zui_webgl.Renderer.zui_corner_shapes;
    pub const zui_extended_color = zui_webgl.Renderer.zui_extended_color;
    pub const ImageHandle = zui_webgl.Renderer.ImageHandle;
    pub const MaterialHandle = zui_webgl.Renderer.MaterialHandle;

    smoothed_draw_microseconds: ?f32 = null,

    pub fn init(_: *PageRenderer, setup: zui.RendererSetup, text: anytype) error{ SurfaceRequired, UnsupportedSurface }!void {
        (try pageOf(setup.surface orelse return error.SurfaceRequired)).fingerprint = zui_wire.fingerprintOf(text);
    }

    pub fn zuiSubmit(_: *PageRenderer, surface: zui.Surface, frame: anytype) error{ UnsupportedSurface, FrameTooLarge }!void {
        try (try pageOf(surface)).writeFrame(frame);
    }

    pub fn drew(self: *PageRenderer, milliseconds: f64) void {
        const microseconds: f32 = @floatCast(milliseconds * std.time.us_per_ms);
        self.smoothed_draw_microseconds = if (self.smoothed_draw_microseconds) |smoothed| smoothed * 0.95 + microseconds * 0.05 else microseconds;
    }

    pub fn submitMicroseconds(self: *const PageRenderer) f32 {
        return self.smoothed_draw_microseconds orelse 0;
    }

    fn pageOf(surface: zui.Surface) error{UnsupportedSurface}!*TourSession {
        return switch (surface.path) {
            .wire => |link| @ptrCast(@alignCast(link.connection)),
            else => error.UnsupportedSurface,
        };
    }
};
