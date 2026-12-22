const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const zui_glyphs = @import("zui_glyphs");
const zui_draw = @import("zui_draw");
const root = @import("root.zig");

const testing = std.testing;
const Renderer = root.Renderer;

/// The second recording holds every texture and buffer.
const OnRecording = Renderer(.{ .backends = &.{
    zui_gpu.Recording(.{ .fail_at_start = error.DriverMissing }),
    zui_gpu.Recording(.{ .api = .vulkan, .memory_bytes = 16 << 20 }),
} });

const FixedWidthText = struct {
    pub fn zuiMeasure(_: *FixedWidthText, run: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        return .{ @as(f32, @floatFromInt(run.len)) * 8, key.size };
    }
};

fn ContextOf(comptime R: type) type {
    return zui.Context(.{
        .Text = FixedWidthText,
        .commands = R.zui_commands,
        .extended_color = R.zui_extended_color,
        .corner_shapes = R.zui_corner_shapes,
        .ImageHandle = R.ImageHandle,
        .MaterialHandle = R.MaterialHandle,
        .limits = .{ .max_elements = 32 },
    });
}

fn setupOf(gpa: std.mem.Allocator) zui.RendererSetup {
    return .{ .gpa = gpa, .io = testing.io, .surface = null };
}

test "the renderer keeps the renderer contract, on this target's backends and on any set" {
    comptime zui.checkRenderer(root.Default);
    comptime zui.checkRenderer(OnRecording);
    try testing.expect(OnRecording.zui_render_thread);
    try testing.expect(!Renderer(.{ .backends = &.{zui_gpu_direct3d.Direct3D12} }).zui_render_thread);
}

test "a renderer naming a backend that fails starts the next, and its report names the first's error" {
    var renderer: OnRecording = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const report = renderer.startReport();
    try testing.expectEqual(zui_gpu.Api.vulkan, report.startedApi().?);
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.DriverMissing }, report.attempts[0].outcome);
}

test "a build naming a recording backend made to fail before Direct3D 12 starts Direct3D 12, and its report names the first's error" {
    var renderer: Renderer(.{ .backends = &.{ zui_gpu.Recording(.{ .fail_at_start = error.DriverMissing }), zui_gpu_direct3d.Direct3D12 } }) = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const outcome = renderer.startReport().attempts[1].outcome;
    if (outcome == .switched_off) {
        std.debug.print("skipped, as Direct3D 12 is switched off\n", .{});
        return error.SkipZigTest;
    }
    if (outcome == .failed and (outcome.failed == error.DriverMissing or outcome.failed == error.NoSuitableAdapter)) {
        std.debug.print("skipped, as Direct3D 12 did not start ({t})\n", .{outcome.failed});
        return error.SkipZigTest;
    }
    const report = renderer.startReport();
    try testing.expectEqual(zui_gpu.Api.direct3d12, report.startedApi().?);
    var buffer: [128]u8 = undefined;
    const written = try std.fmt.bufPrint(&buffer, "{f}", .{root.ReportText{ .report = report }});
    try testing.expectEqualStrings("direct3d12 started, after recording failed with error.DriverMissing", written);
}

test "with no backend starting, the renderer draws through the CPU renderer, and the report says why each failed" {
    var renderer: Renderer(.{ .backends = &.{
        zui_gpu.Recording(.{ .fail_at_start = error.DriverMissing }),
        zui_gpu.Recording(.{ .api = .opengl, .fail_at_start = error.FeatureMissing }),
    } }) = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try testing.expectEqual(root.DrawingThrough.cpu_renderer, renderer.drawing_through);
    const report = renderer.startReport();
    try testing.expectEqual(null, report.started);
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.FeatureMissing }, report.attempts[1].outcome);
    var buffer: [128]u8 = undefined;
    const written = try std.fmt.bufPrint(&buffer, "{f}", .{root.ReportText{ .report = report }});
    try testing.expectEqualStrings("no backend started: recording failed with error.DriverMissing, opengl failed with error.FeatureMissing", written);

    const image = try renderer.makeImage(.{ .size = .{ 1, 1 }, .rgba = &.{ 255, 0, 0, 255 } });
    try renderer.updateImage(image, .{ .width = 1, .height = 1 }, &.{ 0, 255, 0, 255 });
    renderer.destroyImage(image);
    try testing.expectEqual(0, renderer.glyphOverflows());
}

