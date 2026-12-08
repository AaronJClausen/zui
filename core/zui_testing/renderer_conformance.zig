const std = @import("std");
const zui = @import("zui");
const DescribedViolation = @import("violation.zig").DescribedViolation;
const reference_comparison = @import("reference_comparison.zig");
const PixelKind = reference_comparison.PixelKind;

pub const RendererConformance = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    /// How far each color channel read back may be from the color drawn.
    tolerance: u8 = 32,
};

pub const RendererError = error{ SubmitFailed, WrongColor, TextNotDrawn, DiffersFromReference, StreamNotServed };
pub const RendererViolation = DescribedViolation(RendererError);

/// Every frame the suite draws is this size, in layout units at a scale
/// and zoom of 1, so one unit is one pixel.
pub const renderer_viewport: [2]u32 = .{ 320, 192 };

/// The colors of the reference scene, far enough apart that a renderer
/// within any sensible tolerance tells them apart.
pub const scene_colors = struct {
    pub const background: zui.Color = .rgb(0x203040);
    pub const fill: zui.Color = .rgb(0xff0000);
    pub const border: zui.Color = .rgb(0xff8000);
    pub const inner_clip: zui.Color = .rgb(0x00c000);
    pub const outer_clip: zui.Color = .rgb(0x0040ff);
    pub const after_clips: zui.Color = .rgb(0xff00ff);
    pub const text: zui.Color = .rgb(0xffff00);
    /// `harness.image` is asked for an image of this one color.
    pub const image: zui.Color = .rgb(0x00ffff);
    /// The reference scene's image is declared with this tint, so it
    /// draws as `tinted_image`: `image` multiplied by the tint.
    pub const image_tint: zui.Color = .rgb(0xffff80);
    pub const tinted_image: zui.Color = .rgb(0x00ff80);
    /// Far enough apart that the gradient's middle in OKLab, #8c53a2, is
    /// beyond any sensible tolerance of sRGB's, #800080.
    pub const gradient_from: zui.Color = .rgb(0xff0000);
    pub const gradient_to: zui.Color = .rgb(0x0000ff);
    pub const raised: zui.Color = .rgb(0xffffff);
    pub const shadow: zui.Color = .rgb(0x000000);
    /// The stripes a backdrop blur is drawn over, alternating, so blurred
    /// they average to their middle.
    pub const stripe_even: zui.Color = .rgb(0x00ff00);
    pub const stripe_odd: zui.Color = .rgb(0xff00ff);
    /// Drawn over the blurred stripes, and alone where the blur is lowered.
    pub const frost: zui.Color = .rgba(0xffffff80);
    /// The two halves of a box turned a quarter clockwise, which brings its
    /// start to the top.
    pub const turned_start: zui.Color = .rgb(0xff8080);
    pub const turned_end: zui.Color = .rgb(0x8080ff);
    /// `harness.material` is asked for a material that draws this one
    /// color, and the box declaring it falls back to `material_fallback`.
    pub const material: zui.Color = .rgb(0xc08000);
    pub const material_fallback: zui.Color = .rgb(0x008080);
};

/// Four times SDR white, declared on a box of its own. A renderer that
/// draws only `Color` is given it clamped, and an SDR target holds no more
/// than SDR white, so either way it reads back there as `Color.white`; a
/// `.scrgb_fp16` target holds it as declared.
pub const hdr_white: zui.ExtendedColor = .linear(4, 4, 4, 1);

/// The raised box's shadow is cast this far right and down, unblurred.
pub const shadow_offset: f32 = 16;

/// The reference scene's image is rounded by this much, so a pixel just
/// inside its bounding corner lies outside the curve.
pub const image_corner_radius: f32 = 12;

/// The corner-shape scene's boxes are this large and their corners this
/// round: wide enough apart that a pixel near a corner tells a round,
/// a continuous and a chamfered corner from each other.
pub const shaped_box_size: f32 = 64;
pub const shaped_corner_radius: f32 = 24;

/// Each stripe beneath the backdrop blur is this wide, and the blur's
/// radius is the same, enough to average them.
pub const stripe_width: f32 = 8;
pub const stripe_count = 8;

/// The turned box's size as laid out, before its quarter turn.
pub const turned_size: [2]f32 = .{ 48, 16 };

/// Draws frames that every renderer must draw the same way, and fails on
/// the first thing it drew wrong:
/// - a reference scene of the base commands (a fill, a border, text, and
///   a clip inside a clip, each cutting off a child larger than itself),
///   with `image` and `custom` when the renderer has their payload types,
///   the image tinted and with rounded corners, and a gradient and a box
///   casting a shadow, a backdrop blur over stripes, and a box of two
///   halves turned a quarter clockwise, which the core lowers unless the
///   renderer declares `.gradient`, `.shadow`, `.backdrop_blur` or
///   `.transform`, and a material when it has a `MaterialHandle`, lowered
///   unless it declares `.material`, and a box of `hdr_white`;
/// - clips nested 100 deep, then a fill drawn after all of them ended;
/// - commands of no size, and far outside the viewport;
/// - an empty frame;
/// - a box with each corner shape;
/// - the reference scene again, which shows that nothing an earlier frame
///   set, such as a clip, outlived it;
/// - for a renderer whose `zui_stream_paths` has `.pixels_copied`, a
///   content stream over a fill: the fill until its producer, on the
///   suite's own thread, finishes a frame, then the newest frame finished,
///   also while the producer holds another.
///
/// With a reference, each scene is drawn at every scale of
/// `reference_scales`, into a target of `targetSizeAt(scale)` pixels, and
/// a scene of shapes only a reference can check is drawn too: corners,
/// hairlines and translucent fills at fractional positions, a gradient at
/// an angle, a blurred shadow, a stretched image, text and a box turned
/// through an angle. Each pixel the reference drew is compared with the
/// backend's, text included, within `reference_tolerances` for the kinds
/// that drew it; the violation names the pixel, the scale, both colors,
/// the kind drawn last there and the tolerance, and counts the pixels
/// beyond it. A pixel the reference drew nothing on keeps the target's
/// clear color, which is the harness's own, and is not compared.
///
/// With `pixel`, every frame is read back: each clip cuts off exactly what
/// lies outside it and is restored when the clip inside it ends, the
/// scene's colors are where its layout put them, the image's tint is
/// multiplied into its pixels, and its corners are left undrawn; a
/// declared gradient runs from one color to the other through their middle
/// in OKLab and a lowered one is that middle throughout; a declared shadow
/// is drawn and a lowered one is not; a declared backdrop blur averages the
/// stripes beneath it under its tint, a lowered one is its tint over each
/// stripe, and neither reaches beyond its bounds; a declared transform
/// stands the turned box up with its start at the top, and a lowered one
/// leaves it as laid out; a declared material is drawn in place of its
/// fallback background and a lowered one is that background; HDR white is
/// at least SDR white in an SDR target, and `hdr_white` in a `.scrgb_fp16`
/// one; and, for a renderer that declares more corner shapes than `round`,
/// each declared shape cuts its corners as its family does, and each it
/// does not declare is drawn round. These checks run at a scale of 1.
/// Without a way to read the target back, the suite checks only that each
/// frame is drawn without an error.
///
/// The target is in the format of the surface `beginDraw` returns. A
/// `.sdr` target is read with `pixel`, and a translucent color blends into
/// it in sRGB's encoding; a `.scrgb_fp16` target is read with
/// `extendedPixel`, and a color blends into it, and a blur averages it, in
/// linear light; with a reference, it blends in sRGB's encoding, as an SDR
/// target does.
///
/// The scene is declared in `zui.ExtendedColor`. A renderer that declares
/// `zui_extended_color` is given it as declared, and must encode it for its
/// target as `ExtendedColor.toColor` does; any other is given it clamped
/// to `zui.Color`.
///
/// `harness` is a pointer to a value that declares:
/// - `pub const config: zui.Config`, the backend's own (its `Text`,
///   commands and payload types); the suite sets the limits, `Sources`,
///   `Color`, `extended_color` and `corner_shapes`;
/// - `fn renderer(self) *Renderer`;
/// - optionally `pub const scale: [2]f32`, the scale its records declare
///   at the suite's scale of 1, for a device whose steps are not pixels,
///   such as a terminal's cells; `pixel` still reads the target's pixels
///   of `size`, a unit each;
/// - `fn text(self) *config.Text`, when `config.Text` is not `void`;
/// - `fn beginDraw(self, size: [2]u32) zui.Surface`: prepare a target of
///   `size` pixels and return the surface to submit into; with a
///   reference, up to `largest_reference_target`;
/// - optionally `fn endDraw(self) void`, called after each `zuiSubmit`;
/// - optionally `fn pixel(self, x: u32, y: u32) zui.Color`: the color drawn
///   at that pixel of a `.sdr` target, counted from the top left, after
///   `endDraw`;
/// - optionally `fn extendedPixel(self, x: u32, y: u32) zui.ExtendedColor`:
///   the same, of a `.scrgb_fp16` target;
/// - `fn image(self, color: zui.Color) config.ImageHandle`: an image of one
///   color, when `config.ImageHandle` is not `void`;
/// - `fn custom(self) config.CustomData`, when `config.CustomData` is not `void`;
/// - `fn material(self, color: zui.Color) config.MaterialHandle`: a
///   material that draws one opaque color, when `config.MaterialHandle` is
///   not `void`;
/// - optionally `fn reference(self) *Reference`, which draws as the CPU
///   reference does, `zui_draw.ConformanceReference` among them, and
///   declares `fn draw(self, frame, size: [2]u32, format: zui.OutputFormat)
///   !void`, drawing the frame the backend just drew into a target of its
///   own; `fn pixel(self, x, y) zui.Color` or `fn extendedPixel(self, x, y)
///   zui.ExtendedColor` for the formats the harness reads; and `fn
///   kindsAt(self, x, y)`, a value with a `bool` field named after each
///   `PixelKind` that drew the pixel and `topmost`, the last of them.
///
/// ```zig
/// pub fn reference(harness: *WindowHarness) *zui_draw.ConformanceReference {
///     return &harness.cpu_reference;
/// }
/// ```
///
/// ```zig
/// test "the renderer conforms" {
///     var harness: OffscreenHarness = try .init();
///     defer harness.deinit();
///     try zui_testing.expectRendererConforms(zui_gpu_renderer.Default, &harness, .{ .gpa = std.testing.allocator, .io = std.testing.io });
/// }
/// ```
pub fn expectRendererConforms(comptime Renderer: type, harness: anytype, conformance: RendererConformance) !void {
    const violation = try findRendererViolation(Renderer, harness, conformance) orelse return;
    std.debug.print("zui_testing.expectRendererConforms: {s} {s}\n", .{ @typeName(Renderer), violation.description() });
    return violation.kind;
}

