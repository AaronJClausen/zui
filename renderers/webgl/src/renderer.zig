const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_draw = @import("zui_draw");

/// The browser's renderer: it draws a frame on the page's canvas that a
/// `.web` surface names, building the frame into a `zui_draw` scene in the
/// same WebAssembly instance and handing its primitives to that canvas's
/// `FrameDrawer` (`web/frame_drawer.mjs`), which draws them through WebGL
/// 2. It draws any text's fonts, from the text its `init` is given. It runs
/// only in WebAssembly; `RendererOn` draws onto a page of a test's own.
///
/// ```zig
/// const Ui = zui.Context(zui_app.contextConfig(zui_webgl.Renderer, .{ .Text = zui_truetype.Text }));
/// var renderer: zui_webgl.Renderer = .{};
/// const canvas: zui.Surface = .{ .window = .main, .pixel_size = .{ 1280, 720 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 0 } } } };
/// try renderer.init(.{ .gpa = gpa, .io = io, .surface = canvas }, &text);
/// defer renderer.deinit();
/// try renderer.zuiSubmit(canvas, ui.endFrame());
/// ```
pub const Renderer = RendererOn(BrowserPage);

/// The renderer, drawing onto `Page`, which declares
/// `fn blursBackdrops(self: *Page, canvas: u32) bool`, whether the canvas
/// can blur, and `fn draw(self: *Page, canvas: u32, frame: *const
/// DrawnFrame) void`, the frame valid only during the call.
pub fn RendererOn(comptime Page: type) type {
    return struct {
        const Self = @This();

        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.web);
        pub const zui_commands: zui.CommandSet = .initMany(&.{ .gradient, .shadow, .backdrop_blur, .transform, .material });
        pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
        pub const zui_extended_color = true;
        pub const ImageHandle = Image;
        pub const MaterialHandle = Material;

        /// As many as the sokol renderer blurs in a frame; a frame's blurs
        /// past them are drawn as their tint alone.
        pub const max_backdrop_blurs = 16;
        pub const max_blur_taps = max_backdrop_blurs * zui_draw.BlurTaps.max_count;

        page: Page = .{},
        gpa: std.mem.Allocator = undefined,
        memory: zui_draw.SceneMemory(Image) = undefined,
        batches: []DrawnBatch = &.{},
        materials: []DrawnMaterial = &.{},
        backdrop_blurs: []DrawnBackdropBlur = &.{},
        blur_taps: []DrawnBlurTap = &.{},
        fonts: zui_glyphs.Fonts = .none,
        drawn: DrawnFrame = undefined,
        /// What building the last frame left out, culled and lowered.
        diagnostics: zui_draw.Diagnostics = .{},
        commands_left_out: u32 = 0,
        blurs_drawn_as_tint: u32 = 0,

        /// Reserves the scene's memory from `setup.gpa`. `text` is the
        /// frames' text contract, or anything `zui_glyphs.Fonts.of` erases,
        /// and must outlive the renderer.
        pub fn init(self: *Self, setup: zui.RendererSetup, text: anytype) error{ SurfaceRequired, UnsupportedSurface, OutOfMemory }!void {
            _ = try canvasOf(setup.surface orelse return error.SurfaceRequired);
            const gpa = setup.gpa;
            self.gpa = gpa;
            const capacities: zui_draw.Capacities = .{};
            self.memory = try .init(gpa, capacities);
            errdefer self.memory.deinit(gpa);
            self.batches = try gpa.alloc(DrawnBatch, capacities.batches);
            errdefer gpa.free(self.batches);
            self.materials = try gpa.alloc(DrawnMaterial, capacities.batches);
            errdefer gpa.free(self.materials);
            self.backdrop_blurs = try gpa.alloc(DrawnBackdropBlur, max_backdrop_blurs);
            errdefer gpa.free(self.backdrop_blurs);
            self.blur_taps = try gpa.alloc(DrawnBlurTap, max_blur_taps);
            self.fonts = .of(text);
        }

        pub fn deinit(self: *Self) void {
            const gpa = self.gpa;
            gpa.free(self.blur_taps);
            gpa.free(self.backdrop_blurs);
            gpa.free(self.materials);
            gpa.free(self.batches);
            self.memory.deinit(gpa);
        }

        pub fn zuiSubmit(self: *Self, surface: zui.Surface, frame: anytype) error{UnsupportedSurface}!void {
            const canvas = try canvasOf(surface);
            const commands = frame.commands();
            const RenderCommand = @typeInfo(@TypeOf(commands)).pointer.child;
            const builder = self.memory.builder(zui_draw.SceneBuilder(RenderCommand));
            builder.build(commands, frame.params, &self.fonts, .{ .extended_range = false, .backdrop_blurs = self.page.blursBackdrops(canvas) });
            const scene = builder.scene();
            self.diagnostics = scene.diagnostics;
            for (scene.diagnostics.left_out.values) |count| self.commands_left_out +%= count;
            self.drawn = self.frameOf(scene, commands);
            self.page.draw(canvas, &self.drawn);
        }

        /// A canvas given back, as after a lost WebGL context, whose page
        /// starts again without the glyph atlas: the next frame hands over
        /// all of its texels.
        pub fn zuiAttachSurface(self: *Self, surface: zui.Surface) error{UnsupportedSurface}!void {
            _ = try canvasOf(surface);
            self.memory.glyph_atlas.changed = true;
        }

        /// The page keeps nothing of a canvas taken away.
        pub fn zuiDetachSurface(_: *Self, _: zui.Surface) void {}

        /// Since `init`, the commands frames left out because the scene's
        /// primitives, clips, transforms, textures or batches were full,
        /// and the backdrop blurs drawn as their tint alone because the
        /// frame's blurs were.
        pub fn sceneOverflows(self: *const Self) u32 {
            return self.commands_left_out +% self.blurs_drawn_as_tint;
        }

        /// Since `init`, how often a frame left glyphs out because the atlas
        /// was full, and glyphs that could not be rasterized or were too
        /// large for it.
        pub fn glyphOverflows(self: *const Self) u32 {
            const atlas = self.memory.glyph_atlas;
            return atlas.overflows + atlas.raster_refusals + atlas.oversize_glyphs;
        }

        /// Takes the atlas's change, so the next frame hands its texels
        /// only if they change again.
        fn frameOf(self: *Self, scene: anytype, commands: anytype) DrawnFrame {
            var material_count: u32 = 0;
            var blur_count: u32 = 0;
            var tap_count: u32 = 0;
            for (scene.batches, self.batches[0..scene.batches.len]) |batch, *drawn| {
                drawn.* = .{ .first_primitive = batch.first_primitive, .primitive_count = batch.primitive_count };
                if (batch.material_command) |command_index| {
                    const command = commands[command_index];
                    self.materials[material_count] = .of(materialOf(command), command.bounds);
                    drawn.material = material_count;
                    material_count += 1;
                }
                const blur_command = batch.backdrop_blur_command orelse continue;
                if (batch.primitive_count == 0) continue;
                if (blur_count == max_backdrop_blurs) {
                    self.blurs_drawn_as_tint +%= 1;
                    continue;
                }
                const taps: zui_draw.BlurTaps = .gaussian(blurRadiusOf(commands[blur_command]) * scene.pixels_per_unit);
                const tint = &scene.primitives[batch.first_primitive];
                const device = if (tint.header.transform == 0)
                    tint.rectangle.bounds
                else
                    zui_draw.deviceBoundingBox(tint.rectangle.bounds, scene.transforms[tint.header.transform].to_device);
                for (taps.offsets[0..taps.count], taps.weights[0..taps.count], self.blur_taps[tap_count..][0..taps.count]) |offset, weight, *tap| {
                    tap.* = .{ .offset = offset, .weight = weight };
                }
                self.backdrop_blurs[blur_count] = .{ .first_tap = tap_count, .tap_count = @intCast(taps.count), .region = pixelRegion(device, scene.target_size) };
                drawn.backdrop_blur = blur_count;
                blur_count += 1;
                tap_count += @intCast(taps.count);
            }
            const Primitive = @typeInfo(@TypeOf(scene.primitives)).pointer.child;
            const atlas = self.memory.glyph_atlas;
            const changed_glyph_atlas: ?[*]const u8 = if (atlas.changed) @ptrCast(&atlas.texels) else null;
            atlas.changed = false;
            return .{
                .primitives = @ptrCast(scene.primitives.ptr),
                .primitive_count = @intCast(scene.primitives.len),
                .primitive_bytes = @sizeOf(Primitive),
                .clips = scene.clips.ptr,
                .clip_count = @intCast(scene.clips.len),
                .transforms = scene.transforms.ptr,
                .transform_count = @intCast(scene.transforms.len),
                .batches = self.batches.ptr,
                .batch_count = @intCast(scene.batches.len),
                .materials = self.materials.ptr,
                .material_count = material_count,
                .backdrop_blurs = self.backdrop_blurs.ptr,
                .backdrop_blur_count = blur_count,
                .blur_taps = self.blur_taps.ptr,
                .blur_tap_count = tap_count,
                .changed_glyph_atlas = changed_glyph_atlas,
                .target_size = scene.target_size,
                .pixels_per_unit = scene.pixels_per_unit,
            };
        }

        fn materialOf(command: anytype) Material {
            if (comptime !@hasField(@TypeOf(command.payload), "material")) unreachable;
            return switch (command.payload) {
                .material => |material| material.handle,
                else => unreachable,
            };
        }

        fn blurRadiusOf(command: anytype) f32 {
            if (comptime !@hasField(@TypeOf(command.payload), "backdrop_blur")) unreachable;
            return switch (command.payload) {
                .backdrop_blur => |blur| blur.radius,
                else => unreachable,
            };
        }

        fn canvasOf(surface: zui.Surface) error{UnsupportedSurface}!u32 {
            const native = surface.nativeWindow() orelse return error.UnsupportedSurface;
            return switch (native) {
                .web => |web| web.canvas,
                else => error.UnsupportedSurface,
            };
        }
    };
}

