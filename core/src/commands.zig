const std = @import("std");
const style = @import("style.zig");
const paths = @import("paths.zig");
const streams = @import("streams.zig");

/// A command a renderer may declare in `zui_commands`. Emission lowers the
/// ones it does not declare to base commands, so it never sees them.
pub const OptionalCommand = enum {
    gradient,
    shadow,
    backdrop_blur,
    /// `transform_begin` and `transform_end`.
    transform,
    material,
    /// Only in a context with paths, `Config.limits.max_path_points` above 0.
    path,
};

/// `.initMany(&.{ .gradient, .shadow })`
pub const CommandSet = std.EnumSet(OptionalCommand);

/// The payload's `corner_shape`, or `round` for a payload that carries none.
///
/// ```zig
/// .rectangle => |rectangle| fillRectangle(bounds, rectangle.corner_radius, zui.cornerShapeOf(rectangle), rectangle.color),
/// ```
pub fn cornerShapeOf(payload: anytype) style.CornerShape {
    return if (@TypeOf(payload.corner_shape) == style.CornerShape) payload.corner_shape else .round;
}

pub const CommandOptions = struct {
    /// A `zui.UndecoratedTextStyleWith`.
    TextStyle: type,
    /// Counts the texts a frame can decorate.
    TextDecorationIndex: type = u16,
    /// `zui.Color`, or `zui.ExtendedColor` for a renderer that draws HDR.
    Color: type = style.Color,
    /// `void` leaves out the `image` command.
    ImageHandle: type = void,
    /// `void` leaves out the `custom` command.
    CustomData: type = void,
    MaterialHandle: type = void,
    commands: CommandSet = .initEmpty(),
    /// With more than `round`, every payload with corners carries a
    /// `corner_shape`.
    corner_shapes: style.CornerShapeSet = .initOne(.round),
    /// Lets `.path` in `commands` add the `path` variant.
    paths: bool = false,
    /// Adds the `stream` command.
    streams: bool = false,
};