test "a program's device, and the preferences for the queue and memory, reach the backend that adopts it" {
    const memory_bytes = 16 << 20;
    var renderer: Renderer(.{ .backends = &.{ zui_gpu.Recording(.{ .api = .opengl }), zui_gpu.Recording(.{ .api = .direct3d12, .memory_bytes = memory_bytes }) } }) = .{};
    var setup = setupOf(testing.allocator);
    var stand_in: u8 = 0;
    setup.device = .{ .direct3d12 = .{ .device = @intFromPtr(&stand_in) } };
    setup.preferences = .{ .queue_priority = .normal, .memory_budget_bytes = memory_bytes };
    try renderer.init(setup, &zui_glyphs.Fonts.none);
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.CannotAdopt }, renderer.startReport().attempts[0].outcome);
    try testing.expectEqual(zui_gpu.Api.direct3d12, renderer.startReport().startedApi().?);
    try testing.expectEqual(zui_gpu.QueuePriority.normal, renderer.gpu.capabilities().queue_priority);
    renderer.deinit();

    setup.preferences.memory_budget_bytes = memory_bytes - 1;
    try renderer.init(setup, &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try testing.expectEqual(root.DrawingThrough.cpu_renderer, renderer.drawing_through);
    try testing.expectEqual(zui_gpu.Capacity.textures, renderer.gpuDiagnostics().over_budget);
}

test "a renderer that started a backend says so" {
    var renderer: OnRecording = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try testing.expectEqual(root.DrawingThrough.gpu_backend, renderer.drawing_through);
}

test "a frame with a backdrop blur is drawn in three passes, the blur's two drawn around the scene's, and a surface of another kind is refused" {
    const Ui = ContextOf(OnRecording);
    var renderer: OnRecording = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    var text: FixedWidthText = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);

    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 100, 60 } } });
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(60) } } });
    ui.box(.{ .decoration = .{ .background = .rgb(0x00ff00) }, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(60) } } });
    ui.box(.{ .floating = .{}, .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(40) } }, .effects = &.{
        .backdrop_blur = .{ .radius = 4, .tint = .rgba(0xffffff80) },
    } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 100, 60 } }), frame);
    try renderer.diagnostics.check();
    try testing.expectEqual(3, renderer.last_frame.passes);
    try testing.expectEqual(4, renderer.last_frame.draws);
    try testing.expect(renderer.last_frame.bytes_uploaded > 0);
    try testing.expectEqual(0, renderer.backdrop_blurs_lowered);
    var drawn: [100 * 60 * 4]u8 = undefined;
    try renderer.readFrame(.main, &drawn);

    const window: zui.Surface = .{ .window = .main, .pixel_size = .{ 100, 60 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 0 } } } };
    try testing.expectError(error.UnsupportedSurface, renderer.zuiSubmit(window, frame));
}

test "a wide backdrop blur is reduced, blurred both ways and enlarged into the scene in five passes, in half-size textures that later frames reuse" {
    const Ui = ContextOf(OnRecording);
    var renderer: OnRecording = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    var text: FixedWidthText = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 101, 60 } } });
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(101), .height = .fixed(60) } }, .effects = &.{
        .backdrop_blur = .{ .radius = 12, .tint = .rgba(0xffffff80) },
    } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 101, 60 } }), frame);
    try testing.expectEqual(5, renderer.last_frame.passes);
    try testing.expectEqual(5, renderer.last_frame.draws);
    const target = renderer.surfaces[0].?.target.?;
    try testing.expectEqual(null, target.blurred_rows);
    const made = target.reduced_backdrops.?;
    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 101, 60 } }), frame);
    try testing.expectEqual(made, renderer.surfaces[0].?.target.?.reduced_backdrops.?);
    try testing.expectEqual(0, renderer.backdrop_blurs_lowered);
}

fn RecordingWithRuns(comptime prefers_narrow_programs: bool, comptime variant_runs: ?u32) type {
    return Renderer(.{
        .backends = &.{zui_gpu.Recording(.{ .api = .vulkan, .memory_bytes = 16 << 20, .prefers_narrow_programs = prefers_narrow_programs })},
        .variant_runs = variant_runs,
    });
}

fn submitThreeRectangles(comptime R: type, renderer: *R) !void {
    const Ui = ContextOf(R);
    var text: FixedWidthText = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 90, 30 } } });
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(90), .height = .fixed(30) } } });
    ui.box(.{ .decoration = .{ .background = .rgb(0x00ff00) }, .layout = .{ .sizing = .{ .width = .fixed(30), .height = .fixed(30) } } });
    ui.box(.{ .decoration = .{ .background = .rgb(0xff0000), .corner_radius = .all(8) }, .layout = .{ .sizing = .{ .width = .fixed(30), .height = .fixed(30) } } });
    ui.box(.{ .decoration = .{ .background = .rgb(0x0000ff) }, .layout = .{ .sizing = .{ .width = .fixed(30), .height = .fixed(30) } } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();
    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 90, 30 } }), frame);
    try renderer.diagnostics.check();
}

