const std = @import("std");
const zui = @import("zui");

pub const MisplacementKind = enum {
    /// Content that fills a box padded alike on both sides lies further from
    /// one side than from the other.
    inset,
    /// Content centered by `child_alignment` lies off the middle.
    centering,
    /// A floating element centered by its anchor lies off the middle.
    floating_centering,
    /// A gap differs from the others of its row or column, or neighbours
    /// without a gap do not meet.
    gap,
    /// Siblings of one declared fixed size are drawn at different sizes.
    size,
    /// Edges the layout puts at one coordinate are drawn apart.
    edge,
    /// A lone text's ink lies off the middle of the box that centers it.
    ink,
    /// Neighboring labels of one row stand on different baselines.
    baseline,
    /// Labels of one column start less than an indent apart.
    label_edge,
    /// A control lies off the middle of its taller neighbor in a row.
    row_middle,
    /// A lone label is longer than the room of the box that centers it, and
    /// does not reach as far past one end of the room as past the other.
    overflow,
};

/// How many of each kind, written `.{ .gap = 2 }`.
pub const MisplacementCounts = std.enums.EnumFieldStruct(MisplacementKind, u32, 0);

pub fn countMisplacements(counts: *MisplacementCounts, found: anytype) void {
    for (found) |misplacement| switch (misplacement.kind) {
        inline else => |kind| @field(counts, @tagName(kind)) += 1,
    };
}

/// Parts that are equal as declared and a device pixel or more apart as drawn.
pub fn Misplacement(comptime Index: type) type {
    return struct {
        kind: MisplacementKind,
        axis: zui.Axis,
        element: Index,
        /// The element's id hash, as its commands carry it.
        id: u64,
        /// What the element is measured against: the box around it, its row
        /// or column, or for an `edge` or a `size` the part it should match;
        /// null for the viewport.
        against: ?Index,
        against_id: u64,
        /// The two drawn lengths in device pixels: the distances to the box's
        /// start and end; the usual gap and this one; the other's size and
        /// this one's; or the other's edge, baseline or middle and this one's.
        drawn: [2]f32,
        /// The same two lengths as the layout placed them, unrounded; for
        /// `ink`, those of the text's line box.
        placed: [2]f32,
        /// The element's semantic label or text, or those of the nearest part
        /// around it that has one; valid until the frame is released.
        label: []const u8,

        pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
            try writer.print("{t} {t}: element {d} ({x}, \"{s}\") in {?d} ({x}) drawn {d} and {d}, placed {d:.3} and {d:.3}", .{
                self.kind,       self.axis,     self.element,  self.id,        self.label,     self.against,
                self.against_id, self.drawn[0], self.drawn[1], self.placed[0], self.placed[1],
            });
        }
    };
}

pub const Ink = struct {
    /// Left and right, then top and bottom, in device pixels.
    edges: [2][2]f32,
    /// What the letters stand on; null for a sign or an icon.
    baseline: ?f32 = null,
};

/// Finds where a glyph renderer that places runs as `glyphs`, the
/// `zui_glyphs` module, puts a line's ink on the pixel grid. A run with a
/// letter or a digit reaches from a capital's top to the baseline, so a
/// descender does not count as a misplacement; a sign is
/// measured by its own ink, and an icon by the square it is drawn on.
///
/// ```zig
/// const ink: zui_testing.GlyphInk(zui_glyphs) = .{ .fonts = text.glyphFonts() };
/// ```
pub fn GlyphInk(comptime glyphs: type) type {
    return struct {
        const Self = @This();

        fonts: glyphs.Fonts,

        /// Null for a line without ink.
        pub fn inkOf(self: Self, bounds: zui.Rect, line: anytype, pixels_per_unit: [2]f32) ?Ink {
            const scale = pixels_per_unit[0];
            var layout = glyphs.layOut(self.fonts, line.content, line.style, .pixel_grid) orelse return null;
            const run: glyphs.RunMetrics = .of(layout.fontMetrics().?, line.style.size, scale);
            const baseline = run.baselineIn(bounds, scale);
            var ink: ?[2][2]f32 = null;
            var has_letters = false;
            while (layout.next()) |placed| {
                const covered = (if (isIcon(placed.codepoint)) self.squareOf(placed.font, placed.codepoint, line.style.size, bounds.x + placed.pen_x, baseline, scale) else self.edgesOf(placed.font, placed.glyph, run, bounds.x + placed.pen_x, baseline, scale)) orelse continue;
                has_letters = has_letters or isLetterOrDigit(placed.codepoint);
                const before = ink orelse covered;
                ink = .{
                    .{ @min(before[0][0], covered[0][0]), @max(before[0][1], covered[0][1]) },
                    .{ @min(before[1][0], covered[1][0]), @max(before[1][1], covered[1][1]) },
                };
            }
            var found = ink orelse return null;
            if (!has_letters) return .{ .edges = found };
            const capital = self.edgesOf(line.style.font, self.fonts.glyphIndex(line.style.font, 'H'), run, bounds.x, baseline, scale) orelse return null;
            found[1] = capital[1];
            return .{ .edges = found, .baseline = baseline * scale };
        }

        /// By the glyph's outline: a pixel its edge only grazes is not a whole
        /// pixel of ink.
        fn edgesOf(self: Self, font: anytype, glyph: anytype, run: glyphs.RunMetrics, pen_x: f32, baseline: f32, scale: f32) ?[2][2]f32 {
            const box = self.fonts.glyphBox(font, glyph, outline_steps_per_size);
            if (box.width == 0 or box.height == 0) return null;
            const pixels_per_step = @as(f32, @floatFromInt(run.pixel_size)) * run.units_per_raster_pixel * scale / outline_steps_per_size;
            const left = glyphs.snapToPixel(pen_x, scale) * scale + @as(f32, @floatFromInt(box.offset_from_pen[0])) * pixels_per_step;
            const top = baseline * scale + @as(f32, @floatFromInt(box.offset_from_pen[1])) * pixels_per_step;
            return .{
                .{ left, left + @as(f32, @floatFromInt(box.width)) * pixels_per_step },
                .{ top, top + @as(f32, @floatFromInt(box.height)) * pixels_per_step },
            };
        }

        /// The square an icon font draws the icon on, in which its designer
        /// balanced it by eye.
        fn squareOf(self: Self, font: anytype, codepoint: u21, size: f32, pen_x: f32, baseline: f32, scale: f32) ?[2][2]f32 {
            const metrics = self.fonts.fontMetrics(font) orelse return null;
            const pixels_per_font_unit = metrics.scaleFor(size) * scale;
            const left = glyphs.snapToPixel(pen_x, scale) * scale;
            const top = baseline * scale - metrics.ascent * pixels_per_font_unit;
            return .{
                .{ left, left + self.fonts.advance(font, codepoint) * pixels_per_font_unit },
                .{ top, top + size * scale },
            };
        }

        const outline_steps_per_size = 2048;
        const first_private_use = 0xe000;
        const last_private_use = 0xf8ff;

        fn isIcon(codepoint: u21) bool {
            return codepoint >= first_private_use and codepoint <= last_private_use;
        }

        fn isLetterOrDigit(codepoint: u21) bool {
            return (codepoint < 0x80 and std.ascii.isAlphanumeric(@intCast(codepoint))) or (codepoint >= 0xc0 and codepoint < 0x2000) or (codepoint >= 0x3040 and codepoint < first_private_use);
        }
    };
}