/// Every pixel `device` touches, in whole pixels within the target: left,
/// top, right and bottom, so every sample lands on a texel's centre.
fn pixelRegion(device: [4]f32, target_size: [2]u32) [4]f32 {
    const width: f32 = @floatFromInt(target_size[0]);
    const height: f32 = @floatFromInt(target_size[1]);
    return .{
        std.math.clamp(@floor(device[0]), 0, width),
        std.math.clamp(@floor(device[1]), 0, height),
        std.math.clamp(@ceil(device[2]), 0, width),
        std.math.clamp(@ceil(device[3]), 0, height),
    };
}

/// A frame built, as the page's `FrameDrawer` reads it from the
/// WebAssembly instance's memory: the scene's primitives, clips,
/// transforms and batches, each batch's material or backdrop blur, and the
/// glyph atlas's texels when they changed since the frame before.
pub const DrawnFrame = extern struct {
    /// `zui_draw` primitives, `primitive_bytes` each: 64 when the frame's
    /// colors are `zui.Color`, 72 when they are `zui.ExtendedColor`.
    primitives: [*]const u8,
    primitive_count: u32,
    primitive_bytes: u32,
    clips: [*]const zui_draw.Clip,
    clip_count: u32,
    transforms: [*]const zui_draw.Transform,
    transform_count: u32,
    batches: [*]const DrawnBatch,
    batch_count: u32,
    materials: [*]const DrawnMaterial,
    material_count: u32,
    backdrop_blurs: [*]const DrawnBackdropBlur,
    backdrop_blur_count: u32,
    blur_taps: [*]const DrawnBlurTap,
    blur_tap_count: u32,
    /// `GlyphAtlas.side` squared pairs of bytes for an RG8 texture, or
    /// null when the page's copy is current.
    changed_glyph_atlas: ?[*]const u8,
    /// In device pixels.
    target_size: [2]u32,
    /// The frame's scale times its zoom.
    pixels_per_unit: f32,
};

