const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const verdicts_file = @import("verdicts.zig");
const catalog_file = @import("catalog.zig");

const Verdicts = verdicts_file.Verdicts;
const Verdict = verdicts_file.Verdict;

/// Where a permutation stands in a review.
pub const Status = enum {
    /// No verdict has its key.
    unanswered,
    /// Its verdict was given when it drew something else.
    stale,
    accepted,
    flagged,

    /// True when the review asks about it again.
    pub fn asked(status: Status) bool {
        return status == .unanswered or status == .stale;
    }
};

/// What `[` and `]` choose between: the component, or one of a
/// permutation's axes, which the up and down arrows then move along.
pub const Selector = enum {
    component,
    theme,
    contrast,
    spacing,
    text_scale,
    color_adjustment,
    direction,
    corners,
    border_width,
    transparency,
    state,
    preview,

    /// The axis this selects; null for the component.
    pub fn axis(selector: Selector) ?zui_design.Axis {
        if (selector == .component) return null;
        return @enumFromInt(@intFromEnum(selector) - 1);
    }
};

comptime {
    for (std.enums.values(zui_design.Axis)) |axis| {
        std.debug.assert(std.mem.eql(u8, @tagName(axis), @tagName(@as(Selector, @enumFromInt(@intFromEnum(axis) + 1)))));
    }
}

/// How many permutations stand where.
pub const Counts = std.enums.EnumFieldStruct(Status, u32, 0);

/// A remark being written: its text, and the part of the stage dragged
/// over.
pub const Draft = struct {
    bytes: [verdicts_file.max_remark_bytes]u8 = undefined,
    len: u16 = 0,
    region: ?zui.Rect = null,
    drag_start: ?[2]f32 = null,
    /// Text typed past the room, left out.
    cut: bool = false,

    /// What has been typed so far.
    pub fn text(draft: *const Draft) []const u8 {
        return draft.bytes[0..draft.len];
    }

    fn append(draft: *Draft, typed: []const u8) void {
        const kept = verdicts_file.cutAtCharacter(typed, draft.bytes.len - draft.len);
        if (kept.len < typed.len) draft.cut = true;
        @memcpy(draft.bytes[draft.len..][0..kept.len], kept);
        draft.len += @intCast(kept.len);
    }

    fn deleteCharacter(draft: *Draft) void {
        while (draft.len > 0) {
            draft.len -= 1;
            if (draft.bytes[draft.len] & 0b1100_0000 != 0b1000_0000) return;
        }
    }
};

