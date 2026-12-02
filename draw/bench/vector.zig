//! ```sh
//! zig build bench-vector                 # print the table
//! zig build bench-vector -- --frames 20  # time each build 20 times
//! ```
//!
//! Always ReleaseFast. Builds the six scenes of lines, curves, shapes and
//! trails as the views draw them today, in boxes, at scales of 1, 1.25,
//! 1.5 and 2: building the primitives, their bytes, the memory fixed at
//! `init`, and the CPU reference executing them. Each frame is declared
//! and laid out first, untimed, and fails on any allocation after `init`.

const std = @import("std");
const zui = @import("zui");
const zui_draw = @import("zui_draw");
const scenes = @import("zui_bench_scenes");
const scenarios = @import("scenarios.zig");
const vector_scenes = @import("vector_scenes.zig");
const Io = std.Io;

const limits: zui.Limits = .{ .max_elements = 40_000, .max_render_commands = 40_000 };
const Ui = zui.Context(.{ .limits = limits, .Text = scenes.GlyphTableText });
const Builder = zui_draw.SceneBuilder(Ui.RenderCommand);
const Primitive = zui_draw.Primitives(zui.Color).Primitive;

/// The scales every scene is built and drawn at.
pub const scales = [_]f32{ 1, 1.25, 1.5, 2 };

const largest_target: [2]u32 = .{ @intFromFloat(vector_scenes.viewport[0] * scales[scales.len - 1]), @intFromFloat(vector_scenes.viewport[1] * scales[scales.len - 1]) };

const Measurement = struct {
    commands: usize,
    primitives: usize,
    build_min_ns: u64,
    build_median_ns: u64,
    reference_min_ns: u64,
    builder_bytes: usize,
};

fn measure(gpa: std.mem.Allocator, io: Io, scene: *const vector_scenes.Scene, scale: f32, frames: usize, texels: [][4]u8) !Measurement {
    var counting: CountingAllocator = .{ .backing = gpa };
    const ui = try gpa.create(Ui);
    defer gpa.destroy(ui);
    var text: scenes.GlyphTableText = .{};
    ui.* = try .init(gpa, io, &text);
    defer ui.deinit(gpa);
    var builder: Builder = try .init(counting.allocator(), .{});
    defer builder.deinit(counting.allocator());
    const builder_bytes = counting.bytes;
    const allocations_at_init = counting.allocations;

    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = vector_scenes.viewport, .scale = @splat(scale) }, .events = &.{} });
    vector_scenes.declareInBoxes(scene, ui);
    const frame = ui.endFrame();
    defer ui.release(frame);
    if (frame.diagnostics.check()) |_| {} else |err| {
        std.debug.print("{s}: the frame left out what did not fit\n", .{scene.kind.title()});
        return err;
    }

    const times = try gpa.alloc(u64, frames);
    defer gpa.free(times);
    for (0..3) |_| builder.build(frame.commands(), frame.params, &scenarios.fonts, .{});
    for (times) |*time| {
        const start = Io.Timestamp.now(io, .awake);
        builder.build(frame.commands(), frame.params, &scenarios.fonts, .{});
        const end = Io.Timestamp.now(io, .awake);
        time.* = @intCast(start.durationTo(end).nanoseconds);
    }
    const built = builder.scene();
    try built.diagnostics.check();
    std.mem.sortUnstable(u64, times, {}, std.sort.asc(u64));

    const width: u32 = @intFromFloat(vector_scenes.viewport[0] * scale);
    const height: u32 = @intFromFloat(vector_scenes.viewport[1] * scale);
    const target: zui_draw.reference.SdrTarget = .{ .texels = texels[0 .. width * height], .width = width, .height = height };
    var reference_min_ns: u64 = std.math.maxInt(u64);
    for (0..3) |_| {
        zui_draw.reference.clear(target, zui.Color.black);
        const start = Io.Timestamp.now(io, .awake);
        zui_draw.reference.drawScene(built, target, {});
        const end = Io.Timestamp.now(io, .awake);
        reference_min_ns = @min(reference_min_ns, @as(u64, @intCast(start.durationTo(end).nanoseconds)));
    }
    if (counting.allocations != allocations_at_init) return error.BuilderAllocated;
    return .{
        .commands = frame.commands().len,
        .primitives = built.primitives.len,
        .build_min_ns = times[0],
        .build_median_ns = times[times.len / 2],
        .reference_min_ns = reference_min_ns,
        .builder_bytes = builder_bytes,
    };
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    var frames: usize = 50;
    if (arguments.len == 3 and std.mem.eql(u8, arguments[1], "--frames")) {
        frames = try std.fmt.parseInt(usize, arguments[2], 10);
    } else if (arguments.len != 1) {
        std.debug.print("usage: zig build bench-vector [-- --frames <count>]\n", .{});
        return error.InvalidArgument;
    }

    const texels = try gpa.alloc([4]u8, largest_target[0] * largest_target[1]);
    defer gpa.free(texels);

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = Io.File.stdout().writer(io, &stdout_buffer);
    const out = &stdout_writer.interface;
    try out.print("{s:<30} {s:>5} {s:>8} {s:>8} {s:>12} {s:>8} {s:>11} {s:>11} {s:>13} {s:>11}\n", .{ "scene, in boxes", "scale", "points", "commands", "primitives", "KiB", "build min", "build med", "reference", "init KiB" });
    for (std.enums.values(vector_scenes.Kind)) |kind| {
        var scene: vector_scenes.Scene = try .init(gpa, kind);
        defer scene.deinit(gpa);
        for (scales) |scale| {
            const measured = try measure(gpa, io, &scene, scale, frames, texels);
            try out.print("{s:<30} {d:>5.2} {d:>8} {d:>8} {d:>12} {d:>8.1} {d:>9.1}us {d:>9.1}us {d:>10.2} ms {d:>11}\n", .{
                kind.title(),
                scale,
                scene.pointCount(),
                measured.commands,
                measured.primitives,
                kibibytes(measured.primitives * @sizeOf(Primitive)),
                microseconds(measured.build_min_ns),
                microseconds(measured.build_median_ns),
                @as(f64, @floatFromInt(measured.reference_min_ns)) / std.time.ns_per_ms,
                measured.builder_bytes / 1024,
            });
            try out.flush();
        }
    }
    try out.writeAll("allocations after init: 0 in every scene\n");
    try out.flush();
}

fn microseconds(nanoseconds: u64) f64 {
    return @as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_us;
}

fn kibibytes(bytes: usize) f64 {
    return @as(f64, @floatFromInt(bytes)) / 1024;
}

const CountingAllocator = struct {
    backing: std.mem.Allocator,
    allocations: usize = 0,
    bytes: usize = 0,

    fn allocator(self: *CountingAllocator) std.mem.Allocator {
        return .{ .ptr = self, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    fn alloc(context: *anyopaque, len: usize, alignment: std.mem.Alignment, return_address: usize) ?[*]u8 {
        const self: *CountingAllocator = @ptrCast(@alignCast(context));
        self.allocations += 1;
        self.bytes += len;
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