const Scene = enum {
    reference,
    deep_clips,
    out_of_bounds,
    empty,
    corner_shapes,
    compared_shapes,
    /// Drawn after the others, over several frames.
    stream,

    fn description(scene: Scene) []const u8 {
        return switch (scene) {
            .reference => "the reference scene",
            .deep_clips => "clips nested 100 deep",
            .out_of_bounds => "commands of no size or out of bounds",
            .empty => "an empty frame",
            .corner_shapes => "the corner shapes",
            .compared_shapes => "the compared shapes",
            .stream => "a content stream",
        };
    }

    /// Drawn only for a harness with a reference, which says what each of
    /// its pixels must be.
    fn needsReference(scene: Scene) bool {
        return scene == .compared_shapes;
    }
};

const scenes = [_]Scene{ .reference, .deep_clips, .out_of_bounds, .empty, .corner_shapes, .compared_shapes, .reference };
const deep_clip_count = 100;

const ids = zui.ids(.{ "panel", "fill", "frame", "outer", "inner", "picture", "custom", "gradient", "raised", "stripes", "turned", "material", "hdr", "nest", "after_nest", "round_corners", "continuous_corners", "chamfered_corners", "compared" });

fn suiteConfig(comptime Renderer: type, comptime backend: zui.Config) zui.Config {
    var config = backend;
    config.Color = zui.ExtendedColor;
    config.extended_color = @hasDecl(Renderer, "zui_extended_color") and Renderer.zui_extended_color;
    config.corner_shapes = if (@hasDecl(Renderer, "zui_corner_shapes")) Renderer.zui_corner_shapes else .initOne(.round);
    config.limits = .{
        .max_elements = 256,
        .max_depth = deep_clip_count + 16,
        .max_text_bytes = 1024,
        .max_render_commands = 1024,
        .state_slots = 64,
        .measure_cache_entries = 64,
        .string_cache_entries = 64,
    };
    config.Sources = void;
    return config;
}

/// `expectRendererConforms` without printing: the first violation, or null.
pub fn findRendererViolation(comptime Renderer: type, harness: anytype, conformance: RendererConformance) !?RendererViolation {
    comptime zui.checkRenderer(Renderer);
    const Harness = @typeInfo(@TypeOf(harness)).pointer.child;
    const config = suiteConfig(Renderer, Harness.config);
    const Ui = zui.Context(config);
    const Payloads = struct { image: config.ImageHandle, custom: config.CustomData, material: config.MaterialHandle };

    var ui: Ui = if (Ui.has_text) try .init(conformance.gpa, conformance.io, harness.text()) else try .init(conformance.gpa, conformance.io);
    defer ui.deinit(conformance.gpa);
    const payloads: Payloads = .{
        .image = if (config.ImageHandle == void) {} else harness.image(scene_colors.image),
        .custom = if (config.CustomData == void) {} else harness.custom(),
        .material = if (config.MaterialHandle == void) {} else harness.material(scene_colors.material),
    };
    const renderer: *Renderer = harness.renderer();

    const has_reference = @hasDecl(Harness, "reference");
    const scales: []const f32 = if (has_reference) &reference_comparison.reference_scales else &.{1};
    var frame_number: u64 = 0;
    for (scenes) |scene| {
        if (scene.needsReference() and !has_reference) continue;
        for (scales) |scale| {
            defer frame_number += 1;
            ui.beginFrame(&.{ .params = .{
                .now = .fromNanoseconds(frame_number * std.time.ns_per_s / 60),
                .viewport = .{ @floatFromInt(renderer_viewport[0]), @floatFromInt(renderer_viewport[1]) },
                .scale = if (@hasDecl(Harness, "scale")) Harness.scale else @splat(scale),
            } });
            switch (scene) {
                .reference => declareReference(&ui, config, payloads),
                .deep_clips => declareDeepClips(&ui),
                .out_of_bounds => declareOutOfBounds(&ui),
                .empty => {},
                .corner_shapes => declareCornerShapes(&ui),
                .compared_shapes => declareComparedShapes(&ui, config, payloads),
                .stream => unreachable,
            }
            const frame = ui.endFrame();
            defer ui.release(frame);
            try frame.diagnostics.check();

            const size = targetSizeAt(scale);
            const surface = harness.beginDraw(size);
            renderer.zuiSubmit(surface, frame) catch |err| {
                return .init(error.SubmitFailed, "returned error.{t} drawing {s} at a scale of {d}", .{ err, scene.description(), scale });
            };
            if (@hasDecl(Harness, "endDraw")) harness.endDraw();
            const format = surface.format;
            if (!PixelCheck(Harness).canRead(format)) continue;

            if (has_reference) {
                const reference = harness.reference();
                try reference.draw(frame, size, format);
                if (differenceFromReference(harness, reference, size, format, scene, scale)) |violation| return violation;
            }
            if (scale == 1) {
                const pixels: PixelCheck(Harness) = .{ .harness = harness, .tolerance = conformance.tolerance, .scene = scene, .format = format, .blends_in_srgb_encoding = has_reference };
                const found = switch (scene) {
                    .reference => pixels.reference(frame, config),
                    .deep_clips => pixels.deepClips(frame),
                    .corner_shapes => if (comptime config.corner_shapes.count() > 1) pixels.cornerShapes(frame, config.corner_shapes) else null,
                    .out_of_bounds, .empty, .compared_shapes, .stream => null,
                };
                if (found) |violation| return violation;
            }
        }
    }
    if (comptime @hasDecl(Renderer, "zui_stream_paths") and Renderer.zui_stream_paths.contains(.pixels_copied)) return findStreamViolation(Renderer, harness, conformance);
    return null;
}

fn findStreamViolation(comptime Renderer: type, harness: anytype, conformance: RendererConformance) !?RendererViolation {
    const Harness = @typeInfo(@TypeOf(harness)).pointer.child;
    const Ui = zui.Context(config: {
        var config = suiteConfig(Renderer, Harness.config);
        config.stream_paths = Renderer.zui_stream_paths;
        break :config config;
    });
    var ui: Ui = if (Ui.has_text) try .init(conformance.gpa, conformance.io, harness.text()) else try .init(conformance.gpa, conformance.io);
    defer ui.deinit(conformance.gpa);

    const renderer: *Renderer = harness.renderer();
    const frame_size: [2]u32 = .{ 16, 16 };
    const stream = renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = frame_size, .ring = 3 }) catch |err| {
        return .init(error.StreamNotServed, "returned error.{t} making a stream of 16 by 16 pixels", .{err});
    };
    defer renderer.zuiDestroyStream(stream.id);
    const producer = renderer.zuiStreamProducer(stream.id);

    const StreamStep = struct { finishes: ?zui.Color, shows: zui.Color, what: []const u8 };
    const steps = [_]StreamStep{
        .{ .finishes = null, .shows = scene_colors.background, .what = "the fill beneath a stream with no finished frame" },
        .{ .finishes = scene_colors.image, .shows = scene_colors.image, .what = "a stream's first finished frame" },
        .{ .finishes = null, .shows = scene_colors.image, .what = "a stream's last finished frame, while its producer holds another" },
        .{ .finishes = scene_colors.fill, .shows = scene_colors.fill, .what = "a stream's newest finished frame" },
    };
    var held: ?zui.StreamFrame = null;
    for (steps, 0..) |step, step_index| {
        if (held == null and step_index > 0) held = producer.acquire() orelse {
            return .init(error.StreamNotServed, "gave a stream's producer no frame, though at most one of its three is drawn", .{});
        };
        if (step.finishes) |color| {
            const pixels = held.?.pixels;
            for (0..frame_size[1]) |row| for (0..frame_size[0]) |column| {
                pixels.bytes[row * pixels.stride + column * 4 ..][0..4].* = .{ color.r, color.g, color.b, 255 };
            };
            producer.finish(held.?, frame_size);
            held = null;
        }

        ui.beginFrame(&.{ .params = .{
            .now = .fromNanoseconds(step_index * std.time.ns_per_s / 60),
            .viewport = .{ @floatFromInt(renderer_viewport[0]), @floatFromInt(renderer_viewport[1]) },
        } });
        ui.open(.{ .layout = .{ .sizing = .grow_both, .padding = .all(16) }, .decoration = .{ .background = declared(scene_colors.background) } });
        ui.stream(.{ .handle = stream }, .{ .id = ids.picture, .layout = .{ .sizing = fixedSize(64, 64) } });
        ui.close();
        const frame = ui.endFrame();
        defer ui.release(frame);
        try frame.diagnostics.check();
        const surface = harness.beginDraw(renderer_viewport);
        renderer.zuiSubmit(surface, frame) catch |err| {
            return .init(error.SubmitFailed, "returned error.{t} drawing a content stream", .{err});
        };
        if (@hasDecl(Harness, "endDraw")) harness.endDraw();

        const placement = producer.placement() orelse {
            return .init(error.StreamNotServed, "published no placement to the producer of the stream it drew", .{});
        };
        if (placement.stream != stream.id or !std.meta.eql(placement.pixel_size, .{ 64, 64 })) {
            return .init(error.StreamNotServed, "published a placement of {d} by {d} pixels for a stream drawn at 64 by 64", .{ placement.pixel_size[0], placement.pixel_size[1] });
        }
        if (!PixelCheck(Harness).canRead(surface.format)) continue;
        const pixels: PixelCheck(Harness) = .{ .harness = harness, .tolerance = conformance.tolerance, .scene = .stream, .format = surface.format, .blends_in_srgb_encoding = true };
        if (pixels.expect(.{ .at = center(frame.rectOf(ids.picture).?), .color = step.shows, .what = step.what })) |violation| return violation;
    }
    return null;
}

