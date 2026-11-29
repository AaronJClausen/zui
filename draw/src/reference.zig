const std = @import("std");
const zui = @import("zui");
const primitives = @import("primitives.zig");
const scene_ = @import("scene.zig");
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

    /// The texel at `x`, `y`, each clamped to the nearest edge.
    fn texelClamped(image: Image, x: i32, y: i32) [4]u8 {
        const column: u32 = @intCast(std.math.clamp(x, 0, @as(i32, @intCast(image.width)) - 1));
        const row: u32 = @intCast(std.math.clamp(y, 0, @as(i32, @intCast(image.height)) - 1));
        return image.texels[row * image.width + column];
    }
};

/// Pixels the reference draws into, which the caller owns: `width ×
/// height` texels, the top row first, each a working color premultiplied
/// by its alpha. A `.sdr` target holds 8 bits a channel; a `.scrgb_fp16`
/// target holds half floats, its colors past SDR white and outside sRGB's
/// gamut kept.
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

/// What drew a pixel, for a suite that holds another drawing to the
/// reference's within a tolerance for each kind: a solid rectangle's fill
/// wholly covering the pixel or only partly, a border, a gradient, a
/// glyph, an image or a shadow.
pub const CoverageKind = enum(u3) { rectangle_interior, rectangle_edge, border, gradient, glyph, image, shadow };

