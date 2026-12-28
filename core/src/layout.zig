const std = @import("std");
const style = @import("style.zig");
const text = @import("text.zig");
const interaction = @import("interaction.zig");
const parallel_measure = @import("parallel_measure.zig");
const TraceZone = @import("trace.zig").TraceZone;

const Axis = style.Axis;
/// A length along each axis.
const Pair = @Vector(2, f32);
const tolerance = text.tolerance;
const larger = style.larger;
const smaller = style.smaller;
const clampSize = style.clampSize;

/// Each pass is its own function: inlined into one body they ran 3% slower on
/// the 4,096-box benchmark, fused into four loops 17% slower.
pub fn run(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    runPass(Ui, .measure_text, measureTexts, .{ Ui, ui, frame });
    if (frame.traits.expects_fractions) return @call(.never_inline, placeExpectingFractions, .{ Ui, ui, frame });
    if (!placeWithoutRounding(Ui, ui, frame, .unit_scale)) @call(.never_inline, placeAgainInSteps, .{ Ui, ui, frame });
}

/// Whether the viewport is whole device pixels, one to a layout unit.
pub inline fn hasUnitScaleAndWholeViewport(frame: anytype) bool {
    const lengths = std.simd.join(@as(Pair, frame.pixels_per_unit), @as(Pair, frame.params.viewport));
    return @reduce(.And, @select(f32, [4]bool{ true, true, false, false }, @as(@Vector(4, f32), @splat(1)), @floor(lengths)) == lengths);
}

fn placeExpectingFractions(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    const per_unit: Pair = frame.pixels_per_unit;
    if (@reduce(.Or, @floor(per_unit) != per_unit) or lengthsPutABoxOffWholeSteps(Ui, frame)) {
        placeInSteps(Ui, ui, frame);
    } else if (placeWithoutRounding(Ui, ui, frame, .whole_scale)) {
        ui.memory.rounding.last_frame_had_fractions = false;
    } else placeAgainInSteps(Ui, ui, frame);
}

fn placeAgainInSteps(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    forgetSizes(Ui, ui, frame);
    placeInSteps(Ui, ui, frame);
}

fn forgetSizes(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    frame.line_count = 0;
    frame.text_bytes_used -= ui.memory.rounding.cut_text_bytes;
    const needed = &frame.diagnostics.needed;
    needed.set(.max_text_bytes, needed.get(.max_text_bytes) - ui.memory.rounding.cut_text_bytes_needed);
    ui.memory.rounding.cut_text_bytes = 0;
    ui.memory.rounding.cut_text_bytes_needed = 0;
    @memset(frame.size[0..frame.element_count], .{ 0, 0 });
    @memset(frame.min_size[0..frame.element_count], .{ 0, 0 });
}

fn placeInSteps(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    ui.memory.rounding.last_frame_had_fractions = true;
    if (stepsAreCells(frame.pixels_per_unit)) @call(.never_inline, makeRoomForRows, .{ Ui, frame });
    roundLengths(Ui, frame);
    sizeEverything(Ui, ui, frame);
    runPass(Ui, .position, positionInSteps, .{ Ui, ui, frame });
    runPass(Ui, .position, dropSumErrors, .{ Ui, frame });
}

/// Says yes only where `placeWithoutRounding` would find a box off them, so
/// what the last frame was changes no frame's layout.
fn lengthsPutABoxOffWholeSteps(comptime Ui: type, frame: *const Ui.Frame) bool {
    const x: Steps = .of(frame, .x);
    const y: Steps = .of(frame, .y);
    for (0..frame.element_count) |index| {
        const element: Ui.Index = @intCast(index);
        if (Ui.has_text and frame.kindOf(element) == .text) continue;
        const declared = frame.layoutOf(element);
        const width = declared.sizing.width;
        const height = declared.sizing.height;
        if ((width.rule == .fixed and !x.areWhole(width.amount)) or (height.rule == .fixed and !y.areWhole(height.amount))) return true;
        if (wraps(Ui, frame, element)) continue;
        const flow_count = frame.child_counts[element].in_flow;
        if (flow_count > 1 and !(if (declared.direction.axis() == .x) x else y).areWhole(declared.child_gap)) return true;
        const padding = declared.padding;
        if (flow_count > 0 and ((!x.areWhole(padding.left) and !x.areWhole(padding.right)) or (!y.areWhole(padding.top) and !y.areWhole(padding.bottom)))) return true;
    }
    return false;
}

/// Lays out lengths as declared. Returns whether every element landed on
/// whole device steps.
inline fn placeWithoutRounding(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, comptime grid: Grid) bool {
    sizeEverything(Ui, ui, frame);
    const positioning = Ui.Tracing.begin(.position);
    defer positioning.end();
    return @call(.never_inline, position, .{ Ui, ui, frame, grid }) and !frame.traits.hid_a_fraction;
}

inline fn sizeEverything(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    sizeOnce(Ui, ui, frame);
    if (frame.traits.follows_sizes) @call(.never_inline, settleFollowedSizes, .{ Ui, ui, frame });
}

inline fn sizeOnce(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    runPass(Ui, .fit_widths, fit, .{ Ui, frame, .x, {} });
    if (frame.traits.shares_widths) runPass(Ui, .fit_widths, fitTracks, .{ Ui, frame, &ui.memory.width_tracks });
    runPass(Ui, .distribute_widths, distribute, .{ Ui, frame, .x });
    runPass(Ui, .wrap_text, wrapTexts, .{ Ui, ui, frame });
    runPass(Ui, .fit_heights, fit, .{ Ui, frame, .y, {} });
    runPass(Ui, .distribute_heights, distribute, .{ Ui, frame, .y });
}

fn dropSumErrors(comptime Ui: type, frame: *Ui.Frame) void {
    const boxes_at_once = 4;
    const Lengths = @Vector(2 * boxes_at_once, f32);
    const steps_per_unit = std.simd.repeat(2 * boxes_at_once, @as(Pair, frame.pixels_per_unit));
    const units_per_step = @as(Lengths, @splat(1)) / steps_per_unit;
    const in_groups = frame.element_count - frame.element_count % boxes_at_once;
    const position_groups: [][boxes_at_once][2]f32 = @ptrCast(frame.position[0..in_groups]);
    const size_groups: [][boxes_at_once][2]f32 = @ptrCast(frame.size[0..in_groups]);
    for (position_groups, size_groups) |*positions, *sizes| {
        inline for (.{ positions, sizes }) |boxes| {
            const lengths: *align(@alignOf(f32)) Lengths = @ptrCast(boxes);
            lengths.* = roundHalfUp(lengths.* * steps_per_unit) * units_per_step;
        }
    }
    for (frame.position[in_groups..frame.element_count], frame.size[in_groups..frame.element_count]) |*position_left, *size_left| {
        inline for (.{ position_left, size_left }) |box| {
            box.* = roundHalfUp(@as(Pair, box.*) * @as(Pair, frame.pixels_per_unit)) * (@as(Pair, @splat(1)) / @as(Pair, frame.pixels_per_unit));
        }
    }
}

/// Whole device steps along one axis, given and returned in layout units.
const Steps = struct {
    per_unit: f32,

    inline fn of(frame: anytype, axis: Axis) Steps {
        return .{ .per_unit = frame.pixels_per_unit[@intFromEnum(axis)] };
    }

    fn areWhole(self: Steps, length: f32) bool {
        const steps = length * self.per_unit;
        return steps == @trunc(steps);
    }

    /// Beyond what sums of whole steps are off by.
    inline fn hasFraction(self: Steps, length: f32) bool {
        const steps = length * self.per_unit;
        return steps - @floor(steps + rounding_noise) > rounding_noise;
    }

    inline fn round(self: Steps, length: f32) f32 {
        return roundHalfUp(length * self.per_unit) / self.per_unit;
    }

    inline fn roundPair(self: Steps, lengths: Pair) Pair {
        const per_unit: Pair = @splat(self.per_unit);
        return roundToSteps(lengths, per_unit);
    }

    inline fn count(self: Steps, length: f32) f32 {
        return roundHalfUp(length * self.per_unit);
    }

    inline fn floor(self: Steps, length: f32) f32 {
        return @floor(length * self.per_unit + rounding_noise) / self.per_unit;
    }

    inline fn isOdd(self: Steps, length: f32) bool {
        const half = self.count(length) * 0.5;
        return half != @floor(half);
    }

    /// Where content sits in `free` space: centered content leaves the odd
    /// step after it.
    inline fn before(self: Steps, free: f32, alignment: style.Alignment) f32 {
        return larger(0, self.floor(free * alignment.fraction()));
    }

    /// As `before`, of the whole steps nearest to `free`.
    inline fn beforeRounded(self: Steps, free: f32, alignment: style.Alignment) f32 {
        return larger(0, @floor(self.count(free) * alignment.fraction())) / self.per_unit;
    }
};

/// In device steps. Sums of whole steps in layout units are off by their last
/// bits.
pub const rounding_noise = 1.0 / 512.0;

/// Two instructions on x86-64, where `@round`, which rounds halves away from
/// zero, takes four.
pub inline fn roundHalfUp(steps: anytype) @TypeOf(steps) {
    const half: @TypeOf(steps) = if (@typeInfo(@TypeOf(steps)) == .vector) @splat(0.5 + rounding_noise) else 0.5 + rounding_noise;
    return @floor(steps + half);
}

/// For a length whose parts are rounded: they can all be whole though it is
/// not.
inline fn noteHiddenFraction(frame: anytype, steps: Steps, length: f32) void {
    if (steps.hasFraction(length)) frame.traits.hid_a_fraction = true;
}

/// Rounds the shares of one length so that they add up to it: each takes up
/// what the shares before it left over.
const Shares = struct {
    steps: Steps,
    left_over: f32 = 0,

    /// Rounding halves up keeps `left_over` from moving a share that is whole.
    inline fn round(self: *Shares, share: f32) f32 {
        const exact = share * self.steps.per_unit + self.left_over;
        const whole = roundHalfUp(exact);
        self.left_over = exact - whole;
        return whole / self.steps.per_unit;
    }
};

/// A terminal's cells are taller than wide, unlike a pixel.
pub inline fn stepsAreCells(steps_per_unit: [2]f32) bool {
    return steps_per_unit[1] < steps_per_unit[0];
}

/// A line of text and a border's line each take one row of cells, whatever
/// height they are declared. A column that pads its content from its border by
/// less than half a row would lose the padding, and draw the border over its
/// first or last child.
fn makeRoomForRows(comptime Ui: type, frame: *Ui.Frame) void {
    const steps: Steps = .of(frame, .y);
    const row = 1 / steps.per_unit;
    if (Ui.has_text) for (frame.texts[0..frame.text_count]) |*record| {
        record.metrics.line_height = row;
    };
    for (0..frame.element_count) |index| {
        const element: Ui.Index = @intCast(index);
        const decoration = frame.decorationOf(element) orelse continue;
        const border = decoration.border orelse continue;
        const declared = frame.layoutOf(element);
        const loses_top = border.widths.top > 0 and steps.count(declared.padding.top) == 0;
        const loses_bottom = border.widths.bottom > 0 and steps.count(declared.padding.bottom) == 0;
        if (declared.direction == .top_to_bottom and ((loses_top and declared.padding.top > 0) or (loses_bottom and declared.padding.bottom > 0))) {
            const padding = &ownLayoutOf(Ui, frame, element).padding;
            if (loses_top and padding.top > 0) padding.top = row;
            if (loses_bottom and padding.bottom > 0) padding.bottom = row;
        } else if (loses_top and border.widths.bottom == 0) {
            frame.flags[element].has_line_above = true;
        }
    }
}

/// The element's layout to change, copied if it is not the element's alone.
fn ownLayoutOf(comptime Ui: type, frame: *Ui.Frame, element: Ui.Index) *style.Layout {
    const declared = frame.layout[element];
    if (@intFromPtr(declared) -% @intFromPtr(&frame.layouts) < @intFromPtr(frame.next_layout) - @intFromPtr(&frame.layouts)) return @constCast(declared);
    const own = &frame.next_layout[0];
    own.* = declared.*;
    frame.layout[element] = own;
    frame.next_layout += 1;
    return own;
}