pub fn RenderCommand(comptime options: CommandOptions) type {
    return struct {
        bounds: style.Rect,
        /// The element's id hash, or an internal hash for an element declared without an id.
        id: u64,
        z: i16 = 0,
        payload: Payload,

        /// The base commands, then `image` and `custom` when their payload
        /// types are set, then each optional command in `commands`, `path`
        /// only in a context with paths, so a renderer's exhaustive `switch`
        /// covers exactly what it draws.
        pub const Payload = GeneratedPayload: {
            const all = [_]struct { name: []const u8, type: type, present: bool }{
                .{ .name = "rectangle", .type = Rectangle, .present = true },
                .{ .name = "border", .type = Border, .present = true },
                .{ .name = "text", .type = Text, .present = true },
                .{ .name = "image", .type = Image, .present = has_image },
                .{ .name = "clip_begin", .type = style.Rect, .present = true },
                .{ .name = "clip_end", .type = void, .present = true },
                .{ .name = "custom", .type = options.CustomData, .present = has_custom },
                .{ .name = "gradient", .type = Gradient, .present = options.commands.contains(.gradient) },
                .{ .name = "shadow", .type = Shadow, .present = options.commands.contains(.shadow) },
                .{ .name = "backdrop_blur", .type = BackdropBlur, .present = options.commands.contains(.backdrop_blur) },
                .{ .name = "transform_begin", .type = Transform, .present = options.commands.contains(.transform) },
                .{ .name = "transform_end", .type = void, .present = options.commands.contains(.transform) },
                .{ .name = "material", .type = Material, .present = options.commands.contains(.material) },
                .{ .name = "path", .type = Path, .present = draws_paths },
                .{ .name = "stream", .type = Stream, .present = options.streams },
            };
            var names: [all.len][]const u8 = undefined;
            var types: [all.len]type = undefined;
            var count: usize = 0;
            for (all) |variant| {
                if (!variant.present) continue;
                names[count] = variant.name;
                types[count] = variant.type;
                count += 1;
            }
            const Tag = @Enum(u8, .exhaustive, names[0..count], &std.simd.iota(u8, count));
            break :GeneratedPayload @Union(.auto, Tag, names[0..count], types[0..count], &@splat(.{}));
        };

        pub const has_image = options.ImageHandle != void;
        pub const has_custom = options.CustomData != void;
        pub const draws_paths = options.paths and options.commands.contains(.path);
        pub const commands = options.commands;
        pub const corner_shapes = options.corner_shapes;
        pub const carries_corner_shape = !corner_shapes.eql(.initOne(.round));
        /// `zui.CornerShape` for a renderer that draws more than `round`;
        /// otherwise `void`, and every corner is round.
        pub const CornerShape = if (carries_corner_shape) style.CornerShape else void;
        const round_corners: CornerShape = if (carries_corner_shape) .round else {};

        pub const Rectangle = struct {
            color: options.Color,
            corner_radius: style.CornerRadius,
            corner_shape: CornerShape = round_corners,
        };

        pub const Border = struct {
            color: options.Color,
            widths: style.Edges,
            corner_radius: style.CornerRadius,
            corner_shape: CornerShape = round_corners,
        };

        pub const TextDecoration = style.TextDecorationWith(options.Color);
        pub const TextDecorationIndex = options.TextDecorationIndex;
        pub const undecorated: TextDecorationIndex = std.math.maxInt(TextDecorationIndex);

        /// One wrapped line. Renderers never wrap text themselves.
        pub const Text = struct {
            content: []const u8,
            style: options.TextStyle,
            /// Its index among its text's lines; the 65,535th stands for
            /// every line after it.
            line: u16,
            /// Into `Frame.textDecorations()`, or `undecorated`.
            decoration: TextDecorationIndex = undecorated,

            /// ```zig
            /// const decoration = text.decorationIn(frame.textDecorations());
            /// if (decoration.line == .underline) drawUnderline(command.bounds, decoration.color orelse text.style.color);
            /// ```
            pub fn decorationIn(self: *const Text, decorations: []const TextDecoration) TextDecoration {
                return if (self.decoration < decorations.len) decorations[self.decoration] else .none;
            }
        };

        pub const Image = struct {
            handle: options.ImageHandle,
            /// Multiplied into the image's pixels; white leaves them unchanged.
            tint: options.Color = .white,
            corner_radius: style.CornerRadius = .zero,
            corner_shape: CornerShape = round_corners,
        };

        /// A linear gradient across the bounds, interpolated in OKLab; lowered
        /// to a rectangle in its mean color.
        pub const Gradient = struct {
            from: options.Color,
            to: options.Color,
            /// Radians clockwise from left to right.
            angle: f32 = 0,
            corner_radius: style.CornerRadius = .zero,
            corner_shape: CornerShape = round_corners,

            pub fn colorAt(self: Gradient, bounds: style.Rect, point: [2]f32) options.Color {
                const gradient: style.GradientWith(options.Color) = .{ .from = self.from, .to = self.to, .angle = self.angle };
                return gradient.colorAt(bounds, point);
            }
        };

        /// A shadow of the rounded bounds, or a glow when its offset is zero.
        /// It paints outside the bounds; lowered to nothing.
        pub const Shadow = struct {
            color: options.Color,
            offset: [2]f32 = .{ 0, 0 },
            blur: f32 = 0,
            spread: f32 = 0,
            corner_radius: style.CornerRadius = .zero,
            corner_shape: CornerShape = round_corners,
        };

        /// Blurs what zui drew below, within the rounded bounds and in stored
        /// values, then draws `tint` over it. Lowered to a rectangle in `tint`.
        pub const BackdropBlur = struct {
            radius: f32,
            tint: options.Color,
            corner_radius: style.CornerRadius = .zero,
            corner_shape: CornerShape = round_corners,
        };

        /// Applies `affine(bounds)` to every command up to the matching
        /// `transform_end`, clips included, after any transform it lies
        /// inside; lowered to the untransformed commands.
        pub const Transform = style.Transform;

        /// The renderer's own shader or material over the bounds; lowered to
        /// a rectangle in `fallback`.
        pub const Material = struct {
            handle: options.MaterialHandle,
            fallback: options.Color,
            corner_radius: style.CornerRadius = .zero,
            corner_shape: CornerShape = round_corners,
        };

        /// One paint of a path, its fill or its stroke. Its data is in
        /// `Frame.paths()`. Its bounds hold its points and controls grown by
        /// the stroke's reach, not snapped.
        ///
        /// ```zig
        /// .path => |path| {
        ///     const data = frame.paths();
        ///     const points = data.points[path.first_point..][0..path.point_count];
        ///     drawPath(path.origin, points, data.verbs[path.first_verb..][0..path.verb_count], data.paints[path.paint]);
        /// },
        /// ```
        pub const Path = struct {
            /// The element's snapped content box's top left, which every
            /// point is from.
            origin: [2]f32,
            /// Layout units a flattened piece may stray from its curve: a
            /// quarter of a device pixel.
            tolerance: f32,
            first_point: u32,
            point_count: u32,
            first_verb: u32,
            verb_count: u32,
            first_weight: u32,
            paint: u32,
        };

        /// A content stream's newest finished frame, drawn as an untinted
        /// image is. It cuts a hole through zui's pixels for a layer below,
        /// and draws nothing for a layer above.
        pub const Stream = struct {
            id: streams.StreamId,
            corner_radius: style.CornerRadius = .zero,
            corner_shape: CornerShape = round_corners,
            path: streams.StreamPlacementPath,
            not_layer: streams.StreamNotLayer,
            /// The part of the bounds inside every clip around the element,
            /// in its own units, snapped.
            clip: style.Rect,
            /// How far the transforms around the element stretch it.
            stretch: f32 = 1,
        };

        /// What `Frame.paths()` returns.
        pub const PathData = paths.PathDataWith(options.Color);
    };
}

