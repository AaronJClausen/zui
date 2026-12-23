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
};

/// How many of each kind, written `.{ .gap = 2 }`.
pub const MisplacementCounts = std.enums.EnumFieldStruct(MisplacementKind, u32, 0);

pub fn countMisplacements(counts: *MisplacementCounts, found: anytype) void {
    for (found) |misplacement| switch (misplacement.kind) {
        inline else => |kind| @field(counts, @tagName(kind)) += 1,
    };
}

/// The kinds of which `counted` has more than `recorded`.
pub fn risenMisplacements(counted: MisplacementCounts, recorded: MisplacementCounts) std.EnumSet(MisplacementKind) {
    var risen: std.EnumSet(MisplacementKind) = .initEmpty();
    inline for (comptime std.enums.values(MisplacementKind)) |kind| {
        if (@field(counted, @tagName(kind)) > @field(recorded, @tagName(kind))) risen.insert(kind);
    }
    return risen;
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
        /// this one's; or the other's edge and this one's.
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
};

/// Finds where a glyph renderer that places runs as `glyphs`, the
/// `zui_glyphs` module, puts a line's ink on the pixel grid. A run with a
/// letter or a digit reaches from a capital's top to the baseline, so a
/// descender does not count as a misplacement; any other, such as an icon,
/// is measured by its own ink.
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
                const covered = self.edgesOf(placed.font, placed.glyph, run, bounds.x + placed.pen_x, baseline, scale) orelse continue;
                has_letters = has_letters or isLetterOrDigit(placed.codepoint);
                const before = ink orelse covered;
                ink = .{
                    .{ @min(before[0][0], covered[0][0]), @max(before[0][1], covered[0][1]) },
                    .{ @min(before[1][0], covered[1][0]), @max(before[1][1], covered[1][1]) },
                };
            }
            var found = ink orelse return null;
            if (has_letters) {
                const capital = self.edgesOf(line.style.font, self.fonts.glyphIndex(line.style.font, 'H'), run, bounds.x, baseline, scale) orelse return null;
                found[1] = capital[1];
            }
            return .{ .edges = found };
        }

        fn edgesOf(self: Self, font: anytype, glyph: anytype, run: glyphs.RunMetrics, pen_x: f32, baseline: f32, scale: f32) ?[2][2]f32 {
            const box = self.fonts.glyphBox(font, glyph, @floatFromInt(run.pixel_size));
            if (box.width == 0 or box.height == 0) return null;
            const pixels_per_raster_pixel = run.units_per_raster_pixel * scale;
            const left = glyphs.snapToPixel(pen_x, scale) * scale + @as(f32, @floatFromInt(box.offset_from_pen[0])) * pixels_per_raster_pixel;
            const top = baseline * scale + @as(f32, @floatFromInt(box.offset_from_pen[1])) * pixels_per_raster_pixel;
            const blank = self.blankMarginsOf(font, glyph, run.pixel_size, box);
            return .{
                .{ left + blank[0][0] * pixels_per_raster_pixel, left + (@as(f32, @floatFromInt(box.width)) - blank[0][1]) * pixels_per_raster_pixel },
                .{ top + blank[1][0] * pixels_per_raster_pixel, top + (@as(f32, @floatFromInt(box.height)) - blank[1][1]) * pixels_per_raster_pixel },
            };
        }

        /// How much of the box's outermost columns and rows the glyph leaves
        /// uncovered, so a faintly covered pixel does not count as a whole one.
        fn blankMarginsOf(self: Self, font: anytype, glyph: anytype, pixel_size: u16, box: glyphs.GlyphBox) [2][2]f32 {
            const none: [2][2]f32 = @splat(@splat(0));
            var coverage: [256 * 256]u8 = undefined;
            var scratch: [256 * 1024]u8 align(16) = undefined;
            if (box.width * box.height > coverage.len) return none;
            if (!self.fonts.rasterize(font, glyph, @floatFromInt(pixel_size), box, &coverage, box.width, &scratch)) return none;
            var most: [2][2]u8 = @splat(@splat(0));
            for (0..box.height) |row| for (0..box.width) |column| {
                const covered = coverage[row * box.width + column];
                if (column == 0) most[0][0] = @max(most[0][0], covered);
                if (column + 1 == box.width) most[0][1] = @max(most[0][1], covered);
                if (row == 0) most[1][0] = @max(most[1][0], covered);
                if (row + 1 == box.height) most[1][1] = @max(most[1][1], covered);
            };
            var blank = none;
            for (&blank, most) |*sides, covered| for (sides, covered) |*side, side_covered| {
                side.* = 1 - @as(f32, @floatFromInt(side_covered)) / 255;
            };
            return blank;
        }

        fn isLetterOrDigit(codepoint: u21) bool {
            const first_private_use = 0xe000;
            return (codepoint < 0x80 and std.ascii.isAlphanumeric(@intCast(codepoint))) or (codepoint >= 0xc0 and codepoint < 0x2000) or (codepoint >= 0x3040 and codepoint < first_private_use);
        }
    };
}