test "on a backend that prefers narrow programs, a batch is drawn in runs of primitives one of them draws, in order" {
    const R = RecordingWithRuns(true, 4096);
    var renderer: R = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try submitThreeRectangles(R, &renderer);
    try testing.expectEqual(1, renderer.last_frame.passes);
    try testing.expectEqual(3, renderer.last_frame.draws);
    try testing.expectEqual(0, renderer.batches_past_variant_runs);
    try testing.expect(renderer.draws_in_variant_runs);
}

test "on a backend that does not prefer narrow programs, none is made and each batch is one draw" {
    const R = RecordingWithRuns(false, null);
    var renderer: R = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try submitThreeRectangles(R, &renderer);
    try testing.expect(!renderer.gpu.narrow_pipelines_made);
    try testing.expect(!renderer.draws_in_variant_runs);
    try testing.expectEqual(1, renderer.last_frame.draws);
    try testing.expectEqual(0, renderer.batches_past_variant_runs);
}

test "a batch whose runs do not fit draws the rest by the program that draws every primitive, and is counted" {
    const R = RecordingWithRuns(true, 1);
    var renderer: R = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try submitThreeRectangles(R, &renderer);
    try testing.expectEqual(2, renderer.last_frame.draws);
    try testing.expectEqual(1, renderer.batches_past_variant_runs);
}

test "a backend restarted after its device was lost draws again in the memory init reserved" {
    const R = RecordingWithRuns(true, 4096);
    var renderer: R = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try submitThreeRectangles(R, &renderer);
    const passes_reserved = renderer.passes.ptr;
    const draws_reserved = renderer.draws.ptr;
    const uniforms_reserved = renderer.uniform_bytes.ptr;

    renderer.gpu.backendAt(0).?.loseDevice();
    try testing.expectError(error.DeviceLost, submitThreeRectangles(R, &renderer));
    try renderer.restartBackend(null);
    try testing.expect(!renderer.gpu.lost());
    try submitThreeRectangles(R, &renderer);

    try testing.expectEqual(3, renderer.last_frame.draws);
    try testing.expect(renderer.draws_in_variant_runs);
    try testing.expectEqual(passes_reserved, renderer.passes.ptr);
    try testing.expectEqual(draws_reserved, renderer.draws.ptr);
    try testing.expectEqual(uniforms_reserved, renderer.uniform_bytes.ptr);
}

test "ten restarts of the backend allocate nothing" {
    const R = RecordingWithRuns(true, 4096);
    var counting: testing.FailingAllocator = .init(testing.allocator, .{});
    var renderer: R = .{};
    try renderer.init(setupOf(counting.allocator()), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const allocations_at_init = counting.allocations;
    for (0..10) |_| {
        renderer.gpu.backendAt(0).?.loseDevice();
        try renderer.restartBackend(null);
        try submitThreeRectangles(R, &renderer);
    }
    try testing.expectEqual(0, counting.allocations - allocations_at_init);
}

test "a path declared to the renderer reaches the backend as rectangles, one per pixel row of a fill, and is listed as lowered" {
    const Ui = zui.Context(.{
        .Text = FixedWidthText,
        .commands = OnRecording.zui_commands,
        .extended_color = OnRecording.zui_extended_color,
        .corner_shapes = OnRecording.zui_corner_shapes,
        .ImageHandle = OnRecording.ImageHandle,
        .MaterialHandle = OnRecording.MaterialHandle,
        .limits = .{ .max_elements = 32, .max_path_points = 16, .max_paths = 4 },
    });
    var renderer: OnRecording = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    var text: FixedWidthText = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);

    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 60, 40 } } });
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(60), .height = .fixed(40) } } });
    ui.path(&.{ .{ 10, 10 }, .{ 50, 10 }, .{ 50, 30 }, .{ 10, 30 } }, .{ .fill = .{ .color = .rgb(0xff0000) }, .closed = true });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();
    try testing.expect(!frame.diagnostics.lowered.contains(.path));

    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 60, 40 } }), frame);
    try renderer.diagnostics.check();
    try testing.expectEqual(1, renderer.diagnostics.lowered.get(.path));
    try testing.expectEqual(1, renderer.last_frame.draws);
    try testing.expect(renderer.last_frame.bytes_uploaded > 0);
    const builder = renderer.scene_memory.?.builder(zui_draw.SceneBuilder(Ui.RenderCommand));
    try testing.expectEqual(20, builder.scene().primitives.len);
}

test "a renderer drawing through the CPU renderer has no backend to restart" {
    var renderer: Renderer(.{ .backends = &.{zui_gpu.Recording(.{ .fail_at_start = error.DriverMissing })} }) = .{};
    try renderer.init(setupOf(testing.allocator), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try testing.expectError(error.RendererNotStarted, renderer.restartBackend(null));
}