/// The primitives drawn together, with one material or backdrop blur.
pub const DrawnBatch = extern struct {
    first_primitive: u32,
    primitive_count: u32,
    /// Which of the frame's materials draws the batch's one rectangle, or
    /// `none`.
    material: u32 = none,
    /// Which of the frame's backdrop blurs runs before the batch, whose one
    /// rectangle, its tint, is drawn over the blurred backdrop inside its
    /// shape; or `none`.
    backdrop_blur: u32 = none,

    pub const none = std.math.maxInt(u32);
};

/// What was drawn before a batch, inside `region`, blurred along x by each
/// of its taps into one float target, then that along y into another,
/// which the batch's rectangle draws inside its shape. A sample past the
/// region takes its edge pixel.
pub const DrawnBackdropBlur = extern struct {
    first_tap: u32,
    tap_count: u32,
    /// In whole device pixels: left, top, right and bottom.
    region: [4]f32,
};

/// One sample of a blur along its axis: `offset` pixels from the pixel
/// blurred, linearly filtered, scaled by `weight` and added.
pub const DrawnBlurTap = extern struct { offset: f32, weight: f32 };

/// A material's pattern, as the page's shader takes it: colors in sRGB's
/// encoding from 0 to 1, straight.
pub const DrawnMaterial = extern struct {
    first_color: [4]f32,
    second_color: [4]f32,
    /// The element's width and height, and the pattern's scale, in layout
    /// units.
    size_and_scale: [4]f32,
    /// The pattern as its `Material.Pattern`'s value, and the phase.
    pattern_and_phase: [4]f32,

    pub fn of(material: Material, bounds: zui.Rect) DrawnMaterial {
        const first = encodedComponents(material.first);
        return .{
            .first_color = first,
            .second_color = if (material.pattern == .solid) first else encodedComponents(material.second),
            .size_and_scale = .{ bounds.width, bounds.height, material.scale, 0 },
            .pattern_and_phase = .{ @floatFromInt(@intFromEnum(material.pattern)), material.phase, 0, 0 },
        };
    }

    fn encodedComponents(color: zui.Color) [4]f32 {
        return .{
            @as(f32, @floatFromInt(color.r)) / 255,
            @as(f32, @floatFromInt(color.g)) / 255,
            @as(f32, @floatFromInt(color.b)) / 255,
            @as(f32, @floatFromInt(color.a)) / 255,
        };
    }
};

