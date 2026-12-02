const std = @import("std");
const zui = @import("zui");
const zui_profile = @import("zui_profile");
const zui_testing = @import("zui_testing");

const Profiler = zui_profile.Collector(true);
const Text = zui_testing.FixedMetricsText(u16);
const Ui = zui.Context(.{
    .limits = .{ .max_elements = 64, .max_text_bytes = 4096, .max_render_commands = 256, .measure_cache_entries = 64 },
    .Text = Text,
    .features = .{ .Tracer = Profiler.Tracer },
});

/// The problem a run injects, by `--inject`.
const Injection = enum { none, slow_function, ui_thread_read, cache_hostile, serial_reads, near_limit, idle, pool_threads };

const Options = struct {
    trace: []const u8 = "injected.trace",
    data: []const u8 = ".",
    inject: Injection = .none,
    frames: u32 = 60,
    counters: bool = true,

    fn parse(arguments: []const []const u8) !Options {
        var options: Options = .{};
        var index: usize = 0;
        while (index < arguments.len) : (index += 1) {
            const name = arguments[index];
            if (std.mem.eql(u8, name, "--no-counters")) {
                options.counters = false;
                continue;
            }
            index += 1;
            if (index == arguments.len) return error.MissingValue;
            const value = arguments[index];
            if (std.mem.eql(u8, name, "--trace")) {
                options.trace = value;
            } else if (std.mem.eql(u8, name, "--data")) {
                options.data = value;
            } else if (std.mem.eql(u8, name, "--inject")) {
                options.inject = std.meta.stringToEnum(Injection, value) orelse return error.UnknownInjection;
            } else if (std.mem.eql(u8, name, "--frames")) {
                options.frames = try std.fmt.parseInt(u32, value, 10);
            } else return error.UnknownOption;
        }
        return options;
    }
};

const tide_report_bytes = 32 << 20;
const harbor_file_bytes = 1 << 20;
const strided_table_entries = 8 << 20;
const packed_table_entries = 2048;
const stride_entries = 520;
const table_visits = 50_000;
const every_tenth_frame = 10;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const terminated_arguments = try init.minimal.args.toSlice(arena);
    const arguments = try arena.alloc([]const u8, terminated_arguments.len -| 1);
    for (arguments, terminated_arguments[1..]) |*argument, terminated| argument.* = terminated;
    const options = try Options.parse(arguments);

    const own_io = init.io;
    var data = try std.Io.Dir.cwd().openDir(own_io, options.data, .{});
    defer data.close(own_io);
    const harbor_file = try arena.alloc(u8, harbor_file_bytes);
    @memset(harbor_file, 'h');
    for ([_][]const u8{ "berths", "cranes" }) |name| try data.writeFile(own_io, .{ .sub_path = name, .data = harbor_file });
    const tide_report = try arena.alloc(u8, tide_report_bytes);
    if (options.inject == .ui_thread_read) {
        @memset(tide_report, 't');
        try data.writeFile(own_io, .{ .sub_path = "tide-report", .data = tide_report });
    }
    const strided_table = try arena.alloc(u64, if (options.inject == .cache_hostile) strided_table_entries else 1);
    for (strided_table, 0..) |*entry, index| entry.* = index;
    var packed_table: [packed_table_entries]u64 = undefined;
    for (&packed_table, 0..) |*entry, index| entry.* = index;
    const berths = try arena.alloc(u8, harbor_file_bytes);
    const cranes = try arena.alloc(u8, harbor_file_bytes);

    const config: zui_profile.Config = .{ .name = "injected", .commit = "fixture" };
    if (options.counters) {
        comptime var counted = config;
        counted.counters = comptime .initMany(&.{ .cycles, .instructions, .llc_misses });
        try Profiler.init(init.gpa, own_io, .{ .path = options.trace }, counted);
    } else {
        try Profiler.init(init.gpa, own_io, .{ .path = options.trace }, config);
    }
    defer Profiler.deinit();
    const io = Profiler.Io(own_io);
    if (options.inject == .cache_hostile) Profiler.region("tide table", std.mem.sliceAsBytes(strided_table));

    var text: Text = .{};
    var ui: Ui = try .init(init.gpa, own_io, &text);
    defer ui.deinit(init.gpa);

    var table_position: usize = 0;
    for (0..options.frames) |frame_number| {
        ui.beginFrame(&.{ .params = .{ .now = .fromNanoseconds(frame_number * 16 * std.time.ns_per_ms), .viewport = .{ 640, 384 } } });
        declareBoard(&ui, if (options.inject == .near_limit) 60 else 4);
        planBerths(own_io);
        const injected_this_frame = frame_number % every_tenth_frame == every_tenth_frame - 1;
        switch (options.inject) {
            .none, .near_limit, .idle => std.mem.doNotOptimizeAway(sumTideTable(&packed_table, 1, &table_position)),
            .pool_threads => if (frame_number == 0) try mooringsOnThreadsThatComeAndGo(init.gpa),
            .slow_function => if (injected_this_frame) chartCourse(own_io),
            .ui_thread_read => if (injected_this_frame) {
                _ = try awaitTideReport(io, data, tide_report);
            },
            .cache_hostile => std.mem.doNotOptimizeAway(sumTideTable(strided_table, stride_entries, &table_position)),
            .serial_reads => if (injected_this_frame) try loadBerthsAndCranes(io, data, berths, cranes),
        }
        const frame = ui.endFrame();
        Profiler.observe(Ui, &frame.diagnostics);
        ui.release(frame);
        if (options.inject == .idle and injected_this_frame) waitForEvents(own_io);
    }
}