/// Replaces each element's lengths by whole device steps, so every sum of
/// them is whole.
fn roundLengths(comptime Ui: type, frame: *Ui.Frame) void {
    if (frame.floating_count > 0) @call(.never_inline, roundFloatingOffsets, .{ Ui, frame });
    if (Ui.features.flex_wrap and frame.traits.wraps_children) @call(.never_inline, roundLineGaps, .{ Ui, frame });
    const own_layouts = frame.layouts[0 .. frame.next_layout - &frame.layouts];
    const steps_per_unit = frame.pixels_per_unit;
    for (own_layouts) |*own| roundLayout(own, steps_per_unit);
    const text_count = if (Ui.has_text) frame.text_count else 0;
    if (own_layouts.len + text_count < frame.element_count + frame.padded_text_count) @call(.never_inline, roundSharedLayouts, .{ Ui, frame });
}

fn roundLineGaps(comptime Ui: type, frame: *Ui.Frame) void {
    const steps: Steps = .of(frame, .y);
    for (frame.flags[0..frame.element_count], frame.line_gaps[0..frame.element_count]) |flags, *line_gap| {
        if (flags.wraps) line_gap.* = steps.round(line_gap.*);
    }
}

/// Gives each element whose layout is not its own a rounded copy, one to a run
/// of elements that share it.
fn roundSharedLayouts(comptime Ui: type, frame: *Ui.Frame) void {
    const first_copy = frame.next_layout;
    var last_shared: ?*const style.Layout = null;
    for (0..frame.element_count) |index| {
        const element: Ui.Index = @intCast(index);
        if (Ui.has_text and frame.kindOf(element) == .text) continue;
        const declared = frame.layout[element];
        if (@intFromPtr(declared) -% @intFromPtr(&frame.layouts) < @intFromPtr(first_copy) - @intFromPtr(&frame.layouts)) continue;
        if (declared != last_shared) {
            last_shared = declared;
            frame.next_layout[0] = declared.*;
            roundLayout(&frame.next_layout[0], frame.pixels_per_unit);
            frame.next_layout += 1;
        }
        frame.layout[element] = &(frame.next_layout - 1)[0];
    }
}

inline fn roundLayout(layout: *style.Layout, steps_per_unit: Pair) void {
    comptime {
        for ([_][]const u8{ "rule", "amount", "min", "max" }, 0..) |field, lane| std.debug.assert(@offsetOf(style.Sizing, field) == lane * @sizeOf(f32));
        for ([_][]const u8{ "left", "right", "top", "bottom" }, 0..) |side, lane| std.debug.assert(@offsetOf(style.Edges, side) == lane * @sizeOf(f32));
        std.debug.assert(@offsetOf(style.Sizing2, "width") == 0 and @offsetOf(style.Sizing2, "height") == 4 * @sizeOf(f32));
    }
    const sizing: *align(@alignOf(f32)) @Vector(8, f32) = @ptrCast(&layout.sizing);
    const padding: *align(@alignOf(f32)) @Vector(4, f32) = @ptrCast(&layout.padding);
    const declared = sizing.*;
    const is_rule: @Vector(8, bool) = .{ true, false, false, false, true, false, false, false };
    const is_amount: @Vector(8, bool) = .{ false, true, false, false, false, true, false, false };
    const rules = @shuffle(u32, @as(@Vector(8, u32), @bitCast(declared)), undefined, [8]i32{ 0, 0, 0, 0, 4, 4, 4, 4 });
    const is_weight_share_or_ratio = is_amount & (rules != ruleInEveryLane(.fit)) & (rules != ruleInEveryLane(.fixed));

    const gap_in_rule_lanes = @select(f32, is_rule, @as(@Vector(8, f32), @splat(layout.child_gap)), declared);
    const rounded = roundToSteps(gap_in_rule_lanes, @shuffle(f32, steps_per_unit, undefined, [8]i32{ 0, 0, 0, 0, 1, 1, 1, 1 }));
    sizing.* = @select(f32, is_rule | is_weight_share_or_ratio, declared, rounded);
    layout.child_gap = if (layout.direction.axis() == .x) rounded[0] else rounded[4];
    padding.* = roundToSteps(padding.*, @shuffle(f32, steps_per_unit, undefined, [4]i32{ 0, 0, 1, 1 }));
}

inline fn ruleInEveryLane(rule: style.Sizing.Rule) @Vector(8, u32) {
    return @splat(@intFromEnum(rule));
}

inline fn roundToSteps(lengths: anytype, steps_per_unit: @TypeOf(lengths)) @TypeOf(lengths) {
    return roundHalfUp(lengths * steps_per_unit) / steps_per_unit;
}

/// Reads the parents' lengths as declared, so it runs before they are rounded.
fn roundFloatingOffsets(comptime Ui: type, frame: *Ui.Frame) void {
    var floatings_left = frame.floating_count;
    var element: Ui.Index = 0;
    while (floatings_left > 0) : (element += 1) {
        if (!frame.isFloating(element)) continue;
        roundFloatingOffset(Ui, frame, element, .{ .of(frame, .x), .of(frame, .y) });
        floatings_left -= 1;
    }
}

/// Inside a parent of a fixed length, the nearer of the two insets is rounded,
/// so equal insets on opposite sides round alike.
fn roundFloatingOffset(comptime Ui: type, frame: *Ui.Frame, floating: Ui.Index, steps: [2]Steps) void {
    const config = &frame.floatings[frame.floating_index[floating]];
    const attach = config.attach_point.fractions();
    const anchor = config.anchor.fractions();
    inline for (.{ Axis.x, Axis.y }) |axis| {
        const a = @intFromEnum(axis);
        const own = frame.sizingOf(floating, axis);
        const around = frame.sizingOf(frame.parent[floating], axis);
        const offset = config.offset[a];
        config.offset[a] = if (config.attach_to == .parent and own.rule == .fixed and around.rule == .fixed) placed: {
            const declared_before = around.amount * attach[a] - own.amount * anchor[a] + offset;
            const declared_after = around.amount - own.amount - declared_before;
            const box = steps[a].round(around.amount);
            const length = steps[a].round(own.amount);
            const free = box - length;
            const before = if (@abs(declared_before - declared_after) * steps[a].per_unit < rounding_noise)
                steps[a].floor(free * 0.5)
            else if (declared_before < declared_after)
                steps[a].round(declared_before)
            else
                free - steps[a].round(declared_after);
            break :placed before - steps[a].floor(box * attach[a] - length * anchor[a]);
        } else steps[a].round(offset);
    }
}

inline fn runPass(comptime Ui: type, comptime zone: TraceZone, comptime pass: anytype, arguments: anytype) void {
    const traced = Ui.Tracing.begin(zone);
    defer traced.end();
    @call(.never_inline, pass, arguments);
}

/// After `parallel_measure_threshold` text-contract calls in a frame, a
/// thread-safe contract measures the remaining misses in parallel. Warm frames
/// never reach it.
fn measureTexts(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    if (!Ui.has_text) return;
    const cache = &ui.memory.cache;
    const calls_before = cache.measure_calls;
    var switched_to_parallel = false;
    var run_count: u32 = 0;
    for (frame.texts[0..frame.text_count], 0..) |*record, text_index| {
        if (Ui.measures_in_parallel and !switched_to_parallel and cache.measure_calls - calls_before >= Ui.limits.parallel_measure_threshold) {
            switched_to_parallel = true;
            parallel_measure.prefetch(Ui, ui, frame.texts[text_index..frame.text_count], frame.text_bytes[0..frame.text_bytes_used], frame.params.zoom, Ui.limits.parallel_measure_threshold);
        }
        const content = frame.text_bytes[record.bytes_start..][0..record.bytes_len];
        record.string_index = @intCast(text.measureText(ui.measurer(record.style, frame.params.zoom), content, record.style.wrap, record.style.line_height, &ui.memory.run_widths, &run_count, &record.metrics));
    }
}

pub fn FlowChildren(comptime Ui: type) type {
    return struct {
        all_children: Ui.Frame.Children,
        has_floating: bool,

        fn init(frame: *const Ui.Frame, parent: Ui.Index) @This() {
            return .{
                .all_children = frame.children(parent),
                .has_floating = frame.child_counts[parent].in_flow != frame.child_counts[parent].all,
            };
        }

        fn between(frame: *const Ui.Frame, parent: Ui.Index, first: Ui.Index, end: Ui.Index) @This() {
            var children = init(frame, parent);
            children.all_children.next_child = first;
            children.all_children.end = end;
            return children;
        }

        pub fn next(self: *@This()) ?Ui.Index {
            while (self.all_children.next()) |child| {
                if (!self.has_floating or !self.all_children.frame.isFloating(child)) return child;
            }
            return null;
        }
    };
}

/// Valid once widths are distributed, which records `starts_line`.
pub fn Lines(comptime Ui: type) type {
    return struct {
        frame: *const Ui.Frame,
        row: Ui.Index,
        children: FlowChildren(Ui),
        next_first: ?Ui.Index,

        pub fn init(frame: *const Ui.Frame, row: Ui.Index) @This() {
            var children = FlowChildren(Ui).init(frame, row);
            const first = children.next();
            return .{ .frame = frame, .row = row, .children = children, .next_first = first };
        }

        pub fn next(self: *@This()) ?FlowChildren(Ui) {
            const first = self.next_first orelse return null;
            while (self.children.next()) |child| {
                if (self.frame.starts_line[child]) {
                    self.next_first = child;
                    return .between(self.frame, self.row, first, child);
                }
            }
            self.next_first = null;
            return .between(self.frame, self.row, first, self.frame.subtree_end[self.row]);
        }
    };
}

pub inline fn wraps(comptime Ui: type, frame: *const Ui.Frame, element: Ui.Index) bool {
    return Ui.features.flex_wrap and frame.flags[element].wraps;
}

fn gapsFor(child_gap: f32, flow_count: u32) f32 {
    return if (flow_count == 0) 0 else child_gap * @as(f32, @floatFromInt(flow_count - 1));
}

const ContentSize = struct { preferred: f32, min: f32, sizing: style.Sizing };

/// The elements that share widths in the frame being declared.
pub fn WidthTracks(comptime Index: type, comptime max_elements: u32) type {
    return struct {
        const Self = @This();

        pub const Member = struct {
            element: Index,
            track: Index,
            width: style.TrackWidth,
        };

        pub const Track = struct {
            id_hash: u64,
            width: f32 = 0,
            progress: enum(u8) { pending, waiting, ready, resolved } = .pending,
        };

        /// In declaration order. An element is a member once, and a track has
        /// a member, so neither array runs out before the elements do.
        members: [max_elements]Member,
        tracks: [max_elements]Track,
        member_count: u32,
        track_count: u32,

        pub fn clear(self: *Self) void {
            self.member_count = 0;
            self.track_count = 0;
        }

        /// The first track an element joins is the one it keeps.
        pub fn join(self: *Self, element: Index, id_hash: u64, width: style.TrackWidth) void {
            var place = self.member_count;
            while (place > 0 and self.members[place - 1].element >= element) : (place -= 1) {
                if (self.members[place - 1].element == element) return;
            }
            const track = self.trackOf(id_hash);
            std.mem.copyBackwards(Member, self.members[place + 1 .. self.member_count + 1], self.members[place..self.member_count]);
            self.members[place] = .{ .element = element, .track = track, .width = width };
            self.member_count += 1;
        }

        fn trackOf(self: *Self, id_hash: u64) Index {
            var index = self.track_count;
            while (index > 0) {
                index -= 1;
                if (self.tracks[index].id_hash == id_hash) return @intCast(index);
            }
            self.tracks[self.track_count] = .{ .id_hash = id_hash };
            self.track_count += 1;
            return @intCast(self.track_count - 1);
        }
    };
}