/// The page that loaded the module, through the imports `FrameDrawer`
/// gives it.
pub const BrowserPage = struct {
    extern "zui_webgl" fn zuiWebglBlursBackdrops(canvas: u32) bool;
    extern "zui_webgl" fn zuiWebglDraw(canvas: u32, frame: *const DrawnFrame) void;

    pub fn blursBackdrops(_: *BrowserPage, canvas: u32) bool {
        requireWebAssembly();
        return zuiWebglBlursBackdrops(canvas);
    }

    pub fn draw(_: *BrowserPage, canvas: u32, frame: *const DrawnFrame) void {
        requireWebAssembly();
        zuiWebglDraw(canvas, frame);
    }

    fn requireWebAssembly() void {
        if (comptime !builtin.cpu.arch.isWasm()) @compileError("zui_webgl: Renderer draws through the page that loaded its WebAssembly, so it draws only there; elsewhere, draw onto a page of your own with zui_webgl.RendererOn(Page)");
    }
};

/// A texture by the ids of a view and a sampler, as the sokol renderer
/// names one. The page does not draw images yet.
pub const Image = struct {
    view: Id,
    sampler: Id,

    pub const Id = struct { id: u32 = 0 };
};

/// A pattern between two colors, drawn by its own shader over the element,
/// in its corners, as the sokol renderer's materials are.
///
/// ```zig
/// ui.open(.{ .decoration = .{
///     .background = .rgb(0x1a3050),
///     .material = .{ .pattern = .aurora, .first = .rgb(0x10304a), .second = .rgb(0x40e0a0), .phase = seconds / 8 },
///     .corner_radius = .all(12),
/// } });
/// ```
pub const Material = struct {
    pattern: Pattern = .solid,
    first: zui.Color,
    second: zui.Color = .transparent,
    /// Where the pattern is in its cycle, in turns; a pattern moves as its
    /// phase grows, and repeats each whole turn.
    phase: f32 = 0,
    /// The width of one wave of `aurora`, in layout units.
    scale: f32 = 48,

    pub const Pattern = enum(u8) {
        /// `first` alone.
        solid,
        /// `first` with a soft band of `second` sweeping across it from the
        /// top left to the bottom right once per turn of the phase.
        sheen,
        /// `first` and `second` flowing into each other in waves.
        aurora,
    };
};

comptime {
    if (@sizeOf(usize) == 4) {
        const expected_offsets = .{
            .{ "primitives", 0 },           .{ "primitive_count", 4 }, .{ "primitive_bytes", 8 },
            .{ "clips", 12 },               .{ "clip_count", 16 },     .{ "transforms", 20 },
            .{ "transform_count", 24 },     .{ "batches", 28 },        .{ "batch_count", 32 },
            .{ "materials", 36 },           .{ "material_count", 40 }, .{ "backdrop_blurs", 44 },
            .{ "backdrop_blur_count", 48 }, .{ "blur_taps", 52 },      .{ "blur_tap_count", 56 },
            .{ "changed_glyph_atlas", 60 }, .{ "target_size", 64 },    .{ "pixels_per_unit", 72 },
        };
        for (expected_offsets) |field| std.debug.assert(@offsetOf(DrawnFrame, field[0]) == field[1]);
        std.debug.assert(@sizeOf(DrawnFrame) == 76);
    }
    std.debug.assert(@sizeOf(DrawnBatch) == 16);
    std.debug.assert(@sizeOf(DrawnBackdropBlur) == 24);
    std.debug.assert(@sizeOf(DrawnBlurTap) == 8);
    std.debug.assert(@sizeOf(DrawnMaterial) == 64);
    std.debug.assert(@sizeOf(zui_draw.Transform) == 48);
}

