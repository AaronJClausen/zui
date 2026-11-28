//! ```sh
//! zig build bench                          # print the table
//! zig build bench -- --check-targets       # fail if a SPEC.md §20.2 budget is missed
//! zig build bench -- --json results.json   # save each scenario's fastest build
//! zig build bench -- --core 3              # pin to core 3 and raise the priority
//! ```
//!
//! Always ReleaseFast. Times only the scene builder's phase: each frame is
//! declared and laid out first, untimed.

const std = @import("std");
const zui = @import("zui");
const zui_draw = @import("zui_draw");
const machine = @import("zui_bench_machine");
const scenarios = @import("scenarios.zig");
const Io = std.Io;

const warmup_frames = 20;
const timed_frames = 400;

const Measurement = struct {
    name: []const u8,
    commands: usize,
    kinds: std.EnumArray(zui_draw.Kind, u32),
    batches: usize,
    min_ns: u64,
    median_ns: u64,
    p95_ns: u64,
    target_ns: u64,
};

fn measure(comptime Scenario: type, io: Io, gpa: std.mem.Allocator) !Measurement {
    var counting: CountingAllocator = .{ .backing = gpa };
    const frames = try gpa.create(scenarios.Frames(Scenario));
    defer gpa.destroy(frames);
    try frames.init(counting.allocator(), io);
    defer frames.deinit(counting.allocator());
    const allocations_after_init = counting.allocations;

    for (0..warmup_frames) |_| {
        const frame = frames.nextFrame();
        frames.build(frame);
        frames.release(frame);
    }
    var times: [timed_frames]u64 = undefined;
    var commands: usize = 0;
    for (&times) |*time| {
        const frame = frames.nextFrame();
        const start = Io.Timestamp.now(io, .awake);
        frames.build(frame);
        const end = Io.Timestamp.now(io, .awake);
        time.* = @intCast(start.durationTo(end).nanoseconds);
        commands = frame.commands().len;
        frames.release(frame);
    }
    if (counting.allocations != allocations_after_init) return error.FramesAllocated;
    const scene = frames.builder.scene();
    scene.diagnostics.check() catch |err| {
        std.debug.print("{s}: the scene left out {any}\n", .{ Scenario.name, scene.diagnostics.left_out.values });
        return err;
    };
    std.mem.sortUnstable(u64, &times, {}, std.sort.asc(u64));
    return .{
        .name = Scenario.name,
        .commands = commands,
        .kinds = scenarios.countKinds(scene),
        .batches = scene.batches.len,
        .min_ns = times[0],
        .median_ns = times[timed_frames / 2],
        .p95_ns = times[timed_frames * 95 / 100],
        .target_ns = Scenario.target_ns,
    };
}

