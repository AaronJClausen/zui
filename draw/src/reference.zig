const std = @import("std");
const zui = @import("zui");
const primitives = @import("primitives.zig");
const scene_ = @import("scene.zig");
const scene_builder = @import("scene_builder.zig");
const BlurTaps = @import("blur_taps.zig").BlurTaps;
const BackdropReduction = @import("backdrop_reduction.zig").BackdropReduction;
const AffineMap = primitives.AffineMap;
const Transform = primitives.Transform;
const GlyphAtlas = scene_.GlyphAtlas;
const PixelBox = scene_.PixelBox;

/// An image the reference samples: `width × height` texels, the top row
/// first, each sRGB-encoded with straight alpha. As a frame's image
/// handle it is compared by its texels' address, so one image drawn
/// twice binds one texture.
pub const Image = struct {
    width: u32,
    height: u32,
    texels: []const [4]u8,
    /// Null means `width`.
    texels_per_row: ?u32 = null,

    fn texelClamped(image: Image, x: i32, y: i32) [4]u8 {
        const column: u32 = @intCast(std.math.clamp(x, 0, @as(i32, @intCast(image.width)) - 1));
        const row: u32 = @intCast(std.math.clamp(y, 0, @as(i32, @intCast(image.height)) - 1));
        return image.texels[row * (image.texels_per_row orelse image.width) + column];
    }
};

/// Caller-owned pixels, top row first, premultiplied; `.scrgb_fp16` keeps
/// values past SDR white.
///
/// ```zig
/// var texels: [640 * 384][4]u8 = undefined;
/// const target: zui_draw.reference.SdrTarget = .{ .texels = &texels, .width = 640, .height = 384 };
/// zui_draw.reference.clear(target, .black);
/// zui_draw.reference.drawScene(builder.scene(), target, {});
/// ```
pub fn Target(comptime target_format: zui.OutputFormat) type {
    return struct {
        const Self = @This();
        pub const format = target_format;
        pub const Texel = switch (target_format) {
            .sdr => [4]u8,
            .scrgb_fp16 => [4]f16,
        };

        texels: []Texel,
        width: u32,
        height: u32,

        pub fn texel(self: Self, x: u32, y: u32) Texel {
            return self.texels[y * self.width + x];
        }

        fn bytes(self: Self) []const u8 {
            return std.mem.sliceAsBytes(self.texels[0 .. self.width * self.height]);
        }
    };
}

pub const SdrTarget = Target(.sdr);
pub const HalfFloatTarget = Target(.scrgb_fp16);

/// A 64-bit hash of every texel of `target`, for a test that holds the
/// reference's pixels to constants.
pub fn texelHash(target: anytype) u64 {
    return std.hash.Wyhash.hash(0, target.bytes());
}

/// Every pixel of `target` set to `color`, a `zui.Color` or a
/// `zui.ExtendedColor`, as a working color premultiplied by its alpha.
pub fn clear(target: anytype, color: anytype) void {
    const working = workingColor(color);
    const alpha = working[3];
    const premultiplied: [4]f32 = .{ working[0] * alpha, working[1] * alpha, working[2] * alpha, alpha };
    const texel = stored(@TypeOf(target).format, premultiplied);
    @memset(target.texels[0 .. target.width * target.height], texel);
}

/// What drew a pixel, so a suite can allow a tolerance for each kind.
pub const CoverageKind = enum(u4) { rectangle_interior, rectangle_edge, border, gradient, glyph, image, shadow, segment, fill };

pub const PixelKinds = packed struct(u16) {
    rectangle_interior: bool = false,
    rectangle_edge: bool = false,
    border: bool = false,
    gradient: bool = false,
    glyph: bool = false,
    image: bool = false,
    shadow: bool = false,
    segment: bool = false,
    fill: bool = false,
    topmost: CoverageKind = .rectangle_interior,
    padding: u3 = 0,

    pub const none: PixelKinds = .{};

    pub fn isEmpty(kinds: PixelKinds) bool {
        return @as(u16, @bitCast(kinds)) & 0x1ff == 0;
    }

    fn with(kinds: PixelKinds, kind: CoverageKind) PixelKinds {
        var marked = kinds;
        switch (kind) {
            inline else => |each| @field(marked, @tagName(each)) = true,
        }
        marked.topmost = kind;
        return marked;
    }
};

pub const KindMap = struct {
    kinds: []PixelKinds,
    width: u32,
    height: u32,

    pub fn at(self: KindMap, x: u32, y: u32) PixelKinds {
        return self.kinds[y * self.width + x];
    }

    pub fn clear(self: KindMap) void {
        @memset(self.kinds[0 .. self.width * self.height], .none);
    }
};

/// A deliberate mistake in one kind's drawing, for a test that shows a
/// suite catches it; `.none` is the reference.
pub const Mutation = enum {
    none,
    corner_radius,
    border_width,
    gradient_direction,
    glyph_offset,
    image_sampling,
    shadow_fade,
    blend,
};

pub const DrawOptions = struct {
    mutation: Mutation = .none,
};

/// Executes `scene`'s primitives in paint order over `target`; a custom
/// command is left to the renderer.
///
/// `images` is `{}` when the scene's handles are `Image`s or absent, and
/// otherwise has `fn imageOf(images, handle) zui_draw.reference.Image`.
/// Streams draw only when it also has `fn streamFrameOf(images, stream:
/// zui.StreamId) ?zui_draw.reference.Image`.
pub fn drawScene(scene: anytype, target: anytype, images: anytype) void {
    executeScene(scene, target, images, null, .{});
}

/// `drawScene` with a deliberate mistake.
pub fn drawSceneWith(scene: anytype, target: anytype, images: anytype, comptime options: DrawOptions) void {
    executeScene(scene, target, images, null, options);
}

/// A texel between a backdrop blur's passes, held as a GPU renderer holds
/// it in its `rgba16_float` intermediates.
pub const BlurredTexel = [4]f16;

/// `drawScene` that also blurs what lies beneath each backdrop blur, as a
/// GPU renderer does. `blurred_rows` holds at least `blurredTexelCount` of
/// the target's size, which is its pixels for all but a small target.
///
/// ```zig
/// const blurred_rows = try gpa.alloc(zui_draw.reference.BlurredTexel, width * height);
/// builder.build(commands, text_decorations, params, &fonts, .{ .backdrop_blurs = true });
/// zui_draw.reference.drawSceneBlurringBackdrops(builder.scene(), target, {}, blurred_rows);
/// ```
pub fn drawSceneBlurringBackdrops(scene: anytype, target: anytype, images: anytype, blurred_rows: []BlurredTexel) void {
    executeScene(scene, target, images, blurred_rows, .{});
}

/// `drawSceneBlurringBackdrops` with a deliberate mistake.
pub fn drawSceneBlurringBackdropsWith(scene: anytype, target: anytype, images: anytype, blurred_rows: []BlurredTexel, comptime options: DrawOptions) void {
    executeScene(scene, target, images, blurred_rows, options);
}

/// The texels a blur anywhere in a target of this size works in.
pub fn blurredTexelCount(width: u32, height: u32) usize {
    const reduced = @as(usize, BackdropReduction.largestReducedLength(width)) * BackdropReduction.largestReducedLength(height);
    return @max(@as(usize, width) * height, 2 * reduced);
}

/// Marks in `map` each kind `drawScene` would draw over each pixel; a
/// backdrop blur marks as its tint's rectangle.
pub fn markKinds(scene: anytype, map: KindMap, images: anytype) void {
    executeScene(scene, map, images, null, .{});
}

