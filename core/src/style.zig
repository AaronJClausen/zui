const std = @import("std");
const Id = @import("id.zig").Id;

/// Not NaN-aware, unlike `@max`, which costs extra instructions on every
/// element in every layout pass.
pub inline fn larger(a: f32, b: f32) f32 {
    return if (a > b) a else b;
}

pub inline fn smaller(a: f32, b: f32) f32 {
    return if (a < b) a else b;
}

/// `std.math.clamp` without the NaN handling; `min` wins if `min > max`.
pub inline fn clampSize(value: f32, min: f32, max: f32) f32 {
    return larger(min, smaller(value, max));
}

pub const Axis = enum(u1) {
    x,
    y,

    pub fn other(axis: Axis) Axis {
        return if (axis == .x) .y else .x;
    }
};

pub const Color = extern struct {
    r: u8,
    g: u8,
    b: u8,
    a: u8 = 255,

    pub const black: Color = .{ .r = 0, .g = 0, .b = 0 };
    pub const white: Color = .{ .r = 255, .g = 255, .b = 255 };
    pub const transparent: Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };

    /// `.rgb(0x3366ff)`
    pub fn rgb(hex: u24) Color {
        return .{ .r = @truncate(hex >> 16), .g = @truncate(hex >> 8), .b = @truncate(hex) };
    }

    /// `.rgba(0x3366ff80)`
    pub fn rgba(hex: u32) Color {
        return .{ .r = @truncate(hex >> 24), .g = @truncate(hex >> 16), .b = @truncate(hex >> 8), .a = @truncate(hex) };
    }

    /// Linear interpolation per channel; `amount` 0 is `self`, 1 is `other`.
    pub fn mix(self: Color, other: Color, amount: f32) Color {
        const clamped = std.math.clamp(amount, 0, 1);
        return .{
            .r = mixChannel(self.r, other.r, clamped),
            .g = mixChannel(self.g, other.g, clamped),
            .b = mixChannel(self.b, other.b, clamped),
            .a = mixChannel(self.a, other.a, clamped),
        };
    }

    fn mixChannel(from: u8, to: u8, amount: f32) u8 {
        const from_float: f32 = @floatFromInt(from);
        const to_float: f32 = @floatFromInt(to);
        return @intFromFloat(@round(from_float + (to_float - from_float) * amount));
    }

    /// Interpolated in OKLab, so the middle of a mix is neither muddy nor too
    /// dark; alpha mixes linearly. `amount` 0 is `self`, 1 is `other`.
    ///
    /// ```zig
    /// const middle = Color.black.mixOklab(.white, 0.5); // #636363, where `mix` gives #808080
    /// ```
    pub fn mixOklab(self: Color, other: Color, amount: f32) Color {
        const clamped = std.math.clamp(amount, 0, 1);
        const mixed = Oklab.fromLinear(linearOf(self)).mix(.fromLinear(linearOf(other)), clamped).toLinear();
        return .{
            .r = srgbFromLinear(mixed[0]),
            .g = srgbFromLinear(mixed[1]),
            .b = srgbFromLinear(mixed[2]),
            .a = mixChannel(self.a, other.a, clamped),
        };
    }

    pub fn eql(self: Color, other: Color) bool {
        return std.meta.eql(self, other);
    }

    fn linearOf(color: Color) [3]f32 {
        return .{ linearFromSrgb(color.r), linearFromSrgb(color.g), linearFromSrgb(color.b) };
    }
};

/// A linear scRGB color in half floats for HDR and wide gamut: 1 is SDR
/// white, and outside 0 to 1 is brighter or outside sRGB. Alpha is
/// straight. A context uses it with `Config.Color = zui.ExtendedColor`.
///
/// ```zig
/// const hdr_white: zui.ExtendedColor = .linear(4, 4, 4, 1); // four times SDR white, on a display with the headroom
/// const brand: zui.ExtendedColor = .rgb(0x3366ff);          // the sRGB color, exactly
/// ```
pub const ExtendedColor = extern struct {
    r: f16,
    g: f16,
    b: f16,
    a: f16 = 1,

    pub const black: ExtendedColor = .{ .r = 0, .g = 0, .b = 0 };
    pub const white: ExtendedColor = .{ .r = 1, .g = 1, .b = 1 };
    pub const transparent: ExtendedColor = .{ .r = 0, .g = 0, .b = 0, .a = 0 };

    pub fn linear(red: f32, green: f32, blue: f32, alpha: f32) ExtendedColor {
        return .{ .r = @floatCast(red), .g = @floatCast(green), .b = @floatCast(blue), .a = @floatCast(alpha) };
    }

    /// The sRGB color `.rgb(0x3366ff)` names, decoded to linear.
    pub fn rgb(hex: u24) ExtendedColor {
        return .fromColor(.rgb(hex));
    }

    /// `.rgba(0x3366ff80)`
    pub fn rgba(hex: u32) ExtendedColor {
        return .fromColor(.rgba(hex));
    }

    pub fn fromColor(color: Color) ExtendedColor {
        return .linear(linearFromSrgb(color.r), linearFromSrgb(color.g), linearFromSrgb(color.b), @as(f32, @floatFromInt(color.a)) / 255);
    }

    /// Clamped into SDR and sRGB's gamut, then encoded: what a renderer
    /// that draws only `Color` is given.
    pub fn toColor(self: ExtendedColor) Color {
        return .{
            .r = srgbFromLinear(self.r),
            .g = srgbFromLinear(self.g),
            .b = srgbFromLinear(self.b),
            .a = @intFromFloat(@round(std.math.clamp(@as(f32, self.a), 0, 1) * 255)),
        };
    }

    /// Every channel within 0 to 1, so `toColor` loses only precision.
    pub fn isStandard(self: ExtendedColor) bool {
        const all = self.channels();
        return @reduce(.And, all >= @as(@Vector(4, f32), @splat(0))) and @reduce(.And, all <= @as(@Vector(4, f32), @splat(1)));
    }

    /// Linear interpolation per channel; `amount` 0 is `self`, 1 is `other`.
    pub fn mix(self: ExtendedColor, other: ExtendedColor, amount: f32) ExtendedColor {
        const clamped = std.math.clamp(amount, 0, 1);
        const from = self.channels();
        const to = other.channels();
        const mixed = from + (to - from) * @as(@Vector(4, f32), @splat(clamped));
        return .linear(mixed[0], mixed[1], mixed[2], mixed[3]);
    }

    /// As `Color.mixOklab`, without clamping: the middle of two HDR colors
    /// stays HDR.
    pub fn mixOklab(self: ExtendedColor, other: ExtendedColor, amount: f32) ExtendedColor {
        const clamped = std.math.clamp(amount, 0, 1);
        const from = self.channels();
        const to = other.channels();
        const mixed = Oklab.fromLinear(.{ from[0], from[1], from[2] }).mix(.fromLinear(.{ to[0], to[1], to[2] }), clamped).toLinear();
        return .linear(mixed[0], mixed[1], mixed[2], from[3] + (to[3] - from[3]) * clamped);
    }

    pub fn eql(self: ExtendedColor, other: ExtendedColor) bool {
        return std.meta.eql(self, other);
    }

    fn channels(self: ExtendedColor) @Vector(4, f32) {
        return .{ self.r, self.g, self.b, self.a };
    }
};