/// Every kind that drew a pixel, and the last of them.
pub const PixelKinds = packed struct(u16) {
    rectangle_interior: bool = false,
    rectangle_edge: bool = false,
    border: bool = false,
    gradient: bool = false,
    glyph: bool = false,
    image: bool = false,
    shadow: bool = false,
    topmost: CoverageKind = .rectangle_interior,
    padding: u6 = 0,

    pub const none: PixelKinds = .{};

    pub fn isEmpty(kinds: PixelKinds) bool {
        return @as(u16, @bitCast(kinds)) & 0x7f == 0;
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

/// What drew each of `width × height` pixels, the top row first, which
/// the caller owns.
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
    /// A solid rectangle's corners a quarter rounder.
    corner_radius,
    /// A border half as wide.
    border_width,
    /// A gradient run from its end to its start.
    gradient_direction,
    /// A glyph a pixel to the right.
    glyph_offset,
    /// An image's texels past its edges transparent, not clamped.
    image_sampling,
    /// A shadow faded linearly, not by smoothstep.
    shadow_fade,
    /// A translucent color premultiplied by its alpha twice.
    blend,
};

pub const DrawOptions = struct {
    mutation: Mutation = .none,
};

/// Executes every primitive of `scene`, a `Scene`, in paint order into
/// `target`, an `SdrTarget` or a `HalfFloatTarget`, over what it holds.
/// Pixels past either the scene's target or `target` are not drawn. A
/// custom command at a batch's end is not drawn: it is the renderer's.
///
/// `images` says what each image handle's texels are: `{}` when the
/// scene's handles are `Image`s, or have no images, and otherwise a value
/// with `fn imageOf(images, handle) zui_draw.reference.Image`.
pub fn drawScene(scene: anytype, target: anytype, images: anytype) void {
    executeScene(scene, target, images, .{});
}

/// `drawScene` with `options`' mistake made, for a test of a suite.
pub fn drawSceneWith(scene: anytype, target: anytype, images: anytype, comptime options: DrawOptions) void {
    executeScene(scene, target, images, options);
}

/// Marks in `map` every kind each primitive of `scene` draws over each
/// pixel with a coverage and an alpha above zero, as `drawScene` would
/// draw it, over what `map` holds.
pub fn markKinds(scene: anytype, map: KindMap, images: anytype) void {
    executeScene(scene, map, images, .{});
}

fn executeScene(scene: anytype, target: anytype, images: anytype, comptime options: DrawOptions) void {
    const Scene = @TypeOf(scene);
    const Primitive = @typeInfo(@FieldType(Scene, "primitives")).pointer.child;
    const Color = @FieldType(@FieldType(Primitive, "rectangle"), "first");
    const ImageHandle = @FieldType(@typeInfo(@FieldType(Scene, "textures")).pointer.child, "image");
    comptime checkImages(ImageHandle, @TypeOf(images));
    const Executor = PrimitiveExecutor(@TypeOf(target), Color, options);
    const width = @min(scene.target_size[0], target.width);
    const height = @min(scene.target_size[1], target.height);
    for (scene.primitives) |*primitive| {
        const touched = within(scene.touchedPixels(primitive), width, height);
        if (touched.isEmpty()) continue;
        const header = primitive.header;
        const executor: Executor = .{
            .target = target,
            .clip = scene.clips[header.clip],
            .to_local = if (header.transform == 0) null else scene.transforms[header.transform].to_local,
            .touched = touched,
        };
        switch (header.kind) {
            .rectangle => switch (header.fill) {
                .solid => executor.solidRectangle(&primitive.rectangle, header.corner_shape),
                .linear_gradient => executor.linearGradient(&primitive.rectangle, header.corner_shape),
            },
            .glyph => executor.glyph(&primitive.glyph, scene.glyph_atlas),
            .image => {
                const texels = imageOf(images, scene.textures[primitive.image.texture].image);
                if (texels.width == 0 or texels.height == 0) continue;
                executor.image(&primitive.image, header.corner_shape, texels);
            },
            .shadow => executor.shadow(&primitive.shadow, header.corner_shape),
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

fn within(box: PixelBox, width: u32, height: u32) PixelBox {
    return .{
        .left = box.left,
        .top = box.top,
        .right = @min(box.right, @as(i32, @intCast(width))),
        .bottom = @min(box.bottom, @as(i32, @intCast(height))),
    };
}

/// Draws one primitive's touched pixels into `Destination`, a `Target`, or
/// marks what drew them in a `KindMap`.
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

        fn fade(x: f32) f32 {
            return if (mutation == .shadow_fade) x else smoothstep(x);
        }

        /// `color`, straight, covering `coverage` of the pixel: its alpha
        /// times the coverage, and its color premultiplied by that.
        fn overCovered(self: Self, x: i32, y: i32, color: [4]f32, coverage: f32, comptime kind: CoverageKind) void {
            const alpha = color[3] * coverage;
            if (marks_kinds) {
                if (alpha > 0) self.mark(x, y, kind);
                return;
            }
            self.over(x, y, .{ color[0] * alpha, color[1] * alpha, color[2] * alpha, alpha });
        }

        fn mark(self: Self, x: i32, y: i32, kind: CoverageKind) void {
            const index = @as(usize, @intCast(y)) * self.target.width + @as(usize, @intCast(x));
            self.target.kinds[index] = self.target.kinds[index].with(kind);
        }

        /// The premultiplied `source` over the pixel at `x`, `y`.
        fn over(self: Self, x: i32, y: i32, source: [4]f32) void {
            const index = @as(usize, @intCast(y)) * self.target.width + @as(usize, @intCast(x));
            const texel = &self.target.texels[index];
            const remaining = 1 - source[3];
            var blended: [4]f32 = undefined;
            for (&blended, source, texel.*, 0..) |*channel, from_source, held, channel_index| {
                const premultiplied = if (mutation == .blend and channel_index < 3) from_source * source[3] else from_source;
                channel.* = premultiplied + loaded(held) * remaining;
            }
            texel.* = stored(Destination.format, blended);
        }
    };
}

fn halved(widths: [4]f32) [4]f32 {
    return .{ widths[0] * 0.5, widths[1] * 0.5, widths[2] * 0.5, widths[3] * 0.5 };
}

/// Each radius a quarter larger, kept within half the shorter side.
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

/// Each 8-bit level as the fraction it stands for.
const unorm: [256]f32 = table: {
    var levels: [256]f32 = undefined;
    for (&levels, 0..) |*level, index| level.* = @as(f32, @floatFromInt(index)) / 255;
    break :table levels;
};

/// A coverage from 0 to 1 as an 8-bit level.
fn quantize(coverage: f32) u8 {
    return @intFromFloat(@floor(clamp(coverage, 0, 1) * 255 + 0.5));
}

fn clamp(value: f32, low: f32, high: f32) f32 {
    return @min(@max(value, low), high);
}

fn smoothstep(x: f32) f32 {
    return x * x * (3 - 2 * x);
}

/// A color as the target blends it: a `zui.Color`'s channels over 255,
/// and a `zui.ExtendedColor`'s encoded, past SDR white and outside sRGB's
/// gamut. Alpha is straight.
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

/// The linear channel `encode` makes `encoded` of.
pub fn decode(encoded: f32) f32 {
    const magnitude = @abs(encoded);
    const linear = if (magnitude <= 0.04045) magnitude / 12.92 else std.math.pow(f32, (magnitude + 0.055) / 1.055, decoding_exponent);
    return if (encoded < 0) -linear else linear;
}

/// A rectangle of texels, in a glyph atlas or an image.
const TexelRectangle = struct { x: u16, y: u16, width: u16, height: u16 };

/// A glyph's coverage texel at `column`, `row` of its rectangle, 0 outside
/// it.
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

/// The texels around `u`, `v` mixed by its distance from each, each
/// channel from 0 to 255.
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

/// The overlap of the pixel at `centre` and the clip's rectangle.
fn clipCoverage(centre: [2]f32, clip: primitives.Clip) f32 {
    const left, const top, const right, const bottom = clip;
    const across = clamp(@min(centre[0] + 0.5, right) - @max(centre[0] - 0.5, left), 0, 1);
    const down = clamp(@min(centre[1] + 0.5, bottom) - @max(centre[1] - 0.5, top), 0, 1);
    return across * down;
}

const sqrt_half: f32 = 0.70710677;
const chamfer_inset: f32 = 0.58578646;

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

/// The fraction of the pixel inside a rectangle with shaped corners.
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

const Shape = struct { bounds: [4]f32, radii: [4]f32 };

/// A solid rectangle's bounds moved in by its border widths, each radius
/// moved in by the larger of its two sides' widths, as far as the shape
/// grown by it moves.
fn innerShape(bounds: [4]f32, radii: [4]f32, widths: [4]f32, shape: zui.CornerShape) Shape {
    const left, const top, const right, const bottom = widths;
    const inner: [4]f32 = .{ bounds[0] + left, bounds[1] + top, bounds[2] - right, bounds[3] - bottom };
    const half_shorter = @min(inner[2] - inner[0], inner[3] - inner[1]) * 0.5;
    const growth: f32 = if (shape == .chamfer) chamfer_inset else 1;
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