fn executeScene(scene: anytype, target: anytype, images: anytype, blurred_rows: ?[]BlurredTexel, comptime options: DrawOptions) void {
    const Scene = @TypeOf(scene);
    const Primitive = @typeInfo(@FieldType(Scene, "primitives")).pointer.child;
    const Color = @FieldType(@FieldType(Primitive, "rectangle"), "first");
    const ImageHandle = @FieldType(@typeInfo(@FieldType(Scene, "textures")).pointer.child, "image");
    comptime checkImages(ImageHandle, @TypeOf(images));
    const Executor = PrimitiveExecutor(@TypeOf(target), Color, options);
    const width = @min(scene.target_size[0], target.width);
    const height = @min(scene.target_size[1], target.height);
    var next_batch: usize = 0;
    var replaces = false;
    for (scene.primitives, 0..) |*primitive, primitive_index| {
        const touched = within(scene.touchedPixels(primitive), width, height);
        const header = primitive.header;
        const executor: Executor = .{
            .target = target,
            .clip = scene.clips[header.clip],
            .to_local = if (header.transform == 0) null else scene.transforms[header.transform].to_local,
            .touched = touched,
        };
        while (next_batch < scene.batches.len and scene.batches[next_batch].first_primitive <= primitive_index) : (next_batch += 1) {
            const batch = scene.batches[next_batch];
            replaces = batch.replaces;
            if (batch.backdrop_blur_command == null or batch.primitive_count == 0 or batch.first_primitive != primitive_index) continue;
            if (touched.isEmpty() or header.kind != .rectangle) continue;
            executor.blurredBackdrop(&primitive.rectangle, header.corner_shape, batch.backdrop_blur_radius, blurred_rows);
        }
        if (touched.isEmpty()) continue;
        switch (header.kind) {
            .rectangle => switch (header.fill) {
                .solid => if (replaces) executor.hole(&primitive.rectangle, header.corner_shape) else executor.solidRectangle(&primitive.rectangle, header.corner_shape),
                .linear_gradient => executor.linearGradient(&primitive.rectangle, header.corner_shape),
            },
            .glyph => executor.glyph(&primitive.glyph, scene.glyph_atlas),
            .image => {
                const texels = switch (scene.textures[primitive.image.texture]) {
                    .glyph_atlas_page => unreachable,
                    .image => |handle| imageOf(images, handle),
                    .stream => |stream| streamFrameOf(images, stream) orelse continue,
                };
                if (texels.width == 0 or texels.height == 0) continue;
                executor.image(&primitive.image, header.corner_shape, texels);
            },
            .shadow => executor.shadow(&primitive.shadow, header.corner_shape),
            .segment => executor.segment(&primitive.segment),
            .fill => executor.fillBand(&primitive.fill, scene.edges),
        }
    }
}

fn checkImages(comptime ImageHandle: type, comptime Images: type) void {
    if (ImageHandle == void or ImageHandle == Image) return;
    if (Images == void or !@hasDecl(Images, "imageOf")) {
        @compileError("zui_draw: drawScene takes `images` with `fn imageOf(images, handle: " ++ @typeName(ImageHandle) ++ ") zui_draw.reference.Image` for a scene whose images are not zui_draw.reference.Image");
    }
}

fn imageOf(images: anytype, handle: anytype) Image {
    if (@TypeOf(handle) == Image) return handle;
    if (@TypeOf(handle) == void) unreachable;
    return images.imageOf(handle);
}

fn streamFrameOf(images: anytype, stream: zui.StreamId) ?Image {
    const Images = @TypeOf(images);
    if (@typeInfo(Images) != .@"struct" or !@hasDecl(Images, "streamFrameOf")) return null;
    return images.streamFrameOf(stream);
}

fn within(box: PixelBox, width: u32, height: u32) PixelBox {
    return .{
        .left = box.left,
        .top = box.top,
        .right = @min(box.right, @as(i32, @intCast(width))),
        .bottom = @min(box.bottom, @as(i32, @intCast(height))),
    };
}