/// The places where parts that `frame`'s layouts make equal differ by a
/// device pixel or more once drawn, judged by the snapped bounds of its
/// commands. An odd pixel left over beside centered content, or content that
/// cannot stretch, belongs after it: to its right or below, or in a mirrored
/// row to its left. `unrounded` declares what `frame` does at a scale some
/// thousand times as fine, so that it holds the lengths as they are before
/// the layout rounds them to `frame`'s pixels. `nodes` name the findings,
/// and may be empty. `ink` is `{}`, or finds a text's ink as `GlyphInk`
/// does. The caller frees what is returned.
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
            const edges = self.pixelsOf(bounds);
            if (comptime std.mem.eql(u8, command, "text")) {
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
            var part: Part = .{ .placed = self.placedEdges(element, axis), .drawn = .{ null, null }, .drawn_by = .{ element, element } };
            if (self.drawn[element].edges) |edges| {
                part.drawn = .{ edges[a][0], edges[a][1] };
                if (axis == .x and self.drawn[element].lines != 0) self.narrowToLines(element, &part);
                return part;
            }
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
            if (along) try self.judgeGaps(element, axis);
            if (self.frame.flags[element].wraps) return;
            if (!self.frame.flags[element].scrolls(axis)) try self.judgeEdges(element, axis);
            if (along and count > 1) return self.judgeGroup(element, axis);
            var children = self.flowChildren(element);
            while (children.next()) |child| {
                if (self.drawn[child].edges == null) continue;
                try self.judgeMiddle(child, child, element, self.partOf(child, axis), axis, self.stretches(child, axis));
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

        const Around = struct { box: ?Index, kind: MisplacementKind };

        /// What `content` lies in the middle of, and by what declaration, or
        /// null; `single` is null for a group of several children, whose
        /// parent is `parent`.
        fn around(self: *const Self, single: ?Index, parent: Index, content: [2]f32, axis: zui.Axis) ?Around {
            const a = @intFromEnum(axis);
            if (single) |element| if (self.frame.flags[element].floating) {
                const floating = self.unrounded.floatingOf(element);
                const attached = floating.attach_point.fractions();
                const anchor = floating.anchor.fractions();
                if (attached[a] != 0.5 or anchor[a] != 0.5 or floating.offset[a] != 0) return null;
                return .{ .box = self.targetOf(element), .kind = .floating_centering };
            };
            const padding = self.paddingOf(parent, axis);
            if (padding[0] != padding[1]) return null;
            const box = self.placedEdges(parent, axis);
            const before = content[0] - box[0];
            const after = box[1] - content[1];
            if (!isSame(before, after)) return null;
            if (isSame(before, padding[0])) return .{ .box = parent, .kind = .inset };
            const is_centered = self.frame.layoutOf(parent).child_alignment.axis(axis) == .center or
                (single != null and self.frame.kindOf(single.?) == .text);
            return if (is_centered and before > padding[0]) .{ .box = parent, .kind = .centering } else null;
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
            var parent = first_parent;
            var placed = content.placed;
            var mirrored = false;
            const box: ?Index = while (true) {
                const outer = self.around(inner, parent, placed, axis) orelse return;
                kind = @enumFromInt(@max(@intFromEnum(kind), @intFromEnum(outer.kind)));
                mirrored = mirrored or (axis == .x and self.frame.flags[parent].reversed);
                if (outer.kind != .floating_centering) is_lone = is_lone and self.flowCount(parent) == 1;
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
            if (isSame(insets_placed[0], 0)) return;

            if (is_lone) if (self.inkOf(named)) |ink| {
                const insets: [2]f32 = .{ ink.edges[a][0] - outer_drawn[0], outer_drawn[1] - ink.edges[a][1] };
                if (@abs(insets[1] - insets[0]) > most_a_whole_pixel_cannot_mend) try self.report(.ink, axis, named, box, insets, insets_placed);
            };
            const start = content.drawn[0] orelse return;
            const end = content.drawn[1] orelse return;
            const insets: [2]f32 = .{ start - outer_drawn[0], outer_drawn[1] - end };
            const further_after = insets[1] - insets[0];
            if (!isDrawnApart(further_after, 0)) return;
            const takes_the_odd_pixel = kind == .inset and stretching;
            if (!takes_the_odd_pixel and !isDrawnApart(further_after, if (mirrored) -1 else 1)) return;
            try self.report(kind, axis, named, box, insets, insets_placed);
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