/// `renderer_viewport` in pixels at `scale`.
pub fn targetSizeAt(scale: f32) [2]u32 {
    return .{
        @intFromFloat(@round(@as(f32, @floatFromInt(renderer_viewport[0])) * scale)),
        @intFromFloat(@round(@as(f32, @floatFromInt(renderer_viewport[1])) * scale)),
    };
}

/// The largest target the suite draws, at its largest scale.
pub const largest_reference_target: [2]u32 = targetSizeAt(reference_comparison.reference_scales[reference_comparison.reference_scales.len - 1]);

/// Every pixel the reference drew, compared with the backend's within the
/// tolerance of the kinds that drew it there; the first beyond it is the
/// violation, which counts every other.
fn differenceFromReference(harness: anytype, reference: anytype, size: [2]u32, format: zui.OutputFormat, scene: Scene, scale: f32) ?RendererViolation {
    var first: ?struct { x: u32, y: u32, kind: PixelKind, tolerance: u8, found: [3]f32, expected: [3]f32 } = null;
    var beyond_tolerance: usize = 0;
    for (0..size[1]) |row| for (0..size[0]) |column| {
        const x: u32 = @intCast(column);
        const y: u32 = @intCast(row);
        const kinds, const topmost = reference_comparison.kindsOf(reference.kindsAt(x, y));
        if (kinds.count() == 0) continue;
        const found, const expected = switch (format) {
            .sdr => .{ reference_comparison.encodedLevels(readSdr(harness, x, y)), reference_comparison.encodedLevels(readSdr(reference, x, y)) },
            .scrgb_fp16 => .{ reference_comparison.encodedLevels(readExtended(harness, x, y)), reference_comparison.encodedLevels(readExtended(reference, x, y)) },
        };
        const tolerance = reference_comparison.toleranceOf(kinds);
        if (reference_comparison.levelDifference(found, expected) <= @as(f32, @floatFromInt(tolerance))) continue;
        beyond_tolerance += 1;
        if (first == null) first = .{ .x = x, .y = y, .kind = topmost, .tolerance = tolerance, .found = found, .expected = expected };
    };
    const difference = first orelse return null;
    return .init(error.DiffersFromReference, "drew {f} at ({d}, {d}) in {s} at a scale of {d}, where the reference's {s} is {f}, beyond {d}; {d} pixels so", .{
        Levels{ .channels = difference.found },    difference.x,         difference.y,
        scene.description(),                       scale,                difference.kind.description(),
        Levels{ .channels = difference.expected }, difference.tolerance, beyond_tolerance,
    });
}

fn readSdr(harness: anytype, x: u32, y: u32) zui.Color {
    if (!@hasDecl(@typeInfo(@TypeOf(harness)).pointer.child, "pixel")) unreachable;
    return harness.pixel(x, y);
}

fn readExtended(harness: anytype, x: u32, y: u32) zui.ExtendedColor {
    if (!@hasDecl(@typeInfo(@TypeOf(harness)).pointer.child, "extendedPixel")) unreachable;
    return harness.extendedPixel(x, y);
}

/// Channels in levels of the sRGB encoding: `#rrggbb` within SDR, and
/// each level as a number past it.
const Levels = struct {
    channels: [3]f32,

    pub fn format(levels: Levels, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const within_sdr = for (levels.channels) |channel| {
            if (channel < 0 or channel > 255 or channel != @round(channel)) break false;
        } else true;
        if (within_sdr) {
            const r: u24 = @intFromFloat(levels.channels[0]);
            const g: u24 = @intFromFloat(levels.channels[1]);
            const b: u24 = @intFromFloat(levels.channels[2]);
            return writer.print("#{x:0>6}", .{r << 16 | g << 8 | b});
        }
        return writer.print("({d:.1}, {d:.1}, {d:.1})", .{ levels.channels[0], levels.channels[1], levels.channels[2] });
    }
};

fn fixedSize(width: f32, height: f32) zui.Sizing2 {
    return .{ .width = .fixed(width), .height = .fixed(height) };
}

/// Laid out at 16-unit steps, so that a renderer drawing cells of 8 by 16,
/// as a terminal does, covers whole cells.
fn declareReference(ui: anytype, comptime config: zui.Config, payloads: anytype) void {
    ui.open(.{ .id = ids.panel, .decoration = .{ .background = declared(scene_colors.background) }, .layout = .{
        .sizing = fixedSize(renderer_viewport[0], renderer_viewport[1]),
        .padding = .all(16),
        .child_gap = 16,
        .direction = .top_to_bottom,
    } });
    {
        ui.open(.{ .layout = .{ .child_gap = 16 } });
        ui.box(.{ .id = ids.fill, .decoration = .{ .background = declared(scene_colors.fill) }, .layout = .{ .sizing = fixedSize(64, 48) } });
        ui.box(.{ .id = ids.frame, .decoration = .{ .border = .{ .color = declared(scene_colors.border), .widths = .all(4) } }, .layout = .{ .sizing = fixedSize(64, 64) } });
        ui.open(.{ .id = ids.outer, .clip = .both, .layout = .{ .sizing = fixedSize(64, 64), .direction = .top_to_bottom } });
        {
            ui.open(.{ .id = ids.inner, .clip = .both, .layout = .{ .sizing = fixedSize(32, 32) } });
            ui.box(.{ .decoration = .{ .background = declared(scene_colors.inner_clip) }, .layout = .{ .sizing = fixedSize(128, 128) } });
            ui.close();
            ui.box(.{ .decoration = .{ .background = declared(scene_colors.outer_clip) }, .layout = .{ .sizing = fixedSize(128, 128) } });
        }
        ui.close();
        ui.box(.{ .id = ids.after_nest, .decoration = .{ .background = declared(scene_colors.after_clips) }, .layout = .{ .sizing = fixedSize(32, 32) } });
        ui.close();
    }
    {
        ui.open(.{ .layout = .{ .child_gap = 16 } });
        if (config.ImageHandle != void) ui.image(.{
            .handle = payloads.image,
            .tint = declared(scene_colors.image_tint),
            .corner_radius = .all(image_corner_radius),
        }, .{ .id = ids.picture, .layout = .{ .sizing = fixedSize(32, 32) } });
        if (config.CustomData != void) ui.custom(payloads.custom, .{ .id = ids.custom, .layout = .{ .sizing = fixedSize(32, 32) } });
        if (config.Text != void) ui.text("MMMM", .{ .color = declared(scene_colors.text) });
        ui.box(.{ .id = ids.gradient, .layout = .{ .sizing = fixedSize(64, 32) }, .effects = &.{
            .gradient = .{ .from = declared(scene_colors.gradient_from), .to = declared(scene_colors.gradient_to) },
        } });
        ui.box(.{
            .id = ids.raised,
            .layout = .{ .sizing = fixedSize(32, 32) },
            .decoration = .{ .background = declared(scene_colors.raised) },
            .effects = &.{ .shadow = .{ .color = declared(scene_colors.shadow), .offset = .{ shadow_offset, shadow_offset } } },
        });
        ui.close();
    }
    {
        ui.open(.{ .layout = .{ .child_gap = 16 } });
        const stripes_size = fixedSize(stripe_width * stripe_count, 32);
        ui.open(.{ .id = ids.stripes, .layout = .{ .sizing = stripes_size } });
        for (0..stripe_count) |stripe| ui.box(.{
            .decoration = .{ .background = declared(if (stripe % 2 == 0) scene_colors.stripe_even else scene_colors.stripe_odd) },
            .layout = .{ .sizing = fixedSize(stripe_width, 32) },
        });
        ui.box(.{ .floating = .{}, .layout = .{ .sizing = stripes_size }, .effects = &.{
            .backdrop_blur = .{ .radius = stripe_width, .tint = declared(scene_colors.frost) },
        } });
        ui.close();
        ui.open(.{ .id = ids.turned, .layout = .{ .sizing = fixedSize(turned_size[0], turned_size[1]) }, .effects = &.{
            .transform = .{ .rotation = std.math.pi / 2.0 },
        } });
        const half = fixedSize(turned_size[0] / 2, turned_size[1]);
        ui.box(.{ .decoration = .{ .background = declared(scene_colors.turned_start) }, .layout = .{ .sizing = half } });
        ui.box(.{ .decoration = .{ .background = declared(scene_colors.turned_end) }, .layout = .{ .sizing = half } });
        ui.close();
        if (config.MaterialHandle != void) ui.box(.{
            .id = ids.material,
            .layout = .{ .sizing = fixedSize(32, 32) },
            .decoration = .{ .background = declared(scene_colors.material_fallback), .material = payloads.material },
        });
        ui.box(.{ .id = ids.hdr, .layout = .{ .sizing = fixedSize(32, 32) }, .decoration = .{ .background = hdr_white } });
        ui.close();
    }
    ui.close();
}

fn declared(color: zui.Color) zui.ExtendedColor {
    return .fromColor(color);
}