fn PrimitiveExecutor(comptime Destination: type, comptime Color: type, comptime options: DrawOptions) type {
    const Records = primitives.Primitives(Color);
    const marks_kinds = Destination == KindMap;
    const mutation: Mutation = if (marks_kinds) .none else options.mutation;
    return struct {
        const Self = @This();

        target: Destination,
        clip: primitives.Clip,
        to_local: ?AffineMap,
        touched: PixelBox,

        fn pixelCentre(x: i32, y: i32) [2]f32 {
            return .{ @as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5 };
        }

        fn localPoint(self: Self, centre: [2]f32) [2]f32 {
            return if (self.to_local) |map| Transform.apply(map, centre) else centre;
        }

        fn solidRectangle(self: Self, rectangle: *const Records.Rectangle, shape: zui.CornerShape) void {
            const fill = workingColor(rectangle.first);
            const border = workingColor(rectangle.second);
            const widths = if (mutation == .border_width) halved(rectangle.edge.border_widths) else rectangle.edge.border_widths;
            const radii = if (mutation == .corner_radius) rounder(rectangle.radii, rectangle.bounds) else rectangle.radii;
            const has_border = !std.mem.allEqual(f32, &widths, 0);
            const inner = innerShape(rectangle.bounds, radii, widths, shape);
            var y = self.touched.top;
            while (y < self.touched.bottom) : (y += 1) {
                var x = self.touched.left;
                while (x < self.touched.right) : (x += 1) {
                    const centre = pixelCentre(x, y);
                    const clip = clipCoverage(centre, self.clip);
                    if (clip == 0) continue;
                    const p = self.localPoint(centre);
                    const fill_coverage = shapeCoverage(p, inner.bounds, inner.radii, shape, self.to_local);
                    const border_coverage = if (has_border) @max(0, shapeCoverage(p, rectangle.bounds, radii, shape, self.to_local) - fill_coverage) else 0;
                    const fill_level = quantize(fill_coverage * clip);
                    const border_level = quantize(border_coverage * clip);
                    if (fill_level == 0 and border_level == 0) continue;
                    const fill_alpha = fill[3] * unorm[fill_level];
                    const border_alpha = border[3] * unorm[border_level];
                    if (marks_kinds) {
                        if (fill_alpha > 0) self.mark(x, y, if (fill_level == 255) .rectangle_interior else .rectangle_edge);
                        if (border_alpha > 0) self.mark(x, y, .border);
                        continue;
                    }
                    const alpha = @min(1, fill_alpha + border_alpha);
                    self.over(x, y, .{
                        fill[0] * fill_alpha + border[0] * border_alpha,
                        fill[1] * fill_alpha + border[1] * border_alpha,
                        fill[2] * fill_alpha + border[2] * border_alpha,
                        alpha,
                    });
                }
            }
        }

        /// Clears what is beneath by its coverage, alpha included, so the
        /// system shows a layer below through it.
        fn hole(self: Self, rectangle: *const Records.Rectangle, shape: zui.CornerShape) void {
            var y = self.touched.top;
            while (y < self.touched.bottom) : (y += 1) {
                var x = self.touched.left;
                while (x < self.touched.right) : (x += 1) {
                    const centre = pixelCentre(x, y);
                    const clip = clipCoverage(centre, self.clip);
                    if (clip == 0) continue;
                    const level = quantize(shapeCoverage(self.localPoint(centre), rectangle.bounds, rectangle.radii, shape, self.to_local) * clip);
                    if (level == 0) continue;
                    if (marks_kinds) {
                        self.mark(x, y, if (level == 255) .rectangle_interior else .rectangle_edge);
                        continue;
                    }
                    const texel = &self.target.texels[@as(usize, @intCast(y)) * self.target.width + @as(usize, @intCast(x))];
                    var remaining: [4]f32 = undefined;
                    for (&remaining, texel.*) |*channel, held| channel.* = loaded(held) * (1 - unorm[level]);
                    texel.* = stored(Destination.format, remaining);
                }
            }
        }

        fn linearGradient(self: Self, rectangle: *const Records.Rectangle, shape: zui.CornerShape) void {
            const step_x, const step_y, const start, _ = rectangle.edge.gradient;
            var last_amount: ?f32 = null;
            var last_color: [4]f32 = undefined;
            var y = self.touched.top;
            while (y < self.touched.bottom) : (y += 1) {
                var x = self.touched.left;
                while (x < self.touched.right) : (x += 1) {
                    const centre = pixelCentre(x, y);
                    const clip = clipCoverage(centre, self.clip);
                    if (clip == 0) continue;
                    const p = self.localPoint(centre);
                    const level = quantize(shapeCoverage(p, rectangle.bounds, rectangle.radii, shape, self.to_local) * clip);
                    if (level == 0) continue;
                    const along = clamp((step_x * p[0] + step_y * p[1]) + start, 0, 1);
                    const amount = if (mutation == .gradient_direction) 1 - along else along;
                    if (last_amount != amount) {
                        last_amount = amount;
                        last_color = workingColor(rectangle.first.mixOklab(rectangle.second, amount));
                    }
                    self.overCovered(x, y, last_color, unorm[level], .gradient);
                }
            }
        }

        fn glyph(self: Self, record: *const Records.Glyph, atlas: *const GlyphAtlas) void {
            const color = workingColor(record.color);
            const left, const top, const right, const bottom = record.bounds;
            const rectangle: TexelRectangle = .{ .x = record.atlas[0], .y = record.atlas[1], .width = record.atlas[2], .height = record.atlas[3] };
            const width: f32 = @floatFromInt(rectangle.width);
            const height: f32 = @floatFromInt(rectangle.height);
            const shift: f32 = if (mutation == .glyph_offset) 1 else 0;
            var y = self.touched.top;
            while (y < self.touched.bottom) : (y += 1) {
                var x = self.touched.left;
                while (x < self.touched.right) : (x += 1) {
                    const centre = pixelCentre(x, y);
                    const clip = clipCoverage(centre, self.clip);
                    if (clip == 0) continue;
                    const p = self.localPoint(centre);
                    const u = (p[0] - shift - left) * width / (right - left) - 0.5;
                    const v = (p[1] - top) * height / (bottom - top) - 0.5;
                    const sample = bilinear(u, v, rectangle, atlas, glyphCoverageTexel);
                    const level = quantize(sample[0] / 255 * clip);
                    if (level == 0) continue;
                    self.overCovered(x, y, color, unorm[level], .glyph);
                }
            }
        }

        fn image(self: Self, record: *const Records.Image, shape: zui.CornerShape, texels: Image) void {
            const tint = workingColor(record.tint);
            const left, const top, const right, const bottom = record.bounds;
            const source = record.source;
            const width: f32 = @floatFromInt(texels.width);
            const height: f32 = @floatFromInt(texels.height);
            const texelAt = if (mutation == .image_sampling) imageTexelTransparentOutside else imageTexel;
            var y = self.touched.top;
            while (y < self.touched.bottom) : (y += 1) {
                var x = self.touched.left;
                while (x < self.touched.right) : (x += 1) {
                    const centre = pixelCentre(x, y);
                    const clip = clipCoverage(centre, self.clip);
                    if (clip == 0) continue;
                    const p = self.localPoint(centre);
                    const level = quantize(shapeCoverage(p, record.bounds, record.radii, shape, self.to_local) * clip);
                    if (level == 0) continue;
                    const u = (source[0] + (source[2] - source[0]) * ((p[0] - left) / (right - left))) * width - 0.5;
                    const v = (source[1] + (source[3] - source[1]) * ((p[1] - top) / (bottom - top))) * height - 0.5;
                    const sample = bilinear(u, v, texels, {}, texelAt);
                    self.overCovered(x, y, .{
                        tint[0] * (sample[0] / 255),
                        tint[1] * (sample[1] / 255),
                        tint[2] * (sample[2] / 255),
                        tint[3] * (sample[3] / 255),
                    }, unorm[level], .image);
                }
            }
        }

        fn shadow(self: Self, record: *const Records.Shadow, shape: zui.CornerShape) void {
            const color = workingColor(record.color);
            const reach = @max(record.blur, 1);
            var y = self.touched.top;
            while (y < self.touched.bottom) : (y += 1) {
                var x = self.touched.left;
                while (x < self.touched.right) : (x += 1) {
                    const centre = pixelCentre(x, y);
                    const clip = clipCoverage(centre, self.clip);
                    if (clip == 0) continue;
                    const p = self.localPoint(centre);
                    const coverage = if (record.blur == 0)
                        shapeCoverage(p, record.bounds, record.radii, shape, self.to_local)
                    else
                        1 - fade(clamp(shadowDistance(p, record.bounds, record.radii, shape) / reach, 0, 1));
                    const level = quantize(coverage * clip);
                    if (level == 0) continue;
                    self.overCovered(x, y, color, unorm[level], .shadow);
                }
            }
        }

        fn segment(self: Self, record: *const Records.Segment) void {
            const from_color = workingColor(record.from_color);
            const one_color = std.meta.eql(record.from_color, record.to_color);
            const from = record.points[1];
            const along_line = segmentDirection(from, record.points[2]);
            const pixel, const area_scale = pixelPolygon(self.to_local);
            var y = self.touched.top;
            while (y < self.touched.bottom) : (y += 1) {
                var x = self.touched.left;
                while (x < self.touched.right) : (x += 1) {
                    const centre = pixelCentre(x, y);
                    const clip = clipCoverage(centre, self.clip);
                    if (clip == 0) continue;
                    const p = self.localPoint(centre);
                    const level = quantize(segmentCoverage(record.*, p, pixel, area_scale) * clip);
                    if (level == 0) continue;
                    const color = if (one_color) from_color else color: {
                        const amount = clamp(dot(.{ p[0] - from[0], p[1] - from[1] }, along_line.unit) / along_line.length, 0, 1);
                        break :color workingColor(record.from_color.mixOklab(record.to_color, amount));
                    };
                    self.overCovered(x, y, color, unorm[level], .segment);
                }
            }
        }

        fn fillBand(self: Self, band: *const Records.FillBand, edges: []const primitives.FillEdge) void {
            const color = workingColor(band.color);
            const band_edges = edges[band.first_edge..][0..band.edge_count];
            var y = self.touched.top;
            while (y < self.touched.bottom) : (y += 1) {
                var x = self.touched.left;
                while (x < self.touched.right) : (x += 1) {
                    const clip = clipCoverage(pixelCentre(x, y), self.clip);
                    if (clip == 0) continue;
                    const level = quantize(fillCoverage(band.header.rule, band_edges, @floatFromInt(x), @floatFromInt(y)) * clip);
                    if (level == 0) continue;
                    self.overCovered(x, y, color, unorm[level], .fill);
                }
            }
        }

        /// With no `blurred_rows`, or too few, nothing is drawn but the kinds
        /// marked.
        fn blurredBackdrop(self: Self, tint: *const Records.Rectangle, shape: zui.CornerShape, radius_pixels: f32, blurred_rows: ?[]BlurredTexel) void {
            const region = self.touched;
            const reduction: BackdropReduction = .of(radius_pixels);
            const taps: BlurTaps = .gaussian(reduction.sigma);
            const backdrop: BlurredBackdrop = if (marks_kinds) undefined else if (reduction.factor == 1)
                .{ .rows = blurredAlongRows(self.target, region, &taps, blurred_rows orelse return) orelse return }
            else
                .{ .reduced = ReducedBackdrop.blurred(self.target, region, reduction, &taps, blurred_rows orelse return) orelse return };
            var y = region.top;
            while (y < region.bottom) : (y += 1) {
                var x = region.left;
                while (x < region.right) : (x += 1) {
                    const centre = pixelCentre(x, y);
                    const clip = clipCoverage(centre, self.clip);
                    if (clip == 0) continue;
                    const level = quantize(shapeCoverage(self.localPoint(centre), tint.bounds, tint.radii, shape, self.to_local) * clip);
                    if (level == 0) continue;
                    if (marks_kinds) {
                        self.mark(x, y, if (level == 255) .rectangle_interior else .rectangle_edge);
                        continue;
                    }
                    const color = switch (backdrop) {
                        .rows => |rows| (BlurredRegion{ .region = region, .taps = &taps }).alongColumns(rows, x, centre[1]),
                        .reduced => |reduced| reduced.enlargedAt(centre),
                    };
                    const coverage = unorm[level];
                    self.over(x, y, .{ color[0] * coverage, color[1] * coverage, color[2] * coverage, color[3] * coverage });
                }
            }
        }

        fn fade(x: f32) f32 {
            return if (mutation == .shadow_fade) x else smoothstep(x);
        }

        fn overCovered(self: Self, x: i32, y: i32, straight_color: [4]f32, coverage: f32, comptime kind: CoverageKind) void {
            const alpha = straight_color[3] * coverage;
            if (marks_kinds) {
                if (alpha > 0) self.mark(x, y, kind);
                return;
            }
            self.over(x, y, .{ straight_color[0] * alpha, straight_color[1] * alpha, straight_color[2] * alpha, alpha });
        }

        fn mark(self: Self, x: i32, y: i32, kind: CoverageKind) void {
            const index = @as(usize, @intCast(y)) * self.target.width + @as(usize, @intCast(x));
            self.target.kinds[index] = self.target.kinds[index].with(kind);
        }

        fn over(self: Self, x: i32, y: i32, premultiplied_source: [4]f32) void {
            const index = @as(usize, @intCast(y)) * self.target.width + @as(usize, @intCast(x));
            const texel = &self.target.texels[index];
            const remaining = 1 - premultiplied_source[3];
            var blended: [4]f32 = undefined;
            for (&blended, premultiplied_source, texel.*, 0..) |*channel, from_source, held, channel_index| {
                const premultiplied = if (mutation == .blend and channel_index < 3) from_source * premultiplied_source[3] else from_source;
                channel.* = premultiplied + loaded(held) * remaining;
            }
            texel.* = stored(Destination.format, blended);
        }
    };
}

