//! ```sh
//! zig build bench-reference                # print the table
//! zig build bench-reference -- --frames 3  # draw each screen three times
//! ```
//!
//! Always ReleaseFast. Times `CpuRenderer.zuiSubmit` on every screen of
//! the tour the CPU reference is offered, at the tour's window of
//! 1440 × 900 and a scale of 1: building the frame's scene, clearing the
//! target and executing every primitive. Each screen is declared and laid
//! out first, untimed, and fails on any allocation after `init`.

const std = @import("std");
const zui = @import("zui");
const zui_draw = @import("zui_draw");
const zui_truetype = @import("zui_truetype");
const tour = @import("zui_tour");
const Io = std.Io;

const window: [2]u32 = .{ 1440, 900 };

const kit = tour.Kit(.{ .Renderer = zui_draw.CpuRenderer, .FontSystem = zui_truetype.Text, .inspector = false, .renderer_name = "the CPU reference" });
const Ui = kit.Ui;

/// The tour without a host, its frames declared from its own clock. It
/// keeps pointers into itself, so it is initialized where it stays.
const Tour = struct {
    text: kit.Text = .{},
    ui: Ui = undefined,
    tour: *tour.Tour(kit) = undefined,
    frame_number: u64 = 0,

    fn init(self: *Tour, gpa: std.mem.Allocator, io: Io) !void {
        try self.text.init();
        self.ui = try .init(gpa, io, &self.text);
        self.tour = try gpa.create(tour.Tour(kit));
        self.tour.init(io, .zero, self.text.fonts);
    }

    fn deinit(self: *Tour, gpa: std.mem.Allocator) void {
        self.tour.deinit();
        gpa.destroy(self.tour);
        self.ui.deinit(gpa);
    }

    fn frame(self: *Tour) *const Ui.Frame {
        self.frame_number += 1;
        var events: [16]zui.Event = undefined;
        var event_count: usize = 0;
        for (self.tour.environment_changes.drain()) |change| {
            events[event_count] = .{ .environment = change };
            event_count += 1;
        }
        const params: zui.FrameParams = .{ .now = .fromNanoseconds(self.frame_number * std.time.ns_per_s / 60), .viewport = .{ window[0], window[1] } };
        self.ui.beginFrame(&.{ .params = params, .events = events[0..event_count] }, &self.tour.sources);
        self.tour.declare(&self.ui);
        const result = self.ui.endFrame();
        self.tour.observe(&self.ui, result);
        self.tour.afterFrame(&self.ui);
        return result;
    }

    fn settledFrame(self: *Tour, screen: tour.Screen) *const Ui.Frame {
        self.tour.show(screen);
        for (0..3) |_| self.ui.release(self.frame());
        return self.frame();
    }
};

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    var frames: usize = 5;
    if (arguments.len == 3 and std.mem.eql(u8, arguments[1], "--frames")) {
        frames = try std.fmt.parseInt(usize, arguments[2], 10);
    } else if (arguments.len != 1) {
        std.debug.print("usage: zig build bench-reference [-- --frames <count>]\n", .{});
        return error.InvalidArgument;
    }

    const host = try gpa.create(Tour);
    defer gpa.destroy(host);
    host.* = .{};
    try host.init(gpa, io);
    defer host.deinit(gpa);

    var counting: CountingAllocator = .{ .backing = gpa };
    var renderer: zui_draw.CpuRenderer = try .init(counting.allocator(), &host.text, .{ .target_size_limit = window });
    defer renderer.deinit(counting.allocator());
    const allocations_at_init = counting.allocations;

    std.debug.print("{s:<16} {s:>10} {s:>12} {s:>12}\n", .{ "screen", "primitives", "fastest", "median" });
    var total_fastest_ns: u64 = 0;
    for (kit.offered_screens) |screen| {
        const settled = host.settledFrame(screen);
        defer host.ui.release(settled);
        renderer.clear_color = host.tour.background();
        const times = try gpa.alloc(u64, frames);
        defer gpa.free(times);
        for (times) |*time| {
            const start = Io.Timestamp.now(io, .awake);
            try renderer.zuiSubmit(.offscreen(.{ .pixel_size = window }), settled);
            const end = Io.Timestamp.now(io, .awake);
            time.* = @intCast(start.durationTo(end).nanoseconds);
        }
        try renderer.diagnostics.check();
        std.mem.sortUnstable(u64, times, {}, std.sort.asc(u64));
        total_fastest_ns += times[0];
        std.debug.print("{t:<16} {d:>10} {d:>9.2} ms {d:>9.2} ms\n", .{
            screen,
            renderer.diagnostics.needed.get(.primitives),
            milliseconds(times[0]),
            milliseconds(times[times.len / 2]),
        });
    }
    std.debug.print("{s:<16} {s:>10} {d:>9.2} ms\n", .{ "every screen", "", milliseconds(total_fastest_ns) });
    if (counting.allocations != allocations_at_init) return error.RendererAllocated;
}

fn milliseconds(nanoseconds: u64) f64 {
    return @as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_ms;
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
