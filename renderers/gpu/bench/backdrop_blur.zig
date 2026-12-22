//! ```sh
//! zig build bench-blur                  # each backend this machine starts
//! zig build bench-blur -- --repeats 40  # the fastest of 40 measurements
//! ```
//!
//! Times one backdrop blur over 2560 × 1440 pixels on the GPU, at each
//! radius: many blurs a frame and many frames until a pixel is read back,
//! less the same frames without the blurs.

const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const zui_truetype = @import("zui_truetype");
const Io = std.Io;

const size: [2]u32 = .{ 2560, 1440 };
const blurs_per_frame = 8;
const frames_per_measurement = 6;
const radii = [_]f32{ 0, 4, 8, 12, 16, 24, 32, 42, 60, 80, 120 };

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    var repeats: usize = 15;
    if (arguments.len == 3 and std.mem.eql(u8, arguments[1], "--repeats")) {
        repeats = @max(1, try std.fmt.parseInt(usize, arguments[2], 10));
    } else if (arguments.len != 1) {
        std.debug.print("usage: zig build bench-blur [-- --repeats <count>]\n", .{});
        return error.InvalidArgument;
    }
    inline for (zui_gpu_renderer.default_backends) |Backend| try timeBackend(Backend, init.gpa, init.io, repeats);
}

fn timeBackend(comptime Backend: type, gpa: std.mem.Allocator, io: Io, repeats: usize) !void {
    const Renderer = zui_gpu_renderer.Renderer(.{ .backends = &.{Backend} });
    const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = zui_truetype.Text }));
    var text: zui_truetype.Text = .{};
    const renderer = try gpa.create(Renderer);
    defer gpa.destroy(renderer);
    renderer.* = .{};
    try renderer.init(.{ .gpa = gpa, .io = io, .surface = null, .preferences = .{ .power = .high_performance } }, &text);
    defer renderer.deinit();
    if (renderer.drawing_through != .gpu_backend) {
        std.debug.print("{t} did not start\n", .{Backend.zui_api});
        return;
    }
    var ui: Ui = try .init(gpa, io, &text);
    defer ui.deinit(gpa);

    const without_blurs = try fastest(Ui, &ui, renderer, io, repeats, null);
    std.debug.print("{t} on {s}, one blur over {d}x{d}, the fastest of {d}\n{s:>8} {s:>12}\n", .{
        Backend.zui_api, renderer.gpu.capabilities().adapter, size[0], size[1], repeats, "radius", "time",
    });
    for (radii) |radius| {
        const with_blurs = try fastest(Ui, &ui, renderer, io, repeats, radius);
        const blur_ns = @as(f64, @floatFromInt(with_blurs -| without_blurs)) / (blurs_per_frame * frames_per_measurement);
        std.debug.print("{d:>8} {d:>9.3} ms\n", .{ radius, blur_ns / std.time.ns_per_ms });
    }
}

fn fastest(comptime Ui: type, ui: *Ui, renderer: anytype, io: Io, repeats: usize, radius: ?f32) !u64 {
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ size[0], size[1] } } });
    const whole: @FieldType(Ui.Element, "layout") = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) } };
    ui.open(.{ .layout = whole, .decoration = .{ .background = .rgb(0x305070) } });
    if (radius) |pixels| for (0..blurs_per_frame) |_| {
        ui.box(.{ .floating = .{}, .layout = whole, .effects = &.{ .backdrop_blur = .{ .radius = pixels, .tint = .transparent } } });
    };
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    var least: u64 = std.math.maxInt(u64);
    // The first measurement makes the textures the others draw into.
    for (0..repeats + 1) |repeat| {
        const start = Io.Timestamp.now(io, .awake);
        for (0..frames_per_measurement) |_| try renderer.zuiSubmit(.offscreen(.{ .pixel_size = size }), frame);
        try waitUntilDrawn(renderer);
        const end = Io.Timestamp.now(io, .awake);
        if (repeat > 0) least = @min(least, @as(u64, @intCast(start.durationTo(end).nanoseconds)));
    }
    try renderer.diagnostics.check();
    return least;
}

fn waitUntilDrawn(renderer: anytype) !void {
    var pixel: [4]u8 = undefined;
    const drawn_into = renderer.surfaces[0].?.target.?.scene;
    try renderer.gpu.readTexture(drawn_into, .whole(.{ 1, 1 }), &pixel);
}