const BlurredBackdrop = union(enum) {
    /// Blurred along rows, to be blurred along columns as it is drawn.
    rows: []const BlurredTexel,
    reduced: ReducedBackdrop,
};

/// Null when `into` holds fewer texels than the region.
fn blurredAlongRows(target: anytype, region: PixelBox, taps: *const BlurTaps, into: []BlurredTexel) ?[]const BlurredTexel {
    const width: usize = @intCast(region.right - region.left);
    const height: usize = @intCast(region.bottom - region.top);
    if (into.len < width * height) return null;
    const blurred: BlurredRegion = .{ .region = region, .taps = taps };
    for (0..height) |row| for (0..width) |column| {
        const x = region.left + @as(i32, @intCast(column));
        const y = region.top + @as(i32, @intCast(row));
        into[row * width + column] = halfFloats(blurred.alongRows(target, @as(f32, @floatFromInt(x)) + 0.5, y));
    };
    return into[0 .. width * height];
}

fn halfFloats(color: [4]f32) BlurredTexel {
    return .{ @floatCast(color[0]), @floatCast(color[1]), @floatCast(color[2]), @floatCast(color[3]) };
}

/// A region of the target at a fraction of its size, blurred.
const ReducedBackdrop = struct {
    texels: []const BlurredTexel,
    size: [2]u32,
    region: PixelBox,
    factor: f32,

    /// Null when `memory` does not hold the reduced region twice.
    fn blurred(target: anytype, region: PixelBox, reduction: BackdropReduction, taps: *const BlurTaps, memory: []BlurredTexel) ?ReducedBackdrop {
        const size: [2]u32 = .{ reduction.reducedLength(@intCast(region.right - region.left)), reduction.reducedLength(@intCast(region.bottom - region.top)) };
        const texel_count = @as(usize, size[0]) * size[1];
        if (memory.len < 2 * texel_count) return null;
        const reduced = memory[0..texel_count];
        for (0..size[1]) |row| for (0..size[0]) |column| {
            reduced[row * size[0] + column] = halfFloats(meanAt(target, region, reduction.factor, column, row));
        };
        const whole: PixelBox = .{ .left = 0, .top = 0, .right = @intCast(size[0]), .bottom = @intCast(size[1]) };
        const rows = blurredAlongRows(HalfFloatTarget{ .texels = reduced, .width = size[0], .height = size[1] }, whole, taps, memory[texel_count..]).?;
        const along_columns: BlurredRegion = .{ .region = whole, .taps = taps };
        for (0..size[1]) |row| for (0..size[0]) |column| {
            reduced[row * size[0] + column] = halfFloats(along_columns.alongColumns(rows, @intCast(column), @as(f32, @floatFromInt(row)) + 0.5));
        };
        return .{ .texels = reduced, .size = size, .region = region, .factor = @floatFromInt(reduction.factor) };
    }

    /// The mean of a square of `factor` pixels on a side, the region's edges
    /// repeated past them.
    fn meanAt(target: anytype, region: PixelBox, factor: u32, column: usize, row: usize) [4]f32 {
        const side: i32 = @intCast(factor);
        const first_x = region.left + (@as(i32, @intCast(column)) - 1) * side;
        const first_y = region.top + (@as(i32, @intCast(row)) - 1) * side;
        var sum: [4]f32 = @splat(0);
        for (0..factor) |down| for (0..factor) |across| {
            const x: usize = @intCast(std.math.clamp(first_x + @as(i32, @intCast(across)), region.left, region.right - 1));
            const y: usize = @intCast(std.math.clamp(first_y + @as(i32, @intCast(down)), region.top, region.bottom - 1));
            for (&sum, target.texels[y * target.width + x]) |*channel, held| channel.* += loaded(held);
        };
        const pixels: f32 = @floatFromInt(factor * factor);
        return .{ sum[0] / pixels, sum[1] / pixels, sum[2] / pixels, sum[3] / pixels };
    }

    fn enlargedAt(backdrop: ReducedBackdrop, centre: [2]f32) [4]f32 {
        const sampled_x = (centre[0] - @as(f32, @floatFromInt(backdrop.region.left))) / backdrop.factor + 0.5;
        const sampled_y = (centre[1] - @as(f32, @floatFromInt(backdrop.region.top))) / backdrop.factor + 0.5;
        const column: usize = @intFromFloat(@floor(sampled_x));
        const row: usize = @intFromFloat(@floor(sampled_y));
        const upper = mixed(backdrop.at(column, row), backdrop.at(column + 1, row), sampled_x - @floor(sampled_x));
        const lower = mixed(backdrop.at(column, row + 1), backdrop.at(column + 1, row + 1), sampled_x - @floor(sampled_x));
        return mixed(upper, lower, sampled_y - @floor(sampled_y));
    }

    fn at(backdrop: ReducedBackdrop, column: usize, row: usize) [4]f32 {
        const held = backdrop.texels[row * backdrop.size[0] + column];
        return .{ held[0], held[1], held[2], held[3] };
    }

    fn mixed(from: [4]f32, to: [4]f32, amount: f32) [4]f32 {
        var between_them: [4]f32 = undefined;
        for (&between_them, from, to) |*channel, near, far| channel.* = near + (far - near) * amount;
        return between_them;
    }
};