/// The elements that take a length from another's size in the frame being
/// declared.
pub fn SizeFollowers(comptime Index: type, comptime max_elements: u32) type {
    return struct {
        const Self = @This();

        pub const Taken = enum(u8) { end_padding, bottom_padding, least_width };

        pub const Follower = struct {
            element: Index,
            taken: Taken,
            id_hash: u64,
            followed_hash: u64,
            /// The padding to take, or the least width declared.
            declared: f32,
            /// What the element's layout holds now.
            length: f32,
        };

        /// Kept from one frame to the next: each starts from the length it
        /// ended the last with, so only a frame that changes one is sized
        /// again.
        followers: [max_elements]Follower,
        count: u32,
        kept_count: u32,

        pub fn startFrame(self: *Self) void {
            self.kept_count = self.count;
            self.count = 0;
        }

        /// Returns whether there was room.
        pub fn add(self: *Self, comptime Ui: type, frame: *Ui.Frame, element: Index, followed_hash: u64, taken: Taken, padding: f32) bool {
            if (self.count == max_elements) return false;
            const follower = &self.followers[self.count];
            const id_hash = frame.element_id[element];
            const is_kept = self.count < self.kept_count and follower.id_hash == id_hash and follower.followed_hash == followed_hash and follower.taken == taken;
            const steps: Steps = .of(frame, if (taken == .bottom_padding) .y else .x);
            const declared = steps.round(if (taken == .least_width) frame.layoutOf(element).sizing.width.min else padding);
            const expected = if (!is_kept or follower.length == 0) 0 else if (taken == .least_width) follower.length else declared;
            follower.* = .{ .element = element, .taken = taken, .id_hash = id_hash, .followed_hash = followed_hash, .declared = declared, .length = 0 };
            self.count += 1;
            take(Ui, frame, follower, expected);
            return true;
        }

        fn take(comptime Ui: type, frame: *Ui.Frame, follower: *Follower, length: f32) void {
            const own = ownLayoutOf(Ui, frame, follower.element);
            switch (follower.taken) {
                .end_padding => own.padding.right += length - follower.length,
                .bottom_padding => own.padding.bottom += length - follower.length,
                .least_width => own.sizing.width.min = smaller(own.sizing.width.max, larger(follower.declared, length)),
            }
            follower.length = length;
        }

        fn wantedLength(comptime Ui: type, frame: *const Ui.Frame, follower: *const Follower) f32 {
            const followed = frame.lookup(follower.followed_hash) orelse return 0;
            return switch (follower.taken) {
                .end_padding => if (overflows(Ui, frame, followed, .y)) follower.declared else 0,
                .bottom_padding => if (overflows(Ui, frame, followed, .x)) follower.declared else 0,
                .least_width => Steps.of(frame, .x).round(frame.size[followed][0]),
            };
        }
    };
}

const least_overflow = 0.5;

fn overflows(comptime Ui: type, frame: *const Ui.Frame, view: Ui.Index, comptime axis: Axis) bool {
    if (frame.child_counts[view].all == 0) return false;
    const a = @intFromEnum(axis);
    return frame.content_size[view][a] - frame.size[view][a] >= least_overflow;
}

/// Room taken for one scrollbar can make the other axis overflow, and no more.
const most_resizings = 4;

fn settleFollowedSizes(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    for (0..most_resizings) |resizing| {
        if (!takeFollowedSizes(Ui, frame, &ui.memory.size_followers, resizing == 0)) return;
        forgetSizes(Ui, ui, frame);
        sizeOnce(Ui, ui, frame);
    }
}

/// Returns whether any length changed. Padding once taken in a frame is kept
/// in it, since what it wrapped may fit without it.
fn takeFollowedSizes(comptime Ui: type, frame: *Ui.Frame, sizes: *Ui.SizeFollowers, may_drop_padding: bool) bool {
    var any_changed = false;
    for (sizes.followers[0..sizes.count]) |*follower| {
        const wanted = Ui.SizeFollowers.wantedLength(Ui, frame, follower);
        if (@abs(wanted - follower.length) <= tolerance) continue;
        if (wanted < follower.length and follower.taken != .least_width and !may_drop_padding) continue;
        Ui.SizeFollowers.take(Ui, frame, follower, wanted);
        any_changed = true;
    }
    return any_changed;
}

/// Fits the widths again for each level of tracks inside tracks, the innermost
/// first, so an outer track counts members already widened by an inner one.
fn fitTracks(comptime Ui: type, frame: *Ui.Frame, tracks: *Ui.Tracks) void {
    for (tracks.tracks[0..tracks.track_count]) |*track| track.* = .{ .id_hash = track.id_hash };
    keepWidthsInsideOwnTrack(Ui, frame, tracks);
    while (resolveInnermostTracks(Ui, frame, tracks)) {
        @memset(frame.size[0..frame.element_count], .{ 0, 0 });
        @memset(frame.min_size[0..frame.element_count], .{ 0, 0 });
        fit(Ui, frame, .x, tracks);
    }
}

/// A member held as wide as the one around it would widen that one again, by
/// its padding.
fn keepWidthsInsideOwnTrack(comptime Ui: type, frame: *const Ui.Frame, tracks: *Ui.Tracks) void {
    const members = tracks.members[0..tracks.member_count];
    for (members, 1..) |outer, first_inside| {
        if (outer.width == .own_uncounted) continue;
        for (members[first_inside..]) |*inner| {
            if (inner.element >= frame.subtree_end[outer.element]) break;
            if (inner.track == outer.track and inner.width == .shared) inner.width = .own;
        }
    }
}

/// Returns whether any track was left to resolve. Tracks that each wait for
/// another, their members inside one another's, are resolved together.
fn resolveInnermostTracks(comptime Ui: type, frame: *const Ui.Frame, tracks: *Ui.Tracks) bool {
    const members = tracks.members[0..tracks.member_count];
    const every_track = tracks.tracks[0..tracks.track_count];
    for (members, 1..) |outer, first_inside| {
        const track = &every_track[outer.track];
        if (track.progress != .pending or outer.width == .own_uncounted) continue;
        for (members[first_inside..]) |inner| {
            if (inner.element >= frame.subtree_end[outer.element]) break;
            if (inner.track != outer.track and every_track[inner.track].progress != .resolved) {
                track.progress = .waiting;
                break;
            }
        }
    }

    var any_waiting = false;
    var any_ready = false;
    for (every_track) |*track| switch (track.progress) {
        .pending => {
            track.progress = .ready;
            any_ready = true;
        },
        .waiting => any_waiting = true,
        .ready, .resolved => {},
    };
    if (!any_ready and !any_waiting) return false;
    for (every_track) |*track| {
        if (track.progress == .waiting) track.progress = if (any_ready) .pending else .ready;
    }

    for (members) |member| {
        const track = &every_track[member.track];
        if (track.progress == .ready and member.width != .own_uncounted) track.width = larger(track.width, frame.size[member.element][0]);
    }
    for (every_track) |*track| {
        if (track.progress == .ready) track.progress = .resolved;
    }
    return true;
}

fn widenToTrack(comptime Ui: type, frame: *Ui.Frame, tracks: *const Ui.Tracks, member: Ui.Tracks.Member) void {
    const track = tracks.tracks[member.track];
    if (track.progress != .resolved or member.width != .shared) return;
    const sizing = frame.sizingOf(member.element, .x);
    switch (sizing.rule) {
        .fit, .aspect_ratio => {
            const width = &frame.size[member.element][0];
            width.* = larger(width.*, clampSize(track.width, sizing.min, sizing.max));
        },
        .grow, .grow_from_min, .fixed, .percent => {},
    }
}

/// Runs backward, adding each element into its parent's `size` and `min_size`.
/// Relies on both being zero and unwritten on this axis before. `tracks` is
/// `{}` for the pass that every frame runs.
fn fit(comptime Ui: type, frame: *Ui.Frame, comptime axis: Axis, tracks: anytype) void {
    const a = @intFromEnum(axis);
    const widens_members = @TypeOf(tracks) != void;
    var members_left = if (widens_members) tracks.member_count else {};
    var index = frame.element_count;
    while (index > 0) {
        index -= 1;
        const element: Ui.Index = @intCast(index);
        if (Ui.has_text and frame.kindOf(element) == .text) fitText(Ui, frame, element, axis) else {
            const content = if (wraps(Ui, frame, element)) wrappedContentSize(Ui, frame, element, axis) else contentSize(Ui, frame, element, axis);
            const sizing = content.sizing;
            switch (sizing.rule) {
                // `aspect_ratio` shares this arm, after `grow_from_min`, to keep
                // the rules one range. An arm of its own made a jump table: 5.5%
                // slower `endFrame`.
                .fit, .grow, .grow_from_min, .aspect_ratio => if (axis == .y and sizing.rule == .aspect_ratio and sizing.amount > 0) {
                    const height = clampSize(Steps.of(frame, axis).round(frame.size[element][0] / sizing.amount), sizing.min, sizing.max);
                    frame.size[element][a] = height;
                    frame.min_size[element][a] = height;
                } else fitContent(Ui, frame, element, axis, content),
                .fixed => {
                    frame.size[element][a] = sizing.amount;
                    frame.min_size[element][a] = sizing.amount;
                },
                // Resolved in `distribute`. Adding it to a `fit` parent would be
                // circular.
                .percent => {
                    frame.size[element][a] = 0;
                    frame.min_size[element][a] = sizing.min;
                },
            }
            // A scrolled axis may be smaller than its content.
            if (frame.flags[element].scrolls(axis) and sizing.rule != .fixed) frame.min_size[element][a] = sizing.min;

            if (widens_members and members_left > 0 and tracks.members[members_left - 1].element == element) {
                members_left -= 1;
                widenToTrack(Ui, frame, tracks, tracks.members[members_left]);
            }
        }

        if (element == Ui.root_index or frame.isFloating(element)) continue;
        const parent = frame.parent[element];
        if (wraps(Ui, frame, parent)) continue;
        if (frame.flags[parent].top_to_bottom == (axis == .y)) {
            frame.size[parent][a] += frame.size[element][a];
            frame.min_size[parent][a] += frame.min_size[element][a];
        } else {
            frame.size[parent][a] = larger(frame.size[parent][a], frame.size[element][a]);
            frame.min_size[parent][a] = larger(frame.min_size[parent][a], frame.min_size[element][a]);
        }
    }
}

inline fn fitText(comptime Ui: type, frame: *Ui.Frame, element: Ui.Index, comptime axis: Axis) void {
    const steps: Steps = .of(frame, axis);
    const metrics = &frame.texts[frame.content_index[element]].metrics;
    if (axis == .x) {
        const widths = steps.roundPair(.{ metrics.preferred_width, metrics.min_width });
        frame.size[element][0] = widths[0];
        frame.min_size[element][0] = widths[1];
    } else {
        const line_count: f32 = @floatFromInt(frame.texts[frame.content_index[element]].line_count);
        const height = steps.round(line_count * metrics.line_height);
        frame.size[element][1] = height;
        frame.min_size[element][1] = height;
    }
    if (frame.flags[element].padded_text) padText(Ui, frame, element, axis);
}

fn padText(comptime Ui: type, frame: *Ui.Frame, element: Ui.Index, comptime axis: Axis) void {
    const a = @intFromEnum(axis);
    const padding = &frame.layoutOf(element).padding;
    const sides: [2]f32 = if (axis == .x) .{ padding.left, padding.right } else .{ padding.top, padding.bottom };
    for (sides) |side| noteHiddenFraction(frame, .of(frame, axis), side);
    frame.size[element][a] += padding.total(axis);
    frame.min_size[element][a] += padding.total(axis);
}

fn contentSize(comptime Ui: type, frame: *const Ui.Frame, element: Ui.Index, comptime axis: Axis) ContentSize {
    const a = @intFromEnum(axis);
    const element_layout = frame.layoutOf(element);
    const padding = element_layout.padding.total(axis);
    const gaps = if (element_layout.direction.axis() == axis) gapsFor(element_layout.child_gap, frame.child_counts[element].in_flow) else 0;
    return .{ .preferred = frame.size[element][a] + gaps + padding, .min = frame.min_size[element][a] + gaps + padding, .sizing = element_layout.sizing.axis(axis) };
}

/// Its minimum width is its widest child's, since each child may take a line of
/// its own.
fn wrappedContentSize(comptime Ui: type, frame: *const Ui.Frame, row: Ui.Index, comptime axis: Axis) ContentSize {
    const a = @intFromEnum(axis);
    const row_layout = frame.layoutOf(row);
    var preferred: f32 = 0;
    var min: f32 = 0;
    if (axis == .x) {
        var children = FlowChildren(Ui).init(frame, row);
        while (children.next()) |child| {
            preferred += frame.size[child][a];
            min = larger(min, frame.min_size[child][a]);
        }
        preferred += gapsFor(row_layout.child_gap, frame.child_counts[row].in_flow);
    } else {
        var line_count: u32 = 0;
        var lines = Lines(Ui).init(frame, row);
        while (lines.next()) |line| {
            var children = line;
            var line_preferred: f32 = 0;
            var line_min: f32 = 0;
            while (children.next()) |child| {
                line_preferred = larger(line_preferred, frame.size[child][a]);
                line_min = larger(line_min, frame.min_size[child][a]);
            }
            preferred += line_preferred;
            min += line_min;
            line_count += 1;
        }
        const line_gaps = gapsFor(frame.line_gaps[row], line_count);
        preferred += line_gaps;
        min += line_gaps;
    }
    const padding = row_layout.padding.total(axis);
    return .{ .preferred = preferred + padding, .min = min + padding, .sizing = row_layout.sizing.axis(axis) };
}