fn declareDeepClips(ui: anytype) void {
    const half: zui.Sizing2 = fixedSize(renderer_viewport[0], renderer_viewport[1] / 2);
    ui.open(.{ .id = ids.panel, .decoration = .{ .background = declared(scene_colors.background) }, .layout = .{ .direction = .top_to_bottom } });
    for (0..deep_clip_count) |depth| ui.open(.{ .id = if (depth == 0) ids.nest else .none, .clip = .both, .layout = .{ .sizing = half } });
    ui.box(.{ .decoration = .{ .background = declared(scene_colors.inner_clip) }, .layout = .{ .sizing = half } });
    for (0..deep_clip_count) |_| ui.close();
    ui.box(.{ .id = ids.after_nest, .decoration = .{ .background = declared(scene_colors.after_clips) }, .layout = .{ .sizing = half } });
    ui.close();
}

fn declareOutOfBounds(ui: anytype) void {
    ui.open(.{ .decoration = .{ .background = declared(scene_colors.background) }, .layout = .{ .child_gap = 16 } });
    ui.box(.{ .decoration = .{ .background = declared(scene_colors.fill) }, .layout = .{ .sizing = fixedSize(0, 0) } });
    ui.open(.{ .clip = .both, .layout = .{ .sizing = fixedSize(0, 0) } });
    ui.box(.{ .decoration = .{ .background = declared(scene_colors.fill) }, .layout = .{ .sizing = fixedSize(48, 48) } });
    ui.close();
    ui.box(.{ .decoration = .{ .background = declared(scene_colors.fill), .border = .{ .color = declared(scene_colors.border), .widths = .all(2) } }, .layout = .{ .sizing = fixedSize(100_000, 24) } });
    ui.box(.{ .decoration = .{ .background = declared(scene_colors.fill) }, .layout = .{ .sizing = fixedSize(48, 48) } });
    ui.close();
}

fn declareCornerShapes(ui: anytype) void {
    ui.open(.{ .id = ids.panel, .decoration = .{ .background = declared(scene_colors.background) }, .layout = .{
        .sizing = fixedSize(renderer_viewport[0], renderer_viewport[1]),
        .padding = .all(16),
        .child_gap = 16,
    } });
    for ([_]zui.Id{ ids.round_corners, ids.continuous_corners, ids.chamfered_corners }, [_]zui.CornerShape{ .round, .continuous, .chamfer }) |id, shape| ui.box(.{
        .id = id,
        .layout = .{ .sizing = fixedSize(shaped_box_size, shaped_box_size) },
        .decoration = .{ .background = declared(scene_colors.fill), .corner_radius = .all(shaped_corner_radius), .corner_shape = shape },
    });
    ui.close();
}

/// What only a reference says the pixels of: corners, a hairline border
/// and translucent fills at fractional positions, a gradient at an angle,
/// a blurred shadow, an image stretched over its texels, text, and a box
/// turned through an angle that is not a quarter.
fn declareComparedShapes(ui: anytype, comptime config: zui.Config, payloads: anytype) void {
    ui.open(.{ .id = ids.compared, .decoration = .{ .background = declared(scene_colors.background) }, .layout = .{
        .sizing = fixedSize(renderer_viewport[0], renderer_viewport[1]),
        .padding = .all(13),
        .child_gap = 11,
        .direction = .top_to_bottom,
    } });
    {
        ui.open(.{ .layout = .{ .child_gap = 11 } });
        ui.box(.{ .layout = .{ .sizing = fixedSize(57, 41) }, .decoration = .{
            .background = declared(scene_colors.fill),
            .corner_radius = .all(10),
            .border = .{ .color = declared(.rgba(0xffffffa0)), .widths = .all(1.5) },
        } });
        ui.box(.{ .layout = .{ .sizing = fixedSize(70, 41) }, .decoration = .{ .corner_radius = .all(8) }, .effects = &.{
            .gradient = .{ .from = declared(scene_colors.gradient_from), .to = declared(scene_colors.gradient_to), .angle = 0.6 },
        } });
        ui.box(.{
            .layout = .{ .sizing = fixedSize(41, 41) },
            .decoration = .{ .background = declared(scene_colors.raised), .corner_radius = .all(8) },
            .effects = &.{ .shadow = .{ .color = declared(.rgba(0x000000c0)), .offset = .{ 5, 7 }, .blur = 12, .spread = 1 } },
        });
        ui.box(.{ .layout = .{ .sizing = fixedSize(45, 41) }, .decoration = .{
            .background = declared(scene_colors.inner_clip),
            .corner_radius = .all(14),
            .corner_shape = .continuous,
        } });
        ui.box(.{ .layout = .{ .sizing = fixedSize(45, 41) }, .decoration = .{
            .background = declared(scene_colors.outer_clip),
            .corner_radius = .all(12),
            .corner_shape = .chamfer,
        } });
        ui.close();
    }
    {
        ui.open(.{ .layout = .{ .child_gap = 11 } });
        ui.open(.{ .layout = .{ .sizing = fixedSize(70, 45), .padding = .all(7) }, .decoration = .{ .background = declared(scene_colors.fill) } });
        ui.box(.{ .layout = .{ .sizing = fixedSize(70, 45) }, .decoration = .{ .background = declared(.rgba(0xffff0080)), .corner_radius = .all(5) } });
        ui.close();
        if (config.ImageHandle != void) ui.image(.{
            .handle = payloads.image,
            .tint = declared(scene_colors.image_tint),
            .corner_radius = .all(6),
        }, .{ .layout = .{ .sizing = fixedSize(47, 29) } });
        if (config.Text != void) ui.text("zui MMW", .{ .color = declared(scene_colors.text), .size = 13 });
        ui.close();
    }
    ui.box(.{
        .layout = .{ .sizing = fixedSize(60, 30) },
        .decoration = .{
            .background = declared(scene_colors.turned_start),
            .corner_radius = .all(6),
            .border = .{ .color = declared(scene_colors.turned_end), .widths = .all(2) },
        },
        .effects = &.{ .transform = .{ .rotation = 0.5 } },
    });
    ui.close();
}