const Oklab = struct {
    lightness: f32,
    green_red: f32,
    blue_yellow: f32,

    fn fromLinear(rgb: [3]f32) Oklab {
        const red, const green, const blue = rgb;
        const long = std.math.cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue);
        const medium = std.math.cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue);
        const short = std.math.cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue);
        return .{
            .lightness = 0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short,
            .green_red = 1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short,
            .blue_yellow = 0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short,
        };
    }

    fn mix(self: Oklab, other: Oklab, amount: f32) Oklab {
        return .{
            .lightness = self.lightness + (other.lightness - self.lightness) * amount,
            .green_red = self.green_red + (other.green_red - self.green_red) * amount,
            .blue_yellow = self.blue_yellow + (other.blue_yellow - self.blue_yellow) * amount,
        };
    }

    fn toLinear(self: Oklab) [3]f32 {
        const long_root = self.lightness + 0.3963377774 * self.green_red + 0.2158037573 * self.blue_yellow;
        const medium_root = self.lightness - 0.1055613458 * self.green_red - 0.0638541728 * self.blue_yellow;
        const short_root = self.lightness - 0.0894841775 * self.green_red - 1.2914855480 * self.blue_yellow;
        const long = long_root * long_root * long_root;
        const medium = medium_root * medium_root * medium_root;
        const short = short_root * short_root * short_root;
        return .{
            4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short,
            -1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short,
            -0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short,
        };
    }
};

fn linearFromSrgb(channel: u8) f32 {
    const encoded = @as(f32, @floatFromInt(channel)) / 255;
    return if (encoded <= 0.04045) encoded / 12.92 else std.math.pow(f32, (encoded + 0.055) / 1.055, 2.4);
}

fn srgbFromLinear(linear: f32) u8 {
    const clamped = std.math.clamp(linear, 0, 1);
    const encoded = if (clamped <= 0.0031308) clamped * 12.92 else 1.055 * std.math.pow(f32, clamped, 1.0 / 2.4) - 0.055;
    return @intFromFloat(@round(encoded * 255));
}

/// As padding, logical: `left` is the start side and `right` the end,
/// so a mirrored element puts `left` on its right. As a border's widths,
/// physical.
pub const Edges = struct {
    left: f32 = 0,
    right: f32 = 0,
    top: f32 = 0,
    bottom: f32 = 0,

    pub const zero: Edges = .{};

    pub fn all(amount: f32) Edges {
        return .{ .left = amount, .right = amount, .top = amount, .bottom = amount };
    }

    pub fn symmetric(horizontal: f32, vertical: f32) Edges {
        return .{ .left = horizontal, .right = horizontal, .top = vertical, .bottom = vertical };
    }

    pub fn total(self: Edges, axis: Axis) f32 {
        return if (axis == .x) self.left + self.right else self.top + self.bottom;
    }
};

pub const CornerRadius = struct {
    top_left: f32 = 0,
    top_right: f32 = 0,
    bottom_left: f32 = 0,
    bottom_right: f32 = 0,

    pub const zero: CornerRadius = .{};

    pub fn all(radius: f32) CornerRadius {
        return .{ .top_left = radius, .top_right = radius, .bottom_left = radius, .bottom_right = radius };
    }

    /// Each corner at most half the shorter side of `bounds`.
    pub fn clampedTo(self: CornerRadius, bounds: Rect) CornerRadius {
        return self.atMost(@min(bounds.width, bounds.height) * 0.5);
    }

    /// Each corner at most `limit`.
    pub fn atMost(self: CornerRadius, limit: f32) CornerRadius {
        const Radii = @Vector(4, f32);
        const radii: Radii = .{ self.top_left, self.top_right, self.bottom_left, self.bottom_right };
        const held = @min(radii, @as(Radii, @splat(limit)));
        return .{ .top_left = held[0], .top_right = held[1], .bottom_left = held[2], .bottom_right = held[3] };
    }
};