/// A reviewer's place in the permutations of `Reviewed`, a `Catalog`, and
/// what each key does there:
///
/// | Key | Does |
/// |---|---|
/// | Y | accepts the permutation and moves to the next one asked |
/// | N | flags it and moves on |
/// | R | starts a remark: type it, drag over the part of the stage it is about, Enter keeps it, Escape drops it |
/// | Left, Right | the permutation before or after |
/// | Up, Down | along the chosen axis: the nearest permutation with its next value, or the next component |
/// | [, ] | chooses the axis before or after |
///
/// A remark keeps the verdict's judgement, or flags a permutation that
/// had none.
pub fn Session(comptime Reviewed: type) type {
    return struct {
        const Self = @This();

        verdicts: *Verdicts,
        /// Each permutation's command hash, as the examination found it.
        hashes: *const [Reviewed.count]u64,
        cursor: usize = 0,
        selector: Selector = .component,
        draft: ?Draft = null,
        /// Verdicts changed since `changed` was last cleared, for a target
        /// that writes them.
        changed: bool = false,
        /// The text of the key that started a remark, which arrives after
        /// it in the same record.
        swallow_text: bool = false,

        /// Permutation `index`'s key, formatted into `buffer`.
        pub fn keyText(index: usize, buffer: []u8) []const u8 {
            return std.fmt.bufPrint(buffer, "{f}", .{Reviewed.key(index)}) catch buffer[0..0];
        }

        /// The verdict on permutation `index`, current or stale.
        pub fn verdictOf(session: *const Self, index: usize) ?*const Verdict {
            var buffer: [verdicts_file.max_key_bytes + 1]u8 = undefined;
            return session.verdicts.find(keyText(index, &buffer));
        }

        /// Where permutation `index` stands, its verdict's hash compared
        /// with the one it draws now.
        pub fn status(session: *const Self, index: usize) Status {
            const verdict = session.verdictOf(index) orelse return .unanswered;
            if (verdict.hash != session.hashes[index]) return .stale;
            return switch (verdict.judgement) {
                .accepted => .accepted,
                .flagged => .flagged,
            };
        }

        /// How many permutations stand where.
        pub fn counts(session: *const Self) Counts {
            var result: Counts = .{};
            for (0..Reviewed.count) |index| switch (session.status(index)) {
                inline else => |found| @field(result, @tagName(found)) += 1,
            };
            return result;
        }

        /// The first permutation after `from`, going round, that the review
        /// asks about.
        pub fn nextAsked(session: *const Self, from: usize) ?usize {
            for (1..Reviewed.count + 1) |offset| {
                const index = (from + offset) % Reviewed.count;
                if (session.status(index).asked()) return index;
            }
            return null;
        }

        /// Gives the permutation under the cursor `judgement`, keeping its
        /// remark, and moves to the next one asked.
        pub fn judge(session: *Self, judgement: verdicts_file.Judgement) void {
            var buffer: [verdicts_file.max_key_bytes + 1]u8 = undefined;
            const key = keyText(session.cursor, &buffer);
            const earlier = session.verdicts.find(key);
            var remark_bytes: [verdicts_file.max_remark_bytes]u8 = undefined;
            const remark = if (earlier) |verdict| copied(&remark_bytes, verdict.remark()) else "";
            const region = if (earlier) |verdict| verdict.region else null;
            _ = session.verdicts.put(.{ .key = key, .hash = session.hashes[session.cursor], .judgement = judgement, .remark = remark, .region = region });
            session.changed = true;
            if (session.nextAsked(session.cursor)) |next| session.cursor = next;
        }

        /// Starts a remark on the permutation under the cursor, from its
        /// verdict's remark and region.
        pub fn beginRemark(session: *Self) void {
            var draft: Draft = .{};
            if (session.verdictOf(session.cursor)) |verdict| {
                draft.append(verdict.remark());
                draft.region = verdict.region;
            }
            session.draft = draft;
            session.swallow_text = true;
        }

        /// Keeps the remark being written on the permutation under the
        /// cursor.
        pub fn commitRemark(session: *Self) void {
            const draft = session.draft orelse return;
            session.draft = null;
            var buffer: [verdicts_file.max_key_bytes + 1]u8 = undefined;
            const key = keyText(session.cursor, &buffer);
            const hash = session.hashes[session.cursor];
            const judgement: verdicts_file.Judgement = if (session.verdicts.find(key)) |verdict| (if (verdict.hash == hash) verdict.judgement else .flagged) else .flagged;
            _ = session.verdicts.put(.{ .key = key, .hash = hash, .judgement = judgement, .remark = draft.text(), .region = draft.region });
            session.changed = true;
        }

        /// Drops the remark being written.
        pub fn cancelRemark(session: *Self) void {
            session.draft = null;
        }

        /// Moves by `delta` permutations, going round.
        pub fn step(session: *Self, delta: i32) void {
            session.cursor = wrapped(session.cursor, delta, Reviewed.count);
        }

        /// Chooses the selector `delta` away, going round.
        pub fn chooseAxis(session: *Self, delta: i32) void {
            const choices = std.enums.values(Selector).len;
            session.selector = @enumFromInt(wrapped(@intFromEnum(session.selector), delta, choices));
        }

        /// Moves along the chosen axis: to the first permutation of the
        /// component `delta` away, or to the nearest permutation of this
        /// component whose value of the axis is the next one listed.
        pub fn moveAlong(session: *Self, delta: i32) void {
            const component = Reviewed.componentOf(session.cursor);
            const axis = session.selector.axis() orelse {
                session.cursor = Reviewed.starts[wrapped(component, delta, Reviewed.component_count)];
                return;
            };
            const here = Reviewed.permutation(session.cursor);
            const value_count = zui_design.valueCount(axis, previewCountOf(component));
            const value_here = zui_design.valueIndex(here, axis);
            for (1..value_count) |distance| {
                const wanted = wrapped(value_here, delta * @as(i32, @intCast(distance)), value_count);
                var nearest: ?usize = null;
                var fewest_differences: usize = std.math.maxInt(usize);
                for (Reviewed.starts[component]..Reviewed.starts[component + 1]) |candidate| {
                    const listed = Reviewed.permutation(candidate);
                    if (zui_design.valueIndex(listed, axis) != wanted) continue;
                    const differences = differencesBesides(here, listed, axis);
                    if (differences < fewest_differences) {
                        fewest_differences = differences;
                        nearest = candidate;
                    }
                }
                if (nearest) |found| {
                    session.cursor = found;
                    return;
                }
            }
        }

        fn previewCountOf(component: usize) usize {
            inline for (Reviewed.components, 0..) |Component, candidate| {
                if (candidate == component) return zui_design.Permutations(Component, Reviewed.level).preview_count;
            }
            unreachable;
        }

        fn differencesBesides(first: zui_design.Permutation, second: zui_design.Permutation, skipped: zui_design.Axis) usize {
            var differences: usize = 0;
            for (std.enums.values(zui_design.Axis)) |axis| {
                if (axis != skipped and zui_design.valueIndex(first, axis) != zui_design.valueIndex(second, axis)) differences += 1;
            }
            return differences;
        }

        /// Does what `key` does in the review; false when it is not one of
        /// the review's, so the stage gets it.
        pub fn pressKey(session: *Self, key: zui.Key) bool {
            if (session.draft) |*draft| {
                switch (key) {
                    .enter, .numpad_enter => session.commitRemark(),
                    .escape => session.cancelRemark(),
                    .backspace => draft.deleteCharacter(),
                    else => {},
                }
                return true;
            }
            switch (key) {
                .y => session.judge(.accepted),
                .n => session.judge(.flagged),
                .r => session.beginRemark(),
                .left => session.step(-1),
                .right => session.step(1),
                .up => session.moveAlong(-1),
                .down => session.moveAlong(1),
                .left_bracket => session.chooseAxis(-1),
                .right_bracket => session.chooseAxis(1),
                else => return false,
            }
            return true;
        }

        /// Takes the review's own input from `events`, a record's, and
        /// keeps the rest in order, returning how many are kept. While a
        /// remark is written, text goes into it and the pointer drags its
        /// region, measured from `stage_origin`, where the stage was last
        /// drawn.
        pub fn takeInput(session: *Self, events: []zui.Event, stage_origin: ?[2]f32) usize {
            session.swallow_text = false;
            var kept: usize = 0;
            for (events) |event| {
                if (!session.takes(event, stage_origin)) {
                    events[kept] = event;
                    kept += 1;
                }
            }
            return kept;
        }

        fn takes(session: *Self, event: zui.Event, stage_origin: ?[2]f32) bool {
            switch (event) {
                .key_down => |pressed| {
                    if (pressed.modifiers.control or pressed.modifiers.alt or pressed.modifiers.super) return false;
                    return session.pressKey(pressed.key);
                },
                .key_up => |released| return session.draft != null or isReviewKey(released.key),
                .text => |typed| {
                    if (session.swallow_text) {
                        session.swallow_text = false;
                        return true;
                    }
                    if (session.draft) |*draft| {
                        draft.append(typed);
                        return true;
                    }
                    return typed.len == 1 and std.mem.indexOfScalar(u8, "yYnNrR[]", typed[0]) != null;
                },
                .pointer_down => |pressed| {
                    const draft = if (session.draft) |*draft| draft else return false;
                    const local = stageLocal(pressed.pointer.position, stage_origin) orelse return true;
                    draft.drag_start = local;
                    draft.region = regionBetween(local, local);
                    return true;
                },
                .pointer_move => |moved| {
                    const draft = if (session.draft) |*draft| draft else return false;
                    const start = draft.drag_start orelse return true;
                    if (stageLocal(moved.pointer.position, stage_origin)) |local| draft.region = regionBetween(start, local);
                    return true;
                },
                .pointer_up => |released| {
                    const draft = if (session.draft) |*draft| draft else return false;
                    const start = draft.drag_start orelse return true;
                    if (stageLocal(released.pointer.position, stage_origin)) |local| draft.region = regionBetween(start, local);
                    draft.drag_start = null;
                    return true;
                },
                else => return false,
            }
        }
    };
}