/// A backdrop blur's taps over its region, each sample clamped to the
/// region's first and last pixel centres and interpolated between the two
/// pixels either side, in the order the GPU's shader sums them.
const BlurredRegion = struct {
    region: PixelBox,
    taps: *const BlurTaps,

    fn alongRows(blurred: BlurredRegion, target: anytype, along: f32, y: i32) [4]f32 {
        const row_start = @as(usize, @intCast(y)) * target.width;
        return blurred.sum(along, blurred.region.left, blurred.region.right, struct {
            texels: @TypeOf(target.texels),
            row_start: usize,
            fn at(texels: @This(), index: i32) [4]f32 {
                const held = texels.texels[texels.row_start + @as(usize, @intCast(index))];
                return .{ loaded(held[0]), loaded(held[1]), loaded(held[2]), loaded(held[3]) };
            }
        }{ .texels = target.texels, .row_start = row_start });
    }

    fn alongColumns(blurred: BlurredRegion, intermediate: []const BlurredTexel, x: i32, along: f32) [4]f32 {
        const region_width: usize = @intCast(blurred.region.right - blurred.region.left);
        const column: usize = @intCast(x - blurred.region.left);
        return blurred.sum(along, blurred.region.top, blurred.region.bottom, struct {
            intermediate: []const BlurredTexel,
            region_width: usize,
            column: usize,
            top: i32,
            fn at(rows: @This(), index: i32) [4]f32 {
                const held = rows.intermediate[@as(usize, @intCast(index - rows.top)) * rows.region_width + rows.column];
                return .{ held[0], held[1], held[2], held[3] };
            }
        }{ .intermediate = intermediate, .region_width = region_width, .column = column, .top = blurred.region.top });
    }

    fn sum(blurred: BlurredRegion, along: f32, first: i32, end: i32, texels: anytype) [4]f32 {
        const first_centre = @as(f32, @floatFromInt(first)) + 0.5;
        const last_centre = @as(f32, @floatFromInt(end)) - 0.5;
        const last_index: i32 = @intFromFloat(last_centre - 0.5);
        var total: [4]f32 = @splat(0);
        const taps = blurred.taps;
        for (taps.offsets[0..taps.count], taps.weights[0..taps.count]) |offset, weight| {
            const sampled = clamp(along + offset, first_centre, last_centre) - 0.5;
            const near = @floor(sampled);
            const far_share = sampled - near;
            const near_index: i32 = @intFromFloat(near);
            const far_index = @min(near_index + 1, last_index);
            const near_texel = texels.at(near_index);
            const far_texel = texels.at(far_index);
            for (&total, near_texel, far_texel) |*channel, near_value, far_value| {
                channel.* += (near_value + (far_value - near_value) * far_share) * weight;
            }
        }
        return total;
    }
};

fn halved(widths: [4]f32) [4]f32 {
    return .{ widths[0] * 0.5, widths[1] * 0.5, widths[2] * 0.5, widths[3] * 0.5 };
}

fn rounder(radii: [4]f32, bounds: [4]f32) [4]f32 {
    const half_shorter = @min(bounds[2] - bounds[0], bounds[3] - bounds[1]) * 0.5;
    var grown: [4]f32 = undefined;
    for (&grown, radii) |*radius, declared| radius.* = @min(declared * 1.25, half_shorter);
    return grown;
}

fn loaded(held: anytype) f32 {
    return if (@TypeOf(held) == u8) unorm[held] else held;
}

fn stored(comptime format: zui.OutputFormat, value: [4]f32) Target(format).Texel {
    return switch (format) {
        .sdr => .{ storedUnorm(value[0]), storedUnorm(value[1]), storedUnorm(value[2]), storedUnorm(value[3]) },
        .scrgb_fp16 => .{ @floatCast(value[0]), @floatCast(value[1]), @floatCast(value[2]), @floatCast(clamp(value[3], 0, 1)) },
    };
}

fn storedUnorm(value: f32) u8 {
    return @intFromFloat(@floor(clamp(value, 0, 1) * 255 + 0.5));
}

const unorm: [256]f32 = table: {
    var levels: [256]f32 = undefined;
    for (&levels, 0..) |*level, index| level.* = @as(f32, @floatFromInt(index)) / 255;
    break :table levels;
};

fn quantize(coverage: f32) u8 {
    return @intFromFloat(@floor(clamp(coverage, 0, 1) * 255 + 0.5));
}

fn clamp(value: f32, low: f32, high: f32) f32 {
    return @min(@max(value, low), high);
}

fn smoothstep(x: f32) f32 {
    return x * x * (3 - 2 * x);
}

/// A `zui.Color` or `zui.ExtendedColor` as the target blends it, alpha
/// straight.
pub fn workingColor(color: anytype) [4]f32 {
    if (@TypeOf(color) == zui.Color) return .{ unorm[color.r], unorm[color.g], unorm[color.b], unorm[color.a] };
    return .{ encode(color.r), encode(color.g), encode(color.b), color.a };
}

const encoding_exponent: f32 = 1.0 / 2.4;
const decoding_exponent: f32 = 2.4;

/// sRGB's encoding of a linear channel, extended past 0 and 1 by its sign.
pub fn encode(linear: f32) f32 {
    const magnitude = @abs(linear);
    const encoded = if (magnitude <= 0.0031308) magnitude * 12.92 else 1.055 * std.math.pow(f32, magnitude, encoding_exponent) - 0.055;
    return if (linear < 0) -encoded else encoded;
}

/// Inverse of `encode`.
pub fn decode(encoded: f32) f32 {
    const magnitude = @abs(encoded);
    const linear = if (magnitude <= 0.04045) magnitude / 12.92 else std.math.pow(f32, (magnitude + 0.055) / 1.055, decoding_exponent);
    return if (encoded < 0) -linear else linear;
}

const TexelRectangle = struct { x: u16, y: u16, width: u16, height: u16 };

fn glyphCoverageTexel(rectangle: TexelRectangle, atlas: *const GlyphAtlas, column: i32, row: i32) [1]f32 {
    if (column < 0 or row < 0 or column >= rectangle.width or row >= rectangle.height) return .{0};
    const atlas_x = @as(usize, rectangle.x) + @as(usize, @intCast(column));
    const atlas_y = @as(usize, rectangle.y) + @as(usize, @intCast(row));
    return .{@floatFromInt(atlas.texels[atlas_y * GlyphAtlas.side + atlas_x][1])};
}

fn imageTexelTransparentOutside(texels: Image, _: void, column: i32, row: i32) [4]f32 {
    if (column < 0 or row < 0 or column >= texels.width or row >= texels.height) return .{ 0, 0, 0, 0 };
    return imageTexel(texels, {}, column, row);
}

fn imageTexel(texels: Image, _: void, column: i32, row: i32) [4]f32 {
    const texel = texels.texelClamped(column, row);
    return .{ @floatFromInt(texel[0]), @floatFromInt(texel[1]), @floatFromInt(texel[2]), @floatFromInt(texel[3]) };
}