/// The places where parts that `frame`'s layouts make equal differ by a
/// device pixel or more once drawn, judged by the snapped bounds of its
/// commands, and where neighbors that read as one line or one column are not
/// aligned: labels on two baselines or two starts, controls with two
/// middles. An odd pixel left over beside centered content, or content that
/// cannot stretch, belongs after it: to its right or below, or in a mirrored
/// row to its left. An odd row of a terminal's cells may lie on either side,
/// but belongs above content under a border with a line above and none below.
/// `unrounded` declares what `frame` does at a scale some thousand times as
/// fine, so that it holds the lengths as they are before the layout rounds
/// them to `frame`'s pixels. `nodes` name the findings, and may be empty. `ink` is `{}`, which leaves text unjudged, or finds a
/// text's ink as `GlyphInk` does. The caller frees what is returned.
///
/// ```zig
/// const frame = declaredAt(1.25);
/// const unrounded = declaredAt(1.25 * 1024);
/// const found = try zui_testing.findMisplacements(gpa, frame, unrounded, frame.semantics(), {});
/// defer gpa.free(found);
/// try std.testing.expectEqual(0, found.len);
/// ```
pub fn findMisplacements(gpa: std.mem.Allocator, frame: anytype, unrounded: @TypeOf(frame), nodes: []const zui.SemanticNode, ink: anytype) std.mem.Allocator.Error![]Misplacement(@TypeOf(frame.elementCount())) {
    std.debug.assert(std.mem.eql(u64, frame.element_id[0..frame.elementCount()], unrounded.element_id[0..unrounded.elementCount()]));
    var survey: Survey(@TypeOf(frame), @TypeOf(ink)) = .{
        .gpa = gpa,
        .frame = frame,
        .unrounded = unrounded,
        .nodes = nodes,
        .ink = ink,
        .steps = frame.pixels_per_unit,
        .drawn = try gpa.alloc(Drawn, frame.elementCount()),
    };
    defer gpa.free(survey.drawn);
    errdefer survey.found.deinit(gpa);
    try survey.collectDrawn();
    for (0..frame.elementCount()) |index| for ([_]zui.Axis{ .x, .y }) |axis| try survey.judge(@intCast(index), axis);
    return survey.found.toOwnedSlice(gpa);
}

const Drawn = struct {
    edges: ?[2][2]f32 = null,
    /// Of a text's lines, those with a command; the rest were culled.
    lines: u32 = 0,
    /// The command of a text's last line.
    line_command: u32 = 0,
};

/// Moving ink by a pixel changes the difference of its two distances by two.
const most_a_whole_pixel_cannot_mend = 1.0 + same_place;

/// In device pixels.
const same_place = 1.0 / 64.0;

fn isSame(a: f32, b: f32) bool {
    return @abs(a - b) < same_place;
}

fn isDrawnApart(a: f32, b: f32) bool {
    return @abs(a - b) > 0.5;
}

