const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const zui_testing = @import("zui_testing");
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");
const approved = @import("test_card_approved_images");

const pipelines = zui_gpu.pipelines;
const Harness = headless.Harness(zui_draw.CpuRenderer);
const Builder = zui_draw.SceneBuilder(Harness.Ui.RenderCommand);
const Image = zui_draw.reference.Image;

/// The size of the test card, and of a window it is drawn into.
pub const card_size = test_card.window_size;
const Scene = test_card.Scene;
const scene_capacities: zui_draw.Capacities = .{};

const colors: pipelines.Colors = if (Builder.Color == zui.ExtendedColor) .extended_color else .color;
const drawing_pipeline: zui_gpu.Pipeline = @enumFromInt(0);

const handles = struct {
    const target: zui_gpu.Texture = @enumFromInt(0);
    const clips: zui_gpu.Texture = @enumFromInt(1);
    const transforms: zui_gpu.Texture = @enumFromInt(2);
    const glyph_atlas: zui_gpu.Texture = @enumFromInt(3);
    const first_scene_image = 4;
    const instances: zui_gpu.Buffer = @enumFromInt(0);
    const uniforms: zui_gpu.Buffer = @enumFromInt(1);
    const window: zui_gpu.Swapchain = @enumFromInt(0);
};

const gpu_capacities: zui_gpu.Capacities = .{
    .textures = handles.first_scene_image + scene_capacities.textures,
    .buffers = 2,
    .pipelines = 1,
    .swapchains = 1,
    .passes = 1,
    .draws = scene_capacities.batches,
    .staging_bytes = 32 << 20,
    .frames_in_flight = 1,
};

/// A window's swapchain is read back before each present.
pub const Target = union(enum) {
    texture,
    window: zui.Surface,
};

/// How a backend starts for the card, and which of its failures to start
/// skip the test rather than fail it.
pub const Start = struct {
    validation: bool = true,
    skips: *const fn (api: zui_gpu.Api, err: anyerror) bool = noDevice,
};

/// Whether `err` says this machine has no device to start on.
pub fn noDevice(_: zui_gpu.Api, err: anyerror) bool {
    return err == error.DriverMissing or err == error.NoSuitableAdapter;
}

/// Which scenes' distances from their approved images are printed.
pub const Reported = enum { failing_scenes, every_scene };