fn bilinear(u: f32, v: f32, source: anytype, context: anytype, comptime texelAt: anytype) @typeInfo(@TypeOf(texelAt)).@"fn".return_type.? {
    const column_float = @floor(u);
    const row_float = @floor(v);
    const x = u - column_float;
    const y = v - row_float;
    const column = texelIndex(column_float);
    const row = texelIndex(row_float);
    const top_left = texelAt(source, context, column, row);
    const top_right = texelAt(source, context, column + 1, row);
    const bottom_left = texelAt(source, context, column, row + 1);
    const bottom_right = texelAt(source, context, column + 1, row + 1);
    var mixed = top_left;
    for (&mixed, top_left, top_right, bottom_left, bottom_right) |*channel, tl, tr, bl, br| {
        const top = tl + (tr - tl) * x;
        const bottom = bl + (br - bl) * x;
        channel.* = top + (bottom - top) * y;
    }
    return mixed;
}

/// A texel's index from its floor, held where it cannot overflow: every
/// texel this far out is outside or clamped to the edge either way.
fn texelIndex(floor: f32) i32 {
    return @intFromFloat(clamp(floor, -0x1p20, 0x1p20));
}

fn clipCoverage(centre: [2]f32, clip: primitives.Clip) f32 {
    const left, const top, const right, const bottom = clip;
    const across = clamp(@min(centre[0] + 0.5, right) - @max(centre[0] - 0.5, left), 0, 1);
    const down = clamp(@min(centre[1] + 0.5, bottom) - @max(centre[1] - 0.5, top), 0, 1);
    return across * down;
}

const sqrt_half: f32 = 0.70710677;

/// The exact area of the pixel inside a straight edge at distance `d`
/// from its centre: the convolution of the pixel with a half-plane.
fn edgeCoverage(d: f32, n: [2]f32) f32 {
    const a = @max(@abs(n[0]), @abs(n[1]));
    var b = @min(@abs(n[0]), @abs(n[1]));
    if (b < 0x1p-12) b = 0;
    const outer = (a + b) * 0.5;
    const inner = (a - b) * 0.5;
    if (d <= -outer) return 1;
    if (d >= outer) return 0;
    if (@abs(d) <= inner) return 0.5 - d / a;
    if (d < 0) return 1 - (d + outer) * (d + outer) / (2 * a * b);
    return (outer - d) * (outer - d) / (2 * a * b);
}

/// `edgeCoverage` on the device: the gradient of `d` through `to_local`'s
/// linear part gives the device's distance and normal.
fn deviceEdge(d: f32, n: [2]f32, to_local: ?AffineMap) f32 {
    const m = to_local orelse return edgeCoverage(d, n);
    const g: [2]f32 = .{ m[0] * n[0] + m[1] * n[1], m[2] * n[0] + m[3] * n[1] };
    const length = @sqrt(g[0] * g[0] + g[1] * g[1]);
    if (length < 0x1p-20) return if (d <= 0) 1 else 0;
    return edgeCoverage(d / length, .{ g[0] / length, g[1] / length });
}

/// The distance of the corner's curve and its normal there. `q` is the
/// point from the corner's centre, `r` in from both of its sides, toward
/// the corner, so `q` > 0 on both axes in the corner's quadrant.
fn cornerDistance(shape: zui.CornerShape, q: [2]f32, r: f32) struct { f32, [2]f32 } {
    switch (shape) {
        .round => {
            const length = @sqrt(q[0] * q[0] + q[1] * q[1]);
            if (length < 0x1p-10) return .{ -r, .{ sqrt_half, sqrt_half } };
            return .{ length - r, .{ q[0] / length, q[1] / length } };
        },
        .continuous => {
            const squares: [2]f32 = .{ q[0] * q[0], q[1] * q[1] };
            const norm = @sqrt(@sqrt(squares[0] * squares[0] + squares[1] * squares[1]));
            if (norm < 0x1p-10) return .{ -r, .{ sqrt_half, sqrt_half } };
            const cubes: [2]f32 = .{ squares[0] * q[0], squares[1] * q[1] };
            const gradient = @sqrt(cubes[0] * cubes[0] + cubes[1] * cubes[1]);
            return .{ (norm - r) * (norm * norm * norm) / gradient, .{ cubes[0] / gradient, cubes[1] / gradient } };
        },
        .chamfer => return .{ (q[0] + q[1] - r) * sqrt_half, .{ sqrt_half, sqrt_half } },
    }
}

/// `q` for each corner, in the order of the radii.
fn fromCorner(corner: usize, p: [2]f32, bounds: [4]f32, r: f32) [2]f32 {
    const left, const top, const right, const bottom = bounds;
    return switch (corner) {
        0 => .{ (left + r) - p[0], (top + r) - p[1] },
        1 => .{ p[0] - (right - r), (top + r) - p[1] },
        2 => .{ p[0] - (right - r), p[1] - (bottom - r) },
        else => .{ (left + r) - p[0], p[1] - (bottom - r) },
    };
}

fn shapeCoverage(p: [2]f32, bounds: [4]f32, radii: [4]f32, shape: zui.CornerShape, to_local: ?AffineMap) f32 {
    const left, const top, const right, const bottom = bounds;
    if (!(left < right and top < bottom)) return 0;
    const across = @max(0, deviceEdge(left - p[0], .{ 1, 0 }, to_local) + deviceEdge(p[0] - right, .{ 1, 0 }, to_local) - 1);
    const down = @max(0, deviceEdge(top - p[1], .{ 0, 1 }, to_local) + deviceEdge(p[1] - bottom, .{ 0, 1 }, to_local) - 1);
    var coverage = across * down;
    for (radii, 0..) |r, corner| {
        if (r == 0) continue;
        const q = fromCorner(corner, p, bounds, r);
        if (!(q[0] > 0 and q[1] > 0 and q[0] < r + 1 and q[1] < r + 1)) continue;
        const d, const n = cornerDistance(shape, q, r);
        const curve = deviceEdge(d, n, to_local);
        coverage = if (shape == .chamfer) (@min(coverage, curve) + coverage * curve) * 0.5 else @min(coverage, curve);
    }
    return coverage;
}

/// The distance from the shape, from its nearest corner: exact outside a
/// round corner, the first-order distance of a continuous one, and the
/// mitred distance of a chamfer, as the shape grown by d would be.
fn shadowDistance(p: [2]f32, bounds: [4]f32, radii: [4]f32, shape: zui.CornerShape) f32 {
    const left, const top, const right, const bottom = bounds;
    const is_left = p[0] < (left + right) * 0.5;
    const is_top = p[1] < (top + bottom) * 0.5;
    const corner: usize = if (is_top) (if (is_left) 0 else 1) else (if (is_left) 3 else 2);
    const r = radii[corner];
    const q = fromCorner(corner, p, bounds, r);
    const sides = @max(q[0], q[1]) - r;
    if (!(q[0] > 0 and q[1] > 0)) return sides;
    return @max(sides, cornerDistance(shape, q, r)[0]);
}

/// A half-plane: the points r, measured from the pixel's centre, with
/// dot(normal, r) ≤ offset.
const Plane = struct { normal: [2]f32, offset: f32 };

fn dot(a: [2]f32, b: [2]f32) f32 {
    return a[0] * b[0] + a[1] * b[1];
}

fn through(normal: [2]f32, point: [2]f32, outset: f32) Plane {
    return .{ .normal = normal, .offset = dot(normal, point) + outset };
}

fn flipped(plane: Plane) Plane {
    return .{ .normal = .{ -plane.normal[0], -plane.normal[1] }, .offset = -plane.offset };
}

fn segmentDirection(from: [2]f32, to: [2]f32) struct { unit: [2]f32, length: f32 } {
    const d: [2]f32 = .{ to[0] - from[0], to[1] - from[1] };
    const length = @sqrt(dot(d, d));
    return .{ .unit = .{ d[0] / length, d[1] / length }, .length = length };
}