inline fn fitContent(comptime Ui: type, frame: *Ui.Frame, element: Ui.Index, comptime axis: Axis, content: ContentSize) void {
    const a = @intFromEnum(axis);
    const sizing = content.sizing;
    const basis = if (Ui.has_image or Ui.has_streams) naturalContentSize(Ui, frame, element, axis) orelse content else content;
    const preferred = if (axis == .x and sizing.rule == .fit) larger(basis.preferred, sizing.amount) else basis.preferred;
    frame.size[element][a] = clampSize(preferred, sizing.min, sizing.max);
    frame.min_size[element][a] = clampSize(basis.min, sizing.min, sizing.max);
}

/// An image's or a stream's width may shrink below its natural one, as a
/// column narrower than it squeezes it; its height then keeps the natural
/// proportions.
fn naturalContentSize(comptime Ui: type, frame: *const Ui.Frame, element: Ui.Index, comptime axis: Axis) ?ContentSize {
    const kind = frame.kindOf(element);
    const declared = if (Ui.has_image and kind == .image)
        frame.imageOf(element).natural_size
    else if (Ui.has_streams and kind == .stream)
        frame.streamOf(element).natural_size
    else
        return null;
    const natural = declared orelse return null;
    const element_layout = frame.layoutOf(element);
    const sizing = element_layout.sizing.axis(axis);
    const padding = element_layout.padding.total(axis);
    const steps: Steps = .of(frame, axis);
    if (axis == .x) return .{ .preferred = steps.round(natural[0]) + padding, .min = padding, .sizing = sizing };
    const height = steps.round(if (natural[0] > 0)
        larger(0, frame.size[element][0] - element_layout.padding.total(.x)) * natural[1] / natural[0]
    else
        natural[1]);
    return .{ .preferred = height + padding, .min = height + padding, .sizing = sizing };
}

fn distribute(comptime Ui: type, frame: *Ui.Frame, comptime axis: Axis) void {
    const a = @intFromEnum(axis);
    for (0..frame.element_count) |index| {
        const parent: Ui.Index = @intCast(index);
        if (frame.child_counts[parent].all == 0) continue;
        const parent_layout = frame.layoutOf(parent);
        const padding = parent_layout.padding.total(axis);
        const content_box = larger(0, frame.size[parent][a] - padding);
        const scrolls = frame.flags[parent].scrolls(axis);

        if (frame.child_counts[parent].in_flow != frame.child_counts[parent].all) @call(.never_inline, sizeFloatingChildren, .{ Ui, frame, parent, axis });

        if (wraps(Ui, frame, parent)) {
            if (axis == .x) @call(.never_inline, breakLines, .{ Ui, frame, parent }) else @call(.never_inline, stretchLines, .{ Ui, frame, parent });
            continue;
        }

        if (parent_layout.direction.axis() != axis) {
            var widest: f32 = 0;
            var children = FlowChildren(Ui).init(frame, parent);
            while (children.next()) |child| {
                const sizing = frame.sizingOf(child, axis);
                frame.size[child][a] = switch (sizing.rule) {
                    .fixed, .aspect_ratio => frame.size[child][a],
                    .grow, .grow_from_min => larger(frame.min_size[child][a], clampSize(content_box, sizing.min, sizing.max)),
                    .percent => share: {
                        noteHiddenFraction(frame, .of(frame, axis), content_box);
                        break :share clampSize(Steps.of(frame, axis).round(content_box * sizing.amount), sizing.min, sizing.max);
                    },
                    .fit => if (!scrolls and frame.size[child][a] > content_box) larger(frame.min_size[child][a], content_box) else frame.size[child][a],
                };
                widest = larger(widest, frame.size[child][a]);
            }
            frame.content_size[parent][a] = widest + padding;
            continue;
        }

        var used = gapsFor(parent_layout.child_gap, frame.child_counts[parent].in_flow);
        var grow_weight: f32 = 0;
        var any_grow_max = false;
        var any_grow_from_min = false;
        var children = FlowChildren(Ui).init(frame, parent);
        while (children.next()) |child| {
            const sizing = frame.sizingOf(child, axis);
            switch (sizing.rule) {
                .percent => {
                    const share = content_box * sizing.amount;
                    if (frame.child_counts[parent].in_flow == 1) {
                        noteHiddenFraction(frame, .of(frame, axis), content_box);
                        frame.size[child][a] = clampSize(Steps.of(frame, axis).round(share), sizing.min, sizing.max);
                    } else if (share > 0 and frame.size[child][a] == 0)
                        @call(.never_inline, sizePercents, .{ Ui, frame, FlowChildren(Ui).init(frame, parent), axis, content_box });
                },
                .grow => if (sizing.amount > 0) {
                    grow_weight += sizing.amount;
                    any_grow_max = any_grow_max or sizing.max != std.math.inf(f32);
                },
                .grow_from_min => {
                    grow_weight += sizing.amount;
                    any_grow_from_min = true;
                    frame.size[child][a] = frame.min_size[child][a];
                },
                .fit, .fixed, .aspect_ratio => {},
            }
            used += frame.size[child][a];
        }

        const remaining = content_box - used;
        if (remaining > tolerance and grow_weight > 0) {
            if (any_grow_from_min) {
                used += @call(.never_inline, growFromMin, .{ Ui, frame, FlowChildren(Ui).init(frame, parent), frame.child_counts[parent].in_flow, axis, remaining });
            } else if (any_grow_max) {
                used += grow(Ui, frame, .init(frame, parent), axis, remaining);
            } else {
                // No child can reach a max, so the space divides in one go.
                if (frame.child_counts[parent].in_flow == 1) {
                    var only_child = FlowChildren(Ui).init(frame, parent);
                    frame.size[only_child.next().?][a] += remaining;
                } else @call(.never_inline, shareByWeight, .{ Ui, frame, FlowChildren(Ui).init(frame, parent), axis, remaining, grow_weight });
                used = content_box;
            }
        } else if (remaining < -tolerance and !scrolls) {
            if (used > max_precisely_summed_size) used = @call(.never_inline, holdToContentBox, .{ Ui, frame, FlowChildren(Ui).init(frame, parent), axis, content_box, gapsFor(parent_layout.child_gap, frame.child_counts[parent].in_flow) });
            used -= shrink(Ui, frame, .init(frame, parent), frame.child_counts[parent].all, axis, used - content_box);
        }
        frame.content_size[parent][a] = used + padding;
    }
}

fn sizePercents(comptime Ui: type, frame: *Ui.Frame, flow: FlowChildren(Ui), comptime axis: Axis, content_box: f32) void {
    noteHiddenFraction(frame, .of(frame, axis), content_box);
    var shares: Shares = .{ .steps = .of(frame, axis) };
    var children = flow;
    while (children.next()) |child| {
        const sizing = frame.sizingOf(child, axis);
        if (sizing.rule == .percent) frame.size[child][@intFromEnum(axis)] = clampSize(shares.round(content_box * sizing.amount), sizing.min, sizing.max);
    }
}

fn shareByWeight(comptime Ui: type, frame: *Ui.Frame, flow: FlowChildren(Ui), comptime axis: Axis, space: f32, total_weight: f32) void {
    noteHiddenFraction(frame, .of(frame, axis), space);
    var shares: Shares = .{ .steps = .of(frame, axis) };
    var children = flow;
    while (children.next()) |child| {
        const sizing = frame.sizingOf(child, axis);
        if (sizing.rule == .grow) frame.size[child][@intFromEnum(axis)] += shares.round(space * sizing.amount / total_weight);
    }
}

/// Above this, an `f32` sum keeps less than 1/128 unit, so rounding can pass
/// `tolerance`.
const max_precisely_summed_size = 0x1p16;

/// Brings each shrinkable child larger than the content box down to it, but not
/// below its minimum, and returns the new sum. A huge child then adds no
/// rounding to the overflow.
fn holdToContentBox(comptime Ui: type, frame: *Ui.Frame, flow: FlowChildren(Ui), comptime axis: Axis, content_box: f32, gaps: f32) f32 {
    const a = @intFromEnum(axis);
    var used = gaps;
    var children = flow;
    while (children.next()) |child| {
        if (frame.size[child][a] > content_box and frame.sizingOf(child, axis).rule != .fixed) frame.size[child][a] = larger(frame.min_size[child][a], content_box);
        used += frame.size[child][a];
    }
    return used;
}

/// `distribute` keeps its own copy of these steps for rows that do not wrap:
/// sharing them cost 1.5% more `endFrame` instructions.
const FlowTotals = struct {
    used: f32 = 0,
    grow_weight: f32 = 0,
    any_grow_max: bool = false,
    any_grow_from_min: bool = false,

    fn join(self: *FlowTotals, other: FlowTotals, gap: f32) void {
        self.used += gap + other.used;
        self.grow_weight += other.grow_weight;
        self.any_grow_max = self.any_grow_max or other.any_grow_max;
        self.any_grow_from_min = self.any_grow_from_min or other.any_grow_from_min;
    }
};

inline fn resolveFlowChild(comptime Ui: type, frame: *Ui.Frame, child: Ui.Index, comptime axis: Axis, content_box: f32, totals: *FlowTotals, percents: *Shares) void {
    const a = @intFromEnum(axis);
    const sizing = frame.sizingOf(child, axis);
    switch (sizing.rule) {
        .percent => {
            noteHiddenFraction(frame, .of(frame, axis), content_box);
            frame.size[child][a] = clampSize(percents.round(content_box * sizing.amount), sizing.min, sizing.max);
        },
        .grow => if (sizing.amount > 0) {
            totals.grow_weight += sizing.amount;
            totals.any_grow_max = totals.any_grow_max or sizing.max != std.math.inf(f32);
        },
        .grow_from_min => {
            totals.grow_weight += sizing.amount;
            totals.any_grow_from_min = true;
            frame.size[child][a] = frame.min_size[child][a];
        },
        .fit, .fixed, .aspect_ratio => {},
    }
    totals.used += frame.size[child][a];
}

/// Returns the size the flow uses.
inline fn settleFlow(comptime Ui: type, frame: *Ui.Frame, children: FlowChildren(Ui), flow_count: usize, comptime axis: Axis, content_box: f32, totals: FlowTotals, scrolls: bool) f32 {
    var used = totals.used;
    const remaining = content_box - used;
    if (remaining > tolerance and totals.grow_weight > 0) {
        if (totals.any_grow_from_min) {
            used += @call(.never_inline, growFromMin, .{ Ui, frame, children, flow_count, axis, remaining });
        } else if (totals.any_grow_max) {
            used += grow(Ui, frame, children, axis, remaining);
        } else {
            // No child can reach a max, so the space divides in one go.
            shareByWeight(Ui, frame, children, axis, remaining, totals.grow_weight);
            used = content_box;
        }
    } else if (remaining < -tolerance and !scrolls) {
        used -= shrink(Ui, frame, children, flow_count, axis, -remaining);
    }
    return used;
}

/// A child starts a new line unless it fits, at its pre-grow size, on the
/// current one.
fn breakLines(comptime Ui: type, frame: *Ui.Frame, row: Ui.Index) void {
    const row_layout = frame.layoutOf(row);
    const padding = row_layout.padding.total(.x);
    const content_box = larger(0, frame.size[row][0] - padding);
    const gap = row_layout.child_gap;
    const scrolls = frame.flags[row].scroll_x;
    var widest_line: f32 = 0;
    var percents: Shares = .{ .steps = .of(frame, .x) };
    var line: FlowTotals = .{};
    var line_first: Ui.Index = undefined;
    var line_count: u32 = 0;
    var children = FlowChildren(Ui).init(frame, row);
    while (children.next()) |child| {
        var child_totals: FlowTotals = .{};
        resolveFlowChild(Ui, frame, child, .x, content_box, &child_totals, &percents);
        const starts_line = line_count == 0 or line.used + gap + child_totals.used > content_box + tolerance;
        frame.starts_line[child] = starts_line;
        if (starts_line and line_count > 0) {
            percents.left_over = 0;
            child_totals = .{};
            resolveFlowChild(Ui, frame, child, .x, content_box, &child_totals, &percents);
        }
        if (!starts_line) {
            line.join(child_totals, gap);
            line_count += 1;
            continue;
        }
        if (line_count > 0) widest_line = larger(widest_line, settleFlow(Ui, frame, .between(frame, row, line_first, child), line_count, .x, content_box, line, scrolls));
        line = child_totals;
        line_first = child;
        line_count = 1;
    }
    if (line_count > 0) widest_line = larger(widest_line, settleFlow(Ui, frame, .between(frame, row, line_first, frame.subtree_end[row]), line_count, .x, content_box, line, scrolls));
    frame.content_size[row][0] = widest_line + padding;
}