fn PixelCheck(comptime Harness: type) type {
    return struct {
        const Self = @This();

        harness: *Harness,
        tolerance: u8,
        scene: Scene,
        format: zui.OutputFormat,
        /// With a reference, a `.scrgb_fp16` target blends in sRGB's
        /// encoding as an SDR one does; without one, in linear light.
        blends_in_srgb_encoding: bool,

        fn canRead(format: zui.OutputFormat) bool {
            return switch (format) {
                .sdr => @hasDecl(Harness, "pixel"),
                .scrgb_fp16 => @hasDecl(Harness, "extendedPixel"),
            };
        }

        fn read(self: Self, x: u32, y: u32) zui.Color {
            return switch (self.format) {
                .sdr => if (@hasDecl(Harness, "pixel")) self.harness.pixel(x, y) else unreachable,
                .scrgb_fp16 => if (@hasDecl(Harness, "extendedPixel")) self.harness.extendedPixel(x, y).toColor() else unreachable,
            };
        }

        fn reference(self: Self, frame: anytype, comptime config: zui.Config) ?RendererViolation {
            const fill = frame.rectOf(ids.fill).?;
            const bordered = frame.rectOf(ids.frame).?;
            const outer = frame.rectOf(ids.outer).?;
            const inner = frame.rectOf(ids.inner).?;
            const after = frame.rectOf(ids.after_nest).?;
            const below_inner = inner.y + inner.height + 16;
            const expectations = [_]Expectation{
                .{ .at = center(fill), .color = scene_colors.fill, .what = "a fill" },
                .{ .at = .{ bordered.x + 2, bordered.y + bordered.height / 2 }, .color = scene_colors.border, .what = "a border's left edge" },
                .{ .at = center(bordered), .color = scene_colors.background, .what = "the inside of a border, which it does not fill," },
                .{ .at = .{ inner.x + 8, inner.y + 8 }, .color = scene_colors.inner_clip, .what = "the inside of both clips" },
                .{ .at = .{ outer.x + outer.width - 16, inner.y + 8 }, .color = scene_colors.background, .what = "what the inner clip cut off" },
                .{ .at = .{ outer.x + outer.width - 16, below_inner }, .color = scene_colors.outer_clip, .what = "the outer clip, restored when the inner one ended," },
                .{ .at = .{ outer.x + outer.width + 8, below_inner }, .color = scene_colors.background, .what = "what the outer clip cut off" },
                .{ .at = .{ outer.x + 24, outer.y + outer.height + 8 }, .color = scene_colors.background, .what = "what the outer clip cut off below it" },
                .{ .at = center(after), .color = scene_colors.after_clips, .what = "a fill drawn after every clip ended" },
            };
            for (expectations) |expectation| {
                if (self.expect(expectation)) |violation| return violation;
            }
            if (self.effects(frame, config)) |violation| return violation;
            if (config.ImageHandle != void) {
                const picture = frame.rectOf(ids.picture).?;
                const image_expectations = [_]Expectation{
                    .{ .at = center(picture), .color = scene_colors.tinted_image, .what = "a tinted image of one color" },
                    .{ .at = .{ picture.x + 1, picture.y + 1 }, .color = scene_colors.background, .what = "an image's rounded top-left corner" },
                    .{ .at = .{ picture.x + picture.width - 2, picture.y + picture.height - 2 }, .color = scene_colors.background, .what = "an image's rounded bottom-right corner" },
                };
                for (image_expectations) |expectation| {
                    if (self.expect(expectation)) |violation| return violation;
                }
            }
            for (frame.commands()) |command| {
                if (command.payload == .text) return self.expectTextDrawn(command.bounds);
            }
            return null;
        }

        fn effects(self: Self, frame: anytype, comptime config: zui.Config) ?RendererViolation {
            const gradient = frame.rectOf(ids.gradient).?;
            const raised = frame.rectOf(ids.raised).?;
            const middle = scene_colors.gradient_from.mixOklab(scene_colors.gradient_to, 0.5);
            const draws_gradient = comptime config.commands.contains(.gradient);
            const draws_shadow = comptime config.commands.contains(.shadow);
            const across_gradient = gradient.y + gradient.height / 2;
            const beyond_raised = raised.x + raised.width + shadow_offset / 2;
            const expectations = [_]Expectation{
                .{ .at = center(gradient), .color = middle, .what = "the middle of a gradient, in OKLab," },
                if (draws_gradient)
                    .{ .at = .{ gradient.x + 1, across_gradient }, .color = scene_colors.gradient_from, .what = "the start of a gradient" }
                else
                    .{ .at = .{ gradient.x + 1, across_gradient }, .color = middle, .what = "the start of a lowered gradient, its mean color," },
                if (draws_gradient)
                    .{ .at = .{ gradient.x + gradient.width - 2, across_gradient }, .color = scene_colors.gradient_to, .what = "the end of a gradient" }
                else
                    .{ .at = .{ gradient.x + gradient.width - 2, across_gradient }, .color = middle, .what = "the end of a lowered gradient, its mean color," },
                .{ .at = center(raised), .color = scene_colors.raised, .what = "a box over its own shadow" },
                if (draws_shadow)
                    .{ .at = .{ beyond_raised, raised.y + raised.height + shadow_offset / 2 }, .color = scene_colors.shadow, .what = "a shadow cast right and down" }
                else
                    .{ .at = .{ beyond_raised, raised.y + raised.height + shadow_offset / 2 }, .color = scene_colors.background, .what = "where a lowered shadow draws nothing" },
                .{ .at = .{ beyond_raised, raised.y + shadow_offset / 2 }, .color = scene_colors.background, .what = "above where a shadow is offset to" },
            };
            for (expectations) |expectation| {
                if (self.expect(expectation)) |violation| return violation;
            }
            return self.backdropBlur(frame, config);
        }

        fn backdropBlur(self: Self, frame: anytype, comptime config: zui.Config) ?RendererViolation {
            const stripes = frame.rectOf(ids.stripes).?;
            const across_stripes = stripes.y + stripes.height / 2;
            const odd_stripe = stripes.x + stripe_width * 3.5;
            const even_stripe = stripes.x + stripe_width * 4.5;
            const blurred = self.blend(self.mix(scene_colors.stripe_even, scene_colors.stripe_odd, 0.5), scene_colors.frost);
            const expectations = [_]Expectation{
                if (comptime config.commands.contains(.backdrop_blur))
                    .{ .at = .{ odd_stripe, across_stripes }, .color = blurred, .what = "a backdrop blur, the stripes beneath it averaged under its tint," }
                else
                    .{ .at = .{ odd_stripe, across_stripes }, .color = self.blend(scene_colors.stripe_odd, scene_colors.frost), .what = "a lowered backdrop blur, its tint over a stripe," },
                if (comptime config.commands.contains(.backdrop_blur))
                    .{ .at = .{ even_stripe, across_stripes }, .color = blurred, .what = "a backdrop blur, the stripes beneath it averaged under its tint," }
                else
                    .{ .at = .{ even_stripe, across_stripes }, .color = self.blend(scene_colors.stripe_even, scene_colors.frost), .what = "a lowered backdrop blur, its tint over a stripe," },
                .{ .at = .{ stripes.x + stripes.width + 8, across_stripes }, .color = scene_colors.background, .what = "beside a backdrop blur, which stays inside its bounds," },
            };
            for (expectations) |expectation| {
                if (self.expect(expectation)) |violation| return violation;
            }
            return self.transform(frame, config);
        }

        fn transform(self: Self, frame: anytype, comptime config: zui.Config) ?RendererViolation {
            const turned = frame.rectOf(ids.turned).?;
            const middle = center(turned);
            const quarter = turned_size[0] / 4;
            const expectations = if (comptime config.commands.contains(.transform)) [_]Expectation{
                .{ .at = .{ middle[0], middle[1] - quarter }, .color = scene_colors.turned_start, .what = "the start of a box turned a quarter clockwise, now at its top," },
                .{ .at = .{ middle[0], middle[1] + quarter }, .color = scene_colors.turned_end, .what = "the end of a box turned a quarter clockwise, now at its bottom," },
                .{ .at = .{ middle[0] - quarter, middle[1] }, .color = scene_colors.background, .what = "where a turned box was laid out, which it no longer covers," },
            } else [_]Expectation{
                .{ .at = .{ middle[0] - quarter, middle[1] }, .color = scene_colors.turned_start, .what = "the start of a box whose lowered transform leaves it as laid out" },
                .{ .at = .{ middle[0] + quarter, middle[1] }, .color = scene_colors.turned_end, .what = "the end of a box whose lowered transform leaves it as laid out" },
                .{ .at = .{ middle[0], middle[1] - quarter }, .color = scene_colors.background, .what = "above a box whose lowered transform leaves it as laid out" },
            };
            for (expectations) |expectation| {
                if (self.expect(expectation)) |violation| return violation;
            }
            if (self.material(frame, config)) |violation| return violation;
            return self.hdrWhite(center(frame.rectOf(ids.hdr).?));
        }

        fn hdrWhite(self: Self, at: [2]f32) ?RendererViolation {
            if (self.format == .sdr) return self.expect(.{ .at = at, .color = .white, .what = "HDR white, at least SDR white," });
            if (!@hasDecl(Harness, "extendedPixel")) unreachable;
            const x: u32 = @intFromFloat(at[0]);
            const y: u32 = @intFromFloat(at[1]);
            const found = self.harness.extendedPixel(x, y);
            const found_channels = [3]f32{ found.r, found.g, found.b };
            const expected_channels = [3]f32{ hdr_white.r, hdr_white.g, hdr_white.b };
            for (found_channels, expected_channels) |channel, expected| {
                if (@abs(channel - expected) > expected * @as(f32, @floatFromInt(self.tolerance)) / 255) {
                    return .init(error.WrongColor, "drew ({d:.2}, {d:.2}, {d:.2}) at ({d}, {d}) in {s}, where HDR white, brighter than SDR white, should be ({d}, {d}, {d})", .{
                        found_channels[0], found_channels[1], found_channels[2], x, y, self.scene.description(), expected_channels[0], expected_channels[1], expected_channels[2],
                    });
                }
            }
            return null;
        }

        /// As the target blends `above` over `below`.
        fn blend(self: Self, below: zui.Color, above: zui.Color) zui.Color {
            if (self.blends_in_srgb_encoding) return blendOver(below, above);
            return switch (self.format) {
                .sdr => blendOver(below, above),
                .scrgb_fp16 => blendOver(zui.ExtendedColor.fromColor(below), .fromColor(above)).toColor(),
            };
        }

        /// As the target averages `from` and `to`.
        fn mix(self: Self, from: zui.Color, to: zui.Color, amount: f32) zui.Color {
            if (self.blends_in_srgb_encoding) return from.mix(to, amount);
            return switch (self.format) {
                .sdr => from.mix(to, amount),
                .scrgb_fp16 => zui.ExtendedColor.fromColor(from).mix(.fromColor(to), amount).toColor(),
            };
        }

        fn material(self: Self, frame: anytype, comptime config: zui.Config) ?RendererViolation {
            if (config.MaterialHandle == void) return null;
            const box = frame.rectOf(ids.material).?;
            return self.expect(if (comptime config.commands.contains(.material))
                .{ .at = center(box), .color = scene_colors.material, .what = "a material, drawn in place of its fallback background," }
            else
                .{ .at = center(box), .color = scene_colors.material_fallback, .what = "a lowered material, its fallback background," });
        }

        /// Pixels this far in from a corner, along its diagonal, tell the
        /// shapes apart at `shaped_corner_radius`: outside every shape but
        /// continuous, inside round and continuous but not chamfer, and
        /// inside every shape. A shape the renderer does not declare is
        /// checked as round. Each box is checked at its top-left and
        /// bottom-right corners.
        fn cornerShapes(self: Self, frame: anytype, comptime drawn: zui.CornerShapeSet) ?RendererViolation {
            const only_continuous = 5;
            const outside_chamfer = 9;
            const inside_every = 14;
            const boxes = [_]struct { zui.Id, zui.CornerShape }{ .{ ids.round_corners, .round }, .{ ids.continuous_corners, .continuous }, .{ ids.chamfered_corners, .chamfer } };
            for (boxes) |box_and_shape| {
                const id, const declared_shape = box_and_shape;
                const box = frame.rectOf(id).?;
                const shape: zui.CornerShape = if (drawn.contains(declared_shape)) declared_shape else .round;
                const expectations: [2]struct { pixels_in: f32, color: zui.Color, what: []const u8 } = switch (shape) {
                    .round => .{
                        .{ .pixels_in = only_continuous, .color = scene_colors.background, .what = "just outside a round corner's arc" },
                        .{ .pixels_in = outside_chamfer, .color = scene_colors.fill, .what = "just inside a round corner's arc" },
                    },
                    .continuous => .{
                        .{ .pixels_in = 1, .color = scene_colors.background, .what = "outside a continuous corner's curve" },
                        .{ .pixels_in = only_continuous, .color = scene_colors.fill, .what = "inside a continuous corner, where a round one leaves the background," },
                    },
                    .chamfer => .{
                        .{ .pixels_in = outside_chamfer, .color = scene_colors.background, .what = "inside a chamfer's cut, where a round corner is filled," },
                        .{ .pixels_in = inside_every, .color = scene_colors.fill, .what = "just inside a chamfer's cut" },
                    },
                };
                for (expectations) |expectation| {
                    const last_pixel = shaped_box_size - 1;
                    const top_left: Expectation = .{ .at = .{ box.x + expectation.pixels_in, box.y + expectation.pixels_in }, .color = expectation.color, .what = expectation.what };
                    const bottom_right: Expectation = .{ .at = .{ box.x + last_pixel - expectation.pixels_in, box.y + last_pixel - expectation.pixels_in }, .color = expectation.color, .what = expectation.what };
                    if (self.expect(top_left)) |violation| return violation;
                    if (self.expect(bottom_right)) |violation| return violation;
                }
            }
            return null;
        }

        fn deepClips(self: Self, frame: anytype) ?RendererViolation {
            const nest = frame.rectOf(ids.nest).?;
            const after = frame.rectOf(ids.after_nest).?;
            if (self.expect(.{ .at = center(nest), .color = scene_colors.inner_clip, .what = "the inside of the innermost clip" })) |violation| return violation;
            return self.expect(.{ .at = center(after), .color = scene_colors.after_clips, .what = "a fill drawn after the hundredth clip ended" });
        }

        fn expect(self: Self, expectation: Expectation) ?RendererViolation {
            const x: u32 = @intFromFloat(expectation.at[0]);
            const y: u32 = @intFromFloat(expectation.at[1]);
            const found = self.read(x, y);
            if (near(found, expectation.color, self.tolerance)) return null;
            return .init(error.WrongColor, "drew #{x:0>6} at ({d}, {d}) in {s}, where {s} should be #{x:0>6}", .{
                hex(found), x, y, self.scene.description(), expectation.what, hex(expectation.color),
            });
        }

        /// Glyphs differ between fonts, so this asks only that some pixel
        /// inside the text's bounds has its color.
        fn expectTextDrawn(self: Self, bounds: zui.Rect) ?RendererViolation {
            const left: u32 = @intFromFloat(@max(0, bounds.x));
            const top: u32 = @intFromFloat(@max(0, bounds.y));
            const right: u32 = @min(renderer_viewport[0], @as(u32, @intFromFloat(@max(0, bounds.x + bounds.width))));
            const bottom: u32 = @min(renderer_viewport[1], @as(u32, @intFromFloat(@max(0, bounds.y + bounds.height))));
            for (top..bottom) |y| for (left..right) |x| {
                if (near(self.read(@intCast(x), @intCast(y)), scene_colors.text, self.tolerance)) return null;
            };
            return .init(error.TextNotDrawn, "drew no pixel of #{x:0>6} inside the text at ({d}, {d}, {d} by {d}) in {s}", .{
                hex(scene_colors.text), left, top, right - left, bottom - top, self.scene.description(),
            });
        }
    };
}

