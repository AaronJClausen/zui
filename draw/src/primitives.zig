const std = @import("std");
const zui = @import("zui");

pub const Kind = enum(u8) { rectangle, glyph, image, shadow, segment, fill };
pub const Fill = enum(u8) { solid, linear_gradient };

/// At offset 0 of every kind.
pub const Header = extern struct {
    kind: Kind,
    corner_shape: zui.CornerShape = .round,
    /// A rectangle's; `solid` in every other kind.
    fill: Fill = .solid,
    reserved: u8 = 0,
    /// Into the scene's clips; 0 is the whole target.
    clip: u16,
    /// Into the scene's transforms; 0 is none.
    transform: u16,
};

/// Left, top, right and bottom, in device pixels.
pub const Clip = [4]f32;

/// An affine map as `[6]f32` a, b, c, d, e, f, taking (x, y) to
/// (a·x + c·y + e, b·x + d·y + f).
pub const AffineMap = [6]f32;

/// One straight edge of a fill's outline in device pixels, x0, y0, x1,
/// y1, as the scene's edge table holds it.
pub const FillEdge = [4]f32;

/// How a segment ends at `from` or at `to`: a cap, where its line or one
/// of its dashes ends, or a joint with the piece before or after it.
pub const End = enum(u8) { butt, round, square, round_join, mitre_join, bevel_join };

/// `Header`'s layout, its bytes 1 and 2 a segment's ends.
pub const SegmentHeader = extern struct {
    kind: Kind = .segment,
    /// At `from`.
    start: End,
    /// At `to`.
    finish: End,
    reserved: u8 = 0,
    clip: u16,
    transform: u16,
};

/// `Header`'s layout, its byte 1 a band's fill rule. A band's edges are
/// on the device, so its transform is always 0.
pub const FillHeader = extern struct {
    kind: Kind = .fill,
    rule: zui.FillRule,
    reserved: [2]u8 = @splat(0),
    clip: u16,
    transform: u16 = 0,
};

/// From a primitive's own pixels to the device's, and back.
pub const Transform = extern struct {
    to_device: AffineMap,
    to_local: AffineMap,

    pub const identity: Transform = .{ .to_device = .{ 1, 0, 0, 1, 0, 0 }, .to_local = .{ 1, 0, 0, 1, 0, 0 } };

    pub fn apply(map: AffineMap, point: [2]f32) [2]f32 {
        return .{ map[0] * point[0] + map[2] * point[1] + map[4], map[1] * point[0] + map[3] * point[1] + map[5] };
    }
};