const CountingAllocator = struct {
    backing: std.mem.Allocator,
    allocations: usize = 0,

    fn allocator(self: *CountingAllocator) std.mem.Allocator {
        return .{ .ptr = self, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    fn alloc(context: *anyopaque, len: usize, alignment: std.mem.Alignment, return_address: usize) ?[*]u8 {
        const self: *CountingAllocator = @ptrCast(@alignCast(context));
        self.allocations += 1;
        return self.backing.rawAlloc(len, alignment, return_address);
    }

    fn resize(context: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, return_address: usize) bool {
        const self: *CountingAllocator = @ptrCast(@alignCast(context));
        self.allocations += 1;
        return self.backing.rawResize(memory, alignment, new_len, return_address);
    }

    fn remap(context: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, return_address: usize) ?[*]u8 {
        const self: *CountingAllocator = @ptrCast(@alignCast(context));
        self.allocations += 1;
        return self.backing.rawRemap(memory, alignment, new_len, return_address);
    }

    fn free(context: *anyopaque, memory: []u8, alignment: std.mem.Alignment, return_address: usize) void {
        const self: *CountingAllocator = @ptrCast(@alignCast(context));
        self.backing.rawFree(memory, alignment, return_address);
    }
};

const Options = struct {
    json_path: ?[]const u8 = null,
    check_targets: bool = false,
    core: ?u32 = null,
};

fn parseOptions(arguments: []const [:0]const u8) !Options {
    var options: Options = .{};
    var index: usize = 1;
    while (index < arguments.len) : (index += 1) {
        const argument = arguments[index];
        const has_value = index + 1 < arguments.len;
        if (std.mem.eql(u8, argument, "--json") and has_value) {
            index += 1;
            options.json_path = arguments[index];
        } else if (std.mem.eql(u8, argument, "--check-targets")) {
            options.check_targets = true;
        } else if (std.mem.eql(u8, argument, "--core") and has_value) {
            index += 1;
            options.core = std.fmt.parseInt(u32, arguments[index], 10) catch {
                std.debug.print("--core needs a core number, got \"{s}\"\n", .{arguments[index]});
                return error.InvalidArgument;
            };
        } else {
            std.debug.print("unknown argument \"{s}\"; expected --json <path>, --check-targets or --core <n>\n", .{argument});
            return error.UnknownArgument;
        }
    }
    return options;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    const arena = init.arena.allocator();
    const options = try parseOptions(try init.minimal.args.toSlice(arena));
    if (options.core) |core| {
        machine.pinToCore(core, .thread) catch |err| {
            std.debug.print("could not pin to core {d}: {t}\n", .{ core, err });
            return err;
        };
        machine.raisePriority() catch |err| std.debug.print("pinned to core {d}, but could not raise the priority: {t}\n", .{ core, err });
    }

    var measurements: [scenarios.Scenarios.len]Measurement = undefined;
    inline for (scenarios.Scenarios, &measurements) |Scenario, *measurement| measurement.* = try measure(Scenario, io, gpa);

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = Io.File.stdout().writer(io, &stdout_buffer);
    const out = &stdout_writer.interface;
    const missed = try printMeasurements(out, &measurements);
    try out.flush();
    if (options.json_path) |path| try writeJson(io, path, &measurements);
    if (options.check_targets and missed) return error.TargetMissed;
}

/// Prints the table and the per-frame budgets of SPEC.md §20.2, and returns
/// whether any was missed.
fn printMeasurements(out: *Io.Writer, measurements: []const Measurement) !bool {
    var missed = false;
    try out.print("{s:<26} {s:>8} {s:>10} {s:>10} {s:>7} {s:>11} {s:>11} {s:>11} {s:>8} {s:>13} {s:>10}\n", .{ "scenario", "commands", "rectangles", "glyphs", "batches", "build min", "build med", "build p95", "ns/prim", "build budget", "one batch" });
    for (measurements) |measurement| {
        const primitive_count = sum(measurement.kinds);
        const per_primitive = @as(f64, @floatFromInt(measurement.min_ns)) / @as(f64, @floatFromInt(@max(1, primitive_count)));
        const met_time = measurement.min_ns <= measurement.target_ns;
        const one_batch = measurement.batches == 1;
        if (!met_time or !one_batch) missed = true;
        var budget_buffer: [32]u8 = undefined;
        const budget = std.fmt.bufPrint(&budget_buffer, "{s} {d:.0}us", .{ if (met_time) "ok" else "MISS", microseconds(measurement.target_ns) }) catch unreachable;
        try out.print("{s:<26} {d:>8} {d:>10} {d:>10} {d:>7} {d:>9.1}us {d:>9.1}us {d:>9.1}us {d:>8.1} {s:>13} {s:>10}\n", .{
            measurement.name,
            measurement.commands,
            measurement.kinds.get(.rectangle),
            measurement.kinds.get(.glyph),
            measurement.batches,
            microseconds(measurement.min_ns),
            microseconds(measurement.median_ns),
            microseconds(measurement.p95_ns),
            per_primitive,
            budget,
            if (one_batch) "ok" else "MISS",
        });
    }
    try out.print("a primitive: {d} bytes; {d} with ExtendedColor\n", .{ @sizeOf(zui_draw.Primitives(zui.Color).Primitive), @sizeOf(zui_draw.Primitives(zui.ExtendedColor).Primitive) });
    try out.writeAll("allocations after init: 0 in every scenario\n");
    return missed;
}

fn sum(kinds: std.EnumArray(zui_draw.Kind, u32)) u32 {
    var total: u32 = 0;
    for (kinds.values) |count| total += count;
    return total;
}

fn microseconds(nanoseconds: u64) f64 {
    return @as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_us;
}

fn writeJson(io: Io, path: []const u8, measurements: []const Measurement) !void {
    const file = try Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [1024]u8 = undefined;
    var file_writer = file.writer(io, &buffer);
    const writer = &file_writer.interface;
    try writer.writeAll("{\n");
    for (measurements, 0..) |measurement, index| {
        try writer.print("  \"{s}, build\": {d}{s}\n", .{ measurement.name, measurement.min_ns, if (index + 1 < measurements.len) "," else "" });
    }
    try writer.writeAll("}\n");
    try writer.flush();
}