const tugs = 40;

/// Runs each tug's task on a thread of its own, which ends after it, as an
/// `Io`'s pool may run each task on a thread no other task ran on.
noinline fn mooringsOnThreadsThatComeAndGo(gpa: std.mem.Allocator) !void {
    var threaded: std.Io.Threaded = undefined;
    for (0..tugs) |_| {
        threaded = .init(gpa, .{});
        defer threaded.deinit();
        const pool_io = Profiler.Io(threaded.io());
        var mooring = try pool_io.concurrent(moorTug, .{});
        mooring.await(pool_io);
    }
}

noinline fn moorTug() void {
    const zone = Profiler.zone(@src());
    defer zone.end();
}

/// Waits as a host waits for its next event between frames: in a system
/// call of its own, which no `Io` sees.
noinline fn waitForEvents(own_io: std.Io) void {
    const waiting = Profiler.waitForEvents();
    defer waiting.end();
    own_io.sleep(.fromMilliseconds(20), .awake) catch {};
}

fn declareBoard(ui: *Ui, lines: usize) void {
    const zone = Profiler.zone(@src());
    defer zone.end();
    for (0..lines) |_| declareBerth(ui);
}

fn declareBerth(ui: *Ui) void {
    const zone = Profiler.zone(@src());
    defer zone.end();
    ui.text("berth", .{});
}

noinline fn spinFor(io: std.Io, nanoseconds: u64) void {
    const start = std.Io.Timestamp.now(io, .awake);
    while (start.durationTo(std.Io.Timestamp.now(io, .awake)).toNanoseconds() < nanoseconds) {}
}

noinline fn planBerths(io: std.Io) void {
    const zone = Profiler.zone(@src());
    defer zone.end();
    spinFor(io, 500 * std.time.ns_per_us);
}

noinline fn chartCourse(io: std.Io) void {
    const zone = Profiler.zone(@src());
    defer zone.end();
    spinFor(io, 12 * std.time.ns_per_ms);
}

/// Sums `table_visits` entries a stride apart, from where the last call
/// stopped.
noinline fn sumTideTable(table: []const u64, stride: usize, position: *usize) u64 {
    const zone = Profiler.zone(@src());
    defer zone.end();
    const mask = table.len - 1;
    var sum: u64 = 0;
    var index = position.*;
    for (0..table_visits) |_| {
        sum +%= table[index];
        index = (index + stride) & mask;
    }
    position.* = index;
    return sum;
}

fn readTideReport(io: std.Io, data: std.Io.Dir, buffer: []u8) ![]u8 {
    return data.readFile(io, "tide-report", buffer);
}

noinline fn awaitTideReport(io: std.Io, data: std.Io.Dir, buffer: []u8) !usize {
    const zone = Profiler.zone(@src());
    defer zone.end();
    var report = try io.concurrent(readTideReport, .{ io, data, buffer });
    return (try report.await(io)).len;
}

noinline fn loadBerthsAndCranes(io: std.Io, data: std.Io.Dir, berths: []u8, cranes: []u8) !void {
    const zone = Profiler.zone(@src());
    defer zone.end();
    _ = try data.readFile(io, "berths", berths);
    _ = try data.readFile(io, "cranes", cranes);
}
