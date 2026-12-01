const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const zui_testing = @import("zui_testing");
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");

const pipelines = zui_gpu.pipelines;
const Harness = headless.Harness(zui_draw.CpuRenderer);
const Builder = zui_draw.SceneBuilder(Harness.Ui.RenderCommand);
const Image = zui_draw.reference.Image;

pub const card_size = test_card.window_size;
pub const Scene = test_card.Scene;
pub const scene_capacities: zui_draw.Capacities = .{};

const colors: pipelines.Colors = if (Builder.Color == zui.ExtendedColor) .extended_color else .color;
const drawing_pipeline: zui_gpu.Pipeline = @enumFromInt(0);

/// The handles the card's scenes are drawn with.
const handles = struct {
    const target: zui_gpu.Texture = @enumFromInt(0);
    const clips: zui_gpu.Texture = @enumFromInt(1);
    const transforms: zui_gpu.Texture = @enumFromInt(2);
    const glyph_atlas: zui_gpu.Texture = @enumFromInt(3);
    /// Scene texture `n`, an image, is texture `first_image + n`.
    const first_image = 4;
    const instances: zui_gpu.Buffer = @enumFromInt(0);
    const uniforms: zui_gpu.Buffer = @enumFromInt(1);
    const window: zui_gpu.Swapchain = @enumFromInt(0);
};

const gpu_capacities: zui_gpu.Capacities = .{
    .textures = handles.first_image + scene_capacities.textures,
    .buffers = 2,
    .pipelines = 1,
    .swapchains = 1,
    .passes = 1,
    .draws = scene_capacities.batches,
    .staging_bytes = 32 << 20,
    .frames_in_flight = 1,
};

/// Where the card is drawn: a texture of its own, or a window's
/// swapchain, which the backend is started for and which is read back
/// before each present.
pub const Target = union(enum) {
    texture,
    window: zui.Surface,
};