const Expectation = struct { at: [2]f32, color: zui.Color, what: []const u8 };

fn center(rect: zui.Rect) [2]f32 {
    return .{ rect.x + rect.width / 2, rect.y + rect.height / 2 };
}

fn near(found: zui.Color, expected: zui.Color, tolerance: u8) bool {
    const found_channels = [3]u8{ found.r, found.g, found.b };
    const expected_channels = [3]u8{ expected.r, expected.g, expected.b };
    for (found_channels, expected_channels) |a, b| {
        if (@max(a, b) - @min(a, b) > tolerance) return false;
    }
    return true;
}

/// `above` drawn over `below` by its alpha, as a renderer blends a
/// translucent fill, in whichever color both are: a `zui.Color` blends in
/// sRGB's encoding, and a `zui.ExtendedColor` in linear light.
fn blendOver(below: anytype, above: @TypeOf(below)) @TypeOf(below) {
    const opaque_alpha = if (@TypeOf(below) == zui.Color) 255 else 1;
    if (above.a == opaque_alpha) return above;
    var solid = above;
    solid.a = opaque_alpha;
    const amount: f32 = if (@TypeOf(below) == zui.Color) @as(f32, @floatFromInt(above.a)) / 255 else above.a;
    return below.mix(solid, amount);
}

fn hex(color: zui.Color) u24 {
    return @as(u24, color.r) << 16 | @as(u24, color.g) << 8 | color.b;
}

const Flaw = enum { none, forgets_enclosing_clip, ignores_image_decoration, interpolates_gradient_in_srgb, tints_without_blurring, turns_the_wrong_way, draws_material_fallback, skips_srgb_encoding, clamps_hdr_target, draws_every_corner_round };