/// Growing children stretch to their line's height, not the row's.
fn stretchLines(comptime Ui: type, frame: *Ui.Frame, row: Ui.Index) void {
    const row_layout = frame.layoutOf(row);
    const padding = row_layout.padding.total(.y);
    const content_box = larger(0, frame.size[row][1] - padding);
    const steps: Steps = .of(frame, .y);
    var lines_height: f32 = 0;
    var line_count: u32 = 0;
    var lines = Lines(Ui).init(frame, row);
    while (lines.next()) |line| {
        var line_height: f32 = 0;
        var children = line;
        while (children.next()) |child| {
            const sizing = frame.sizingOf(child, .y);
            if (sizing.rule == .percent) {
                noteHiddenFraction(frame, steps, content_box);
                frame.size[child][1] = clampSize(steps.round(content_box * sizing.amount), sizing.min, sizing.max);
            }
            line_height = larger(line_height, frame.size[child][1]);
        }
        var stretched_height = line_height;
        children = line;
        while (children.next()) |child| {
            const sizing = frame.sizingOf(child, .y);
            if (!sizing.rule.grows()) continue;
            frame.size[child][1] = larger(frame.min_size[child][1], clampSize(line_height, sizing.min, sizing.max));
            stretched_height = larger(stretched_height, frame.size[child][1]);
        }
        lines_height += stretched_height;
        line_count += 1;
    }
    frame.content_size[row][1] = lines_height + gapsFor(frame.line_gaps[row], line_count) + padding;
}

/// An `.element` target may not be sized yet, so it resolves against the
/// parent.
fn sizeFloatingChildren(comptime Ui: type, frame: *Ui.Frame, parent: Ui.Index, comptime axis: Axis) void {
    const a = @intFromEnum(axis);
    const steps: Steps = .of(frame, axis);
    var children = frame.children(parent);
    while (children.next()) |child| {
        if (!frame.isFloating(child)) continue;
        const reference = switch (frame.floatingOf(child).attach_to) {
            .root => frame.params.viewport[a],
            .parent, .element => frame.size[parent][a],
        };
        const sizing = frame.sizingOf(child, axis);
        switch (sizing.rule) {
            .grow, .grow_from_min => frame.size[child][a] = larger(frame.min_size[child][a], clampSize(steps.round(reference), sizing.min, sizing.max)),
            .percent => frame.size[child][a] = clampSize(steps.round(reference * sizing.amount), sizing.min, sizing.max),
            .fit, .fixed, .aspect_ratio => {},
        }
    }
}

/// Each round clamps at least one child at its max, so this ends. Returns the
/// space handed out.
fn grow(comptime Ui: type, frame: *Ui.Frame, flow: FlowChildren(Ui), comptime axis: Axis, free_space: f32) f32 {
    const a = @intFromEnum(axis);
    var remaining = free_space;
    while (remaining > tolerance) {
        var total_weight: f32 = 0;
        var children = flow;
        while (children.next()) |child| {
            if (canGrow(Ui, frame, child, axis)) total_weight += frame.sizingOf(child, axis).amount;
        }
        if (total_weight <= 0) return free_space - remaining;

        var clamped_any = false;
        children = flow;
        while (children.next()) |child| {
            if (!canGrow(Ui, frame, child, axis)) continue;
            const sizing = frame.sizingOf(child, axis);
            const share = remaining * sizing.amount / total_weight;
            if (frame.size[child][a] + share > sizing.max) {
                remaining -= sizing.max - frame.size[child][a];
                frame.size[child][a] = sizing.max;
                clamped_any = true;
            }
        }
        if (clamped_any) continue;

        noteHiddenFraction(frame, .of(frame, axis), remaining);
        var shares: Shares = .{ .steps = .of(frame, axis) };
        children = flow;
        while (children.next()) |child| {
            if (!canGrow(Ui, frame, child, axis)) continue;
            frame.size[child][a] += shares.round(remaining * frame.sizingOf(child, axis).amount / total_weight);
        }
        return free_space;
    }
    return free_space - remaining;
}

fn canGrow(comptime Ui: type, frame: *const Ui.Frame, child: Ui.Index, comptime axis: Axis) bool {
    const sizing = frame.sizingOf(child, axis);
    return sizing.rule == .grow and sizing.amount > 0 and frame.size[child][@intFromEnum(axis)] < sizing.max - tolerance;
}

/// One `share` for all: each child ends at `clamp(start + share × weight,
/// floor, max)`. `share` steps through each child's two bends, so this ends.
/// Returns the space handed out.
fn growFromMin(comptime Ui: type, frame: *Ui.Frame, flow: FlowChildren(Ui), flow_count: usize, comptime axis: Axis, free_space: f32) f32 {
    const a = @intFromEnum(axis);
    var share: f32 = 0;
    var bends_left = 2 * flow_count + 1;
    while (bends_left > 0) : (bends_left -= 1) {
        var handed_out: f32 = 0;
        var growing_weight: f32 = 0;
        var next_bend = std.math.inf(f32);
        var children = flow;
        while (children.next()) |child| {
            const sizing = frame.sizingOf(child, axis);
            if (!sizing.rule.grows() or sizing.amount <= 0) continue;
            const floor = frame.size[child][a];
            const start = growStart(sizing, floor);
            const unclamped = start + share * sizing.amount;
            if (unclamped < floor - tolerance) {
                next_bend = smaller(next_bend, (floor - start) / sizing.amount);
            } else if (unclamped >= sizing.max - tolerance) {
                handed_out += sizing.max - floor;
            } else {
                handed_out += unclamped - floor;
                growing_weight += sizing.amount;
                next_bend = smaller(next_bend, (sizing.max - start) / sizing.amount);
            }
        }
        const missing = free_space - handed_out;
        if (missing <= tolerance) break;
        if (growing_weight > 0 and share + missing / growing_weight <= next_bend) {
            share += missing / growing_weight;
            break;
        }
        if (next_bend == std.math.inf(f32)) break;
        share = next_bend;
    }

    noteHiddenFraction(frame, .of(frame, axis), free_space);
    var shares: Shares = .{ .steps = .of(frame, axis) };
    var handed_out: f32 = 0;
    var children = flow;
    while (children.next()) |child| {
        const sizing = frame.sizingOf(child, axis);
        if (!sizing.rule.grows() or sizing.amount <= 0) continue;
        const floor = frame.size[child][a];
        const exact = clampSize(growStart(sizing, floor) + share * sizing.amount, floor, sizing.max);
        noteHiddenFraction(frame, .of(frame, axis), growStart(sizing, floor));
        noteHiddenFraction(frame, .of(frame, axis), floor);
        if (exact == sizing.max) noteHiddenFraction(frame, .of(frame, axis), exact);
        const grown = shares.round(exact);
        handed_out += grown - floor;
        frame.size[child][a] = grown;
    }
    return handed_out;
}

inline fn growStart(sizing: style.Sizing, floor: f32) f32 {
    return if (sizing.rule == .grow_from_min) sizing.min else floor;
}

/// Levels the largest shrinkable children down to the next largest, never below
/// a minimum. Returns the size taken.
fn shrink(comptime Ui: type, frame: *Ui.Frame, flow: FlowChildren(Ui), flow_count: usize, comptime axis: Axis, overflow: f32) f32 {
    const a = @intFromEnum(axis);
    if (flow_count > 1) {
        noteHiddenFraction(frame, .of(frame, axis), overflow);
        var children = flow;
        while (children.next()) |child| {
            noteHiddenFraction(frame, .of(frame, axis), frame.size[child][a]);
            noteHiddenFraction(frame, .of(frame, axis), frame.min_size[child][a]);
        }
    }
    var deficit = overflow;
    var rounds: usize = 0;
    const max_rounds = 2 * flow_count + 2;
    while (deficit > tolerance and rounds < max_rounds) : (rounds += 1) {
        var largest: f32 = 0;
        var largest_count: f32 = 0;
        var children = flow;
        while (children.next()) |child| {
            if (!canShrink(Ui, frame, child, axis)) continue;
            const size = frame.size[child][a];
            if (size > largest + tolerance) {
                largest = size;
                largest_count = 1;
            } else if (size > largest - tolerance) {
                largest_count += 1;
            }
        }
        if (largest_count == 0) break;

        var next_largest: f32 = 0;
        children = flow;
        while (children.next()) |child| {
            if (!canShrink(Ui, frame, child, axis)) continue;
            const size = frame.size[child][a];
            if (size < largest - tolerance) next_largest = larger(next_largest, size);
        }

        const share = deficit / largest_count;
        var removed: f32 = 0;
        children = flow;
        while (children.next()) |child| {
            if (!canShrink(Ui, frame, child, axis)) continue;
            const size = frame.size[child][a];
            if (size < largest - tolerance) continue;
            const target = larger(larger(size - share, next_largest), frame.min_size[child][a]);
            removed += size - target;
            frame.size[child][a] = target;
        }
        if (removed <= 0) break;
        deficit -= removed;
    }
    if (flow_count > 1) @call(.never_inline, shareShrunkSizes, .{ Ui, frame, flow, axis });
    return overflow - deficit;
}

fn shareShrunkSizes(comptime Ui: type, frame: *Ui.Frame, flow: FlowChildren(Ui), comptime axis: Axis) void {
    const a = @intFromEnum(axis);
    var shares: Shares = .{ .steps = .of(frame, axis) };
    var children = flow;
    while (children.next()) |child| {
        if (frame.sizingOf(child, axis).rule != .fixed) frame.size[child][a] = shares.round(frame.size[child][a]);
    }
}

fn canShrink(comptime Ui: type, frame: *const Ui.Frame, child: Ui.Index, comptime axis: Axis) bool {
    const a = @intFromEnum(axis);
    return frame.sizingOf(child, axis).rule != .fixed and frame.size[child][a] > frame.min_size[child][a] + tolerance;
}

fn wrapTexts(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    if (!Ui.has_text) return;
    switch (frame.padded_text_count > 0) {
        inline else => |has_padded_texts| wrapEachText(Ui, ui, frame, has_padded_texts),
    }
}

fn wrapEachText(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, comptime has_padded_texts: bool) void {
    const half_a_step = 0.5 / frame.pixels_per_unit[0];
    for (frame.texts[0..frame.text_count]) |*record| {
        const element = record.element;
        const padding = if (has_padded_texts and frame.flags[element].padded_text) frame.layoutOf(element).padding.total(.x) else 0;
        const width = frame.size[element][0] - padding + half_a_step;
        const first_line = frame.line_count;
        record.first_line = @intCast(first_line);
        const fitted = if (record.bytes_len == 0)
            true
        else if (text.fitsOneLine(record.style.wrap, record.metrics, width))
            appendLine(frame, record.bytes_start, record.bytes_start + record.bytes_len, record.metrics.preferred_width)
        else if (record.style.wrap == .ellipsis)
            appendCutLine(Ui, ui, frame, record, width)
        else
            wrapOrReuseLines(Ui, ui, frame, record, width);
        record.line_count = @intCast(frame.line_count - first_line);
        if (!fitted) {
            frame.diagnostics.exceeded.insert(.max_render_commands);
            if (frame.diagnostics.first_dropped_id == 0) frame.diagnostics.first_dropped_id = frame.element_id[element];
        }
    }
}

fn appendLine(frame: anytype, start: u32, end: u32, width: f32) bool {
    if (frame.line_count >= frame.lines.len) return false;
    frame.lines[frame.line_count] = .{ .start = start, .end = end, .width = width };
    frame.line_count += 1;
    return true;
}