fn isReviewKey(key: zui.Key) bool {
    return switch (key) {
        .y, .n, .r, .left, .right, .up, .down, .left_bracket, .right_bracket => true,
        else => false,
    };
}

fn stageLocal(position: [2]f32, stage_origin: ?[2]f32) ?[2]f32 {
    const origin = stage_origin orelse return null;
    return .{
        std.math.clamp(position[0] - origin[0], 0, catalog_file.stage_size[0]),
        std.math.clamp(position[1] - origin[1], 0, catalog_file.stage_size[1]),
    };
}

/// The rectangle between two corners, in whole units.
fn regionBetween(first: [2]f32, second: [2]f32) zui.Rect {
    const left = @round(@min(first[0], second[0]));
    const top = @round(@min(first[1], second[1]));
    return .{ .x = left, .y = top, .width = @round(@max(first[0], second[0])) - left, .height = @round(@max(first[1], second[1])) - top };
}

fn wrapped(value: usize, delta: i32, count: usize) usize {
    const signed_count: i64 = @intCast(count);
    return @intCast(@mod(@as(i64, @intCast(value)) + delta, signed_count));
}

fn copied(buffer: []u8, text: []const u8) []const u8 {
    @memcpy(buffer[0..text.len], text);
    return buffer[0..text.len];
}