/// The family of an element's four corners, whatever their radii:
/// `round` is circular arcs, `continuous` a superellipse whose curvature
/// does not break where the corner meets the side, and `chamfer` a 45° cut.
pub const CornerShape = enum(u8) {
    round,
    continuous,
    chamfer,

    /// How far a corner of radius 1 lies in from each side at its 45°
    /// point.
    pub fn insetAtDiagonal(shape: CornerShape) f32 {
        return switch (shape) {
            .round => 1 - std.math.sqrt1_2,
            .continuous => 1 - superellipse_diagonal,
            .chamfer => 0.5,
        };
    }

    /// How much a radius grows across each unit of gap, so that a part
    /// `gap` inside another keeps that gap at the corner's 45° point too.
    ///
    /// ```zig
    /// const list_radius = item_radius + padding * shape.radiusPerGap();
    /// ```
    pub fn radiusPerGap(shape: CornerShape) f32 {
        return switch (shape) {
            .round => 1,
            .continuous => 1 + superellipse_diagonal,
            .chamfer => 2 - std.math.sqrt2,
        };
    }

    /// The largest radius whose corner stays clear of a point `across`
    /// and `down` in from its two sides; 0 for a point on either side.
    pub fn radiusClearing(shape: CornerShape, across: f32, down: f32) f32 {
        if (!(across > 0) or !(down > 0)) return 0;
        return switch (shape) {
            .round => across + down + @sqrt(2 * across * down),
            .chamfer => across + down,
            .continuous => continuousRadiusClearing(across, down),
        };
    }

    /// The shape a part's corners are drawn in: `round` when every corner
    /// that is not square reaches half the shorter side of `bounds`, as a
    /// circle or a capsule has no corner left to smooth or cut, and this
    /// shape otherwise.
    pub fn drawnAt(shape: CornerShape, radius: CornerRadius, bounds: Rect) CornerShape {
        return shape.drawnAtRadii(.{ radius.top_left, radius.top_right, radius.bottom_left, radius.bottom_right }, @min(bounds.width, bounds.height));
    }

    /// The most of a part's shorter side one chamfered corner cuts, so at
    /// least a third of every side stays straight between its two cuts.
    pub const chamfer_cut_share_of_shorter_side: f32 = 1.0 / 3.0;

    /// The radii a part of this shape is drawn with in `bounds`: each at
    /// most half the shorter side and, where the part is still drawn
    /// `chamfer`, at most `chamfer_cut_share_of_shorter_side` of it.
    pub fn radiusIn(shape: CornerShape, radius: CornerRadius, bounds: Rect) CornerRadius {
        const clamped = radius.clampedTo(bounds);
        if (shape.drawnAt(clamped, bounds) != .chamfer) return clamped;
        return clamped.atMost(@min(bounds.width, bounds.height) * chamfer_cut_share_of_shorter_side);
    }

    /// `drawnAt` for four radii, in any order, and the shorter side.
    pub fn drawnAtRadii(shape: CornerShape, radii: [4]f32, shorter_side: f32) CornerShape {
        if (shape == .round) return .round;
        const Radii = @Vector(4, f32);
        const corners: Radii = radii;
        const square = corners == @as(Radii, @splat(0));
        const full = corners >= @as(Radii, @splat(shorter_side * 0.5 - full_radius_tolerance));
        const every_rounded_full = @reduce(.And, @select(bool, square, @as(@Vector(4, bool), @splat(true)), full));
        return if (every_rounded_full and !@reduce(.And, square)) .round else shape;
    }

    /// Lets a radius computed to be half a side, a hair short of it after
    /// rounding, still count as full.
    const full_radius_tolerance = 0.01;

    /// The radius of a corner of this shape `gap` outside a corner of
    /// `inner`'s shape and radius, keeping the gap at their 45° points
    /// that their sides keep. Of the same shape, that is
    /// `inner_radius + gap * shape.radiusPerGap()`.
    pub fn radiusAround(shape: CornerShape, inner: CornerShape, inner_radius: f32, gap: f32) f32 {
        if (inner == shape) return inner_radius + gap * shape.radiusPerGap();
        return (gap * CornerShape.round.insetAtDiagonal() + inner_radius * inner.insetAtDiagonal()) / shape.insetAtDiagonal();
    }

    /// The radius of a corner of this shape `gap` inside a corner of
    /// `outer`'s shape and radius, keeping the gap at their 45° points
    /// that their sides keep; negative when the corner is too far in.
    pub fn radiusWithin(shape: CornerShape, outer: CornerShape, outer_radius: f32, gap: f32) f32 {
        if (outer == shape) return outer_radius - gap * shape.radiusPerGap();
        return (outer_radius * outer.insetAtDiagonal() - gap * CornerShape.round.insetAtDiagonal()) / shape.insetAtDiagonal();
    }

    /// 2^-1/4: where |x|^4 + |y|^4 = 1 crosses the diagonal.
    const superellipse_diagonal = 0.8408964152537145;

    /// Bisects (r - across)^4 + (r - down)^4 = r^4, which has no closed form.
    fn continuousRadiusClearing(across: f32, down: f32) f32 {
        var clear = @max(across, down);
        var crossing = clear / CornerShape.continuous.insetAtDiagonal();
        for (0..24) |_| {
            const radius = (clear + crossing) / 2;
            const reach_across = radius - across;
            const reach_down = radius - down;
            const square_across = reach_across * reach_across;
            const square_down = reach_down * reach_down;
            if (square_across * square_across + square_down * square_down <= radius * radius * radius * radius) clear = radius else crossing = radius;
        }
        return clear;
    }
};

/// The corner shapes a renderer draws, its `zui_corner_shapes`. It always
/// holds `round`, which every other shape is drawn as where it is missing.
///
/// ```zig
/// pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
/// ```
pub const CornerShapeSet = std.EnumSet(CornerShape);

/// Corners concentric with the parts they nest in or around. With `lead`
/// `.parent`, each takes the radius of the nearest ancestor painted at
/// rest less its inset, by the shape's `radiusPerGap`, never less than
/// `minimum`; with no such ancestor, each takes `minimum`. With
/// `.children`, each takes the radius of the child painted at rest and
/// laid against the padding at it, plus the gap, and `corner_radius`
/// where no child leads, held clear of every child. With `.itself`, the
/// corners are `corner_radius`.
///
/// An element that paints a fill or an outline only in some state, such as
/// while hovered, declares `painted_at_rest = false` in every state. A
/// frame cannot tell such a fill from one that is always there, so without
/// the declaration the corners around it move while it is painted.
///
/// ```zig
/// ui.open(.{ .id = .of("card"), .decoration = .{ .background = .rgb(0x202830), .corner_radius = .all(16) }, .layout = .{ .padding = .all(6) } });
/// defer ui.close();
/// ui.box(.{ .id = .of("thumbnail"), .decoration = .{ .background = .rgb(0x405060), .nested_corners = .{ .minimum = 2 } } }); // radius 10
///
/// ui.open(.{ .id = .of("menu"), .decoration = .{ .background = .rgb(0x202830), .corner_radius = .all(16), .nested_corners = .{ .lead = .children } }, .layout = .{ .padding = .all(4), .direction = .top_to_bottom } });
/// defer ui.close();
/// ui.box(.{ .id = .of("item"), .decoration = .{ .background = .rgb(0x405060), .corner_radius = .all(8) }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(32) } } }); // the menu's top corners: 12
///
/// ui.box(.{ .id = id, .decoration = .{ .background = if (ui.hovered(id)) .rgb(0x405060) else null, .corner_radius = .all(8), .nested_corners = .{ .lead = .itself, .painted_at_rest = false } } }); // hovering it leaves the menu's corners at 16
/// ```
pub const NestedCorners = struct {
    /// The least radius any corner takes while following its parent; 0
    /// leaves square the corners that do not follow the ancestor's.
    minimum: f32 = 0,
    /// `.itself` for an element that keeps its own `corner_radius` and
    /// only declares `painted_at_rest`.
    lead: Lead = .parent,
    /// False has the corners around and within the element pass it over in
    /// every state, so they hold still. True for an element that paints
    /// nothing now has no effect.
    painted_at_rest: bool = true,

    /// Which side of the element sets its corners.
    pub const Lead = enum { parent, children, itself };
};

/// A field's coercion cannot raise a `@compileError`, so the type's name is
/// the message Zig's error quotes.
const @"zui: Decoration.nested_corners needs Config.features.nested_corners = true" = enum { off };
const NestedCornersOff = @"zui: Decoration.nested_corners needs Config.features.nested_corners = true";

pub const Rect = struct {
    x: f32 = 0,
    y: f32 = 0,
    width: f32 = 0,
    height: f32 = 0,

    pub fn contains(self: Rect, point: [2]f32) bool {
        return point[0] >= self.x and point[0] < self.x + self.width and
            point[1] >= self.y and point[1] < self.y + self.height;
    }

    /// The overlap of two rectangles; empty (zero-sized) when they do not meet.
    pub fn intersect(self: Rect, other: Rect) Rect {
        const left = larger(self.x, other.x);
        const top = larger(self.y, other.y);
        const right = smaller(self.x + self.width, other.x + other.width);
        const bottom = smaller(self.y + self.height, other.y + other.height);
        return .{ .x = left, .y = top, .width = larger(0, right - left), .height = larger(0, bottom - top) };
    }

    pub fn isEmpty(self: Rect) bool {
        return self.width <= 0 or self.height <= 0;
    }

    /// At least `least` wide and tall, grown evenly about its middle.
    pub fn grownTo(self: Rect, least: [2]f32) Rect {
        const width = larger(self.width, least[0]);
        const height = larger(self.height, least[1]);
        return .{ .x = self.x - (width - self.width) / 2, .y = self.y - (height - self.height) / 2, .width = width, .height = height };
    }

    /// The square of the distance from `point` to its nearest edge; 0 inside.
    pub fn distanceSquaredTo(self: Rect, point: [2]f32) f32 {
        const dx = larger(larger(self.x - point[0], point[0] - (self.x + self.width)), 0);
        const dy = larger(larger(self.y - point[1], point[1] - (self.y + self.height)), 0);
        return dx * dx + dy * dy;
    }
};