fn Survey(comptime FramePointer: type, comptime InkFinder: type) type {
    return struct {
        const Self = @This();
        const Frame = @typeInfo(FramePointer).pointer.child;
        const Index = @typeInfo(@TypeOf(Frame.elementCount)).@"fn".return_type.?;
        const root: Index = 0;

        gpa: std.mem.Allocator,
        frame: FramePointer,
        unrounded: FramePointer,
        nodes: []const zui.SemanticNode,
        ink: InkFinder,
        steps: [2]f32,
        drawn: []Drawn,
        found: std.ArrayList(Misplacement(Index)) = .empty,

        /// An element along one axis, in device pixels.
        const Part = struct {
            placed: [2]f32,
            /// Null for an edge at which nothing is drawn.
            drawn: [2]?f32,
            /// What draws each edge: the element, or one inside it that
            /// reaches the same edge.
            drawn_by: [2]Index,
        };

        fn collectDrawn(self: *Self) !void {
            @memset(self.drawn, .{});
            var elements: std.AutoHashMapUnmanaged(u64, Index) = .empty;
            defer elements.deinit(self.gpa);
            try elements.ensureTotalCapacity(self.gpa, self.frame.elementCount());
            for (0..self.frame.elementCount()) |index| elements.putAssumeCapacity(self.frame.element_id[index], @intCast(index));
            for (self.frame.commands(), 0..) |command, index| {
                const element = elements.get(command.id) orelse continue;
                switch (command.payload) {
                    inline else => |payload, tag| self.keepDrawn(element, @intCast(index), command.bounds, payload, @tagName(tag)),
                }
            }
            for (self.drawn, 0..) |*drawn, index| {
                if (drawn.lines != 0 and drawn.lines != self.lineCountOf(@intCast(index))) drawn.* = .{};
            }
        }

        fn keepDrawn(self: *Self, element: Index, command_index: u32, bounds: zui.Rect, payload: anytype, comptime command: []const u8) void {
            if (bounds.width <= 0 or bounds.height <= 0) return;
            const drawn = &self.drawn[element];
            var edges = self.pixelsOf(bounds);
            if (comptime std.mem.eql(u8, command, "text")) {
                if (self.stepsAreCells()) edges[1][1] = edges[1][0] + 1;
                const before = if (drawn.lines == 0) edges else drawn.edges.?;
                drawn.edges = .{ .{ @min(before[0][0], edges[0][0]), @max(before[0][1], edges[0][1]) }, .{ @min(before[1][0], edges[1][0]), @max(before[1][1], edges[1][1]) } };
                drawn.lines += 1;
                drawn.line_command = command_index;
                return;
            }
            const is_box = comptime for ([_][]const u8{ "rectangle", "border", "image", "custom", "gradient", "material", "stream" }) |box| {
                if (std.mem.eql(u8, box, command)) break true;
            } else false;
            if (!is_box or drawn.edges != null) return;
            if (comptime std.mem.eql(u8, command, "rectangle") or std.mem.eql(u8, command, "border")) if (payload.color.a == 0) return;
            if (comptime std.mem.eql(u8, command, "border")) if (self.frame.decorationOf(element).?.border.?.offset != 0) return;
            drawn.edges = edges;
        }

        /// A cell is taller than wide. A line of text fills only the first row of
        /// cells it covers.
        fn stepsAreCells(self: *const Self) bool {
            return self.steps[1] < self.steps[0];
        }

        fn pixelsOf(self: *const Self, rect: zui.Rect) [2][2]f32 {
            return .{ .{ rect.x * self.steps[0], (rect.x + rect.width) * self.steps[0] }, .{ rect.y * self.steps[1], (rect.y + rect.height) * self.steps[1] } };
        }

        fn lineCountOf(self: *const Self, element: Index) u32 {
            return if (self.frame.kindOf(element) == .text) self.frame.texts[self.frame.content_index[element]].line_count else 0;
        }

        /// Null for anything but a text of one line.
        fn inkOf(self: *const Self, element: Index) ?Ink {
            if (InkFinder == void) return null;
            const drawn = self.drawn[element];
            if (drawn.lines != 1) return null;
            const command = self.frame.commands()[drawn.line_command];
            return self.ink.inkOf(command.bounds, command.payload.text, self.steps);
        }

        fn isBox(self: *const Self, element: Index) bool {
            return self.drawn[element].edges != null and self.drawn[element].lines == 0;
        }

        fn placedEdges(self: *const Self, element: Index, axis: zui.Axis) [2]f32 {
            return self.pixelsOf(self.unrounded.inspect(element).rect)[@intFromEnum(axis)];
        }

        fn partOf(self: *const Self, element: Index, axis: zui.Axis) Part {
            const a = @intFromEnum(axis);
            if (self.isPaddedText(element)) return self.paddedTextOf(element, axis);
            if (self.drawn[element].edges != null) return self.drawnPartOf(element, axis);
            var part: Part = .{ .placed = self.placedEdges(element, axis), .drawn = .{ null, null }, .drawn_by = .{ element, element } };
            if (self.isScrolled(element, a)) return part;
            var children = self.flowChildren(element);
            while (children.next()) |child| {
                const inner = self.partOf(child, axis);
                for (0..2) |side| {
                    if (part.drawn[side] != null or inner.drawn[side] == null or !isSame(inner.placed[side], part.placed[side])) continue;
                    part.drawn[side] = inner.drawn[side];
                    part.drawn_by[side] = inner.drawn_by[side];
                }
            }
            return part;
        }

        /// What the element itself draws: of a text its lines, without its
        /// padding.
        fn drawnPartOf(self: *const Self, element: Index, axis: zui.Axis) Part {
            const edges = self.drawn[element].edges.?[@intFromEnum(axis)];
            var part: Part = .{ .placed = self.placedEdges(element, axis), .drawn = .{ edges[0], edges[1] }, .drawn_by = .{ element, element } };
            if (self.drawn[element].lines == 0) return part;
            const padding = self.paddingOf(element, axis);
            part.placed = .{ part.placed[0] + padding[0], part.placed[1] - padding[1] };
            if (axis == .x) self.narrowToLines(element, &part);
            return part;
        }

        fn isPaddedText(self: *const Self, element: Index) bool {
            return self.frame.flags[element].padded_text;
        }

        /// A padded text as its neighbors see it: to the edges its lines
        /// reach, or where its padding centers its ink, to its own across;
        /// down, where the padding ends is not seen.
        fn paddedTextOf(self: *const Self, element: Index, axis: zui.Axis) Part {
            var part: Part = .{ .placed = self.placedEdges(element, axis), .drawn = .{ null, null }, .drawn_by = .{ element, element } };
            if (self.drawn[element].edges == null) return part;
            if (self.centersInk(element, axis)) {
                if (axis == .y) return part;
                const across = self.pixelsOf(self.frame.inspect(element).rect)[0];
                part.drawn = .{ across[0], across[1] };
                return part;
            }
            const lines = self.drawnPartOf(element, axis);
            for (0..2) |side| if (isSame(lines.placed[side], part.placed[side])) {
                part.drawn[side] = lines.drawn[side];
            };
            return part;
        }

        fn isScrolled(self: *const Self, element: Index, a: usize) bool {
            const flags = self.frame.flags[element];
            if (!(if (a == 0) flags.scroll_x else flags.scroll_y)) return false;
            var children = self.flowChildren(element);
            const first = children.next() orelse return false;
            return self.frame.position[first][a] < self.frame.position[element][a];
        }

        /// Whether a text is padded by less on one side, so that its ink is
        /// centered.
        fn centersInk(self: *const Self, text: Index, axis: zui.Axis) bool {
            const padding = self.settledPaddingOf(text, axis);
            return padding[0] != padding[1] and @abs(padding[0] - padding[1]) <= self.mostInkCorrection(text, axis);
        }

        /// Ink is centered by whole device pixels, which the unrounded frame
        /// may not need.
        fn settledPaddingOf(self: *const Self, element: Index, axis: zui.Axis) [2]f32 {
            const padding = self.frame.layoutOf(element).padding;
            const across: [2]f32 = if (axis == .x) .{ padding.left, padding.right } else .{ padding.top, padding.bottom };
            const steps = self.steps[@intFromEnum(axis)];
            return .{ across[0] * steps, across[1] * steps };
        }

        /// A text is drawn as wide as its lines, not as its element.
        fn narrowToLines(self: *const Self, element: Index, part: *Part) void {
            const record = &self.frame.texts[self.frame.content_index[element]];
            const share = record.style.alignment.fraction();
            if (record.line_count == 1) {
                const width = self.frame.lines[record.first_line].width * self.steps[0];
                const free = @max(part.placed[1] - part.placed[0] - width, 0);
                part.placed[0] += free * share;
                part.placed[1] = part.placed[0] + width;
                return;
            }
            if (share != 0) part.drawn[0] = null;
            if (share != 1) part.drawn[1] = null;
        }

        const FlowChildren = struct {
            frame: FramePointer,
            all: Frame.Children,

            fn next(children: *FlowChildren) ?Index {
                while (children.all.next()) |child| if (!children.frame.isFloating(child)) return child;
                return null;
            }
        };

        fn flowChildren(self: *const Self, parent: Index) FlowChildren {
            return .{ .frame = self.frame, .all = self.frame.children(parent) };
        }

        fn flowCount(self: *const Self, parent: Index) usize {
            var children = self.flowChildren(parent);
            var count: usize = 0;
            while (children.next()) |_| count += 1;
            return count;
        }

        fn paddingOf(self: *const Self, element: Index, axis: zui.Axis) [2]f32 {
            const padding = self.unrounded.layoutOf(element).padding;
            const steps = self.steps[@intFromEnum(axis)];
            const across: [2]f32 = switch (axis) {
                .x => if (self.frame.flags[element].mirrored) .{ padding.right, padding.left } else .{ padding.left, padding.right },
                .y => .{ padding.top, padding.bottom },
            };
            return .{ across[0] * steps, across[1] * steps };
        }

        fn flowsAlong(self: *const Self, element: Index, axis: zui.Axis) bool {
            return self.frame.flags[element].top_to_bottom == (axis == .y);
        }

        fn judge(self: *Self, element: Index, axis: zui.Axis) !void {
            if (self.frame.flags[element].floating and self.isBox(element)) {
                try self.judgeMiddle(element, element, self.frame.parent[element], self.partOf(element, axis), axis, false);
            }
            const count = self.flowCount(element);
            if (count == 0) return;
            try self.judgeSizes(element, axis);
            const along = self.flowsAlong(element, axis);
            if (!along and count > 1) switch (axis) {
                .x => try self.judgeLabelEdges(element),
                .y => {
                    try self.judgeBaselines(element);
                    try self.judgeRowMiddles(element);
                },
            };
            if (along) try self.judgeGaps(element, axis);
            if (self.frame.flags[element].wraps) return;
            if (!self.frame.flags[element].scrolls(axis)) try self.judgeEdges(element, axis);
            if (along and count > 1) return self.judgeGroup(element, axis);
            var children = self.flowChildren(element);
            while (children.next()) |child| {
                if (self.drawn[child].edges == null) continue;
                try self.judgeMiddle(child, child, element, self.drawnPartOf(child, axis), axis, self.stretches(child, axis));
            }
        }

        fn judgeGroup(self: *Self, parent: Index, axis: zui.Axis) !void {
            var children = self.flowChildren(parent);
            var group = self.partOf(children.next().?, axis);
            var stretching = false;
            while (children.next()) |child| {
                const part = self.partOf(child, axis);
                for (0..2) |side| {
                    const is_outer = if (side == 0) part.placed[0] < group.placed[0] else part.placed[1] > group.placed[1];
                    if (!is_outer) continue;
                    group.placed[side] = part.placed[side];
                    group.drawn[side] = part.drawn[side];
                    group.drawn_by[side] = part.drawn_by[side];
                }
                stretching = stretching or self.stretches(child, axis);
            }
            try self.judgeMiddle(group.drawn_by[0], null, parent, group, axis, stretching);
        }

        fn stretches(self: *const Self, element: Index, axis: zui.Axis) bool {
            if (self.frame.kindOf(element) == .text) return false;
            return switch (self.sizingOf(element, axis).rule) {
                .grow, .grow_from_min, .percent => true,
                .fit, .fixed, .aspect_ratio => false,
            };
        }

        fn sizingOf(self: *const Self, element: Index, axis: zui.Axis) zui.Sizing {
            return switch (axis) {
                inline else => |known| self.unrounded.sizingOf(element, known),
            };
        }

        const Around = struct { box: ?Index, kind: MisplacementKind, is_uneven: bool = false };

        /// What `content` lies in the middle of, and by what declaration, or
        /// null; `single` is null for a group of several children, whose
        /// parent is `parent`, and `parent` itself for a text's lines in
        /// its padding.
        fn around(self: *const Self, single: ?Index, parent: Index, content: [2]f32, axis: zui.Axis, most_uneven_padding: f32) ?Around {
            const a = @intFromEnum(axis);
            if (single) |element| if (self.frame.flags[element].floating) {
                const floating = self.unrounded.floatingOf(element);
                const attached = floating.attach_point.fractions();
                const anchor = floating.anchor.fractions();
                if (attached[a] != 0.5 or anchor[a] != 0.5 or floating.offset[a] != 0) return null;
                return .{ .box = self.targetOf(element), .kind = .floating_centering };
            };
            const padding = self.paddingOf(parent, axis);
            const settled_padding = self.settledPaddingOf(parent, axis);
            const uneven_by = @max(@abs(padding[0] - padding[1]), @abs(settled_padding[0] - settled_padding[1]));
            const is_uneven = uneven_by != 0;
            const centers = self.frame.layoutOf(parent).child_alignment.axis(axis) == .center;
            if (is_uneven and (uneven_by > most_uneven_padding or !(centers or self.sizingOf(parent, axis).rule == .fit))) return null;
            const box = self.placedEdges(parent, axis);
            const before = content[0] - box[0] - padding[0];
            const after = box[1] - content[1] - padding[1];
            const is_label_overflowing = centers and self.isLabelOverflowing(single, parent, axis, content, before + after);
            if (is_label_overflowing) return .{ .box = parent, .kind = if (isSame(before, after)) .centering else .overflow, .is_uneven = is_uneven };
            if (!isSame(before, after)) return null;
            if (isSame(before, 0)) return .{ .box = parent, .kind = .inset, .is_uneven = is_uneven };
            const is_text_alone = if (single) |element| self.frame.kindOf(element) == .text and (element == parent or !self.isPaddedText(element)) else false;
            const is_centered = centers or is_text_alone;
            return if (is_centered and before > 0) .{ .box = parent, .kind = .centering, .is_uneven = is_uneven } else null;
        }

        /// A lone label longer than the room its parent gives it. Text that narrows to an ellipsis, scrolls or is
        /// clipped overflows on purpose.
        fn isLabelOverflowing(self: *const Self, single: ?Index, parent: Index, axis: zui.Axis, content: [2]f32, room_left: f32) bool {
            const element = single orelse return false;
            if (room_left >= -same_place or !self.isLabel(element)) return false;
            const flags = self.frame.flags[parent];
            return !flags.scrolls(axis) and !(if (axis == .x) flags.clip_x else flags.clip_y) and content[1] > content[0];
        }

        /// A text, padded or not, or undrawn boxes that each hold only a label.
        fn isLabel(self: *const Self, element: Index) bool {
            var inner = element;
            while (self.frame.kindOf(inner) != .text) {
                if (self.isBox(inner)) return false;
                var children = self.flowChildren(inner);
                inner = children.next() orelse return false;
                if (children.next() != null) return false;
            }
            return true;
        }

        /// How far a lone text's padding may differ on opposite sides and
        /// still be read as centering its ink, in device pixels.
        fn mostInkCorrection(self: *const Self, element: Index, axis: zui.Axis) f32 {
            if (self.inkOf(element) == null) return 0;
            return self.textSizeOf(element, axis) / 2;
        }

        fn textSizeOf(self: *const Self, element: Index, axis: zui.Axis) f32 {
            return self.frame.texts[self.frame.content_index[element]].style.size * self.steps[@intFromEnum(axis)];
        }

        /// Null for the viewport.
        fn targetOf(self: *const Self, floating: Index) ?Index {
            const parent = self.frame.parent[floating];
            return switch (self.frame.floatingOf(floating).attach_to) {
                .parent => parent,
                .root => null,
                .element => |id| if (self.frame.lookup(id.hash)) |target| (if (target < floating or target >= self.frame.subtree_end[floating]) target else parent) else parent,
            };
        }

        /// Measures `content` against the nearest box drawn around it, through
        /// undrawn elements that each keep it in the middle.
        fn judgeMiddle(self: *Self, named: Index, single: ?Index, first_parent: Index, content: Part, axis: zui.Axis, stretching: bool) !void {
            const a = @intFromEnum(axis);
            var kind: MisplacementKind = .inset;
            var is_lone = single != null;
            var inner = single;
            var parent = if (is_lone and self.isPaddedText(named)) named else first_parent;
            var placed = content.placed;
            var mirrored = false;
            var is_uneven = false;
            const most_uneven_padding = if (is_lone) self.mostInkCorrection(named, axis) else 0;
            const box: ?Index = while (true) {
                const outer = self.around(inner, parent, placed, axis, most_uneven_padding) orelse return;
                is_uneven = is_uneven or outer.is_uneven;
                kind = @enumFromInt(@max(@intFromEnum(kind), @intFromEnum(outer.kind)));
                mirrored = mirrored or (axis == .x and self.frame.flags[parent].reversed);
                if (outer.kind != .floating_centering) is_lone = is_lone and (parent == named or self.flowCount(parent) == 1);
                const reached = outer.box orelse break null;
                if (self.isBox(reached)) break reached;
                if (reached == root) return;
                parent = self.frame.parent[reached];
                if (!self.frame.flags[reached].floating and self.flowsAlong(parent, axis) and self.flowCount(parent) > 1) return;
                inner = reached;
                placed = self.placedEdges(reached, axis);
            };
            const outer_placed: [2]f32 = if (box) |found| self.placedEdges(found, axis) else .{ 0, self.frame.params.viewport[a] * self.steps[a] };
            const outer_drawn = if (box) |found| self.drawn[found].edges.?[a] else outer_placed;
            const insets_placed: [2]f32 = .{ content.placed[0] - outer_placed[0], outer_placed[1] - content.placed[1] };
            if (isSame(insets_placed[0], 0) and !is_uneven and kind != .overflow) return;

            if (is_lone) if (self.inkOf(named)) |ink| {
                const insets: [2]f32 = .{ ink.edges[a][0] - outer_drawn[0], outer_drawn[1] - ink.edges[a][1] };
                if (@abs(insets[1] - insets[0]) > most_a_whole_pixel_cannot_mend) {
                    try self.report(if (kind == .overflow) .overflow else .ink, axis, named, box, insets, insets_placed);
                    if (kind == .overflow) return;
                }
            };
            if (is_uneven) return;
            const start = content.drawn[0] orelse return;
            const end = content.drawn[1] orelse return;
            const insets: [2]f32 = .{ start - outer_drawn[0], outer_drawn[1] - end };
            const further_after = insets[1] - insets[0];
            if (!isDrawnApart(further_after, 0)) return;
            const takes_the_odd_pixel = kind == .inset and stretching;
            const is_among_rows = axis == .y and self.stepsAreCells();
            const belongs_before = mirrored or (is_among_rows and box != null and self.hasOnlyALineAbove(box.?));
            const odd_step = if (is_among_rows and !belongs_before) @abs(further_after) else further_after;
            if (!takes_the_odd_pixel and !isDrawnApart(odd_step, if (belongs_before) -1 else 1)) return;
            try self.report(kind, axis, named, box, insets, insets_placed);
        }

        fn hasOnlyALineAbove(self: *const Self, box: Index) bool {
            const decoration = self.frame.decorationOf(box) orelse return false;
            const border = decoration.border orelse return false;
            return border.widths.top > 0 and border.widths.bottom == 0 and self.frame.layoutOf(box).padding.top == 0;
        }

        fn judgeSizes(self: *Self, parent: Index, axis: zui.Axis) !void {
            const a = @intFromEnum(axis);
            var children = self.frame.children(parent);
            while (children.next()) |child| {
                const size = self.boxSizeOf(child, a) orelse continue;
                const declared = self.fixedSizeOf(child, axis) orelse continue;
                var earlier = self.frame.children(parent);
                while (earlier.next()) |sibling| {
                    if (sibling == child) break;
                    const other = self.boxSizeOf(sibling, a) orelse continue;
                    if (declared != self.fixedSizeOf(sibling, axis) or !isSame(size.placed, other.placed)) continue;
                    if (isDrawnApart(size.drawn, other.drawn)) try self.report(.size, axis, child, sibling, .{ other.drawn, size.drawn }, .{ other.placed, size.placed });
                    break;
                }
            }
        }

        fn fixedSizeOf(self: *const Self, element: Index, axis: zui.Axis) ?f32 {
            const sizing = self.sizingOf(element, axis);
            return if (sizing.rule == .fixed) sizing.amount else null;
        }

        fn boxSizeOf(self: *const Self, element: Index, a: usize) ?struct { placed: f32, drawn: f32 } {
            if (!self.isBox(element)) return null;
            const edges = self.drawn[element].edges.?[a];
            return .{ .placed = self.unrounded.size[element][a] * self.steps[a], .drawn = edges[1] - edges[0] };
        }

        const Gap = struct { after: Index, placed: f32, drawn: f32 };

        /// The drawn gaps between neighbours that lie the declared gap apart.
        const Gaps = struct {
            survey: *const Self,
            axis: zui.Axis,
            declared: f32,
            children: FlowChildren,
            previous: ?Part = null,

            fn next(gaps: *Gaps) ?Gap {
                while (gaps.children.next()) |child| {
                    const part = gaps.survey.partOf(child, gaps.axis);
                    defer gaps.previous = part;
                    const neighbour = gaps.previous orelse continue;
                    const forward = neighbour.placed[0] <= part.placed[0];
                    const first = if (forward) neighbour else part;
                    const second = if (forward) part else neighbour;
                    const placed = second.placed[0] - first.placed[1];
                    if (!isSame(placed, gaps.declared)) continue;
                    const end = first.drawn[1] orelse continue;
                    const start = second.drawn[0] orelse continue;
                    return .{ .after = child, .placed = placed, .drawn = start - end };
                }
                return null;
            }
        };

        fn gapsOf(self: *const Self, parent: Index, axis: zui.Axis) Gaps {
            return .{ .survey = self, .axis = axis, .declared = self.unrounded.layoutOf(parent).child_gap * self.steps[@intFromEnum(axis)], .children = self.flowChildren(parent) };
        }

        fn judgeGaps(self: *Self, parent: Index, axis: zui.Axis) !void {
            const usual = self.usualGap(parent, axis) orelse return;
            var gaps = self.gapsOf(parent, axis);
            while (gaps.next()) |gap| {
                if (isDrawnApart(gap.drawn, usual)) try self.report(.gap, axis, gap.after, parent, .{ usual, gap.drawn }, .{ gaps.declared, gap.placed });
            }
        }

        /// Null for a row without gaps to compare.
        fn usualGap(self: *const Self, parent: Index, axis: zui.Axis) ?f32 {
            var gaps = self.gapsOf(parent, axis);
            if (gaps.declared < 0) return null;
            if (gaps.declared == 0) return 0;
            const Tally = struct { drawn: f32, count: u32 };
            var tallies: [8]Tally = undefined;
            var tally_count: usize = 0;
            while (gaps.next()) |gap| {
                for (tallies[0..tally_count]) |*tally| {
                    if (isDrawnApart(tally.drawn, gap.drawn)) continue;
                    tally.count += 1;
                    break;
                } else if (tally_count < tallies.len) {
                    tallies[tally_count] = .{ .drawn = gap.drawn, .count = 1 };
                    tally_count += 1;
                }
            }
            if (tally_count == 0) return null;
            var usual = tallies[0];
            for (tallies[1..tally_count]) |tally| if (tally.count > usual.count) {
                usual = tally;
            };
            return usual.drawn;
        }

        /// Children that start, or end, where the parent's content box does,
        /// against each other, and against the parent where it has no padding.
        fn judgeEdges(self: *Self, parent: Index, axis: zui.Axis) !void {
            const a = @intFromEnum(axis);
            const box = self.placedEdges(parent, axis);
            const padding = self.paddingOf(parent, axis);
            for (0..2) |side| {
                const shared = if (side == 0) box[0] + padding[0] else box[1] - padding[1];
                const Reference = struct { edge: f32, by: Index };
                var reference: ?Reference = if (padding[side] == 0 and self.isBox(parent)) .{ .edge = self.drawn[parent].edges.?[a][side], .by = parent } else null;
                var children = self.flowChildren(parent);
                while (children.next()) |child| {
                    const part = self.partOf(child, axis);
                    const edge = part.drawn[side] orelse continue;
                    if (!isSame(part.placed[side], shared)) continue;
                    const matched = reference orelse {
                        reference = .{ .edge = edge, .by = part.drawn_by[side] };
                        continue;
                    };
                    if (isDrawnApart(edge, matched.edge)) try self.report(.edge, axis, part.drawn_by[side], matched.by, .{ matched.edge, edge }, .{ shared, part.placed[side] });
                }
            }
        }

        const Label = struct { element: Index, ink: Ink };

        /// The line of letters `element` shows, or the first of a row of them,
        /// through undrawn elements; null where it shows anything more, and
        /// for a control, whose label is centered in its own box.
        fn lineIn(self: *const Self, element: Index) ?Label {
            if (self.frame.kindOf(element) == .text) {
                const ink = self.inkOf(element) orelse return null;
                return if (ink.baseline != null) .{ .element = element, .ink = ink } else null;
            }
            if (self.isBox(element) or self.takesInput(element)) return null;
            var children = self.flowChildren(element);
            const first = self.lineIn(children.next() orelse return null) orelse return null;
            while (children.next()) |child| if (self.frame.flags[element].top_to_bottom or self.lineIn(child) == null) return null;
            return first;
        }

        fn shareALine(self: *const Self, first: Index, second: Index) bool {
            const above = self.placedEdges(first, .y);
            const below = self.placedEdges(second, .y);
            return above[0] < below[1] and below[0] < above[1];
        }

        fn judgeBaselines(self: *Self, row: Index) !void {
            var neighbour: ?Label = null;
            var children = self.flowChildren(row);
            while (children.next()) |child| {
                const label = self.lineIn(child) orelse continue;
                defer neighbour = label;
                const other = neighbour orelse continue;
                if (!self.shareALine(other.element, label.element)) continue;
                const baselines: [2]f32 = .{ other.ink.baseline.?, label.ink.baseline.? };
                if (isDrawnApart(baselines[0], baselines[1])) try self.report(.baseline, .y, label.element, other.element, baselines, .{ self.placedEdges(other.element, .y)[0], self.placedEdges(label.element, .y)[0] });
            }
        }

        const FirstLine = struct { element: Index, boxes_around: u32 };

        /// The line of letters `element` begins with, through the rows and
        /// boxes that start with it.
        fn firstLineIn(self: *const Self, element: Index) ?FirstLine {
            if (self.frame.kindOf(element) == .text) {
                const ink = self.inkOf(element) orelse return null;
                return if (ink.baseline != null) .{ .element = element, .boxes_around = 0 } else null;
            }
            if (self.frame.layoutOf(element).child_alignment.axis(.x) != .start) return null;
            if (self.frame.flags[element].top_to_bottom and self.flowCount(element) > 1) return null;
            var children = self.flowChildren(element);
            const inner = self.firstLineIn(children.next() orelse return null) orelse return null;
            return .{ .element = inner.element, .boxes_around = inner.boxes_around + @intFromBool(self.isBox(element) or self.takesInput(element)) };
        }

        fn judgeLabelEdges(self: *Self, column: Index) !void {
            if (self.frame.layoutOf(column).child_alignment.axis(.x) != .start) return;
            const side = @intFromBool(self.frame.flags[column].reversed);
            var neighbour: ?FirstLine = null;
            var children = self.flowChildren(column);
            while (children.next()) |child| {
                const line = self.firstLineIn(child) orelse continue;
                defer neighbour = line;
                const above = neighbour orelse continue;
                if (above.boxes_around != line.boxes_around) continue;
                const other = above.element;
                const label = line.element;
                const edges: [2]f32 = .{ self.drawn[other].edges.?[0][side], self.drawn[label].edges.?[0][side] };
                const least_indent = @min(self.textSizeOf(other, .x), self.textSizeOf(label, .x)) / 2;
                if (isDrawnApart(edges[0], edges[1]) and @abs(edges[0] - edges[1]) < least_indent) try self.report(.label_edge, .x, label, other, edges, .{ self.placedEdges(other, .x)[side], self.placedEdges(label, .x)[side] });
            }
        }

        /// A leaf or a row that takes the keyboard or the pointer, rather than
        /// a column that stacks such controls.
        fn isControl(self: *const Self, element: Index) bool {
            if (self.frame.flags[element].top_to_bottom and self.flowCount(element) > 1) return false;
            for (element..self.frame.subtree_end[element]) |inside| if (self.takesInput(@intCast(inside))) return true;
            return false;
        }

        fn takesInput(self: *const Self, element: Index) bool {
            const flags = self.frame.flags[element];
            return flags.interactive or flags.focusable;
        }

        fn judgeRowMiddles(self: *Self, row: Index) !void {
            var neighbour: ?Index = null;
            var children = self.flowChildren(row);
            while (children.next()) |child| {
                if (self.stretches(child, .y) or !self.isControl(child)) {
                    neighbour = null;
                    continue;
                }
                defer neighbour = child;
                const other = neighbour orelse continue;
                if (!self.shareALine(other, child)) continue;
                const steps = self.steps[1];
                var middles: [2]f32 = undefined;
                var placed: [2]f32 = undefined;
                for ([_]Index{ other, child }, &middles, &placed) |control, *middle, *placed_middle| {
                    const rect = self.frame.inspect(control).rect;
                    middle.* = (rect.y + rect.height / 2) * steps;
                    const edges = self.placedEdges(control, .y);
                    placed_middle.* = (edges[0] + edges[1]) / 2;
                }
                if (@abs(middles[0] - middles[1]) > most_a_whole_pixel_cannot_mend / 2.0) try self.report(.row_middle, .y, child, other, middles, placed);
            }
        }

        fn report(self: *Self, kind: MisplacementKind, axis: zui.Axis, element: Index, against: ?Index, drawn: [2]f32, placed: [2]f32) !void {
            try self.found.append(self.gpa, .{
                .kind = kind,
                .axis = axis,
                .element = element,
                .id = self.frame.element_id[element],
                .against = against,
                .against_id = if (against) |other| self.frame.element_id[other] else 0,
                .drawn = drawn,
                .placed = placed,
                .label = self.labelOf(element),
            });
        }

        fn labelOf(self: *const Self, element: Index) []const u8 {
            var named = element;
            while (named != root) : (named = self.frame.parent[named]) {
                for (self.nodes) |node| if (node.id == self.frame.element_id[named] and node.label.len != 0) return node.label;
                for (named..self.frame.subtree_end[named]) |inside| switch (self.frame.inspect(@intCast(inside)).content) {
                    .text => |text| if (text.bytes.len != 0) return text.bytes,
                    else => {},
                };
            }
            return "";
        }
    };
}