/// The test card drawn by `Backend` and compared with its approved images.
/// It keeps pointers into itself, so it is initialized where it stays.
pub fn CardOn(comptime Backend: type, comptime start: Start) type {
    return struct {
        const CardOnBackend = @This();

        harness: Harness = .{},
        reference: zui_draw.ConformanceReference = undefined,
        memory: zui_draw.SceneMemory(Image) = undefined,
        backend: Backend = .{},
        target: Target = .texture,
        drawn: [][4]u8 = &.{},
        draws: []zui_gpu.Draw = &.{},
        areas: [std.enums.values(test_card.Region).len]zui_testing.SnapshotRegion = undefined,

        const window_rows_count_up = switch (Backend.zui_api) {
            .opengl, .opengl_es, .webgl2 => true,
            else => false,
        };

        pub fn init(card: *CardOnBackend, gpa: std.mem.Allocator, io: std.Io, target: Target) !void {
            card.* = .{ .target = target };
            try startOrSkip(&card.backend, gpa, target, start);
            errdefer card.backend.zuiStop();
            try card.harness.init(gpa, io);
            errdefer card.harness.deinit();
            try card.reference.init(gpa, &card.harness.text, card_size);
            errdefer card.reference.deinit(gpa);
            card.reference.renderer.clear_color = card.harness.card.background();
            card.memory = try .init(gpa, scene_capacities);
            errdefer card.memory.deinit(gpa);
            card.drawn = try gpa.alloc([4]u8, card_size[0] * card_size[1]);
            errdefer gpa.free(card.drawn);
            card.draws = try gpa.alloc(zui_gpu.Draw, scene_capacities.batches);
            errdefer gpa.free(card.draws);
            try card.makeResources();
        }

        pub fn deinit(card: *CardOnBackend, gpa: std.mem.Allocator) void {
            gpa.free(card.draws);
            gpa.free(card.drawn);
            card.memory.deinit(gpa);
            card.reference.deinit(gpa);
            card.harness.deinit();
            card.backend.zuiStop();
        }

        fn makeResources(card: *CardOnBackend) !void {
            const backend = &card.backend;
            try backend.zuiCreatePipeline(drawing_pipeline, &pipelines.primitives(.{ .colors = colors }));
            switch (card.target) {
                .texture => try backend.zuiCreateTexture(handles.target, .{ .size = card_size, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .read_back }) }),
                .window => |surface| backend.zuiCreateSwapchain(handles.window, surface, .of(surface)) catch |err| {
                    std.debug.print("the window's swapchain was refused ({t}): {s}\n", .{ err, backend.failureMessage() });
                    return err;
                },
            }
            try backend.zuiCreateTexture(handles.clips, .{ .size = tableSize(scene_capacities.clips), .format = .rgba32_float });
            try backend.zuiCreateTexture(handles.transforms, .{ .size = tableSize(3 * @as(u32, scene_capacities.transforms)), .format = .rgba32_float });
            const side = zui_draw.GlyphAtlas.side;
            try backend.zuiCreateTexture(handles.glyph_atlas, .{ .size = .{ side, side }, .format = .rg8_unorm });
            try backend.zuiCreateBuffer(handles.instances, .{ .size = scene_capacities.primitives * @sizeOf(Builder.Primitive), .use = .instances });
            try backend.zuiCreateBuffer(handles.uniforms, .{ .size = scene_capacities.batches * zui_gpu.uniform_alignment, .use = .uniforms });
        }

        /// Draws every scene, compares each with its approved image, and
        /// fails once the last is drawn if any differs.
        pub fn expectEveryScene(card: *CardOnBackend, gpa: std.mem.Allocator, reported: Reported) !void {
            var failed = false;
            inline for (comptime std.enums.values(Scene)) |scene| {
                try card.draw(scene);
                const comparison = try card.comparisonWithApproved(gpa, approved.of(@tagName(scene)));
                if (!comparison.passes()) failed = true;
                if (!comparison.passes() or reported == .every_scene) {
                    const capabilities = card.backend.zuiCapabilities();
                    std.debug.print("{t} on {t}, {s}: {f}\n", .{ scene, capabilities.api, capabilities.adapter, comparison });
                }
            }
            if (failed) return error.TestUnexpectedResult;
        }

        /// A window is presented once it is read back.
        fn draw(card: *CardOnBackend, scene: Scene) !void {
            const draws = card.draws;
            const frame = card.harness.heldFrame(scene);
            defer card.harness.ui.release(frame);
            try frame.diagnostics.check();
            try card.reference.draw(frame, card_size, .sdr);
            card.areas = headless.regionsOf(frame);
            const builder = card.memory.builder(Builder);
            builder.build(frame.commands(), frame.textDecorations(), frame.params, &card.harness.text, .{ .extended_range = false, .materials = false });
            const built = builder.scene();
            try built.diagnostics.check();

            const backend = &card.backend;
            const side = zui_draw.GlyphAtlas.side;
            try backend.zuiWriteTexture(handles.glyph_atlas, .whole(.{ side, side }), std.mem.sliceAsBytes(&built.glyph_atlas.texels));
            try writeTable(backend, handles.clips, std.mem.sliceAsBytes(built.clips));
            try writeTable(backend, handles.transforms, std.mem.sliceAsBytes(built.transforms));
            try backend.zuiWriteBuffer(handles.instances, 0, std.mem.sliceAsBytes(built.primitives));
            defer for (built.textures, 0..) |texture, index| switch (texture) {
                .glyph_atlas_page, .stream => {},
                .image => backend.zuiDestroyTexture(imageTexture(index)),
            };
            for (built.textures, 0..) |texture, index| switch (texture) {
                .glyph_atlas_page, .stream => {},
                .image => |image| {
                    const size: [2]u32 = .{ image.width, image.height };
                    try backend.zuiCreateTexture(imageTexture(index), .{ .size = size, .format = .rgba8_unorm });
                    try backend.zuiWriteTexture(imageTexture(index), .whole(size), std.mem.sliceAsBytes(image.texels));
                },
            };

            for (built.batches, draws[0..built.batches.len], 0..) |*batch, *batch_draw, index| {
                var uniforms: pipelines.DrawUniforms = .{
                    .target_size = .{ @floatFromInt(card_size[0]), @floatFromInt(card_size[1]) },
                    .rows_count_up = if (card.target == .window and window_rows_count_up) 1 else 0,
                };
                const uniforms_offset: u32 = @intCast(index * zui_gpu.uniform_alignment);
                batch_draw.* = .{
                    .pipeline = drawing_pipeline,
                    .vertex_count = pipelines.vertex_count,
                    .instance_count = batch.primitive_count,
                    .instances = .{ .buffer = handles.instances, .offset = batch.first_primitive * @sizeOf(Builder.Primitive), .size = batch.primitive_count * @sizeOf(Builder.Primitive) },
                };
                batch_draw.textures[pipelines.texture_slots.clips] = handles.clips;
                batch_draw.textures[pipelines.texture_slots.transforms] = handles.transforms;
                for (batch.textures(), 0..) |scene_texture, slot| {
                    uniforms.scene_texture_in_slot[slot] = scene_texture;
                    batch_draw.textures[pipelines.texture_slots.first_scene_texture + slot] = switch (built.textures[scene_texture]) {
                        .glyph_atlas_page => handles.glyph_atlas,
                        .image => imageTexture(scene_texture),
                        .stream => unreachable,
                    };
                }
                batch_draw.uniforms[pipelines.uniform_ranges.draw] = .{ .buffer = handles.uniforms, .offset = uniforms_offset, .size = @sizeOf(pipelines.DrawUniforms) };
                try backend.zuiWriteBuffer(handles.uniforms, uniforms_offset, std.mem.asBytes(&uniforms));
            }
            const background = card.harness.card.background();
            const target: zui_gpu.Target = switch (card.target) {
                .texture => .{ .texture = handles.target },
                .window => .{ .swapchain = handles.window },
            };
            try backend.zuiExecute(&.{.{
                .target = target,
                .load = .{ .clear = .{ unorm(background.r), unorm(background.g), unorm(background.b), unorm(background.a) } },
                .draws = draws[0..built.batches.len],
            }});
            switch (card.target) {
                .texture => try backend.zuiReadTexture(handles.target, .whole(card_size), std.mem.sliceAsBytes(card.drawn)),
                .window => {
                    try backend.readSwapchain(handles.window, .whole(card_size), std.mem.sliceAsBytes(card.drawn));
                    try backend.zuiPresent(handles.window);
                },
            }
        }

        fn comparisonWithApproved(card: *CardOnBackend, gpa: std.mem.Allocator, approved_png: []const u8) !zui_testing.ImageComparison {
            const decoded = try zui_draw.png.read(gpa, approved_png);
            defer decoded.deinit(gpa);
            return zui_testing.compareImages(&card.reference, card_size, card.drawn, decoded.texels, &card.areas, .{ 1, 1 }, null);
        }

        fn imageTexture(scene_texture: usize) zui_gpu.Texture {
            return @enumFromInt(handles.first_scene_image + scene_texture);
        }
    };
}