/// Drawn over the element's children, after its subtree.
pub const Border = BorderWith(Color);

/// `Border` in a context's own color type, `Ui.Border`.
pub fn BorderWith(comptime ColorType: type) type {
    return struct {
        color: ColorType,
        /// All zero: no outline, so a border can draw only its dividers.
        widths: Edges = .zero,
        /// The width of a divider between each two adjacent children in the
        /// flow, centered in the gap between them and spanning the element
        /// inside its `widths`. Dividers scroll and clip with the children.
        ///
        /// ```zig
        /// ui.open(.{
        ///     .layout = .{ .direction = .top_to_bottom, .child_gap = 9 },
        ///     .decoration = .{ .border = .{ .color = .rgb(0x2c2c38), .between_children = 1 } },
        /// });
        /// ```
        between_children: f32 = 0,
        /// Above zero, draws the outline outside the element, this far from
        /// its edge, with radii grown to stay concentric. Below zero, insets
        /// it. It takes no space and does not change hit testing. The
        /// element's clips, its own included, cut it off.
        ///
        /// ```zig
        /// .decoration = .{ .background = accent, .corner_radius = .all(6), .border = .{ .color = focus, .widths = .all(2), .offset = 2 } },
        /// ```
        offset: f32 = 0,
    };
}

/// How an element's size along one axis is decided: `.width = .grow`,
/// `.height = .fixed(48)`.
pub const Sizing = struct {
    rule: Rule = .fit,
    /// fixed: the size. percent: the fraction of the parent's content box (0..1). grow, grow_from_min: the weight.
    /// aspect_ratio: width / height. fit: a preferred size, 0 for none.
    amount: f32 = 0,
    min: f32 = 0,
    max: f32 = std.math.inf(f32),

    // Four bytes, so `Sizing` has no padding: a separate grow-basis field
    // cost 3.8% more instructions, and an aspect field 6.6%.
    pub const Rule = enum(u32) {
        fit,
        /// Starts from the content's size and adds a share of the free space
        /// by weight, as CSS `flex: auto`: two `.grow` siblings holding "a"
        /// and "abcdefghijklmnop" in 300 come out 90 and 210.
        grow,
        /// Starts from `min`, a zero basis, and shares the content box by
        /// weight, as CSS `flex: 1`, never narrower than the content's
        /// minimum: the same two siblings come out 150 and 150.
        grow_from_min,
        /// A height derived from the settled width, `width / amount`,
        /// within `min` and `max`. Children do not stretch it; they
        /// overflow. A width cannot follow the height, so on a width, or
        /// with a ratio that is not positive, it takes its content's size.
        aspect_ratio,
        fixed,
        percent,

        pub fn grows(self: Rule) bool {
            return self == .grow or self == .grow_from_min;
        }
    };

    pub const fit: Sizing = .{};
    pub const grow: Sizing = .{ .rule = .grow, .amount = 1 };
    /// Columns or rows of one size, whatever their content.
    pub const grow_equal: Sizing = .{ .rule = .grow_from_min, .amount = 1 };

    pub fn fixed(size: f32) Sizing {
        return .{ .rule = .fixed, .amount = size, .min = size, .max = size };
    }

    pub fn percent(fraction: f32) Sizing {
        return .{ .rule = .percent, .amount = fraction };
    }

    /// A weight of 2 takes twice the free space of a `.grow` sibling.
    pub fn growWeighted(weight: f32) Sizing {
        return .{ .rule = .grow, .amount = weight };
    }

    pub fn fitBetween(min: f32, max: f32) Sizing {
        return .{ .rule = .fit, .min = min, .max = max };
    }

    /// For a width: fits its content, but is at least `preferred` while the room allows,
    /// shrinking from it toward the content's minimum when the room runs
    /// out, as CSS `flex-basis`.
    pub fn fitPreferring(preferred: f32) Sizing {
        return .{ .rule = .fit, .amount = preferred };
    }

    /// For a height: `.height = .aspectRatio(16.0 / 9.0)` is a 16:9 box at
    /// whatever width its own rule gives it.
    pub fn aspectRatio(width_over_height: f32) Sizing {
        return .{ .rule = .aspect_ratio, .amount = width_over_height };
    }
};

/// How an element's own width and a track's meet, for `ui.shareWidth`. A
/// width that is fixed or a share stays the element's own.
pub const TrackWidth = enum(u8) {
    /// As wide as the track's widest member, within its own `min` and `max`.
    shared,
    /// Keeps its own width, and the others are at least as wide.
    own,
    /// Keeps its own width, and the others pay it no attention.
    own_uncounted,
};

pub const Sizing2 = struct {
    width: Sizing = .fit,
    height: Sizing = .fit,

    pub const grow_both: Sizing2 = .{ .width = .grow, .height = .grow };

    pub fn axis(self: Sizing2, which: Axis) Sizing {
        return if (which == .x) self.width else self.height;
    }
};

/// How an element's children flow. A row starts at the left, or the right
/// in a mirrored element. `right_to_left` mirrors the element for its own
/// children alone.
pub const Direction = enum(u8) {
    left_to_right,
    top_to_bottom,
    right_to_left,

    pub fn axis(self: Direction) Axis {
        return if (self == .top_to_bottom) .y else .x;
    }
};

/// Whether an element and its subtree lay out right to left. One byte: a
/// `?bool` would grow `Layout` by four.
pub const Mirrored = enum(u8) {
    /// As the parent is; the root follows the environment's `direction`.
    inherit,
    yes,
    no,
};

pub const Alignment = enum(u8) {
    start,
    center,
    end,

    /// The fraction of the free space placed before the content.
    pub fn fraction(self: Alignment) f32 {
        return switch (self) {
            .start => 0,
            .center => 0.5,
            .end => 1,
        };
    }

    pub fn opposite(self: Alignment) Alignment {
        return switch (self) {
            .start => .end,
            .center => .center,
            .end => .start,
        };
    }
};

pub const Alignment2 = struct {
    x: Alignment = .start,
    y: Alignment = .start,

    pub fn axis(self: Alignment2, which: Axis) Alignment {
        return if (which == .x) self.x else self.y;
    }
};