/// A page that keeps what it was handed, and blurs unless told not to.
const KeptPage = struct {
    blurs: bool = true,
    draws: u32 = 0,
    canvas: u32 = 0,
    frame: DrawnFrame = undefined,

    pub fn blursBackdrops(self: *KeptPage, _: u32) bool {
        return self.blurs;
    }

    pub fn draw(self: *KeptPage, canvas: u32, frame: *const DrawnFrame) void {
        self.draws += 1;
        self.canvas = canvas;
        self.frame = frame.*;
    }
};

const TestRenderer = RendererOn(KeptPage);
const TestUi = zui.Context(.{
    .commands = TestRenderer.zui_commands,
    .extended_color = TestRenderer.zui_extended_color,
    .ImageHandle = TestRenderer.ImageHandle,
    .MaterialHandle = TestRenderer.MaterialHandle,
    .corner_shapes = TestRenderer.zui_corner_shapes,
    .limits = .{ .max_elements = 8 },
});

const ListedFrame = struct {
    params: zui.FrameParams,
    list: []const TestUi.RenderCommand,

    pub fn commands(self: *const ListedFrame) []const TestUi.RenderCommand {
        return self.list;
    }
};

fn canvasSurface(canvas: u32) zui.Surface {
    return .{ .window = .main, .pixel_size = .{ 100, 100 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = canvas } } } };
}

fn canvasSetup(canvas: u32) zui.RendererSetup {
    return .{ .gpa = std.testing.allocator, .io = .failing, .surface = canvasSurface(canvas) };
}

fn headerOf(frame: DrawnFrame, index: usize) *const zui_draw.Header {
    return @ptrCast(@alignCast(frame.primitives + index * frame.primitive_bytes));
}

test "a context configured for the renderer declares exactly the commands it draws" {
    const Payload = TestUi.RenderCommand.Payload;
    inline for (.{ "gradient", "shadow", "backdrop_blur", "transform_begin", "transform_end", "material", "image" }) |command| try std.testing.expect(@hasField(Payload, command));
    comptime zui.checkRenderer(Renderer);
    comptime zui.checkRenderer(TestRenderer);
}

test "a frame is built and handed to the canvas its surface names, the atlas only when it changed or the canvas came back" {
    const boxes: zui_glyphs.testing.BoxFonts = .{};
    var renderer: TestRenderer = .{};
    try renderer.init(canvasSetup(3), &boxes);
    defer renderer.deinit();
    const square = [_]TestUi.RenderCommand{
        .{ .bounds = .{ .x = 0, .y = 0, .width = 10, .height = 10 }, .id = 1, .payload = .{ .rectangle = .{ .color = .rgb(0x102030), .corner_radius = .zero } } },
        .{ .bounds = .{ .x = 0, .y = 0, .width = 40, .height = 10 }, .id = 2, .payload = .{ .text = .{ .content = "Hi", .style = .{ .size = 10, .color = .white }, .line = 0 } } },
    };
    const frame: ListedFrame = .{ .params = .{ .now = .zero, .viewport = .{ 40, 20 }, .scale = @splat(2) }, .list = &square };

    try renderer.zuiSubmit(canvasSurface(3), &frame);
    try std.testing.expectEqual(1, renderer.page.draws);
    try std.testing.expectEqual(3, renderer.page.canvas);
    const drawn = renderer.page.frame;
    try std.testing.expectEqual(64, drawn.primitive_bytes);
    try std.testing.expectEqual(3, drawn.primitive_count);
    try std.testing.expectEqual(zui_draw.Kind.rectangle, headerOf(drawn, 0).kind);
    try std.testing.expectEqual(zui_draw.Kind.glyph, headerOf(drawn, 1).kind);
    try std.testing.expectEqual(1, drawn.batch_count);
    try std.testing.expectEqual(DrawnBatch{ .first_primitive = 0, .primitive_count = 3 }, drawn.batches[0]);
    try std.testing.expectEqualDeep([2]u32{ 80, 40 }, drawn.target_size);
    try std.testing.expectEqual(2, drawn.pixels_per_unit);
    try std.testing.expect(drawn.changed_glyph_atlas != null);

    try renderer.zuiSubmit(canvasSurface(3), &frame);
    try std.testing.expectEqual(null, renderer.page.frame.changed_glyph_atlas);
    try std.testing.expectEqual(0, renderer.sceneOverflows());
    try std.testing.expectEqual(0, renderer.glyphOverflows());

    renderer.zuiDetachSurface(canvasSurface(3));
    try renderer.zuiAttachSurface(canvasSurface(3));
    try renderer.zuiSubmit(canvasSurface(3), &frame);
    try std.testing.expect(renderer.page.frame.changed_glyph_atlas != null);
    try std.testing.expectError(error.UnsupportedSurface, renderer.zuiAttachSurface(.offscreen(.{ .pixel_size = .{ 1, 1 } })));
}

