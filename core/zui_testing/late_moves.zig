const std = @import("std");
const zui = @import("zui");

pub const LateMoveKind = enum {
    /// In sight in the later frame, and not declared in the first.
    appeared,
    /// In sight in the first frame, and not declared in the later one.
    vanished,
    moved,
    resized,
};

/// A part of a fresh screen that a later frame placed otherwise than the first.
pub fn LateMove(comptime Index: type) type {
    return struct {
        kind: LateMoveKind,
        /// In the later frame, or in the first for a part that vanished.
        element: Index,
        /// The element's id hash.
        id: u64,
        /// The nearest element at or around it that was declared with an id.
        named: zui.Id,
        first: ?zui.Rect,
        later: ?zui.Rect,

        pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
            try writer.print("{t}: element {d} ({x}) in {x}", .{ self.kind, self.element, self.id, self.named.hash });
            if (@TypeOf(self.named.debug_name) != void) try writer.print(" \"{s}\"", .{self.named.debug_name});
            for ([_]?zui.Rect{ self.first, self.later }, [_][]const u8{ "first", "later" }) |rect, when| {
                if (rect) |placed| try writer.print(", {s} {d:.2} {d:.2} {d:.2}x{d:.2}", .{ when, placed.x, placed.y, placed.width, placed.height });
            }
        }
    };
}

/// Each element of a fresh screen that `later` places or sizes otherwise than
/// `first`, the frame the screen opened in, so a person sees it jump. A part
/// is measured from what holds it, its parent or what it floats beside, so one
/// that only follows what holds it is not listed; nor is one out of sight in
/// both frames, such as a row a list declares ahead. Draw both frames at one
/// instant with motion reduced, so nothing between them is an animation. The
/// caller frees the list.
///
/// ```zig
/// const found = try zui_testing.findLateMoves(std.testing.allocator, first, third);
/// defer std.testing.allocator.free(found);
/// try std.testing.expectEqual(0, found.len);
/// ```
pub fn findLateMoves(gpa: std.mem.Allocator, first: anytype, later: @TypeOf(first)) std.mem.Allocator.Error![]LateMove(@TypeOf(first.elementCount())) {
    const Index = @TypeOf(first.elementCount());
    var found: std.ArrayList(LateMove(Index)) = .empty;
    errdefer found.deinit(gpa);
    const first_views = try viewsOf(gpa, first);
    defer gpa.free(first_views);
    const later_views = try viewsOf(gpa, later);
    defer gpa.free(later_views);
    var first_elements = try elementsById(gpa, first);
    defer first_elements.deinit(gpa);
    var later_elements = try elementsById(gpa, later);
    defer later_elements.deinit(gpa);

    for (1..later.elementCount()) |position| {
        const element: Index = @intCast(position);
        const placed = later.inspect(element).rect;
        const in_sight = isInSight(placed, later_views[element]);
        const before = first_elements.get(later.element_id[element]) orelse {
            if (in_sight) try found.append(gpa, lateMove(later, element, .appeared, null, placed));
            continue;
        };
        const placed_before = first.inspect(before).rect;
        if (!in_sight and !isInSight(placed_before, first_views[before])) continue;
        const was_resized = differs(placed.width, placed_before.width) or differs(placed.height, placed_before.height);
        const offset = offsetFromHolder(later, element);
        const offset_before = offsetFromHolder(first, before);
        const has_moved = differs(offset[0], offset_before[0]) or differs(offset[1], offset_before[1]);
        if (was_resized or has_moved) try found.append(gpa, lateMove(later, element, if (was_resized) .resized else .moved, placed_before, placed));
    }
    for (1..first.elementCount()) |position| {
        const element: Index = @intCast(position);
        if (later_elements.contains(first.element_id[element])) continue;
        const placed = first.inspect(element).rect;
        if (isInSight(placed, first_views[element])) try found.append(gpa, lateMove(first, element, .vanished, placed, null));
    }
    return found.toOwnedSlice(gpa);
}

/// Parts known to be placed a frame late, which a test of late moves lets by.
pub const LateMoveException = struct {
    pub const Part = union(enum) {
        /// The element with this id and all inside it.
        inside: zui.Id,
        /// The element with this id alone.
        only: zui.Id,
        /// All inside any element whose id this makes of one around it, such
        /// as every scrollbar.
        child_of_any: *const fn (holder: zui.Id) zui.Id,
    };

    part: Part,
    because: []const u8,

    /// `frame` is the one `LateMove.element` indexes.
    ///
    /// ```zig
    /// const plot: zui_testing.LateMoveException = .{ .part = .{ .inside = .of("speed.plot") }, .because = "its marks are placed by its size" };
    /// if (!plot.covers(if (move.kind == .vanished) first else later, move.element)) return error.MovedLate;
    /// ```
    pub fn covers(exception: LateMoveException, frame: anytype, element: @TypeOf(frame.elementCount())) bool {
        switch (exception.part) {
            .only => |id| return frame.element_id[element] == id.hash,
            .inside => |id| {
                var around = element;
                while (around != 0) : (around = frame.parent[around]) if (frame.element_id[around] == id.hash) return true;
                return false;
            },
            .child_of_any => |childOf| {
                var around = element;
                while (around != 0) : (around = frame.parent[around]) {
                    var holder = around;
                    while (holder != 0) {
                        holder = frame.parent[holder];
                        if (childOf(.{ .hash = frame.element_id[holder] }).hash == frame.element_id[around]) return true;
                    }
                }
                return false;
            },
        }
    }
};