pub const Layout = struct {
    direction: Direction = .left_to_right,
    sizing: Sizing2 = .{},
    /// `left` is the start side, so a mirrored element puts it on the right.
    padding: Edges = .{},
    child_gap: f32 = 0,
    /// `x = .start` is the left, or the right in a mirrored element.
    child_alignment: Alignment2 = .{},
    /// Overrides the parent's for the whole subtree. A phone number in an
    /// Arabic form stays left to right:
    ///
    /// ```zig
    /// ui.open(.{ .layout = .{ .mirrored = .no } });
    /// ```
    mirrored: Mirrored = .inherit,
};

/// A byte, not two bits: LLVM cannot fold an element's default `clip` from
/// a two-bit field.
pub const Axes = enum(u8) {
    none,
    horizontal,
    vertical,
    both,

    pub fn includes(self: Axes, axis: Axis) bool {
        return self == .both or self == if (axis == .x) Axes.horizontal else Axes.vertical;
    }
};

/// A linear gradient across an element, interpolated in OKLab, reaching
/// `from` and `to` at the farthest corners. Physical: a mirrored element
/// keeps its angle.
///
/// ```zig
/// .effects = &.{ .gradient = .{ .from = .rgb(0x3a1c71), .to = .rgb(0xffaf7b), .angle = std.math.pi / 2 } },
/// ```
pub const Gradient = GradientWith(Color);

/// `Gradient` in a context's own color type, `Ui.Gradient`.
pub fn GradientWith(comptime ColorType: type) type {
    return struct {
        const Self = @This();

        from: ColorType,
        to: ColorType,
        /// Radians clockwise from left to right: 0 runs from the left edge to
        /// the right, pi / 2 from the top to the bottom.
        angle: f32 = 0,

        /// How far along the gradient `point` lies: 0 takes `from`, 1 takes `to`.
        pub fn amountAt(self: Self, bounds: Rect, point: [2]f32) f32 {
            const along: [2]f32 = .{ @cos(self.angle), @sin(self.angle) };
            const length = @abs(bounds.width * along[0]) + @abs(bounds.height * along[1]);
            if (length == 0) return 0.5;
            const from_center: [2]f32 = .{ point[0] - (bounds.x + bounds.width / 2), point[1] - (bounds.y + bounds.height / 2) };
            return std.math.clamp((from_center[0] * along[0] + from_center[1] * along[1]) / length + 0.5, 0, 1);
        }

        pub fn colorAt(self: Self, bounds: Rect, point: [2]f32) ColorType {
            return self.from.mixOklab(self.to, self.amountAt(bounds, point));
        }

        /// The gradient's average over its element: its middle, at any angle.
        pub fn meanColor(self: Self) ColorType {
            return self.from.mixOklab(self.to, 0.5);
        }
    };
}

/// A shadow cast beneath an element in the shape of its rounded box, or
/// with no offset, a glow around it. In layout units.
///
/// ```zig
/// .effects = &.{ .shadow = .{ .color = .rgba(0x00000060), .offset = .{ 0, 4 }, .blur = 12 } },
/// .effects = &.{ .shadow = .glow(.rgba(0x4080ff80), 16) },
/// ```
pub const Shadow = ShadowWith(Color);

/// `Shadow` in a context's own color type, `Ui.Shadow`.
pub fn ShadowWith(comptime ColorType: type) type {
    return struct {
        const Self = @This();

        color: ColorType,
        /// Right and down from the element.
        offset: [2]f32 = .{ 0, 0 },
        /// How far the edge fades, outward from where it would end unblurred.
        blur: f32 = 0,
        /// How far the shape grows on every side before it is blurred.
        spread: f32 = 0,

        pub fn glow(color: ColorType, radius: f32) Self {
            return .{ .color = color, .blur = radius };
        }

        /// Everything the shadow may paint, for an element at `bounds`.
        pub fn paintedBounds(self: Self, bounds: Rect) Rect {
            const reach = larger(0, self.spread + self.blur);
            return .{
                .x = bounds.x + self.offset[0] - reach,
                .y = bounds.y + self.offset[1] - reach,
                .width = bounds.width + 2 * reach,
                .height = bounds.height + 2 * reach,
            };
        }
    };
}

/// Frosted glass: what zui drew beneath an element, blurred within its
/// rounded box, then `tint` over it. A renderer that does not blur draws
/// the tint alone, so a tint that reads well unblurred is the safe choice.
///
/// ```zig
/// .effects = &.{ .backdrop_blur = .{ .radius = 12, .tint = .rgba(0xffffff40) } },
/// ```
pub const BackdropBlur = BackdropBlurWith(Color);

/// `BackdropBlur` in a context's own color type, `Ui.BackdropBlur`.
pub fn BackdropBlurWith(comptime ColorType: type) type {
    return struct {
        /// The blur's standard deviation in layout units, as CSS's `blur()`
        /// takes it. Only what lies within the element is sampled, its edges
        /// extended, so nothing outside it bleeds in.
        radius: f32,
        tint: ColorType,
    };
}

/// A map of the plane that keeps straight lines straight: `point` goes to
/// `x_axis * point[0] + y_axis * point[1] + offset`.
pub const Affine = struct {
    x_axis: [2]f32 = .{ 1, 0 },
    y_axis: [2]f32 = .{ 0, 1 },
    offset: [2]f32 = .{ 0, 0 },

    pub const identity: Affine = .{};

    pub fn apply(self: Affine, point: [2]f32) [2]f32 {
        const moved = self.applyLinear(point);
        return .{ moved[0] + self.offset[0], moved[1] + self.offset[1] };
    }

    fn applyLinear(self: Affine, vector: [2]f32) [2]f32 {
        return .{
            self.x_axis[0] * vector[0] + self.y_axis[0] * vector[1],
            self.x_axis[1] * vector[0] + self.y_axis[1] * vector[1],
        };
    }

    /// `first`, then `self`.
    pub fn after(self: Affine, first: Affine) Affine {
        return .{ .x_axis = self.applyLinear(first.x_axis), .y_axis = self.applyLinear(first.y_axis), .offset = self.apply(first.offset) };
    }

    /// Null when the map flattens the plane onto a line or a point, as a
    /// scale of 0 does.
    pub fn inverse(self: Affine) ?Affine {
        const determinant = self.x_axis[0] * self.y_axis[1] - self.y_axis[0] * self.x_axis[1];
        if (determinant == 0 or !std.math.isFinite(determinant)) return null;
        const linear: Affine = .{
            .x_axis = .{ self.y_axis[1] / determinant, -self.x_axis[1] / determinant },
            .y_axis = .{ -self.y_axis[0] / determinant, self.x_axis[0] / determinant },
        };
        const moved_offset = linear.applyLinear(self.offset);
        return .{ .x_axis = linear.x_axis, .y_axis = linear.y_axis, .offset = .{ -moved_offset[0], -moved_offset[1] } };
    }

    /// The smallest rectangle holding all of `rect` once mapped.
    pub fn boundsOf(self: Affine, rect: Rect) Rect {
        const corners = [_][2]f32{
            self.apply(.{ rect.x, rect.y }),
            self.apply(.{ rect.x + rect.width, rect.y }),
            self.apply(.{ rect.x, rect.y + rect.height }),
            self.apply(.{ rect.x + rect.width, rect.y + rect.height }),
        };
        var low = corners[0];
        var high = corners[0];
        for (corners[1..]) |corner| for (0..2) |axis| {
            low[axis] = smaller(low[axis], corner[axis]);
            high[axis] = larger(high[axis], corner[axis]);
        };
        return .{ .x = low[0], .y = low[1], .width = high[0] - low[0], .height = high[1] - low[1] };
    }
};