/// The text's start and an ellipsis, written after the frame's other text.
/// Without the room for that, the whole text overflows its width.
fn appendCutLine(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, record: *const Ui.TextRecord, width: f32) bool {
    const content = frame.text_bytes[record.bytes_start..][0..record.bytes_len];
    const start = frame.text_bytes_used;
    const most_needed = content.len + text.ellipsis.len;
    const free = frame.text_bytes[start..];
    const short_of_room = free.len < most_needed;
    if (short_of_room) {
        frame.diagnostics.exceeded.insert(.max_text_bytes);
        if (frame.diagnostics.first_dropped_id == 0) frame.diagnostics.first_dropped_id = frame.element_id[record.element];
    }
    const cut = text.cutWithEllipsis(ui.measurer(record.style, frame.params.zoom), content, width, free[0..@min(free.len, most_needed)]);
    const needed = &frame.diagnostics.needed;
    const bytes_needed: u32 = @intCast(if (short_of_room or cut == null) most_needed else cut.?.len);
    needed.set(.max_text_bytes, needed.get(.max_text_bytes) + bytes_needed);
    ui.memory.rounding.cut_text_bytes_needed += bytes_needed;
    const kept = cut orelse return appendLine(frame, record.bytes_start, record.bytes_start + record.bytes_len, record.metrics.preferred_width);
    if (!appendLine(frame, start, start + kept.len, kept.width)) return false;
    frame.text_bytes_used += kept.len;
    ui.memory.rounding.cut_text_bytes += kept.len;
    return true;
}

/// For a text that does not fit on one line: the lines it was wrapped into
/// at this width before, or else wrapped now, and kept for the next frame.
fn wrapOrReuseLines(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, record: *const Ui.TextRecord, width: f32) bool {
    const cache = &ui.memory.cache;
    const string_index = record.string_index;
    if (string_index != Ui.Cache.new_string) if (cache.linesWrappedAt(string_index, width)) |lines| if (frame.line_count + lines.len <= frame.lines.len) {
        for (lines, frame.lines[frame.line_count..][0..lines.len]) |line, *wrapped| {
            wrapped.* = .{ .start = record.bytes_start + line.start, .end = record.bytes_start + line.end, .width = line.width };
        }
        frame.line_count += @intCast(lines.len);
        return true;
    };
    const content = frame.text_bytes[record.bytes_start..][0..record.bytes_len];
    if (record.metrics.run_widths_pending) {
        text.measurePendingRuns(ui.measurer(record.style, frame.params.zoom), content, record.style.wrap, record.metrics, &ui.memory.run_widths);
    }
    const first_line = frame.line_count;
    const fitted = if (Ui.segments_text)
        text.wrapSegmentedIntoLines(ui.segmenter(), content, record.bytes_start, record.style.wrap, record.metrics, &ui.memory.run_widths, width, &frame.lines, &frame.line_count)
    else
        text.wrapIntoLines(content, record.bytes_start, record.style.wrap, record.metrics, &ui.memory.run_widths, width, &frame.lines, &frame.line_count);
    if (fitted and string_index != Ui.Cache.new_string) cache.keepLines(string_index, width, record.bytes_start, content.len, frame.lines[first_line..frame.line_count]);
    return fitted;
}

/// Parents come first, so each element's position is final when it places its
/// children. A floating element whose target comes later is placed against its
/// parent, then again after the target. Runs without mirroring until a parent
/// mirrors, then starts again.
fn position(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, comptime grid: Grid) bool {
    if (!frame.traits.may_mirror) if (positionUnlessMirrored(Ui, ui, frame, .{ .grid = grid })) |fraction| return fraction.isNone();
    frame.traits.may_mirror = true;
    return @call(.never_inline, positionMirrored, .{ Ui, ui, frame, @as(Placing, .{ .grid = grid, .may_mirror = true }) });
}

fn positionInSteps(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    if (!frame.traits.may_mirror and positionUnlessMirrored(Ui, ui, frame, .{ .grid = .rounded }) != null) return;
    frame.traits.may_mirror = true;
    _ = @call(.never_inline, positionMirrored, .{ Ui, ui, frame, @as(Placing, .{ .grid = .rounded, .may_mirror = true }) });
}

fn positionMirrored(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, comptime placing: Placing) bool {
    return positionUnlessMirrored(Ui, ui, frame, placing).?.isNone();
}

const Placing = struct {
    grid: Grid,
    /// An earlier placing may have marked elements half a step early.
    is_placed_again: bool = false,
    may_mirror: bool = false,
};

/// What the lengths to place are to the device steps.
const Grid = enum {
    /// As declared, a step to a layout unit, so finding a step takes no scale.
    unit_scale,
    /// As declared, whole steps to a layout unit.
    whole_scale,
    /// Rounded to whole steps.
    rounded,

    inline fn stepsPerUnit(comptime grid: Grid, frame: anytype) Pair {
        return if (grid == .unit_scale) .{ 1, 1 } else frame.pixels_per_unit;
    }
};

/// Whether any box placed so far is off the device steps.
const Fraction = struct {
    bits: @Vector(4, u32) = @splat(0),

    inline fn include(self: *Fraction, placed: Pair, size: Pair, steps_per_unit: Pair) void {
        const box = std.simd.join(placed, size) * std.simd.join(steps_per_unit, steps_per_unit);
        self.bits |= @as(@Vector(4, u32), @bitCast(box)) ^ @as(@Vector(4, u32), @bitCast(@trunc(box)));
    }

    inline fn join(self: *Fraction, other: Fraction) void {
        self.bits |= other.bits;
    }

    fn isNone(self: Fraction) bool {
        return @reduce(.Or, self.bits) == 0;
    }
};

/// Returns false, having placed only some elements, when `placing.may_mirror` is
/// false and a parent mirrors its children.
inline fn positionUnlessMirrored(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, comptime placing: Placing) ?Fraction {
    var fraction: Fraction = .{};
    frame.position[Ui.root_index] = .{ 0, 0 };
    var first_with_later_target: ?Ui.Index = null;
    for (0..frame.element_count) |index| {
        const element: Ui.Index = @intCast(index);
        if (placing.may_mirror) resolveMirroring(Ui, ui, frame, element);
        if (frame.isFloating(element)) {
            @call(.never_inline, placeFloatingInPass, .{ Ui, frame, element, &first_with_later_target, placing });
            fraction.include(frame.position[element], frame.size[element], placing.grid.stepsPerUnit(frame));
        }
        if (frame.child_counts[element].all == 0) continue;
        if (!placing.may_mirror and mirrorsChildren(frame.layoutOf(element))) return null;
        fraction.join(placeChildrenOf(Ui, ui, frame, element, placing));
    }
    if (first_with_later_target) |first| fraction.join(@call(.never_inline, placeAfterLaterTargets, .{ Ui, ui, frame, first, @as(Placing, .{ .grid = placing.grid, .may_mirror = placing.may_mirror, .is_placed_again = true }) }));
    return fraction;
}

inline fn mirrorsChildren(element_layout: *const style.Layout) bool {
    return element_layout.direction == .right_to_left or element_layout.mirrored != .inherit;
}

/// Relies on parents coming first.
fn resolveMirroring(comptime Ui: type, ui: *const Ui, frame: *Ui.Frame, element: Ui.Index) void {
    const element_layout = frame.layoutOf(element);
    const flags = &frame.flags[element];
    flags.mirrored = switch (element_layout.mirrored) {
        .yes => true,
        .no => false,
        .inherit => if (element == Ui.root_index)
            ui.environment().direction == .right_to_left
        else
            frame.flags[frame.parent[element]].mirrored,
    };
    flags.reversed = flags.mirrored != (element_layout.direction == .right_to_left);
    if (Ui.has_text and flags.reversed and frame.kindOf(element) == .text) {
        const alignment = &frame.texts[frame.content_index[element]].style.alignment;
        alignment.* = switch (alignment.*) {
            .start => .end,
            .center => .center,
            .end => .start,
        };
    }
}

fn placeFloatingInPass(comptime Ui: type, frame: *Ui.Frame, floating: Ui.Index, first_with_later_target: *?Ui.Index, comptime placing: Placing) void {
    if (!placeFloating(Ui, frame, floating, .earlier_targets, placing) and first_with_later_target.* == null) first_with_later_target.* = floating;
}

inline fn placeChildrenOf(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, parent: Ui.Index, comptime placing: Placing) Fraction {
    if (wraps(Ui, frame, parent)) return @call(.never_inline, placeLines, .{ Ui, ui, frame, parent, placing });
    switch (frame.flags[parent].top_to_bottom) {
        inline else => |top_to_bottom| {
            const flow_axis: Axis = if (top_to_bottom) .y else .x;
            if (placing.grid == .rounded and (placing.is_placed_again or makesUpForRounding(Ui, frame, parent, flow_axis))) {
                @call(.never_inline, placeChildrenMakingUp, .{ Ui, ui, frame, parent, flow_axis, placing.may_mirror });
                return .{};
            }
            return placeChildren(Ui, ui, frame, parent, flow_axis, placing);
        },
    }
}

fn placeLines(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, row: Ui.Index, comptime placing: Placing) Fraction {
    var fraction: Fraction = .{};
    const row_layout = frame.layoutOf(row);
    const padding = row_layout.padding;
    const gap = row_layout.child_gap;
    const alignment = row_layout.child_alignment;
    const steps: [2]Steps = .{ .of(frame, .x), .of(frame, .y) };
    const offset = scrollOffset(Ui, ui, frame, row);
    const content_width = frame.size[row][0] - padding.total(.x);
    const line_start = frame.position[row][0] + padding.left - offset[0];
    const free_height = frame.size[row][1] - frame.content_size[row][1];
    var line_top = frame.position[row][1] + padding.top - offset[1] + steps[1].before(free_height, alignment.y);
    if (alignment.x != .start) noteHiddenFraction(frame, steps[0], content_width);
    if (alignment.y != .start) noteHiddenFraction(frame, steps[1], free_height);
    const reversed = placing.may_mirror and frame.flags[row].reversed;
    const reflected_sum = 2 * frame.position[row][0] + frame.size[row][0];

    var lines = Lines(Ui).init(frame, row);
    while (lines.next()) |line| {
        var line_width = -gap;
        var line_height: f32 = 0;
        var children = line;
        while (children.next()) |child| {
            line_width += frame.size[child][0] + gap;
            line_height = larger(line_height, frame.size[child][1]);
        }
        const free_width = content_width - line_width;
        var next_x = line_start + steps[0].before(free_width, alignment.x);
        children = line;
        while (children.next()) |child| {
            const size = frame.size[child];
            const free_across = line_height - size[1];
            var placed: [2]f32 = .{ next_x, line_top + steps[1].before(free_across, alignment.y) };
            if (reversed) placed[0] = reflected_sum - placed[0] - size[0];
            frame.position[child] = placed;
            fraction.include(placed, size, placing.grid.stepsPerUnit(frame));
            next_x += size[0] + gap;
        }
        line_top += line_height + frame.line_gaps[row];
    }
    return fraction;
}

/// Places each floating subtree whose target was declared after it, in
/// declaration order, so a subtree nested in another is placed after the
/// one it moves with. A target inside a floating subtree that is itself
/// placed here later is taken where that subtree was first placed.
fn placeAfterLaterTargets(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, first: Ui.Index, comptime placing: Placing) Fraction {
    var fraction: Fraction = .{};
    for (first..frame.element_count) |index| {
        const floating: Ui.Index = @intCast(index);
        if (!frame.isFloating(floating)) continue;
        const target = targetOf(Ui, frame, floating) orelse continue;
        if (target < floating) continue;
        _ = placeFloating(Ui, frame, floating, .all_targets, placing);
        fraction.include(frame.position[floating], frame.size[floating], placing.grid.stepsPerUnit(frame));
        for (floating..frame.subtree_end[floating]) |subtree_index| {
            const element: Ui.Index = @intCast(subtree_index);
            if (element != floating and frame.isFloating(element)) _ = placeFloating(Ui, frame, element, .all_targets, placing);
            if (frame.child_counts[element].all != 0) fraction.join(placeChildrenOf(Ui, ui, frame, element, placing));
        }
    }
    return fraction;
}