/// The pixel's corners from its centre, through `to_local`'s linear part,
/// and what an area there is on the device.
fn pixelPolygon(to_local: ?AffineMap) struct { [4][2]f32, f32 } {
    const corners: [4][2]f32 = .{ .{ -0.5, -0.5 }, .{ 0.5, -0.5 }, .{ 0.5, 0.5 }, .{ -0.5, 0.5 } };
    const m = to_local orelse return .{ corners, 1 };
    var mapped: [4][2]f32 = undefined;
    for (&mapped, corners) |*corner, from_centre| corner.* = .{ m[0] * from_centre[0] + m[2] * from_centre[1], m[1] * from_centre[0] + m[3] * from_centre[1] };
    return .{ mapped, 1 / @abs(m[0] * m[3] - m[2] * m[1]) };
}

/// The fraction of the pixel inside every plane of `planes`, then of
/// `cuts`, in that order, at most 8 in all: the pixel's corners clipped
/// by each plane in turn, and the area of what is left.
fn clippedArea(pixel: [4][2]f32, area_scale: f32, planes: []const Plane, cuts: []const Plane) f32 {
    var polygon: [12][2]f32 = undefined;
    @memcpy(polygon[0..4], &pixel);
    var count: usize = 4;
    for (0..planes.len + cuts.len) |index| {
        const plane = if (index < planes.len) planes[index] else cuts[index - planes.len];
        var clipped: [12][2]f32 = undefined;
        var kept: usize = 0;
        for (0..count) |i| {
            const p = polygon[i];
            const q = polygon[if (i + 1 == count) 0 else i + 1];
            const p_outside = dot(plane.normal, p) - plane.offset;
            const q_outside = dot(plane.normal, q) - plane.offset;
            if (p_outside <= 0) {
                clipped[kept] = p;
                kept += 1;
            }
            if ((p_outside < 0 and q_outside > 0) or (p_outside > 0 and q_outside < 0)) {
                const t = p_outside / (p_outside - q_outside);
                clipped[kept] = .{ p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t };
                kept += 1;
            }
        }
        if (kept < 3) return 0;
        polygon = clipped;
        count = kept;
    }
    var twice_area: f32 = 0;
    for (0..count) |i| {
        const p = polygon[i];
        const q = polygon[if (i + 1 == count) 0 else i + 1];
        twice_area += p[0] * q[1] - q[0] * p[1];
    }
    return @abs(twice_area) * 0.5 * area_scale;
}

const Piece = struct {
    a: [2]f32,
    b: [2]f32,
    half_width_a: f32,
    half_width_b: f32,
    along: [2]f32,
    across: [2]f32,
    /// The sine of the angle its sides lean in by toward `b`.
    tilt: f32,

    fn of(a: [2]f32, b: [2]f32, half_width_a: f32, half_width_b: f32) Piece {
        const d: [2]f32 = .{ b[0] - a[0], b[1] - a[1] };
        const length = @sqrt(dot(d, d));
        const along: [2]f32 = .{ d[0] / length, d[1] / length };
        return .{
            .a = a,
            .b = b,
            .half_width_a = half_width_a,
            .half_width_b = half_width_b,
            .along = along,
            .across = .{ -along[1], along[0] },
            .tilt = clamp((half_width_a - half_width_b) / length, -1, 1),
        };
    }
};

/// The earlier piece's side of the line between two pieces at their
/// joint, `later.a`. The pixel belongs to the earlier piece when its
/// centre is strictly inside, offset > 0, and to the later otherwise.
/// Both records compute it from the same three points and half widths,
/// in this order, so one and only one of them takes each pixel.
fn earlierSide(earlier: Piece, later: Piece) Plane {
    const sum: [2]f32 = .{ earlier.along[0] + later.along[0], earlier.along[1] + later.along[1] };
    const length = @sqrt(dot(sum, sum));
    const normal: [2]f32 = if (length < 0x1p-12) later.along else .{ sum[0] / length, sum[1] / length };
    return through(normal, later.a, later.half_width_a * ((earlier.tilt + later.tilt) * 0.5));
}

/// A bevel's cut: the line through the joint's two outer corners, or
/// none where the pieces do not turn.
fn bevelCut(earlier: Piece, later: Piece) ?Plane {
    const turn: [2]f32 = .{ earlier.along[0] - later.along[0], earlier.along[1] - later.along[1] };
    const length = @sqrt(dot(turn, turn));
    if (length < 0x1p-12) return null;
    const sum: [2]f32 = .{ earlier.along[0] + later.along[0], earlier.along[1] + later.along[1] };
    return through(.{ turn[0] / length, turn[1] / length }, later.a, later.half_width_a * (@sqrt(dot(sum, sum)) * 0.5));
}

/// A disc's edge near the pixel: the line touching it at the point
/// nearest the pixel's centre.
fn discEdge(centre: [2]f32, radius: f32) Plane {
    const distance = @sqrt(dot(centre, centre));
    const normal: [2]f32 = if (distance < 0x1p-10) .{ 1, 0 } else .{ -centre[0] / distance, -centre[1] / distance };
    return through(normal, centre, radius);
}

const EndShape = enum { butt, square, round, open };

fn endShape(end: primitives.End) EndShape {
    return switch (end) {
        .butt => .butt,
        .square => .square,
        .round, .round_join => .round,
        .mitre_join, .bevel_join => .open,
    };
}

/// The area of the pixel inside a piece: between its sides, ended at each
/// end as `start` and `finish` say, and inside each of `cuts`.
fn pieceArea(pixel: [4][2]f32, area_scale: f32, piece: Piece, start: EndShape, finish: EndShape, cuts: []const Plane) f32 {
    if (@abs(piece.tilt) == 1) {
        const larger_a = piece.half_width_a >= piece.half_width_b;
        const centre = if (larger_a) piece.a else piece.b;
        const radius = if (larger_a) piece.half_width_a else piece.half_width_b;
        return clippedArea(pixel, area_scale, &.{discEdge(centre, radius)}, cuts);
    }
    const lean = @sqrt(1 - piece.tilt * piece.tilt);
    const back: [2]f32 = .{ -piece.along[0], -piece.along[1] };
    const outward: [2]f32 = .{ -piece.across[0], -piece.across[1] };
    var planes: [4]Plane = undefined;
    planes[0] = through(.{ piece.along[0] * piece.tilt + piece.across[0] * lean, piece.along[1] * piece.tilt + piece.across[1] * lean }, piece.a, piece.half_width_a);
    planes[1] = through(.{ piece.along[0] * piece.tilt - piece.across[0] * lean, piece.along[1] * piece.tilt - piece.across[1] * lean }, piece.a, piece.half_width_a);
    var count: usize = 2;
    var discs: f32 = 0;
    switch (start) {
        .butt => {
            planes[count] = through(back, piece.a, 0);
            count += 1;
        },
        .square => {
            planes[count] = through(back, piece.a, piece.half_width_a);
            count += 1;
        },
        .round => {
            planes[count] = through(back, piece.a, -piece.half_width_a * piece.tilt);
            count += 1;
            discs += clippedArea(pixel, area_scale, &.{
                through(piece.along, piece.a, piece.half_width_a * piece.tilt),
                through(piece.across, piece.a, piece.half_width_a),
                through(outward, piece.a, piece.half_width_a),
                discEdge(piece.a, piece.half_width_a),
            }, cuts);
        },
        .open => {},
    }
    switch (finish) {
        .butt => {
            planes[count] = through(piece.along, piece.b, 0);
            count += 1;
        },
        .square => {
            planes[count] = through(piece.along, piece.b, piece.half_width_b);
            count += 1;
        },
        .round => {
            planes[count] = through(piece.along, piece.b, piece.half_width_b * piece.tilt);
            count += 1;
            discs += clippedArea(pixel, area_scale, &.{
                through(back, piece.b, -piece.half_width_b * piece.tilt),
                through(piece.across, piece.b, piece.half_width_b),
                through(outward, piece.b, piece.half_width_b),
                discEdge(piece.b, piece.half_width_b),
            }, cuts);
        },
        .open => {},
    }
    return clippedArea(pixel, area_scale, planes[0..count], cuts) + discs;
}