/// Moves, scales and rotates an element and its subtree as painted, leaving
/// layout alone. A pointer hits it where it is drawn. A renderer without
/// `.transform` draws and hit-tests it untransformed.
///
/// ```zig
/// .effects = &.{ .transform = .{ .rotation = std.math.pi / 12.0 } },
/// .effects = &.{ .transform = .{ .scale = @splat(0.9 + 0.1 * app.dialog_shown), .origin = .{ 0.5, 0 } } },
/// ```
///
/// A floating element clips to its box as laid out, before its transform.
pub const Transform = struct {
    /// In layout units, right and down.
    translation: [2]f32 = .{ 0, 0 },
    scale: [2]f32 = .{ 1, 1 },
    /// Radians clockwise, as a gradient's angle is.
    rotation: f32 = 0,
    /// A fraction of the element's box: `.{ 0.5, 0.5 }` is its center and
    /// `.{ 0, 0 }` its top-left corner.
    origin: [2]f32 = .{ 0.5, 0.5 },

    /// From the element laid out at `bounds` to where it is painted:
    /// scaled, then rotated, about the origin, then translated.
    pub fn affine(self: Transform, bounds: Rect) Affine {
        const cosine = @cos(self.rotation);
        const sine = @sin(self.rotation);
        const pivot: [2]f32 = .{ bounds.x + self.origin[0] * bounds.width, bounds.y + self.origin[1] * bounds.height };
        const turned: Affine = .{
            .x_axis = .{ cosine * self.scale[0], sine * self.scale[0] },
            .y_axis = .{ -sine * self.scale[1], cosine * self.scale[1] },
        };
        const turned_pivot = turned.applyLinear(pivot);
        return .{
            .x_axis = turned.x_axis,
            .y_axis = turned.y_axis,
            .offset = .{ pivot[0] + self.translation[0] - turned_pivot[0], pivot[1] + self.translation[1] - turned_pivot[1] },
        };
    }
};

/// Background, border, corner radius and shape: what an element draws
/// behind and around its children.
pub const Decoration = DecorationWith(Color, void, false);

/// The darkest and the lightest color that something the audit cannot see
/// into, an image, a content stream or a material, shows under text.
///
/// ```zig
/// ui.stream(.{ .handle = camera, .stands_for = .{ .darkest = .rgb(0x101820), .lightest = .rgb(0xd0d8e0) } }, .{ .id = .of("camera") });
/// ```
pub fn ColorRangeWith(comptime ColorType: type) type {
    return struct {
        darkest: ColorType,
        lightest: ColorType,

        /// A range of one color, for something that shows only that.
        pub fn only(color: ColorType) @This() {
            return .{ .darkest = color, .lightest = color };
        }
    };
}

pub const ColorRange = ColorRangeWith(Color);

/// `Decoration` in a context's color type, with `material` when
/// `MaterialHandle` is not `void` and `nested_corners` when that feature is
/// on: `Ui.Decoration`.
///
/// ```zig
/// ui.open(.{ .decoration = .{ .background = .rgb(0x202830), .material = .frosted_glass, .corner_radius = .all(8) } });
/// ```
pub fn DecorationWith(comptime ColorType: type, comptime MaterialHandle: type, comptime has_nested_corners: bool) type {
    return struct {
        background: ?ColorType = null,
        border: ?BorderWith(ColorType) = null,
        /// Each at most half the shorter side, however large declared.
        corner_radius: CornerRadius = .zero,
        /// Drawn as `round` by a renderer whose `zui_corner_shapes` lacks it.
        corner_shape: CornerShape = .round,
        /// Replaces `corner_radius` with corners concentric with the
        /// nearest decorated ancestor's, or keeps it as the target for
        /// corners concentric around the children.
        nested_corners: if (has_nested_corners) ?NestedCorners else NestedCornersOff = if (has_nested_corners) null else .off,
        /// Drawn over the bounds, in the corners, by a renderer that
        /// declares `.material`. Any other draws `background` instead, so
        /// the background is the material's fallback.
        material: if (MaterialHandle == void) void else ?MaterialHandle = if (MaterialHandle == void) {} else null,
        /// What the audit measures text over the material against; without
        /// it, that text is listed as unmeasured.
        material_stands_for: if (MaterialHandle == void) void else ?ColorRangeWith(ColorType) = if (MaterialHandle == void) {} else null,

        const has_material = MaterialHandle != void;

        pub inline fn materialOf(self: *const @This()) ?MaterialHandle {
            return if (comptime has_material) self.material else null;
        }

        /// Null in a context without `features.nested_corners`.
        pub inline fn nestedCornersOf(self: *const @This()) ?NestedCorners {
            return if (comptime has_nested_corners) self.nested_corners else null;
        }

        /// Without `nested_corners` to say so, a border drawn outside the
        /// element with nothing inside it is taken for a focus ring.
        pub inline fn paintedAtRest(self: *const @This()) bool {
            if (self.nestedCornersOf()) |nested| return nested.painted_at_rest;
            if (self.background != null or self.materialOf() != null) return true;
            const border = self.border orelse return true;
            return !(border.offset > 0);
        }
    };
}

/// The optional effects an element draws, from the bottom: shadow, backdrop
/// blur, background, gradient, all moved by its transform. An element
/// points at them, so none costs nothing.
///
/// ```zig
/// const card_effects: zui.Effects = .{ .shadow = .{ .color = .rgba(0x00000060), .offset = .{ 0, 4 }, .blur = 12 } };
///
/// ui.box(.{ .style = styles.card, .effects = &card_effects });
/// ```
pub const Effects = EffectsWith(Color);

/// `Effects` in a context's own color type, `Ui.Effects`.
pub fn EffectsWith(comptime ColorType: type) type {
    return struct {
        /// Painted over the background, so a translucent gradient tints it.
        gradient: ?GradientWith(ColorType) = null,
        shadow: ?ShadowWith(ColorType) = null,
        /// Painted under the background, so only a translucent one shows it.
        backdrop_blur: ?BackdropBlurWith(ColorType) = null,
        /// Applies to the element's children and other effects too.
        transform: ?Transform = null,
    };
}