/// A software renderer into its own pixels, the plainest that conforms:
/// text fills its bounds, an image is its
/// handle's color times its tint, inside its rounded corners, a gradient
/// is each pixel's `colorAt`, a shadow is unblurred, a backdrop blur is a
/// box average as wide as its radius each way, and each pixel is drawn
/// from where its center lies in the transforms' units, a material is its
/// handle's color. A `.sdr` target holds each color encoded into `Color`;
/// with `extended_color` it also draws into a `.scrgb_fp16` target, which
/// holds each color as linear `ExtendedColor`. Each `Flaw` is a mistake
/// the suite must catch.
fn PixelRenderer(comptime flaw: Flaw, comptime commands: zui.CommandSet, comptime corner_shapes: zui.CornerShapeSet, comptime extended_color: bool) type {
    return struct {
        const Self = @This();
        const width = renderer_viewport[0];
        const height = renderer_viewport[1];
        const width_units: f32 = width;
        const height_units: f32 = height;

        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
        pub const zui_commands = commands;
        pub const zui_corner_shapes = corner_shapes;
        pub const zui_extended_color = extended_color;
        pub const zui_output_formats: zui.OutputFormats = if (extended_color) .initMany(&.{ .sdr, .scrgb_fp16 }) else .initOne(.sdr);
        pub const ImageHandle = zui.Color;
        pub const MaterialHandle = zui.Color;

        sdr: Canvas(zui.Color) = .{},
        hdr: Canvas(zui.ExtendedColor) = .{},
        /// Each clip in effect, with the transforms in effect where it began.
        clips: [128]Clip = undefined,
        clip_depth: usize = 0,
        /// From the window to the units of the innermost transform, and
        /// back, for each transform in effect and the window's own first.
        to_local: [32]zui.Affine = .{zui.Affine.identity} ** 32,
        from_local: [32]zui.Affine = .{zui.Affine.identity} ** 32,
        transform_depth: usize = 0,

        const Clip = struct { rect: zui.Rect, to_local: zui.Affine };

        fn Canvas(comptime PixelColor: type) type {
            return struct {
                const Pixel = PixelColor;

                pixels: [width * height]Pixel = undefined,
                beneath_blur: [width * height]Pixel = undefined,
            };
        }

        /// Where a transform that flattens its subtree sends each pixel, so
        /// that none of it is drawn.
        const nowhere: zui.Affine = .{ .x_axis = .{ 0, 0 }, .y_axis = .{ 0, 0 }, .offset = .{ std.math.inf(f32), 0 } };

        pub fn zuiSubmit(self: *Self, surface: zui.Surface, frame: anytype) !void {
            if (surface.kind() != .offscreen) return error.UnsupportedSurface;
            const format = surface.format;
            if (!zui_output_formats.contains(format)) return error.UnsupportedOutputFormat;
            self.clip_depth = 0;
            self.transform_depth = 0;
            switch (format) {
                .sdr => self.draw(&self.sdr, frame),
                .scrgb_fp16 => self.draw(&self.hdr, frame),
            }
        }

        fn draw(self: *Self, canvas: anytype, frame: anytype) void {
            const Pixel = @TypeOf(canvas.*).Pixel;
            for (frame.commands()) |command| {
                const bounds = command.bounds;
                switch (command.payload) {
                    .rectangle => |rectangle| self.fillShaped(canvas, bounds, inTarget(Pixel, rectangle.color), .of(rectangle)),
                    .border => |border| {
                        const widths = border.widths;
                        const color = inTarget(Pixel, border.color);
                        self.fill(canvas, .{ .x = bounds.x, .y = bounds.y, .width = bounds.width, .height = widths.top }, color);
                        self.fill(canvas, .{ .x = bounds.x, .y = bounds.y + bounds.height - widths.bottom, .width = bounds.width, .height = widths.bottom }, color);
                        self.fill(canvas, .{ .x = bounds.x, .y = bounds.y, .width = widths.left, .height = bounds.height }, color);
                        self.fill(canvas, .{ .x = bounds.x + bounds.width - widths.right, .y = bounds.y, .width = widths.right, .height = bounds.height }, color);
                    },
                    .text => |text| self.fill(canvas, bounds, inTarget(Pixel, text.style.color)),
                    .clip_begin => |rect| {
                        self.clips[self.clip_depth] = .{ .rect = rect, .to_local = self.to_local[self.transform_depth] };
                        self.clip_depth += 1;
                    },
                    .clip_end => self.clip_depth = if (flaw == .forgets_enclosing_clip) 0 else self.clip_depth - 1,
                    inline else => |payload, kind| if (comptime std.mem.eql(u8, @tagName(kind), "transform_begin")) {
                        var turned = payload;
                        if (flaw == .turns_the_wrong_way) turned.rotation = -turned.rotation;
                        const affine = turned.affine(bounds);
                        const depth = self.transform_depth;
                        self.to_local[depth + 1] = (affine.inverse() orelse nowhere).after(self.to_local[depth]);
                        self.from_local[depth + 1] = self.from_local[depth].after(affine);
                        self.transform_depth += 1;
                    } else if (comptime std.mem.eql(u8, @tagName(kind), "transform_end")) {
                        self.transform_depth -= 1;
                    } else if (comptime std.mem.eql(u8, @tagName(kind), "image")) {
                        if (flaw == .ignores_image_decoration)
                            self.fill(canvas, bounds, inTarget(Pixel, payload.handle))
                        else
                            self.fillShaped(canvas, bounds, multiply(inTarget(Pixel, payload.handle), inTarget(Pixel, payload.tint)), .of(payload));
                    } else if (comptime std.mem.eql(u8, @tagName(kind), "gradient")) {
                        self.fillGradient(canvas, bounds, payload);
                    } else if (comptime std.mem.eql(u8, @tagName(kind), "shadow")) {
                        const shape: zui.Rect = .{
                            .x = bounds.x + payload.offset[0] - payload.spread,
                            .y = bounds.y + payload.offset[1] - payload.spread,
                            .width = bounds.width + 2 * payload.spread,
                            .height = bounds.height + 2 * payload.spread,
                        };
                        self.fillShaped(canvas, shape, inTarget(Pixel, payload.color), .of(payload));
                    } else if (comptime std.mem.eql(u8, @tagName(kind), "backdrop_blur")) {
                        if (flaw != .tints_without_blurring) self.blurBeneath(canvas, bounds, payload.radius, .of(payload));
                        self.fillShaped(canvas, bounds, inTarget(Pixel, payload.tint), .of(payload));
                    } else if (comptime std.mem.eql(u8, @tagName(kind), "material")) {
                        const color = if (flaw == .draws_material_fallback) inTarget(Pixel, payload.fallback) else inTarget(Pixel, payload.handle);
                        self.fillShaped(canvas, bounds, color, .of(payload));
                    } else comptime unreachable,
                }
            }
        }

        /// The pixels whose centers may lie in `rect`, in the innermost
        /// transform's units, each with where its center lies in them, if
        /// every clip in effect holds it.
        fn covered(self: *const Self, rect: zui.Rect) Covered {
            const around = self.from_local[self.transform_depth].boundsOf(rect);
            return .{
                .renderer = self,
                .left = @intFromFloat(std.math.clamp(@floor(around.x), 0, width_units)),
                .right = @intFromFloat(std.math.clamp(@ceil(around.x + around.width), 0, width_units)),
                .bottom = @intFromFloat(std.math.clamp(@ceil(around.y + around.height), 0, height_units)),
                .x = @intFromFloat(std.math.clamp(@floor(around.x), 0, width_units)),
                .y = @intFromFloat(std.math.clamp(@floor(around.y), 0, height_units)),
            };
        }

        const Covered = struct {
            renderer: *const Self,
            left: usize,
            right: usize,
            bottom: usize,
            x: usize,
            y: usize,

            const Pixel = struct { index: usize, at: [2]f32 };

            fn next(self: *Covered) ?Pixel {
                while (self.y < self.bottom) {
                    if (self.x >= self.right) {
                        self.x = self.left;
                        self.y += 1;
                        continue;
                    }
                    const x = self.x;
                    self.x += 1;
                    const in_window: [2]f32 = .{ @as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(self.y)) + 0.5 };
                    if (!self.renderer.insideClips(in_window)) continue;
                    return .{ .index = self.y * width + x, .at = self.renderer.to_local[self.renderer.transform_depth].apply(in_window) };
                }
                return null;
            }
        };

        fn insideClips(self: *const Self, in_window: [2]f32) bool {
            for (self.clips[0..self.clip_depth]) |clip| {
                if (!contains(clip.rect, clip.to_local.apply(in_window))) return false;
            }
            return true;
        }

        /// `color` as a target of `Pixel` holds it.
        fn inTarget(comptime Pixel: type, color: anytype) Pixel {
            if (Pixel == zui.Color) return encoded(color);
            if (@TypeOf(color) == zui.Color) return .fromColor(color);
            if (flaw == .clamps_hdr_target) return .fromColor(color.toColor());
            return color;
        }

        fn encoded(color: anytype) zui.Color {
            if (@TypeOf(color) == zui.Color) return color;
            if (flaw == .skips_srgb_encoding) return .{
                .r = @intFromFloat(std.math.clamp(@as(f32, color.r), 0, 1) * 255),
                .g = @intFromFloat(std.math.clamp(@as(f32, color.g), 0, 1) * 255),
                .b = @intFromFloat(std.math.clamp(@as(f32, color.b), 0, 1) * 255),
                .a = @intFromFloat(std.math.clamp(@as(f32, color.a), 0, 1) * 255),
            };
            return color.toColor();
        }

        fn fill(self: *Self, canvas: anytype, rect: zui.Rect, color: @TypeOf(canvas.*).Pixel) void {
            self.fillShaped(canvas, rect, color, .square);
        }

        fn fillShaped(self: *Self, canvas: anytype, rect: zui.Rect, color: @TypeOf(canvas.*).Pixel, corners: Corners) void {
            const drawn = if (flaw == .draws_every_corner_round) Corners{ .radius = corners.radius, .shape = .round } else corners;
            var pixels = self.covered(rect);
            while (pixels.next()) |pixel| {
                if (drawn.contain(rect, pixel.at)) canvas.pixels[pixel.index] = blendOver(canvas.pixels[pixel.index], color);
            }
        }

        /// Untransformed, as the reference scene draws it.
        fn blurBeneath(self: *Self, canvas: anytype, rect: zui.Rect, radius: f32, corners: Corners) void {
            const Pixel = @TypeOf(canvas.*).Pixel;
            const left: usize = @intFromFloat(std.math.clamp(rect.x, 0, width_units));
            const top: usize = @intFromFloat(std.math.clamp(rect.y, 0, height_units));
            const right: usize = @intFromFloat(std.math.clamp(rect.x + rect.width, 0, width_units));
            const bottom: usize = @intFromFloat(std.math.clamp(rect.y + rect.height, 0, height_units));
            if (right <= left or bottom <= top) return;
            const reach: isize = @intFromFloat(@ceil(radius));
            canvas.beneath_blur = canvas.pixels;
            for (top..bottom) |y| for (left..right) |x| {
                const at: [2]f32 = .{ @as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5 };
                if (!self.insideClips(at) or !corners.contain(rect, at)) continue;
                var sum: @Vector(3, f32) = @splat(0);
                var count: f32 = 0;
                var dy: isize = -reach;
                while (dy <= reach) : (dy += 1) {
                    var dx: isize = -reach;
                    while (dx <= reach) : (dx += 1) {
                        const sample_x = std.math.clamp(@as(isize, @intCast(x)) + dx, @as(isize, @intCast(left)), @as(isize, @intCast(right - 1)));
                        const sample_y = std.math.clamp(@as(isize, @intCast(y)) + dy, @as(isize, @intCast(top)), @as(isize, @intCast(bottom - 1)));
                        sum += channelsOf(canvas.beneath_blur[@as(usize, @intCast(sample_y)) * width + @as(usize, @intCast(sample_x))]);
                        count += 1;
                    }
                }
                canvas.pixels[y * width + x] = opaqueOf(Pixel, sum / @as(@Vector(3, f32), @splat(count)));
            };
        }

        fn fillGradient(self: *Self, canvas: anytype, rect: zui.Rect, gradient: anytype) void {
            const Pixel = @TypeOf(canvas.*).Pixel;
            var pixels = self.covered(rect);
            while (pixels.next()) |pixel| {
                if (!Corners.of(gradient).contain(rect, pixel.at)) continue;
                canvas.pixels[pixel.index] = if (flaw == .interpolates_gradient_in_srgb)
                    inTarget(Pixel, encoded(gradient.from).mix(encoded(gradient.to), (zui.Gradient{ .from = encoded(gradient.from), .to = encoded(gradient.to), .angle = gradient.angle }).amountAt(rect, pixel.at)))
                else
                    inTarget(Pixel, gradient.colorAt(rect, pixel.at));
            }
        }
    };
}

fn channelsOf(color: anytype) @Vector(3, f32) {
    if (@TypeOf(color) == zui.Color) return .{ @floatFromInt(color.r), @floatFromInt(color.g), @floatFromInt(color.b) };
    return .{ color.r, color.g, color.b };
}

fn opaqueOf(comptime Pixel: type, channels: @Vector(3, f32)) Pixel {
    if (Pixel == zui.Color) return .{ .r = @intFromFloat(channels[0]), .g = @intFromFloat(channels[1]), .b = @intFromFloat(channels[2]) };
    return .linear(channels[0], channels[1], channels[2], 1);
}

fn contains(rect: zui.Rect, at: [2]f32) bool {
    return at[0] >= rect.x and at[0] < rect.x + rect.width and at[1] >= rect.y and at[1] < rect.y + rect.height;
}

const Corners = struct {
    radius: zui.CornerRadius,
    shape: zui.CornerShape,

    const square: Corners = .{ .radius = .zero, .shape = .round };

    fn of(payload: anytype) Corners {
        return .{ .radius = payload.corner_radius, .shape = zui.cornerShapeOf(payload) };
    }

    /// Within `radius` of a corner, along both sides, a round corner is a
    /// quarter circle, a continuous one the quarter superellipse
    /// |x|⁴ + |y|⁴ = radius⁴, and a chamfer the straight cut between the
    /// two sides' points.
    fn contain(self: Corners, rect: zui.Rect, at: [2]f32) bool {
        if (!contains(rect, at)) return false;
        const is_left = at[0] < rect.x + rect.width / 2;
        const is_top = at[1] < rect.y + rect.height / 2;
        const radius = self.radius;
        const declared_radius = if (is_top)
            (if (is_left) radius.top_left else radius.top_right)
        else
            (if (is_left) radius.bottom_left else radius.bottom_right);
        const corner_radius = @min(declared_radius, @min(rect.width, rect.height) / 2);
        const arc_x = if (is_left) rect.x + corner_radius else rect.x + rect.width - corner_radius;
        const arc_y = if (is_top) rect.y + corner_radius else rect.y + rect.height - corner_radius;
        const beyond_x = if (is_left) arc_x - at[0] else at[0] - arc_x;
        const beyond_y = if (is_top) arc_y - at[1] else at[1] - arc_y;
        if (beyond_x <= 0 or beyond_y <= 0) return true;
        return switch (self.shape) {
            .round => beyond_x * beyond_x + beyond_y * beyond_y <= corner_radius * corner_radius,
            .continuous => std.math.pow(f32, beyond_x / corner_radius, 4) + std.math.pow(f32, beyond_y / corner_radius, 4) <= 1,
            .chamfer => beyond_x + beyond_y <= corner_radius,
        };
    }
};