/// The card's scenes held as the approved images are, built into
/// primitives by `zui_draw` and drawn by `Backend`, `OpenGl` or
/// `OpenGlEs`, beside the CPU reference that says what drew each pixel.
/// It keeps pointers into itself, so it is initialized where it stays.
pub fn CardOn(comptime Backend: type) type {
    return struct {
        const CardOnBackend = @This();

        harness: Harness = .{},
        reference: zui_draw.ConformanceReference = undefined,
        memory: zui_draw.SceneMemory(Image) = undefined,
        backend: Backend = .{},
        target: Target = .texture,
        drawn: [][4]u8 = &.{},

        /// Skips the test where EGL has no device to draw a texture with.
        pub fn init(card: *CardOnBackend, gpa: std.mem.Allocator, io: std.Io, target: Target) !void {
            card.* = .{ .target = target };
            try startOrSkip(&card.backend, gpa, target);
            errdefer card.backend.zuiStop();
            try card.harness.init(gpa, io);
            errdefer card.harness.deinit();
            try card.reference.init(gpa, &card.harness.text, card_size);
            errdefer card.reference.deinit(gpa);
            card.reference.drawn.clear_color = card.harness.card.background();
            card.memory = try .init(gpa, scene_capacities);
            errdefer card.memory.deinit(gpa);
            card.drawn = try gpa.alloc([4]u8, card_size[0] * card_size[1]);
            errdefer gpa.free(card.drawn);
            try card.makeResources();
        }

        pub fn deinit(card: *CardOnBackend, gpa: std.mem.Allocator) void {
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
                .window => |surface| backend.zuiCreateSwapchain(handles.window, surface, .of(surface, card_size)) catch |err| {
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

        /// `scene` drawn by the backend into `drawn`, and by the reference,
        /// which marks what drew each pixel. A window is presented once it is
        /// read.
        pub fn draw(card: *CardOnBackend, scene: Scene, draws: []zui_gpu.Draw) !void {
            const frame = card.harness.heldFrame(scene);
            defer card.harness.ui.release(frame);
            try frame.diagnostics.check();
            try card.reference.draw(frame, card_size, .sdr);
            const builder = card.memory.builder(Builder);
            builder.build(frame.commands(), frame.params, &card.harness.text, .{ .extended_range = false, .materials = false });
            const built = builder.scene();
            try built.diagnostics.check();

            const backend = &card.backend;
            const side = zui_draw.GlyphAtlas.side;
            try backend.zuiWriteTexture(handles.glyph_atlas, .whole(.{ side, side }), std.mem.sliceAsBytes(&built.glyph_atlas.texels));
            try writeTable(backend, handles.clips, std.mem.sliceAsBytes(built.clips));
            try writeTable(backend, handles.transforms, std.mem.sliceAsBytes(built.transforms));
            try backend.zuiWriteBuffer(handles.instances, 0, std.mem.sliceAsBytes(built.primitives));
            defer for (built.textures, 0..) |texture, index| switch (texture) {
                .glyph_atlas_page => {},
                .image => backend.zuiDestroyTexture(imageTexture(index)),
            };
            for (built.textures, 0..) |texture, index| switch (texture) {
                .glyph_atlas_page => {},
                .image => |image| {
                    const size: [2]u32 = .{ image.width, image.height };
                    try backend.zuiCreateTexture(imageTexture(index), .{ .size = size, .format = .rgba8_unorm });
                    try backend.zuiWriteTexture(imageTexture(index), .whole(size), std.mem.sliceAsBytes(image.texels));
                },
            };

            for (built.batches, draws[0..built.batches.len], 0..) |*batch, *batch_draw, index| {
                var uniforms: pipelines.DrawUniforms = .{
                    .target_size = .{ @floatFromInt(card_size[0]), @floatFromInt(card_size[1]) },
                    .rows_count_up = if (card.target == .window) 1 else 0,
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

        /// How far the last scene drawn is from `approved_png`, its approved
        /// image.
        pub fn distanceFromApproved(card: *CardOnBackend, gpa: std.mem.Allocator, approved_png: []const u8) !Distance {
            const decoded = try zui_draw.png.read(gpa, approved_png);
            defer decoded.deinit(gpa);
            return distanceFrom(&card.reference, card.drawn, decoded.pixels());
        }

        fn imageTexture(scene_texture: usize) zui_gpu.Texture {
            return @enumFromInt(handles.first_image + scene_texture);
        }
    };
}

fn unorm(level: u8) f32 {
    return @as(f32, @floatFromInt(level)) / 255;
}

fn tableSize(entries: u32) [2]u32 {
    return .{ pipelines.table_row_texels, std.math.divCeil(u32, @max(entries, 1), pipelines.table_row_texels) catch unreachable };
}

/// `entries`, 16 bytes a texel, written along the table's rows from the
/// first: its whole rows, then what is left in one row more.
fn writeTable(backend: anytype, table: zui_gpu.Texture, entries: []const u8) !void {
    const texel_bytes = 16;
    const texel_count: u32 = @intCast(entries.len / texel_bytes);
    const whole_rows = texel_count / pipelines.table_row_texels;
    const row_bytes = pipelines.table_row_texels * texel_bytes;
    if (whole_rows > 0) try backend.zuiWriteTexture(table, .{ .width = pipelines.table_row_texels, .height = whole_rows }, entries[0 .. whole_rows * row_bytes]);
    const rest = texel_count % pipelines.table_row_texels;
    if (rest > 0) try backend.zuiWriteTexture(table, .{ .y = whole_rows, .width = rest, .height = 1 }, entries[whole_rows * row_bytes ..]);
}

/// A texture's drawing is skipped where EGL has no device, and either's
/// where the display makes no OpenGL ES context; a window's display that
/// makes no desktop OpenGL context fails.
fn startOrSkip(backend: anytype, gpa: std.mem.Allocator, target: Target) !void {
    const api = @TypeOf(backend.*).zui_api;
    const surface: ?zui.Surface = switch (target) {
        .texture => null,
        .window => |window| window,
    };
    backend.zuiStart(gpa, &.{ .capacities = gpu_capacities, .surface = surface }) catch |err| {
        const no_device = target == .texture and (err == error.DriverMissing or err == error.NoSuitableAdapter);
        const skipped = no_device or (api == .opengl_es and err == error.FeatureMissing);
        std.debug.print("{s}{t} did not start ({t}): {s}\n", .{ if (skipped) "skipped, as " else "", api, err, backend.failureMessage() });
        return if (skipped) error.SkipZigTest else err;
    };
}

/// How far a drawing of a scene is from its approved image: the largest
/// difference among the pixels the reference drew, in levels of the sRGB
/// encoding, where it is, and the pixels beyond their kinds' tolerance.
pub const Distance = struct {
    largest: f32 = 0,
    at: [2]u32 = .{ 0, 0 },
    kind: zui_testing.PixelKind = .rectangle_interior,
    beyond_tolerance: usize = 0,
    first_beyond: ?[2]u32 = null,
    /// Pixels the reference drew nothing on that are not the background.
    background_changed: usize = 0,

    pub fn passes(distance: Distance) bool {
        return distance.beyond_tolerance == 0 and distance.background_changed == 0;
    }

    pub fn report(distance: Distance, scene: Scene, capabilities: zui_gpu.Capabilities) void {
        std.debug.print("{t} on {t}, {s}: largest difference {d} at ({d}, {d}), the reference's {s}; {d} pixels beyond their tolerance, first at {any}; {d} pixels of the background changed\n", .{
            scene,          capabilities.api,            capabilities.adapter,      distance.largest,      distance.at[0],
            distance.at[1], distance.kind.description(), distance.beyond_tolerance, distance.first_beyond, distance.background_changed,
        });
    }
};

fn distanceFrom(reference: *const zui_draw.ConformanceReference, drawn: []const [4]u8, expected: zui_draw.png.Pixels) Distance {
    var distance: Distance = .{};
    for (0..card_size[1]) |row| for (0..card_size[0]) |column| {
        const x: u32 = @intCast(column);
        const y: u32 = @intCast(row);
        const index = row * card_size[0] + column;
        const found = drawn[index];
        const wanted = expected.texels[index];
        const kinds, const topmost = zui_testing.kindsOf(reference.kindsAt(x, y));
        if (kinds.count() == 0) {
            if (!std.mem.eql(u8, &found, &wanted)) distance.background_changed += 1;
            continue;
        }
        const difference = zui_testing.levelDifference(zui_testing.encodedLevels(colorOf(found)), zui_testing.encodedLevels(colorOf(wanted)));
        if (difference > distance.largest) distance = .{
            .largest = difference,
            .at = .{ x, y },
            .kind = topmost,
            .beyond_tolerance = distance.beyond_tolerance,
            .first_beyond = distance.first_beyond,
            .background_changed = distance.background_changed,
        };
        if (difference > @as(f32, @floatFromInt(zui_testing.toleranceOf(kinds)))) {
            distance.beyond_tolerance += 1;
            if (distance.first_beyond == null) distance.first_beyond = .{ x, y };
        }
    };
    return distance;
}

fn colorOf(texel: [4]u8) zui.Color {
    return .{ .r = texel[0], .g = texel[1], .b = texel[2], .a = texel[3] };
}