/// An element's layout and decoration together, made once at comptime with
/// `zui.static` and referenced by every element that uses it.
pub const Style = StyleWith(Decoration);

/// `Style` with a context's own decoration, `Ui.Style`; it is `Style`
/// unless the context has a `MaterialHandle`.
pub fn StyleWith(comptime ContextDecoration: type) type {
    return struct {
        layout: Layout = .{},
        decoration: ContextDecoration = .{},
    };
}

/// A value in read-only memory for the life of the program, which an
/// element references instead of copying. Only `zui.static` makes one, at
/// comptime, so it is safe under any number of frames in flight.
pub fn Static(comptime T: type) type {
    return struct {
        value: *const T,
    };
}

/// ```zig
/// const toolbar_style = zui.static(zui.Style{
///     .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(40) }, .padding = .all(4) },
///     .decoration = .{ .background = .rgb(0x202020) },
/// });
/// ui.open(.{ .id = .of("toolbar"), .style = toolbar_style });
/// ```
pub fn static(comptime value: anytype) Static(@TypeOf(value)) {
    const Holder = struct {
        const held = value;
    };
    return .{ .value = &Holder.held };
}

/// Which axes of an element scroll. Scrolling also clips those axes, and
/// needs an explicit id, because the offset lives in the state table.
pub const Scroll = struct {
    horizontal: bool = false,
    vertical: bool = true,

    pub const both: Scroll = .{ .horizontal = true, .vertical = true };
};

pub const AnchorPoint = enum(u4) {
    top_left,
    top_center,
    top_right,
    center_left,
    center,
    center_right,
    bottom_left,
    bottom_center,
    bottom_right,

    /// The point at one alignment across and another down.
    pub fn of(alignments: [2]Alignment) AnchorPoint {
        return @enumFromInt(@intFromEnum(alignments[0]) + 3 * @intFromEnum(alignments[1]));
    }

    /// The point's position within a box, as fractions of its width and height.
    pub fn fractions(self: AnchorPoint) [2]f32 {
        const index = @intFromEnum(self);
        return .{ @as(f32, @floatFromInt(index % 3)) / 2, @as(f32, @floatFromInt(index / 3)) / 2 };
    }
};

pub const AttachTo = union(enum) {
    /// The element's parent in the tree.
    parent,
    /// The viewport.
    root,
    /// Another element, declared before or after this one but not inside
    /// it; one declared after is placed once the rest of the frame is. An
    /// id no element has, or one inside this element, falls back to the
    /// parent.
    element: Id,
};

/// What cuts off a floating element and its subtree.
pub const FloatingClip = enum(u8) {
    /// Only the viewport: it escapes every ancestor's clip, as a menu
    /// that opens past the edge of a scrolled list should.
    none,
    /// Whatever cuts off its target's children: the viewport for `.root`,
    /// and otherwise the target's own clip within its ancestors', so a
    /// badge on a row scrolls out of sight with the row.
    target,
};

/// Which stacking context a floating element is ordered in.
pub const Stack = enum(u8) {
    /// The nearest one around it, so a part floating inside a dialog
    /// paints above the dialog with a `z` of its own.
    context,
    /// The root's, as a scrim, a dialog, a toast or a tooltip that must
    /// paint above everything is, wherever it is declared.
    frame,
};

/// A side of a box in the reading direction: `leading` is where a line
/// starts, the right one right to left.
pub const Side = enum(u8) {
    below,
    above,
    leading,
    trailing,

    pub fn opposite(self: Side) Side {
        return switch (self) {
            .below => .above,
            .above => .below,
            .leading => .trailing,
            .trailing => .leading,
        };
    }
};

/// The sides of its target a floating element may take, in the order it
/// tries them.
///
/// ```zig
/// .sides = .around(.below), // below, above, trailing, leading
/// .sides = .of(&.{ .above, .below }), // never beside it
/// ```
pub const Sides = struct {
    order: [most]Side,
    count: u8,

    pub const most = @typeInfo(Side).@"enum".fields.len;

    /// These sides alone, each once.
    pub fn of(comptime sides: []const Side) Sides {
        const order = comptime order: {
            if (sides.len == 0) @compileError("zui: Sides.of() needs at least one side");
            var order: [most]Side = @splat(sides[0]);
            for (sides, 0..) |side, index| {
                if (std.mem.indexOfScalar(Side, sides[0..index], side) != null) @compileError("zui: Sides.of() takes each side once, got ." ++ @tagName(side) ++ " twice");
                order[index] = side;
            }
            break :order order;
        };
        return .{ .order = order, .count = sides.len };
    }

    /// `first`, its opposite, then the two across it: trailing before
    /// leading, and below before above.
    pub fn around(first: Side) Sides {
        const across: [2]Side = switch (first) {
            .below, .above => .{ .trailing, .leading },
            .leading, .trailing => .{ .below, .above },
        };
        return .{ .order = .{ first, first.opposite(), across[0], across[1] }, .count = most };
    }

    pub fn slice(self: *const Sides) []const Side {
        return self.order[0..self.count];
    }
};

/// Places a floating element on whichever side of its target the layout
/// finds room for it in the viewport, in the frame it is first declared.
///
/// It takes the first of `sides` with room for it whose length along the
/// viewport it fits, else the first with room, else the one it runs over
/// least. It then lines up with its target by `alignment`, or by the
/// opposite edges where only those keep it whole.
///
/// ```zig
/// ui.open(.{ .id = list, .floating = .{ .attach_to = .{ .element = field }, .beside = .{ .gap = 4, .margin = 8 } } });
///
/// // A context menu at the pointer.
/// ui.open(.{ .id = menu, .floating = .{ .attach_to = .root, .beside = .{ .sides = .of(&.{ .below, .above }), .at = app.menu_point, .margin = 8 } } });
/// ```
pub const Beside = struct {
    sides: Sides = .around(.below),
    /// Along the side it takes; beside its target, `start` is the top.
    alignment: Alignment = .start,
    /// Between it and its target.
    gap: f32 = 0,
    /// Kept between it and the viewport's edges.
    margin: f32 = 0,
    /// Moves it onto the viewport where it would still leave it. One longer
    /// than the viewport keeps its top and its leading edge in view.
    slide: bool = true,
    /// A point right and down from the target's top-left corner that stands
    /// for the target, as the pointer does for a context menu. At a point it
    /// also runs the other way where neither way has room but that has more.
    at: ?[2]f32 = null,
    /// How far short of its place it is drawn, toward its target: what is
    /// left of its entrance.
    short_by: f32 = 0,
    /// Its transform's origin becomes the point of it that meets its target,
    /// so it grows from the side it took.
    grows_from_target: bool = false,
};