/// Reflecting after placing carries padding, alignment and scroll offset over.
inline fn placeChildren(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, parent: Ui.Index, comptime flow_axis: Axis, comptime placing: Placing) Fraction {
    const along = @intFromEnum(flow_axis);
    const steps_per_unit = placing.grid.stepsPerUnit(frame);
    const steps: [2]Steps = .{ .{ .per_unit = steps_per_unit[0] }, .{ .per_unit = steps_per_unit[1] } };
    const across_axis = comptime flow_axis.other();
    const across = 1 - along;
    const parent_layout = frame.layoutOf(parent);
    const parent_position = frame.position[parent];
    const parent_size = frame.size[parent];
    const offset = scrollOffset(Ui, ui, frame, parent);
    const free_along = parent_size[along] - frame.content_size[parent][along];
    var start: Pair = @as(Pair, parent_position) + Pair{ parent_layout.padding.left, parent_layout.padding.top } - @as(Pair, offset);
    const along_alignment = parent_layout.child_alignment.axis(flow_axis);
    if (along_alignment != .start) {
        if (placing.grid != .rounded) noteHiddenFraction(frame, steps[along], free_along);
        start[along] += if (placing.grid == .rounded) steps[along].beforeRounded(free_along, along_alignment) else steps[along].before(free_along, along_alignment);
        if (free_along < 0 and frame.child_counts[parent].in_flow == 1) {
            @branchHint(.unlikely);
            var only_child = FlowChildren(Ui).init(frame, parent);
            start[along] -= @call(.never_inline, splitLabelOverflow, .{ Ui, frame, parent, only_child.next().?, flow_axis, free_along, placing.grid });
        }
    }

    const reversed = placing.may_mirror and frame.flags[parent].reversed;
    const reflected_sum = 2 * parent_position[0] + parent_size[0];
    const across_alignment = parent_layout.child_alignment.axis(across_axis);
    const across_space = parent_size[across] - parent_layout.padding.total(across_axis);

    const is_along: @Vector(2, bool) = if (flow_axis == .x) .{ true, false } else .{ false, true };
    const none: Pair = @splat(0);
    const gap = @select(f32, is_along, @as(Pair, @splat(parent_layout.child_gap)), none);

    if (placing.grid == .rounded and along_alignment == .center) noteCenteringAlong(Ui, frame, parent, flow_axis, free_along);

    if (placing.grid != .rounded and across_alignment != .start) noteHiddenFraction(frame, steps[across], across_space);

    var fraction: Fraction = .{};
    var children = FlowChildren(Ui).init(frame, parent);
    switch (across_alignment == .start) {
        inline else => |starts_across| while (children.next()) |child| {
            const size: Pair = frame.size[child];
            const free_across = across_space - size[across];
            var placed = start;
            if (!starts_across) placed[across] += if (placing.grid == .rounded) steps[across].beforeRounded(free_across, across_alignment) else steps[across].before(free_across, across_alignment);
            if (!starts_across and placing.grid != .rounded and free_across < 0) {
                @branchHint(.unlikely);
                placed[across] -= @call(.never_inline, splitLabelOverflow, .{ Ui, frame, parent, child, across_axis, free_across, placing.grid });
            }
            if (placing.grid == .rounded) {
                if (free_across * steps[across].per_unit < -0.5) {
                    @branchHint(.unlikely);
                    placed[across] -= @call(.never_inline, if (starts_across) splitRoundedOverflow else splitOverflow, .{ Ui, frame, parent, child, across_axis, free_across });
                } else if (!starts_across and across_alignment == .center and steps[across].isOdd(free_across)) {
                    setHalfAStepEarlyAlong(Ui, frame, child, across_axis);
                }
            }
            if (reversed) placed[0] = reflected_sum - placed[0] - size[0];
            frame.position[child] = placed;
            if (placing.grid != .rounded) fraction.include(placed, size, steps_per_unit);
            start += @select(f32, is_along, size, none) + gap;
        },
    }
    return fraction;
}

/// Whether placing the children takes more than `placeChildren` does: the parent
/// is itself half a step early, or they overflow it by no more than rounding
/// could have made them.
inline fn makesUpForRounding(comptime Ui: type, frame: *const Ui.Frame, parent: Ui.Index, comptime flow_axis: Axis) bool {
    const along = @intFromEnum(flow_axis);
    const flags = frame.flags[parent];
    if (flags.half_a_step_early_x or flags.half_a_step_early_y or flags.has_line_above) return true;
    const free = (frame.size[parent][along] - frame.content_size[parent][along]) * frame.pixels_per_unit[along];
    return free < -0.5 and -free < mostRoundedOverflow(frame.child_counts[parent].in_flow) + 0.5;
}

fn mostRoundedOverflow(flow_count: u32) f32 {
    return @floatFromInt((flow_count + 2) / 2);
}

inline fn noteCenteringAlong(comptime Ui: type, frame: *Ui.Frame, parent: Ui.Index, comptime axis: Axis, free: f32) void {
    if (frame.child_counts[parent].in_flow != 1 or !(free > 0) or !Steps.of(frame, axis).isOdd(free)) return;
    var only_child = FlowChildren(Ui).init(frame, parent);
    setHalfAStepEarlyAlong(Ui, frame, only_child.next().?, axis);
}

inline fn setHalfAStepEarlyAlong(comptime Ui: type, frame: *Ui.Frame, element: Ui.Index, comptime axis: Axis) void {
    if (axis == .x) frame.flags[element].half_a_step_early_x = true else frame.flags[element].half_a_step_early_y = true;
}

/// How far before the start of its space a child longer than it begins.
fn splitOverflow(comptime Ui: type, frame: *Ui.Frame, parent: Ui.Index, child: Ui.Index, comptime axis: Axis, free: f32) f32 {
    if (centersOverflowingLabel(Ui, frame, parent, child, axis)) return splitLabelOverflow(Ui, frame, parent, child, axis, free, .rounded);
    return splitRoundedOverflow(Ui, frame, parent, child, axis, free);
}

/// Nothing for a child that is not centered over the space it overflows.
fn splitLabelOverflow(comptime Ui: type, frame: *Ui.Frame, parent: Ui.Index, child: Ui.Index, comptime axis: Axis, free: f32, comptime grid: Grid) f32 {
    if (!centersOverflowingLabel(Ui, frame, parent, child, axis)) return 0;
    const steps: Steps = .of(frame, axis);
    const centering: Centering = .middle(steps.count(free), false);
    if (grid == .rounded and centering.is_half_a_step_early) setHalfAStepEarlyAlong(Ui, frame, child, axis);
    return -centering.before / steps.per_unit;
}

/// Whether `child`, where it is longer than its space, stays in the middle of
/// it: a label alone in its parent does, unless it is cut or scrolled, and so
/// read from its start.
pub fn centersOverflowingLabel(comptime Ui: type, frame: *const Ui.Frame, parent: Ui.Index, child: Ui.Index, comptime axis: Axis) bool {
    if (!Ui.has_text or frame.child_counts[parent].in_flow != 1 or wraps(Ui, frame, parent) or frame.layoutOf(parent).child_alignment.axis(axis) != .center) return false;
    const flags = frame.flags[parent];
    if (flags.scrolls(axis) or (if (axis == .x) flags.clip_x else flags.clip_y)) return false;
    return isLabel(Ui, frame, child);
}

/// A text, or undrawn elements that each hold only one.
fn isLabel(comptime Ui: type, frame: *const Ui.Frame, element: Ui.Index) bool {
    var inner = element;
    while (frame.kindOf(inner) != .text) {
        if (frame.kindOf(inner) != .none or frame.decorationOf(inner) != null or frame.child_counts[inner].in_flow != 1) return false;
        var only_child = FlowChildren(Ui).init(frame, inner);
        inner = only_child.next().?;
    }
    return true;
}

/// How far before the start of its space a child begins. A fixed length and
/// equal padding, rounded apart, can be a step longer than the fixed length
/// they fill as declared.
fn splitRoundedOverflow(comptime Ui: type, frame: *Ui.Frame, parent: Ui.Index, child: Ui.Index, comptime axis: Axis, free: f32) f32 {
    const steps: Steps = .of(frame, axis);
    const padding = frame.layoutOf(parent).padding;
    const is_padded_alike = if (axis == .x) padding.left == padding.right else padding.top == padding.bottom;
    const is_rounded_overflow = steps.count(free) == -1 and is_padded_alike and !frame.flags[parent].scrolls(axis) and frame.sizingOf(child, axis).rule == .fixed;
    if (!is_rounded_overflow) return 0;
    setHalfAStepEarlyAlong(Ui, frame, child, axis);
    return 1 / steps.per_unit;
}

/// Where content sits in the space its parent has for it, in steps.
const Centering = struct {
    before: f32,
    /// The odd step after the content leaves its middle half a step early.
    is_half_a_step_early: bool,

    fn middle(free: f32, parent_is_half_a_step_early: bool) Centering {
        const twice_before = free + @as(f32, if (parent_is_half_a_step_early) 1 else 0);
        const before = @floor(twice_before / 2);
        return .{ .before = before, .is_half_a_step_early = 2 * before != twice_before };
    }

    /// Fixed lengths rounded apart can overflow a space they fill as
    /// declared; an overflow of up to `most_split_overflow` is split like free
    /// space.
    fn of(free: f32, alignment: style.Alignment, parent_is_half_a_step_early: bool, most_split_overflow: f32) Centering {
        const is_split_overflow = free < 0 and free >= -most_split_overflow;
        if (is_split_overflow or (alignment == .center and free >= 0)) return .middle(free, parent_is_half_a_step_early);
        return .{ .before = if (alignment == .end) larger(0, free) else 0, .is_half_a_step_early = parent_is_half_a_step_early and free == 0 };
    }
};

/// Whether the element is centered half a step early on each axis, as far as
/// its children can make up for it: one that draws a box is what they are
/// centered in. Among cells its texts share the row of those beside it all the
/// same, and what is under a line is centered in the rows the line leaves.
fn isHalfAStepEarly(comptime Ui: type, frame: *const Ui.Frame, element: Ui.Index) [2]bool {
    const flags = frame.flags[element];
    if (frame.decorationOf(element) == null and frame.kindOf(element) == .none) return .{ flags.half_a_step_early_x, flags.half_a_step_early_y };
    return .{ false, flags.has_line_above or (flags.half_a_step_early_y and stepsAreCells(frame.pixels_per_unit)) };
}

fn everyChildIsFixed(comptime Ui: type, frame: *const Ui.Frame, parent: Ui.Index, comptime axis: Axis) bool {
    var children = FlowChildren(Ui).init(frame, parent);
    while (children.next()) |child| if (frame.sizingOf(child, axis).rule != .fixed) return false;
    return true;
}

/// As `placeChildren`, and content centered inside undrawn elements that are
/// centered themselves leaves one odd step in all.
fn placeChildrenMakingUp(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, parent: Ui.Index, comptime flow_axis: Axis, comptime may_mirror: bool) void {
    const along = @intFromEnum(flow_axis);
    const across_axis = comptime flow_axis.other();
    const across = 1 - along;
    const parent_layout = frame.layoutOf(parent);
    const padding: [2][2]f32 = .{ .{ parent_layout.padding.left, parent_layout.padding.right }, .{ parent_layout.padding.top, parent_layout.padding.bottom } };
    const parent_size = frame.size[parent];
    const offset = scrollOffset(Ui, ui, frame, parent);
    const steps: [2]Steps = .{ .of(frame, .x), .of(frame, .y) };
    const parent_is_early = isHalfAStepEarly(Ui, frame, parent);
    const is_padded_alike: [2]bool = .{ padding[0][0] == padding[0][1], padding[1][0] == padding[1][1] };
    const flags = frame.flags[parent];
    const flow_count = frame.child_counts[parent].in_flow;
    const splits_overflow: [2]bool = .{ is_padded_alike[0] and !flags.scroll_x, is_padded_alike[1] and !flags.scroll_y };

    const free_along = steps[along].count(parent_size[along] - frame.content_size[parent][along]);
    var only_child = FlowChildren(Ui).init(frame, parent);
    const most_split_along: f32 = if (free_along >= 0)
        0
    else if (flow_count == 1 and centersOverflowingLabel(Ui, frame, parent, only_child.next().?, flow_axis))
        std.math.inf(f32)
    else if (splits_overflow[along] and everyChildIsFixed(Ui, frame, parent, flow_axis))
        mostRoundedOverflow(flow_count)
    else
        0;
    const centering_along: Centering = .of(free_along, parent_layout.child_alignment.axis(flow_axis), parent_is_early[along] and is_padded_alike[along], most_split_along);
    const is_early_along = flow_count == 1 and centering_along.is_half_a_step_early;

    var start: Pair = @as(Pair, frame.position[parent]) + Pair{ parent_layout.padding.left, parent_layout.padding.top } - @as(Pair, offset);
    start[along] += centering_along.before / steps[along].per_unit;
    const space_across = parent_size[across] - parent_layout.padding.total(across_axis);
    const across_alignment = parent_layout.child_alignment.axis(across_axis);
    const is_parent_early_across = parent_is_early[across] and is_padded_alike[across];
    const reversed = may_mirror and flags.reversed;
    const reflected_sum = 2 * frame.position[parent][0] + parent_size[0];

    const is_along: @Vector(2, bool) = if (flow_axis == .x) .{ true, false } else .{ false, true };
    const none: Pair = @splat(0);
    const gap = @select(f32, is_along, @as(Pair, @splat(parent_layout.child_gap)), none);

    var children = FlowChildren(Ui).init(frame, parent);
    switch (across_alignment == .start and !is_parent_early_across) {
        inline else => |starts_across| while (children.next()) |child| {
            const size: Pair = frame.size[child];
            const free_across = space_across - size[across];
            var placed = start;
            var is_early_across = false;
            if (!starts_across or free_across < 0) {
                @branchHint(if (starts_across) .unlikely else .none);
                const most_split_across: f32 = if (free_across < 0 and centersOverflowingLabel(Ui, frame, parent, child, across_axis))
                    std.math.inf(f32)
                else if (splits_overflow[across] and frame.sizingOf(child, across_axis).rule == .fixed)
                    1
                else
                    0;
                const centering_across: Centering = .of(steps[across].count(free_across), across_alignment, is_parent_early_across, most_split_across);
                placed[across] += centering_across.before / steps[across].per_unit;
                is_early_across = centering_across.is_half_a_step_early;
            }
            if (reversed) placed[0] = reflected_sum - placed[0] - size[0];
            frame.position[child] = placed;
            start += @select(f32, is_along, size, none) + gap;
            setHalfAStepEarly(Ui, frame, child, if (flow_axis == .x) .{ is_early_along, is_early_across } else .{ is_early_across, is_early_along });
        },
    }
}