/// The six kinds of record a scene holds, and their union, with colors of
/// `Color`: `zui.Color` makes every record 64 bytes, `zui.ExtendedColor`
/// 72. Every byte a kind does not name is zero.
pub fn Primitives(comptime Color: type) type {
    comptime {
        if (Color != zui.Color and Color != zui.ExtendedColor) {
            @compileError("zui_draw: a primitive's color is zui.Color or zui.ExtendedColor, got " ++ @typeName(Color));
        }
    }
    return struct {
        const primitive_size: usize = if (Color == zui.Color) 64 else 72;
        pub const Rectangle = extern struct {
            header: Header,
            /// Left, top, right, bottom.
            bounds: [4]f32,
            /// Top left, top right, bottom right, bottom left.
            radii: [4]f32,
            edge: Edge,
            /// `solid`: the fill; `linear_gradient`: where it starts.
            first: Color,
            /// `solid`: the border; `linear_gradient`: where it ends.
            second: Color,

            pub const Edge = extern union {
                /// `solid`: left, top, right, bottom; zero for a fill alone.
                border_widths: [4]f32,
                /// `linear_gradient`: step_x, step_y, start, 0.
                gradient: [4]f32,
            };
        };

        pub const Glyph = extern struct {
            header: Header,
            /// The glyph's coverage: left, top, right, bottom.
            bounds: [4]f32,
            /// X, y, width and height, in texels of its atlas page.
            atlas: [4]u16,
            reserved: [24]u8 = @splat(0),
            color: Color,
            /// Into the scene's textures.
            page: u16,
            tail: [primitive_size - 58 - @sizeOf(Color)]u8 = @splat(0),
        };

        pub const Image = extern struct {
            header: Header,
            bounds: [4]f32,
            radii: [4]f32,
            /// Left, top, right, bottom, from 0 to 1 of the image.
            source: [4]f32,
            tint: Color,
            /// Into the scene's textures.
            texture: u16,
            tail: [primitive_size - 58 - @sizeOf(Color)]u8 = @splat(0),
        };

        pub const Shadow = extern struct {
            header: Header,
            /// The shape that casts it, moved and spread.
            bounds: [4]f32,
            radii: [4]f32,
            blur: f32,
            reserved: [12]u8 = @splat(0),
            color: Color,
            tail: [primitive_size - 56 - @sizeOf(Color)]u8 = @splat(0),
        };

        /// One straight piece of a stroke, which also covers its side of
        /// each joint with the pieces before and after it.
        pub const Segment = extern struct {
            header: SegmentHeader,
            /// Before, from, to, after, in its own pixels; `before` is zero
            /// when `start` is a cap, and `after` when `finish` is.
            points: [4][2]f32,
            /// At each of `points`, zero at one that is zero.
            half_widths: [4]f32,
            from_color: Color,
            to_color: Color,
        };

        /// A strip of a fill 8 device rows tall at most, which reads its
        /// edges from the scene's edge table.
        pub const FillBand = extern struct {
            header: FillHeader,
            /// On whole device pixels.
            bounds: [4]f32,
            /// Into the scene's edges.
            first_edge: u32,
            edge_count: u32,
            reserved: [24]u8 = @splat(0),
            color: Color,
            tail: [primitive_size - 56 - @sizeOf(Color)]u8 = @splat(0),
        };

        pub const Primitive = extern union {
            header: Header,
            rectangle: Rectangle,
            glyph: Glyph,
            image: Image,
            shadow: Shadow,
            segment: Segment,
            fill: FillBand,

            pub fn kind(primitive: *const Primitive) Kind {
                return primitive.header.kind;
            }
        };

        comptime {
            std.debug.assert(@sizeOf(Primitive) == primitive_size);
            for (std.meta.fields(Primitive)) |variant| {
                if (variant.type != Header) std.debug.assert(@sizeOf(variant.type) == primitive_size);
            }
            std.debug.assert(@alignOf(Primitive) == 4);
            for (.{ Rectangle, Glyph, Image, Shadow }) |Record| {
                std.debug.assert(@offsetOf(Record, "header") == 0);
                std.debug.assert(@offsetOf(Record, "bounds") == 8);
            }
            std.debug.assert(@offsetOf(Rectangle, "edge") == 40 and @offsetOf(Rectangle, "first") == 56 and @offsetOf(Rectangle, "second") == 56 + @sizeOf(Color));
            std.debug.assert(@offsetOf(Glyph, "atlas") == 24 and @offsetOf(Glyph, "color") == 56 and @offsetOf(Glyph, "page") == 56 + @sizeOf(Color));
            std.debug.assert(@offsetOf(Image, "source") == 40 and @offsetOf(Image, "tint") == 56 and @offsetOf(Image, "texture") == 56 + @sizeOf(Color));
            std.debug.assert(@offsetOf(Shadow, "blur") == 40 and @offsetOf(Shadow, "color") == 56);
            std.debug.assert(@sizeOf(SegmentHeader) == @sizeOf(Header) and @offsetOf(SegmentHeader, "clip") == @offsetOf(Header, "clip") and @offsetOf(SegmentHeader, "transform") == @offsetOf(Header, "transform"));
            std.debug.assert(@sizeOf(FillHeader) == @sizeOf(Header) and @offsetOf(FillHeader, "clip") == @offsetOf(Header, "clip") and @offsetOf(FillHeader, "transform") == @offsetOf(Header, "transform"));
            std.debug.assert(@offsetOf(Segment, "points") == 8 and @offsetOf(Segment, "half_widths") == 40 and @offsetOf(Segment, "from_color") == 56 and @offsetOf(Segment, "to_color") == 56 + @sizeOf(Color));
            std.debug.assert(@offsetOf(FillBand, "bounds") == 8 and @offsetOf(FillBand, "first_edge") == 24 and @offsetOf(FillBand, "edge_count") == 28 and @offsetOf(FillBand, "color") == 56);
        }
    };
}

test "a primitive is 64 bytes with zui.Color and 72 with zui.ExtendedColor" {
    try std.testing.expectEqual(64, @sizeOf(Primitives(zui.Color).Primitive));
    try std.testing.expectEqual(72, @sizeOf(Primitives(zui.ExtendedColor).Primitive));
    try std.testing.expectEqual(8, @sizeOf(Header));
}