/// An element placed against another box, outside its parent's flow. It
/// takes no space and starts a stacking context, painted by `z`: above for
/// positive, beneath for negative, in order at 0. It escapes clips unless
/// `clip` is `.target`.
pub const Floating = struct {
    attach_to: AttachTo = .parent,
    /// The point of the floating element that is placed...
    anchor: AnchorPoint = .top_left,
    /// ...on this point of the box it attaches to.
    attach_point: AnchorPoint = .top_left,
    offset: [2]f32 = .{ 0, 0 },
    /// Lets the layout choose `anchor`, `attach_point` and `offset`, which
    /// are ignored as declared and hold its choice in the finished frame.
    beside: ?Beside = null,
    z: i16 = 1,
    /// False lets the pointer through to whatever lies beneath, as a
    /// tooltip should; interactive elements inside it still take it.
    capture: bool = true,
    clip: FloatingClip = .none,
    stack: Stack = .context,
};

pub const TextWrap = enum(u8) {
    /// Break between words to fit the element's width, and at newlines.
    words,
    /// Break only at newlines.
    newlines,
    /// Never break; the text is one line.
    none,
    /// One line, as `none`, but able to narrow to an ellipsis: given less
    /// room than its width, the text is cut at a character boundary and
    /// ends in "…".
    ellipsis,
};

/// What the text contract is asked to measure. `size` already includes the
/// frame's zoom.
pub fn MeasureKey(comptime FontId: type) type {
    return struct {
        font: FontId,
        size: f32,
        letter_spacing: f32,
    };
}

/// Where a decoration's line runs: under the text or through it.
pub const TextDecorationLine = enum(u8) { none, underline, strike };

pub const TextDecoration = TextDecorationWith(Color);

/// A line under or through each line of a text, from its first glyph to the
/// last before its trailing spaces.
///
/// ```zig
/// ui.text("Terms of carriage", .{ .decoration = .underline });
/// ui.text("Terns", .{ .decoration = .{ .line = .underline, .color = red, .thickness = 2 } });
/// ```
pub fn TextDecorationWith(comptime ColorType: type) type {
    return struct {
        const Self = @This();

        line: TextDecorationLine = .none,
        /// Null means the text's color.
        color: ?ColorType = null,
        /// Layout units. 0 means the font's own, and what is drawn is at
        /// least a device pixel.
        thickness: f32 = 0,
        /// An underline leaves gaps around the letters that cross it, where
        /// the font system tells their ink. A strike has none.
        skips_ink: bool = true,

        pub const none: Self = .{};
        pub const underline: Self = .{ .line = .underline };
        pub const strike: Self = .{ .line = .strike };
    };
}

pub fn TextStyle(comptime FontId: type) type {
    return TextStyleWith(FontId, Color);
}

/// `TextStyle` in a context's own color type, `Ui.TextStyle`.
pub fn TextStyleWith(comptime FontId: type, comptime ColorType: type) type {
    return struct {
        font: FontId = std.mem.zeroes(FontId),
        /// Layout units, not points.
        size: f32 = 16,
        /// Layout units added after each glyph, including the last.
        letter_spacing: f32 = 0,
        /// 0 means the height the text contract measures for the font.
        line_height: f32 = 0,
        color: ColorType = .black,
        wrap: TextWrap = .words,
        alignment: Alignment = .start,
        decoration: TextDecorationWith(ColorType) = .none,

        pub fn withoutDecoration(self: @This()) UndecoratedTextStyleWith(FontId, ColorType) {
            var kept: UndecoratedTextStyleWith(FontId, ColorType) = undefined;
            inline for (@typeInfo(@TypeOf(kept)).@"struct".fields) |field| @field(kept, field.name) = @field(self, field.name);
            return kept;
        }
    };
}

/// A text's style in the records every text pays for. The few texts that are
/// decorated keep their decoration in `Frame.textDecorations()`.
pub fn UndecoratedTextStyleWith(comptime FontId: type, comptime ColorType: type) type {
    return struct {
        font: FontId = std.mem.zeroes(FontId),
        size: f32 = 16,
        letter_spacing: f32 = 0,
        line_height: f32 = 0,
        color: ColorType = .black,
        wrap: TextWrap = .words,
        alignment: Alignment = .start,

        pub fn withDecoration(self: @This(), decoration: TextDecorationWith(ColorType)) TextStyleWith(FontId, ColorType) {
            var decorated: TextStyleWith(FontId, ColorType) = .{ .decoration = decoration };
            inline for (@typeInfo(@This()).@"struct".fields) |field| @field(decorated, field.name) = @field(self, field.name);
            return decorated;
        }
    };
}

test "Color helpers" {
    try std.testing.expectEqual(Color{ .r = 0x33, .g = 0x66, .b = 0xff }, Color.rgb(0x3366ff));
    try std.testing.expectEqual(Color{ .r = 0x33, .g = 0x66, .b = 0xff, .a = 0x80 }, Color.rgba(0x3366ff80));
    try std.testing.expectEqual(Color{ .r = 128, .g = 128, .b = 128 }, Color.black.mix(.white, 0.5));
}

test "Rect intersection and containment" {
    const rect: Rect = .{ .x = 0, .y = 0, .width = 10, .height = 10 };
    try std.testing.expectEqual(Rect{ .x = 5, .y = 5, .width = 5, .height = 5 }, rect.intersect(.{ .x = 5, .y = 5, .width = 20, .height = 20 }));
    try std.testing.expect(rect.intersect(.{ .x = 20, .y = 0, .width = 5, .height = 5 }).isEmpty());
    try std.testing.expect(rect.contains(.{ 0, 9.5 }));
    try std.testing.expect(!rect.contains(.{ 10, 5 }));
}

test "anchor points" {
    try std.testing.expectEqual([2]f32{ 0, 0 }, AnchorPoint.top_left.fractions());
    try std.testing.expectEqual([2]f32{ 0.5, 0.5 }, AnchorPoint.center.fractions());
    try std.testing.expectEqual([2]f32{ 1, 1 }, AnchorPoint.bottom_right.fractions());
    try std.testing.expectEqual([2]f32{ 0.5, 1 }, AnchorPoint.bottom_center.fractions());
}

test "Sizing decl literals" {
    const sizing: Sizing2 = .{ .width = .grow, .height = .fixed(48) };
    try std.testing.expectEqual(Sizing.Rule.grow, sizing.width.rule);
    try std.testing.expectEqual(@as(f32, 48), sizing.axis(.y).amount);
    try std.testing.expectEqual(Sizing.Rule.grow_from_min, (Sizing2{ .width = .grow_equal }).width.rule);
    try std.testing.expectEqual(Sizing{ .rule = .aspect_ratio, .amount = 2 }, (Sizing2{ .height = .aspectRatio(2) }).height);
}

test "Layout keeps its size with mirroring" {
    try std.testing.expectEqual(56, @sizeOf(Layout));
}

test "Sizing has no padding bytes" {
    try std.testing.expectEqual(3 * @sizeOf(f32) + @sizeOf(Sizing.Rule), @sizeOf(Sizing));
}