test "rows clipped and transformed share one batch, each carrying its clip and transform" {
    var renderer: TestRenderer = .{};
    try renderer.init(canvasSetup(0), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const list: zui.Rect = .{ .x = 0, .y = 0, .width = 40, .height = 30 };
    const commands = [_]TestUi.RenderCommand{
        .{ .bounds = list, .id = 1, .payload = .{ .clip_begin = list } },
        .{ .bounds = .{ .x = 0, .y = 0, .width = 40, .height = 1 }, .id = 2, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .all(4), .corner_shape = .chamfer } } },
        .{ .bounds = list, .id = 1, .payload = .clip_end },
        .{ .bounds = list, .id = 3, .payload = .{ .transform_begin = .{ .rotation = 0.5 } } },
        .{ .bounds = .{ .x = 0, .y = 4, .width = 40, .height = 1 }, .id = 4, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } } },
        .{ .bounds = list, .id = 3, .payload = .transform_end },
    };
    try renderer.zuiSubmit(canvasSurface(0), &ListedFrame{ .params = .{ .now = .zero, .viewport = .{ 40, 40 } }, .list = &commands });
    const drawn = renderer.page.frame;
    try std.testing.expectEqual(1, drawn.batch_count);
    try std.testing.expectEqual(2, drawn.primitive_count);
    try std.testing.expectEqual(2, drawn.clip_count);
    try std.testing.expectEqual(2, drawn.transform_count);
    try std.testing.expectEqual(1, headerOf(drawn, 0).clip);
    try std.testing.expectEqual(zui.CornerShape.chamfer, headerOf(drawn, 0).corner_shape);
    try std.testing.expectEqual(1, headerOf(drawn, 1).transform);
}

test "a backdrop blur runs before a batch of its own, its tint, with taps that sum to one" {
    var renderer: TestRenderer = .{};
    try renderer.init(canvasSetup(0), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const blurred = [_]TestUi.RenderCommand{
        .{ .bounds = .{ .x = 0, .y = 0, .width = 30, .height = 30 }, .id = 1, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } } },
        .{ .bounds = .{ .x = 10.5, .y = 20, .width = 30, .height = 40 }, .id = 2, .payload = .{ .backdrop_blur = .{ .radius = 5, .tint = .rgba(0xffffff33), .corner_radius = .all(4) } } },
    };
    try renderer.zuiSubmit(canvasSurface(0), &ListedFrame{ .params = .{ .now = .zero, .viewport = .{ 100, 100 }, .scale = @splat(2) }, .list = &blurred });
    const drawn = renderer.page.frame;
    try std.testing.expectEqual(1, drawn.backdrop_blur_count);
    try std.testing.expectEqual(DrawnBatch{ .first_primitive = 1, .primitive_count = 1, .backdrop_blur = 0 }, drawn.batches[1]);
    const blur = drawn.backdrop_blurs[0];
    try std.testing.expectEqualDeep([4]f32{ 21, 40, 81, 120 }, blur.region);
    var total: f32 = 0;
    for (drawn.blur_taps[blur.first_tap..][0..blur.tap_count]) |tap| total += tap.weight;
    try std.testing.expectApproxEqAbs(@as(f32, 1), total, 1e-5);
    try std.testing.expectEqual(0, renderer.diagnostics.lowered.get(.backdrop_blur));
}