inline fn setHalfAStepEarly(comptime Ui: type, frame: *Ui.Frame, element: Ui.Index, is_early: [2]bool) void {
    const flags = &frame.flags[element];
    if (!(is_early[0] or is_early[1] or flags.half_a_step_early_x or flags.half_a_step_early_y)) return;
    flags.half_a_step_early_x = is_early[0];
    flags.half_a_step_early_y = is_early[1];
}

/// Null for the viewport. A missing target, or one inside its own subtree,
/// falls back to the parent.
pub fn targetOf(comptime Ui: type, frame: *const Ui.Frame, floating: Ui.Index) ?Ui.Index {
    const parent = frame.parent[floating];
    return switch (frame.floatingOf(floating).attach_to) {
        .parent => parent,
        .root => null,
        .element => |target_id| if (frame.lookup(target_id.hash)) |target|
            (if (target < floating or target >= frame.subtree_end[floating]) target else parent)
        else
            parent,
    };
}

const PlacedTargets = enum { earlier_targets, all_targets };

const PhysicalSide = enum {
    below,
    above,
    left,
    right,

    fn of(side: style.Side, mirrored: bool) PhysicalSide {
        return switch (side) {
            .below => .below,
            .above => .above,
            .leading => if (mirrored) .right else .left,
            .trailing => if (mirrored) .left else .right,
        };
    }

    fn axis(self: PhysicalSide) Axis {
        return if (self == .below or self == .above) .y else .x;
    }

    fn isAfterTarget(self: PhysicalSide) bool {
        return self == .below or self == .right;
    }
};

/// A span along one axis.
const Span = struct {
    start: f32,
    length: f32,

    fn end(self: Span) f32 {
        return self.start + self.length;
    }

    fn holds(self: Span, other: Span) bool {
        return other.start >= self.start - tolerance and other.end() <= self.end() + tolerance;
    }

    /// How far `other` moves to lie in this span; one longer than it keeps
    /// its start in it, or its end when `keeps_end`.
    fn shiftInto(self: Span, other: Span, keeps_end: bool) f32 {
        const latest = self.end() - other.length;
        const moved = if (keeps_end) smaller(larger(other.start, self.start), latest) else larger(smaller(other.start, latest), self.start);
        return moved - other.start;
    }
};

/// Where a floating element may go beside its target, in the lengths of the
/// frame being placed.
const Surroundings = struct {
    target: [2]Span,
    stage: [2]Span,
    size: [2]f32,
    gap: [2]f32,
    steps: [2]Steps,

    fn overrun(self: *const Surroundings, side: PhysicalSide) f32 {
        const a = @intFromEnum(side.axis());
        const room = if (side.isAfterTarget()) self.stage[a].end() - self.target[a].end() else self.target[a].start - self.stage[a].start;
        return self.size[a] + self.gap[a] - room;
    }

    fn hasRoom(self: *const Surroundings, side: PhysicalSide) bool {
        return self.overrun(side) <= tolerance;
    }

    fn fitsAcross(self: *const Surroundings, side: PhysicalSide) bool {
        const across = @intFromEnum(side.axis().other());
        return self.size[across] <= self.stage[across].length + tolerance;
    }

    fn sideTaken(self: *const Surroundings, sides: []const style.Side, mirrored: bool) PhysicalSide {
        for (sides) |logical| {
            const side: PhysicalSide = .of(logical, mirrored);
            if (self.hasRoom(side) and self.fitsAcross(side)) return side;
        }
        var least: PhysicalSide = .of(sides[0], mirrored);
        for (sides) |logical| {
            const side: PhysicalSide = .of(logical, mirrored);
            if (self.hasRoom(side)) return side;
            if (self.overrun(side) < self.overrun(least)) least = side;
        }
        return least;
    }

    fn aligned(self: *const Surroundings, axis: Axis, alignment: style.Alignment) Span {
        const a = @intFromEnum(axis);
        const free = self.target[a].length - self.size[a];
        return .{ .start = self.target[a].start + self.steps[a].floor(free * alignment.fraction()), .length = self.size[a] };
    }
};

/// Rewrites the anchor, the attach point and the offset of `config` to the
/// place it takes beside its target. Positions are physical, so mirroring has
/// nothing left to reflect.
fn takePlaceBeside(config: *style.Floating, target_position: [2]f32, target_size: [2]f32, size: [2]f32, viewport: [2]f32, mirrored: bool, steps: [2]Steps, comptime grid: Grid) void {
    const beside = &config.beside.?;
    var at: [2]f32 = beside.at orelse .{ 0, 0 };
    var short_by: [2]f32 = @splat(beside.short_by);
    var around: Surroundings = .{ .target = undefined, .stage = undefined, .size = size, .gap = @splat(beside.gap), .steps = steps };
    for (0..2) |a| {
        var margin = beside.margin;
        if (grid == .rounded) {
            margin = steps[a].round(margin);
            at[a] = steps[a].round(at[a]);
            short_by[a] = steps[a].round(short_by[a]);
            around.gap[a] = steps[a].round(around.gap[a]);
        }
        around.target[a] = .{ .start = target_position[a] + at[a], .length = if (beside.at == null) target_size[a] else 0 };
        around.stage[a] = .{ .start = margin, .length = steps[a].floor(viewport[a]) - 2 * margin };
    }

    const side = around.sideTaken(beside.sides.slice(), mirrored);
    const own = @intFromEnum(side.axis());
    const across_axis = side.axis().other();
    const across = @intFromEnum(across_axis);
    const declared: style.Alignment = if (across_axis == .x and mirrored) beside.alignment.opposite() else beside.alignment;
    const flipped = declared.opposite();
    const stage_across = around.stage[across];
    const alignment = if (stage_across.holds(around.aligned(across_axis, declared)))
        declared
    else if (stage_across.holds(around.aligned(across_axis, flipped)) or (beside.at != null and hasMoreRoom(flipped, around.target[across].start, stage_across)))
        flipped
    else
        declared;

    const toward_far: f32 = if (side.isAfterTarget()) 1 else -1;
    const own_start = if (side.isAfterTarget()) around.target[own].end() + around.gap[own] else around.target[own].start - around.gap[own] - size[own];
    var offset: [2]f32 = at;
    offset[own] += toward_far * (around.gap[own] - short_by[own]);
    if (beside.slide) {
        offset[own] += around.stage[own].shiftInto(.{ .start = own_start, .length = size[own] }, own == 0 and mirrored);
        offset[across] += stage_across.shiftInto(around.aligned(across_axis, alignment), across == 0 and mirrored);
    }

    var anchor: [2]style.Alignment = @splat(alignment);
    anchor[own] = if (side.isAfterTarget()) .start else .end;
    var attach_point = anchor;
    attach_point[own] = anchor[own].opposite();
    config.anchor = .of(anchor);
    config.attach_point = if (beside.at == null) .of(attach_point) else .top_left;
    config.offset = offset;
}

/// Whether running from `point` as `alignment` does has more room than
/// running the other way.
fn hasMoreRoom(alignment: style.Alignment, point: f32, stage: Span) bool {
    const after = stage.end() - point;
    const before = point - stage.start;
    return switch (alignment) {
        .start => after > before,
        .center => false,
        .end => before > after,
    };
}

/// Returns false when the target comes later; it is then placed against its
/// parent.
fn placeFloating(comptime Ui: type, frame: *Ui.Frame, floating: Ui.Index, comptime placed: PlacedTargets, comptime placing: Placing) bool {
    const config = &frame.floatings[frame.floating_index[floating]];
    const parent = frame.parent[floating];
    var placed_against_target = true;
    var target_position: [2]f32 = .{ 0, 0 };
    var target_size = frame.params.viewport;
    var target_is_early: [2]bool = .{ false, false };
    if (targetOf(Ui, frame, floating)) |found| {
        var target = found;
        if (placed == .earlier_targets and target > floating) {
            placed_against_target = false;
            target = parent;
        }
        target_position = frame.position[target];
        target_size = frame.size[target];
        if (placing.grid == .rounded) target_is_early = isHalfAStepEarly(Ui, frame, target);
    }
    if (config.beside != null) {
        const mirrored = placing.may_mirror and frame.flags[parent].mirrored;
        @call(.never_inline, takePlaceBeside, .{ config, target_position, target_size, frame.size[floating], frame.params.viewport, mirrored, @as([2]Steps, .{ .of(frame, .x), .of(frame, .y) }), placing.grid });
    }
    const attach = config.attach_point.fractions();
    const anchor = config.anchor.fractions();
    var is_early: [2]bool = .{ false, false };
    inline for (.{ Axis.x, Axis.y }) |axis| {
        const a = @intFromEnum(axis);
        const steps: Steps = .of(frame, axis);
        const exact = target_size[a] * attach[a] - frame.size[floating][a] * anchor[a];
        const is_centered = attach[a] == 0.5 and anchor[a] == 0.5 and config.offset[a] == 0;
        if (placing.grid == .rounded and is_centered) {
            const centering: Centering = .middle(steps.count(2 * exact), target_is_early[a]);
            is_early[a] = centering.is_half_a_step_early;
            frame.position[floating][a] = target_position[a] + centering.before / steps.per_unit;
        } else frame.position[floating][a] = target_position[a] + steps.floor(exact) + config.offset[a];
    }
    if (placing.grid == .rounded) {
        frame.flags[floating].half_a_step_early_x = is_early[0];
        frame.flags[floating].half_a_step_early_y = is_early[1];
    }
    if (placing.may_mirror and frame.flags[parent].reversed and config.beside == null) {
        frame.position[floating][0] = 2 * target_position[0] + target_size[0] - frame.position[floating][0] - frame.size[floating][0];
    }
    return placed_against_target;
}

/// The element's scroll offset, clamped to its content now that the
/// content is measured, and written back so the state stays in range.
inline fn scrollOffset(comptime Ui: type, ui: *Ui, frame: *const Ui.Frame, parent: Ui.Index) [2]f32 {
    const flags = frame.flags[parent];
    if (flags.scroll_x or flags.scroll_y) {
        @branchHint(.unlikely);
        return @call(.never_inline, clampedScrollOffset, .{ Ui, ui, frame, parent });
    }
    return .{ 0, 0 };
}

/// Out of line: few elements scroll, and inlined, the state lookup costs
/// register saves for every parent placed.
fn clampedScrollOffset(comptime Ui: type, ui: *Ui, frame: *const Ui.Frame, parent: Ui.Index) [2]f32 {
    const flags = frame.flags[parent];
    const scroll = ui.memory.states.get(frame.element_id[parent], interaction.ScrollState, ui.stateGeneration(), .create) orelse return .{ 0, 0 };
    for (0..2) |a| {
        const scrolls = if (a == 0) flags.scroll_x else flags.scroll_y;
        const limit = larger(0, frame.content_size[parent][a] - frame.size[parent][a]);
        scroll.offset[a] = if (scrolls) clampSize(scroll.offset[a], 0, limit) else 0;
    }
    return .{ Steps.of(frame, .x).round(scroll.offset[0]), Steps.of(frame, .y).round(scroll.offset[1]) };
}
