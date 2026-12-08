const std = @import("std");
const zui = @import("zui");

/// What a scene builder holds a fixed number of, by name.
pub const Capacity = enum { primitives, clips, transforms, textures, batches, edges };

/// What a scene was drawn without, by name, because this device cannot
/// draw it: each is drawn another way.
pub const Lowering = enum {
    /// A backdrop blur, drawn as a rectangle in its tint.
    backdrop_blur,
    /// A material on a device without material pipelines, drawn as a
    /// rectangle in its fallback.
    material,
    /// A corner shape the device does not draw, drawn round.
    corner_shape,
    /// An `ExtendedColor` past what the device's target holds, clamped to
    /// 0 and 1.
    extended_color,
    /// A path on a device that draws no segments or bands, drawn as
    /// rectangles: its fill a rectangle for each run of each pixel row
    /// inside it, its stroke dots along its line.
    path,
};

/// How a frame drew a content stream.
pub const DrawnStream = struct {
    stream: zui.StreamId,
    /// `layer`, or the texture path the renderer made it on; null from a
    /// scene builder alone, which does not know that path.
    path: ?zui.StreamPath,
    /// Why it is not a layer.
    not_layer: zui.StreamNotLayer,
    /// Why its texture path is not an earlier one.
    reason: zui.StreamPathReason = .first,
};

/// The content streams a frame drew, each once, in paint order.
pub const DrawnStreams = struct {
    /// The most listed; a frame may draw more.
    pub const capacity = 16;

    items: [capacity]DrawnStream = undefined,
    listed: u8 = 0,
    /// Those past the list included, each time one is drawn.
    count: u32 = 0,

    pub fn slice(self: *const DrawnStreams) []const DrawnStream {
        return self.items[0..self.listed];
    }

    pub fn add(self: *DrawnStreams, drawn: DrawnStream) void {
        for (self.slice()) |known| if (known.stream == drawn.stream) return;
        self.count += 1;
        if (self.listed == capacity) return;
        self.items[self.listed] = drawn;
        self.listed += 1;
    }

    /// Fills in the texture path of each stream drawn from one, by
    /// `renderer`'s `zuiStreamReport`.
    pub fn addReportsOf(self: *DrawnStreams, renderer: anytype) void {
        for (self.items[0..self.listed]) |*drawn| {
            if (drawn.path != null) continue;
            const report = renderer.zuiStreamReport(drawn.stream);
            drawn.path = report.path;
            drawn.reason = report.reason;
        }
    }
};

/// What building one scene left out and lowered.
pub const Diagnostics = struct {
    exceeded: std.EnumSet(Capacity) = .initEmpty(),
    /// What the frame asked for of each capacity, including what was left
    /// out: commands inside a clip or transform that was left out are not
    /// asked of, so with one this is at least what the frame needs.
    needed: std.EnumArray(Capacity, u32) = .initFill(0),
    /// The most each capacity was asked of by any frame since the builder's
    /// `init`, at whatever scale: what to size the capacities by for the
    /// densest display the application meets.
    peak_needed: std.EnumArray(Capacity, u32) = .initFill(0),
    /// Commands left out because a capacity was full, by that capacity.
    left_out: std.EnumArray(Capacity, u32) = .initFill(0),
    /// The id of the first command each capacity left out.
    first_left_out_id: std.EnumArray(Capacity, u64) = .initFill(0),
    /// Primitives drawn another way, by how.
    lowered: std.EnumArray(Lowering, u32) = .initFill(0),
    /// The frame needed more glyphs than the atlas holds, so text drew
    /// without the ones that did not fit.
    glyph_atlas_full: bool = false,
    /// Glyphs this frame left out because each is larger than the atlas
    /// rasterizes.
    oversize_glyphs: u32 = 0,
    /// Glyphs this frame drew blank because the rasterizer ran out of
    /// scratch.
    refused_glyph_rasters: u32 = 0,
    /// Text in a font the text it was built with has no face for, which
    /// makes no glyphs. Not a failure.
    texts_without_font: u32 = 0,
    /// Texts this frame laid out again because the texts kept from one
    /// frame to the next filled their store: each was drawn the same, more
    /// slowly. Not a failure.
    texts_not_stored: u32 = 0,
    /// The segments this frame's strokes made.
    segments: u32 = 0,
    /// The bands this frame's fills made.
    bands: u32 = 0,
    /// Primitives not made because they touch no pixel or are transparent.
    /// Not a failure.
    culled: u32 = 0,
    /// Every command the frame held, each made into primitives, culled,
    /// left out or kept as a clip, a transform or a boundary.
    commands_consumed: u32 = 0,
    /// How each content stream was drawn.
    streams: DrawnStreams = .{},

    pub fn ok(self: Diagnostics) bool {
        return self.exceeded.count() == 0 and !self.glyph_atlas_full;
    }

    /// For applications that would rather stop than draw what fit.
    ///
    /// ```zig
    /// builder.build(frame.commands(), frame.params, &text, .{});
    /// try builder.scene().diagnostics.check();
    /// ```
    pub fn check(self: Diagnostics) error{CapacityExceeded}!void {
        if (!self.ok()) return error.CapacityExceeded;
    }

    /// The number of primitives drawn another way, over every lowering.
    pub fn loweredCount(self: Diagnostics) u32 {
        var total: u32 = 0;
        for (self.lowered.values) |count| total += count;
        return total;
    }

    pub fn leaveOut(self: *Diagnostics, capacity: Capacity, id: u64) void {
        if (self.left_out.get(capacity) == 0) self.first_left_out_id.set(capacity, id);
        self.exceeded.insert(capacity);
        self.left_out.getPtr(capacity).* += 1;
    }

    pub fn lower(self: *Diagnostics, lowering: Lowering) void {
        self.lowered.getPtr(lowering).* += 1;
    }
};

test "a capacity left out fails the check, and a lowering does not" {
    var diagnostics: Diagnostics = .{};
    diagnostics.lower(.material);
    try diagnostics.check();
    diagnostics.leaveOut(.clips, 7);
    diagnostics.leaveOut(.clips, 9);
    try std.testing.expectError(error.CapacityExceeded, diagnostics.check());
    try std.testing.expectEqual(2, diagnostics.left_out.get(.clips));
    try std.testing.expectEqual(7, diagnostics.first_left_out_id.get(.clips));
    try std.testing.expectEqual(1, diagnostics.loweredCount());
}