fn unorm(level: u8) f32 {
    return @as(f32, @floatFromInt(level)) / 255;
}

fn tableSize(entries: u32) [2]u32 {
    return .{ pipelines.table_row_texels, std.math.divCeil(u32, @max(entries, 1), pipelines.table_row_texels) catch unreachable };
}

/// Writes whole rows of the table, then the rest in one row.
fn writeTable(backend: anytype, table: zui_gpu.Texture, entries: []const u8) !void {
    const texel_bytes = 16;
    const texel_count: u32 = @intCast(entries.len / texel_bytes);
    const whole_rows = texel_count / pipelines.table_row_texels;
    const row_bytes = pipelines.table_row_texels * texel_bytes;
    if (whole_rows > 0) try backend.zuiWriteTexture(table, .{ .width = pipelines.table_row_texels, .height = whole_rows }, entries[0 .. whole_rows * row_bytes]);
    const rest = texel_count % pipelines.table_row_texels;
    if (rest > 0) try backend.zuiWriteTexture(table, .{ .y = whole_rows, .width = rest, .height = 1 }, entries[whole_rows * row_bytes ..]);
}

fn startOrSkip(backend: anytype, gpa: std.mem.Allocator, target: Target, comptime start: Start) !void {
    const api = @TypeOf(backend.*).zui_api;
    const surface: ?zui.Surface = switch (target) {
        .texture => null,
        .window => |window| window,
    };
    backend.zuiStart(gpa, &.{ .capacities = gpu_capacities, .surface = surface, .validation = start.validation }) catch |err| {
        const skipped = start.skips(api, err);
        std.debug.print("{s}{t} did not start ({t}): {s}\n", .{ if (skipped) "skipped, as " else "", api, err, backend.failureMessage() });
        return if (skipped) error.SkipZigTest else err;
    };
}