test "a renderer that declares nothing optional switches over the base commands only" {
    const Command = RenderCommand(.{ .TextStyle = style.UndecoratedTextStyleWith(u16, style.Color) });
    const fields = @typeInfo(Command.Payload).@"union".fields;
    try std.testing.expectEqual(5, fields.len);
    const command: Command = .{ .bounds = .{}, .id = 0, .payload = .clip_end };
    const name = switch (command.payload) {
        .rectangle => "rectangle",
        .border => "border",
        .text => "text",
        .clip_begin => "clip_begin",
        .clip_end => "clip_end",
    };
    try std.testing.expectEqualStrings("clip_end", name);
}

test "a renderer that declares paths has a path variant only in a context with paths" {
    const Declared = RenderCommand(.{ .TextStyle = style.UndecoratedTextStyleWith(u16, style.Color), .commands = .initOne(.path) });
    try std.testing.expect(!@hasField(Declared.Payload, "path"));
    const Drawn = RenderCommand(.{ .TextStyle = style.UndecoratedTextStyleWith(u16, style.Color), .commands = .initOne(.path), .paths = true });
    try std.testing.expect(@hasField(Drawn.Payload, "path"));
}

test "only a context with stream paths has a stream variant" {
    const Without = RenderCommand(.{ .TextStyle = style.UndecoratedTextStyleWith(u16, style.Color) });
    try std.testing.expect(!@hasField(Without.Payload, "stream"));
    const With = RenderCommand(.{ .TextStyle = style.UndecoratedTextStyleWith(u16, style.Color), .streams = true });
    try std.testing.expect(@hasField(With.Payload, "stream"));
}

test "payload types and optional commands add their variants in order" {
    const Command = RenderCommand(.{
        .TextStyle = style.UndecoratedTextStyleWith(u16, style.Color),
        .ImageHandle = u32,
        .CustomData = u8,
        .MaterialHandle = u16,
        .commands = .initMany(&.{ .material, .transform }),
    });
    var names: [@typeInfo(Command.Payload).@"union".fields.len][]const u8 = undefined;
    inline for (@typeInfo(Command.Payload).@"union".fields, &names) |field, *name| name.* = field.name;
    const expected = [_][]const u8{ "rectangle", "border", "text", "image", "clip_begin", "clip_end", "custom", "transform_begin", "transform_end", "material" };
    try std.testing.expectEqual(expected.len, names.len);
    for (expected, names) |expected_name, name| try std.testing.expectEqualStrings(expected_name, name);
}