/// The scrollbars and edge fades of `zui_widgets`, which lie over what
/// scrolls and are drawn once a frame has measured it.
pub const scrollbar_exceptions: []const LateMoveException = &scrollbarExceptions(&.{
    Scrollbar.verticalTrack, Scrollbar.verticalThumb, Scrollbar.horizontalTrack, Scrollbar.horizontalThumb, Scrollbar.verticalFade, Scrollbar.horizontalFade,
});

fn scrollbarExceptions(comptime parts: []const *const fn (zui.Id) zui.Id) [parts.len]LateMoveException {
    var exceptions: [parts.len]LateMoveException = undefined;
    for (parts, &exceptions) |part, *exception| exception.* = .{ .part = .{ .child_of_any = part }, .because = "it lies over what scrolls, moving none of it, and shows once a frame has measured both" };
    return exceptions;
}

const Scrollbar = struct {
    fn verticalTrack(holder: zui.Id) zui.Id {
        return holder.child("vertical_track");
    }

    fn verticalThumb(holder: zui.Id) zui.Id {
        return verticalTrack(holder).child("thumb");
    }

    fn horizontalTrack(holder: zui.Id) zui.Id {
        return holder.child("horizontal_track");
    }

    fn horizontalThumb(holder: zui.Id) zui.Id {
        return horizontalTrack(holder).child("thumb");
    }

    fn verticalFade(holder: zui.Id) zui.Id {
        return holder.child("vertical_fade");
    }

    fn horizontalFade(holder: zui.Id) zui.Id {
        return holder.child("horizontal_fade");
    }
};

/// `frame.lookup` finds only the elements given an id.
fn elementsById(gpa: std.mem.Allocator, frame: anytype) std.mem.Allocator.Error!std.AutoHashMapUnmanaged(u64, @TypeOf(frame.elementCount())) {
    var elements: std.AutoHashMapUnmanaged(u64, @TypeOf(frame.elementCount())) = .empty;
    errdefer elements.deinit(gpa);
    try elements.ensureTotalCapacity(gpa, frame.elementCount());
    for (frame.element_id[0..frame.elementCount()], 0..) |id, element| elements.putAssumeCapacity(id, @intCast(element));
    return elements;
}

const tolerance = 0.01;

fn differs(a: f32, b: f32) bool {
    return @abs(a - b) > tolerance;
}

fn lateMove(frame: anytype, element: @TypeOf(frame.elementCount()), kind: LateMoveKind, first: ?zui.Rect, later: ?zui.Rect) LateMove(@TypeOf(frame.elementCount())) {
    var named = element;
    while (named != 0 and !frame.flags[named].explicit_id) named = frame.parent[named];
    return .{ .kind = kind, .element = element, .id = frame.element_id[element], .named = .{ .hash = frame.element_id[named], .debug_name = frame.element_name[named] }, .first = first, .later = later };
}

fn offsetFromHolder(frame: anytype, element: @TypeOf(frame.elementCount())) [2]f32 {
    const holder = holderOf(frame, element);
    const placed = frame.position[element];
    return .{ placed[0] - frame.position[holder][0], placed[1] - frame.position[holder][1] };
}

fn holderOf(frame: anytype, element: @TypeOf(frame.elementCount())) @TypeOf(frame.elementCount()) {
    const parent = frame.parent[element];
    if (!frame.isFloating(element)) return parent;
    return switch (frame.floatingOf(element).attach_to) {
        .parent => parent,
        .root => 0,
        .element => |target| frame.lookup(target.hash) orelse parent,
    };
}

/// The part of the window each element can be seen through.
fn viewsOf(gpa: std.mem.Allocator, frame: anytype) std.mem.Allocator.Error![]zui.Rect {
    const views = try gpa.alloc(zui.Rect, frame.elementCount());
    const window = frame.inspect(0).rect;
    views[0] = window;
    for (views[1..], 1..) |*view, position| {
        const element: @TypeOf(frame.elementCount()) = @intCast(position);
        const holder = holderOf(frame, element);
        const escapes = frame.isFloating(element) and frame.floatingOf(element).clip == .none;
        view.* = if (escapes or holder >= element) window else clippedBy(views[holder], frame.flags[holder], frame.inspect(holder).rect);
    }
    return views;
}

fn clippedBy(view: zui.Rect, flags: anytype, bounds: zui.Rect) zui.Rect {
    const across = if (flags.clip_x or flags.scroll_x) overlap(view.x, view.width, bounds.x, bounds.width) else .{ view.x, view.width };
    const down = if (flags.clip_y or flags.scroll_y) overlap(view.y, view.height, bounds.y, bounds.height) else .{ view.y, view.height };
    return .{ .x = across[0], .y = down[0], .width = across[1], .height = down[1] };
}

fn overlap(start: f32, length: f32, other_start: f32, other_length: f32) [2]f32 {
    const from = @max(start, other_start);
    return .{ from, @max(@min(start + length, other_start + other_length) - from, 0) };
}

fn isInSight(placed: zui.Rect, view: zui.Rect) bool {
    return reaches(placed.x, placed.width, view.x, view.width) and reaches(placed.y, placed.height, view.y, view.height);
}

fn reaches(start: f32, length: f32, view_start: f32, view_length: f32) bool {
    if (view_length <= 0) return false;
    if (length <= 0) return start >= view_start and start <= view_start + view_length;
    return start + length > view_start + tolerance and start < view_start + view_length - tolerance;
}