fn multiply(color: anytype, tint: @TypeOf(color)) @TypeOf(color) {
    if (@TypeOf(color) == zui.ExtendedColor) return .linear(color.r * tint.r, color.g * tint.g, color.b * tint.b, color.a * tint.a);
    return .{
        .r = multiplyChannel(color.r, tint.r),
        .g = multiplyChannel(color.g, tint.g),
        .b = multiplyChannel(color.b, tint.b),
        .a = multiplyChannel(color.a, tint.a),
    };
}

fn multiplyChannel(a: u8, b: u8) u8 {
    return @intCast(@as(u16, a) * b / 255);
}

fn PixelHarness(comptime Renderer: type) type {
    return struct {
        const Self = @This();
        pub const config: zui.Config = .{ .Text = FixedText, .ImageHandle = zui.Color, .MaterialHandle = zui.Color, .commands = Renderer.zui_commands };

        drawn: Renderer = .{},
        text_contract: FixedText = .{},
        format: zui.OutputFormat = .sdr,

        pub fn renderer(self: *Self) *Renderer {
            return &self.drawn;
        }

        pub fn text(self: *Self) *FixedText {
            return &self.text_contract;
        }

        pub fn beginDraw(self: *Self, size: [2]u32) zui.Surface {
            switch (self.format) {
                .sdr => @memset(&self.drawn.sdr.pixels, .black),
                .scrgb_fp16 => @memset(&self.drawn.hdr.pixels, .black),
            }
            return .offscreen(.{ .pixel_size = size, .format = self.format });
        }

        pub fn pixel(self: *Self, x: u32, y: u32) zui.Color {
            return self.drawn.sdr.pixels[y * renderer_viewport[0] + x];
        }

        pub fn extendedPixel(self: *Self, x: u32, y: u32) zui.ExtendedColor {
            return self.drawn.hdr.pixels[y * renderer_viewport[0] + x];
        }

        pub fn image(_: *Self, color: zui.Color) zui.Color {
            return color;
        }

        pub fn material(_: *Self, color: zui.Color) zui.Color {
            return color;
        }
    };
}

const FixedText = struct {
    pub fn zuiMeasure(_: *FixedText, text: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        return .{ @as(f32, @floatFromInt(text.len)) * (key.size / 2 + key.letter_spacing), key.size };
    }
};

const draws_effects: zui.CommandSet = .initMany(&.{ .gradient, .shadow, .backdrop_blur, .transform, .material });
const round_only: zui.CornerShapeSet = .initOne(.round);

/// On the heap, since its targets are too large for a test's stack.
fn violationIn(comptime Renderer: type, format: zui.OutputFormat) !?RendererViolation {
    const harness = try std.testing.allocator.create(PixelHarness(Renderer));
    defer std.testing.allocator.destroy(harness);
    harness.* = .{ .format = format };
    return findRendererViolation(Renderer, harness, .{ .gpa = std.testing.allocator, .io = std.testing.io });
}

fn expectViolation(comptime Renderer: type, format: zui.OutputFormat, expected_description: []const u8) !void {
    const violation = (try violationIn(Renderer, format)).?;
    try std.testing.expectEqual(error.WrongColor, violation.kind);
    try std.testing.expectEqualStrings(expected_description, violation.description());
}

test "a renderer that draws every frame right passes the suite, with gradients, shadows, backdrop blurs, transforms and materials drawn or lowered, and HDR colors drawn or clamped, into an SDR or an scRGB target" {
    inline for (comptime .{ draws_effects, zui.CommandSet.initEmpty() }) |commands| {
        inline for (.{ false, true }) |extended_color| {
            const Renderer = PixelRenderer(.none, commands, round_only, extended_color);
            const formats: []const zui.OutputFormat = if (extended_color) &.{ .sdr, .scrgb_fp16 } else &.{.sdr};
            for (formats) |format| {
                if (try violationIn(Renderer, format)) |violation| {
                    std.debug.print("{t}: {s}\n", .{ format, violation.description() });
                    return violation.kind;
                }
            }
        }
    }
}

test "a renderer that forgets the enclosing clip when a clip ends fails the suite" {
    try expectViolation(PixelRenderer(.forgets_enclosing_clip, draws_effects, round_only, false), .sdr, "drew #0040ff at (248, 64) in the reference scene, where what the outer clip cut off should be #203040");
}

test "a renderer that draws an image untinted and square fails the suite" {
    try expectViolation(PixelRenderer(.ignores_image_decoration, draws_effects, round_only, false), .sdr, "drew #00ffff at (32, 112) in the reference scene, where a tinted image of one color should be #00ff80");
}

test "a renderer that interpolates a gradient in sRGB fails the suite" {
    try expectViolation(PixelRenderer(.interpolates_gradient_in_srgb, draws_effects, round_only, false), .sdr, "drew #7e0081 at (144, 112) in the reference scene, where the middle of a gradient, in OKLab, should be #8c53a2");
}

test "a renderer that draws a backdrop blur's tint without blurring fails the suite" {
    try expectViolation(PixelRenderer(.tints_without_blurring, draws_effects, round_only, false), .sdr, "drew #ff80ff at (44, 160) in the reference scene, where a backdrop blur, the stripes beneath it averaged under its tint, should be #c0c0c0");
}

test "a renderer that turns a transform the wrong way fails the suite" {
    try expectViolation(PixelRenderer(.turns_the_wrong_way, draws_effects, round_only, false), .sdr, "drew #8080ff at (120, 140) in the reference scene, where the start of a box turned a quarter clockwise, now at its top, should be #ff8080");
}

test "a renderer that draws a material's fallback in its place fails the suite" {
    try expectViolation(PixelRenderer(.draws_material_fallback, draws_effects, round_only, false), .sdr, "drew #008080 at (176, 160) in the reference scene, where a material, drawn in place of its fallback background, should be #c08000");
}

test "a renderer that draws ExtendedColor's linear channels without encoding them fails the suite" {
    try expectViolation(PixelRenderer(.skips_srgb_encoding, draws_effects, round_only, true), .sdr, "drew #ff3700 at (98, 48) in the reference scene, where a border's left edge should be #ff8000");
}

test "a renderer that clamps HDR white into an scRGB target fails the suite" {
    try expectViolation(PixelRenderer(.clamps_hdr_target, draws_effects, round_only, true), .scrgb_fp16, "drew (1.00, 1.00, 1.00) at (224, 160) in the reference scene, where HDR white, brighter than SDR white, should be (4, 4, 4)");
}

test "a renderer that draws every corner shape it declares passes the suite, the shapes it does not declare drawn round" {
    inline for (comptime .{ zui.CornerShapeSet.initFull(), zui.CornerShapeSet.initMany(&.{ .round, .chamfer }), zui.CornerShapeSet.initMany(&.{ .round, .continuous }) }) |corner_shapes| {
        if (try violationIn(PixelRenderer(.none, draws_effects, corner_shapes, false), .sdr)) |violation| {
            std.debug.print("{s}\n", .{violation.description()});
            return violation.kind;
        }
    }
}

test "a renderer that declares corner shapes but draws every corner round fails the suite" {
    try expectViolation(PixelRenderer(.draws_every_corner_round, draws_effects, .initFull(), false), .sdr, "drew #203040 at (101, 21) in the corner shapes, where inside a continuous corner, where a round one leaves the background, should be #ff0000");
}

/// A drawing of one color everywhere, as a backend or as its reference,
/// whose kinds are given.
fn FlatDrawing(comptime DrawnKinds: type) type {
    return struct {
        const Self = @This();

        color: zui.Color,
        kinds: DrawnKinds,

        pub fn pixel(self: *const Self, _: u32, _: u32) zui.Color {
            return self.color;
        }

        pub fn kindsAt(self: *const Self, _: u32, _: u32) DrawnKinds {
            return self.kinds;
        }
    };
}

const ReportedKinds = struct {
    rectangle_interior: bool = false,
    rectangle_edge: bool = false,
    border: bool = false,
    gradient: bool = false,
    glyph: bool = false,
    image: bool = false,
    shadow: bool = false,
    topmost: PixelKind = .rectangle_interior,
};

test "a pixel within the tolerance of every kind that drew it matches the reference, and one beyond it is the violation" {
    const Flat = FlatDrawing(ReportedKinds);
    const backend: Flat = .{ .color = .rgb(0x203043), .kinds = .{} };
    const glyph_over_interior: Flat = .{ .color = .rgb(0x203040), .kinds = .{ .rectangle_interior = true, .glyph = true, .topmost = .glyph } };
    try std.testing.expectEqual(null, differenceFromReference(&backend, &Flat{ .color = .rgb(0x203041), .kinds = glyph_over_interior.kinds }, .{ 4, 2 }, .sdr, .reference, 1));
    const violation = differenceFromReference(&backend, &glyph_over_interior, .{ 4, 2 }, .sdr, .compared_shapes, 1.25).?;
    try std.testing.expectEqual(error.DiffersFromReference, violation.kind);
    try std.testing.expectEqualStrings("drew #203043 at (0, 0) in the compared shapes at a scale of 1.25, where the reference's glyph is #203040, beyond 2; 8 pixels so", violation.description());
}

test "a pixel the reference drew nothing on is not compared" {
    const Flat = FlatDrawing(ReportedKinds);
    try std.testing.expectEqual(null, differenceFromReference(&Flat{ .color = .white, .kinds = .{} }, &Flat{ .color = .black, .kinds = .{} }, .{ 4, 2 }, .sdr, .empty, 2));
}

test "the suite's targets grow with the scale, to twice the viewport" {
    try std.testing.expectEqual([2]u32{ 400, 240 }, targetSizeAt(1.25));
    try std.testing.expectEqual([2]u32{ 640, 384 }, largest_reference_target);
    try std.testing.expectEqual(4, reference_comparison.toleranceOf(.initMany(&.{ .rectangle_interior, .border })));
}