fn isJoin(end: primitives.End) bool {
    return end == .round_join or end == .mitre_join or end == .bevel_join;
}

/// The joint's whole stroke is drawn by the piece on whose side of the
/// joint's line the centre lies. `p` is the pixel's centre through
/// `to_local`; every point is taken from it.
fn segmentCoverage(segment: anytype, p: [2]f32, pixel: [4][2]f32, area_scale: f32) f32 {
    var points: [4][2]f32 = undefined;
    for (segment.points, 0..) |point, i| points[i] = .{ point[0] - p[0], point[1] - p[1] };
    const half_widths = segment.half_widths;
    const start = segment.header.start;
    const finish = segment.header.finish;
    const own: Piece = .of(points[1], points[2], half_widths[1], half_widths[2]);
    var own_cuts: [4]Plane = undefined;
    var own_cut_count: usize = 0;
    var earlier_area: f32 = 0;
    var later_area: f32 = 0;
    if (isJoin(start)) {
        const earlier: Piece = .of(points[0], points[1], half_widths[0], half_widths[1]);
        const side = earlierSide(earlier, own);
        if (side.offset > 0) return 0;
        var cuts: [2]Plane = .{ side, undefined };
        var cut_count: usize = 1;
        own_cuts[own_cut_count] = flipped(side);
        own_cut_count += 1;
        if (start == .bevel_join) if (bevelCut(earlier, own)) |cut| {
            cuts[1] = cut;
            cut_count = 2;
            own_cuts[own_cut_count] = cut;
            own_cut_count += 1;
        };
        earlier_area = pieceArea(pixel, area_scale, earlier, .round, endShape(start), cuts[0..cut_count]);
    }
    if (isJoin(finish)) {
        const later: Piece = .of(points[2], points[3], half_widths[2], half_widths[3]);
        const side = earlierSide(own, later);
        if (!(side.offset > 0)) return 0;
        var cuts: [2]Plane = .{ flipped(side), undefined };
        var cut_count: usize = 1;
        own_cuts[own_cut_count] = side;
        own_cut_count += 1;
        if (finish == .bevel_join) if (bevelCut(own, later)) |cut| {
            cuts[1] = cut;
            cut_count = 2;
            own_cuts[own_cut_count] = cut;
            own_cut_count += 1;
        };
        later_area = pieceArea(pixel, area_scale, later, endShape(finish), .round, cuts[0..cut_count]);
    }
    const own_area = pieceArea(pixel, area_scale, own, endShape(start), endShape(finish), own_cuts[0..own_cut_count]);
    return @min(1, (own_area + earlier_area) + later_area);
}

/// The mean over a line from `start` to `finish` of clamp(u, 0, 1): the
/// part of a pixel's row left of an edge whose distance from the row's
/// left side runs from `start` to `finish`.
fn meanCovered(start: f32, finish: f32) f32 {
    if (start >= 1 and finish >= 1) return 1;
    if (start <= 0 and finish <= 0) return 0;
    if (@abs(finish - start) < 0x1p-12) return clamp((start + finish) * 0.5, 0, 1);
    return (rampIntegral(finish) - rampIntegral(start)) / (finish - start);
}

fn rampIntegral(u: f32) f32 {
    if (u <= 0) return 0;
    if (u >= 1) return u - 0.5;
    return u * u * 0.5;
}

/// The winding an edge adds to the pixel, averaged over its area: each
/// point of the pixel whose rightward ray crosses the edge counts +1 for
/// an edge going down and −1 for one going up.
fn edgeWinding(pixel_left: f32, pixel_top: f32, edge: primitives.FillEdge) f32 {
    const x0, const y0, const x1, const y1 = edge;
    if (y0 == y1) return 0;
    const direction: f32 = if (y1 > y0) 1 else -1;
    const upper = @max(@min(y0, y1), pixel_top);
    const lower = @min(@max(y0, y1), pixel_top + 1);
    if (!(upper < lower)) return 0;
    const run = (x1 - x0) / (y1 - y0);
    const at_upper = (x0 + (upper - y0) * run) - pixel_left;
    const at_lower = (x0 + (lower - y0) * run) - pixel_left;
    return direction * ((lower - upper) * meanCovered(at_upper, at_lower));
}

/// Summed edge by edge in the table's order; even-odd is the distance from
/// the nearest even number.
fn fillCoverage(rule: zui.FillRule, edges: []const primitives.FillEdge, pixel_left: f32, pixel_top: f32) f32 {
    var winding: f32 = 0;
    for (edges) |edge| winding += edgeWinding(pixel_left, pixel_top, edge);
    return switch (rule) {
        .non_zero => @min(@abs(winding), 1),
        .even_odd => @abs(winding - 2 * @floor(winding * 0.5 + 0.5)),
    };
}

const Shape = struct { bounds: [4]f32, radii: [4]f32 };

/// Each radius moves in by the larger of its two sides' widths, as far as
/// the grown shape moves.
fn innerShape(bounds: [4]f32, radii: [4]f32, widths: [4]f32, shape: zui.CornerShape) Shape {
    const left, const top, const right, const bottom = widths;
    const inner: [4]f32 = .{ bounds[0] + left, bounds[1] + top, bounds[2] - right, bounds[3] - bottom };
    const half_shorter = @min(inner[2] - inner[0], inner[3] - inner[1]) * 0.5;
    const growth: f32 = if (shape == .chamfer) scene_builder.chamfer_inset else 1;
    const larger_widths: [4]f32 = .{ @max(left, top), @max(right, top), @max(right, bottom), @max(left, bottom) };
    var inner_radii: [4]f32 = undefined;
    for (&inner_radii, radii, larger_widths) |*inner_radius, radius, width| {
        inner_radius.* = clamp(radius - growth * width, 0, half_shorter);
    }
    return .{ .bounds = inner, .radii = inner_radii };
}

test "an edge's coverage is the pixel's area inside it" {
    try std.testing.expectEqual(0.5, edgeCoverage(0, .{ 1, 0 }));
    try std.testing.expectEqual(1, edgeCoverage(-0.5, .{ 1, 0 }));
    try std.testing.expectEqual(0.25, edgeCoverage(0.25, .{ 1, 0 }));
    try std.testing.expectEqual(0, edgeCoverage(0.5, .{ 0, 1 }));
    try std.testing.expectEqual(0.5, edgeCoverage(0, .{ sqrt_half, sqrt_half }));
}

test "a working color is a Color's channels over 255, and an ExtendedColor's encoded" {
    try std.testing.expectEqual([4]f32{ 1, 0, 0.2, 1 }, workingColor(zui.Color.rgb(0xff0033)));
    const white = workingColor(zui.ExtendedColor.white);
    try std.testing.expectApproxEqAbs(1, white[0], 1e-6);
    try std.testing.expect(workingColor(zui.ExtendedColor.linear(4, 4, 4, 1))[0] > 1.5);
    try std.testing.expect(workingColor(zui.ExtendedColor.linear(-0.5, 0, 0, 1))[0] < 0);
    try std.testing.expectApproxEqAbs(0.25, decode(encode(0.25)), 1e-6);
}