test "a canvas that cannot blur has its backdrop blurs drawn as their tint, among the other primitives" {
    var renderer: TestRenderer = .{ .page = .{ .blurs = false } };
    try renderer.init(canvasSetup(0), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const blurred = [_]TestUi.RenderCommand{
        .{ .bounds = .{ .x = 0, .y = 0, .width = 10, .height = 10 }, .id = 1, .payload = .{ .backdrop_blur = .{ .radius = 4, .tint = .rgba(0xffffff80) } } },
    };
    try renderer.zuiSubmit(canvasSurface(0), &ListedFrame{ .params = .{ .now = .zero, .viewport = .{ 10, 10 } }, .list = &blurred });
    try std.testing.expectEqual(1, renderer.page.frame.primitive_count);
    try std.testing.expectEqual(0, renderer.page.frame.backdrop_blur_count);
    try std.testing.expectEqual(1, renderer.diagnostics.lowered.get(.backdrop_blur));
}

test "blurs past the frame's limit are their tint alone, and counted" {
    var renderer: TestRenderer = .{};
    try renderer.init(canvasSetup(0), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const frost: TestUi.RenderCommand = .{ .bounds = .{ .x = 0, .y = 0, .width = 10, .height = 10 }, .id = 1, .payload = .{ .backdrop_blur = .{ .radius = 4, .tint = .rgba(0xffffff80) } } };
    const too_many: [TestRenderer.max_backdrop_blurs + 1]TestUi.RenderCommand = @splat(frost);
    try renderer.zuiSubmit(canvasSurface(0), &ListedFrame{ .params = .{ .now = .zero, .viewport = .{ 10, 10 } }, .list = &too_many });
    try std.testing.expectEqual(TestRenderer.max_backdrop_blurs, renderer.page.frame.backdrop_blur_count);
    try std.testing.expectEqual(1, renderer.sceneOverflows());
}

test "a material is a batch of its own, which names its pattern" {
    var renderer: TestRenderer = .{};
    try renderer.init(canvasSetup(0), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const aurora: Material = .{ .pattern = .aurora, .first = .rgb(0x336699), .second = .white, .phase = 0.25, .scale = 20 };
    const commands = [_]TestUi.RenderCommand{
        .{ .bounds = .{ .x = 0, .y = 0, .width = 10, .height = 10 }, .id = 1, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } } },
        .{ .bounds = .{ .x = 0, .y = 0, .width = 30, .height = 20 }, .id = 2, .payload = .{ .material = .{ .handle = aurora, .fallback = .black } } },
        .{ .bounds = .{ .x = 0, .y = 0, .width = 10, .height = 10 }, .id = 3, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } } },
    };
    try renderer.zuiSubmit(canvasSurface(0), &ListedFrame{ .params = .{ .now = .zero, .viewport = .{ 40, 40 } }, .list = &commands });
    const drawn = renderer.page.frame;
    try std.testing.expectEqual(3, drawn.batch_count);
    try std.testing.expectEqual(DrawnBatch{ .first_primitive = 1, .primitive_count = 1, .material = 0 }, drawn.batches[1]);
    try std.testing.expectEqual(DrawnBatch.none, drawn.batches[2].material);
    try std.testing.expectEqual(1, drawn.material_count);
    try std.testing.expectEqualDeep([4]f32{ 30, 20, 20, 0 }, drawn.materials[0].size_and_scale);
    try std.testing.expectEqualDeep([4]f32{ 2, 0.25, 0, 0 }, drawn.materials[0].pattern_and_phase);
}

test "a surface of another kind, or none, is refused" {
    var renderer: TestRenderer = .{};
    try std.testing.expectError(error.SurfaceRequired, renderer.init(.{ .gpa = std.testing.allocator, .io = .failing, .surface = null }, &zui_glyphs.Fonts.none));
    try std.testing.expectError(error.UnsupportedSurface, renderer.init(.{ .gpa = std.testing.allocator, .io = .failing, .surface = .offscreen(.{ .pixel_size = .{ 1, 1 } }) }, &zui_glyphs.Fonts.none));
    try renderer.init(canvasSetup(0), &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try std.testing.expectError(error.UnsupportedSurface, renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 1, 1 } }), &ListedFrame{ .params = .{ .now = .zero, .viewport = .{ 1, 1 } }, .list = &.{} }));
    try std.testing.expectEqual(0, renderer.page.draws);
}
