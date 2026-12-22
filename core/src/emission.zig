const std = @import("std");
const style = @import("style.zig");
const interaction = @import("interaction.zig");
const layout = @import("layout.zig");
const exit_module = @import("exit.zig");
const Instant = @import("record.zig").Instant;
const paths = @import("paths.zig");
const streams = @import("streams.zig");

/// An entered element whose subtree needs work when it ends. Other elements
/// open no level.
pub fn EmitLevel(comptime Index: type, comptime draws_transforms: bool, comptime keeps_exit_ghosts: bool) type {
    return struct {
        element: Index,
        subtree_end: Index,
        /// The clip inside the element: its children's.
        clip: style.Rect,
        /// The clip around the element. It culls the element and its border.
        outer_clip: style.Rect,
        ends_clip: bool,
        z: i16,
        region: u32,
        focus_scope: u64,
        space: if (draws_transforms) u32 else void,
        transform_ends: if (draws_transforms) TransformEnds else void,
        exit: if (keeps_exit_ghosts) ExitTrack else void,
    };
}

/// The focused element's border, its focus ring, drawn after its stacking
/// context's own commands so no later sibling covers it.
pub fn KeptRing(comptime RenderCommand: type, comptime draws_transforms: bool) type {
    return struct {
        focused_id: u64 = 0,
        command: ?RenderCommand = null,
        /// In effect where the border would have been drawn.
        clip: style.Rect = .{},
        space: if (draws_transforms) u32 else void = if (draws_transforms) interaction.no_space else {},
        /// Starts the stacking context it is drawn in.
        context: u32 = 0,
    };
}

/// A stacking context the walk is inside: the root, a floating element, or an
/// `isolate` element.
pub fn OpenContext(comptime draws_transforms: bool) type {
    return struct {
        element: u32,
        first_command: u32,
        first_region: u32,
        first_child_block: u32,
        /// Its own moving block, or `no_block` when its context leaves it
        /// where it is declared.
        own_block: u32,
        /// The space around its commands. A floating element it moves reopens
        /// transforms from here.
        base_space: if (draws_transforms) u32 else void,
    };
}

pub const no_block = std.math.maxInt(u32);

/// What a level needs to keep its subtree's commands as an exit snapshot.
pub const ExitTrack = struct {
    /// Into the frame's exit list, or `no_candidate`.
    candidate: u32,
    /// The nearest element at or above this level that declares `exit`,
    /// for its children's `enclosing_id`; 0 for none.
    nearest_id: u64,
    enclosing_id: u64,
    first_command: u32,
    /// Commands pushed before the element's own, counting those dropped
    /// past `max_render_commands`.
    attempted_before: u32,
    /// The clip around the element, in which its ghost is drawn; none for a
    /// floating element, whose own commands hold its clip.
    outer_clip: ?style.Rect,
    /// The innermost space around the element whose transforms its ghost
    /// begins again, or `interaction.no_space`.
    outer_space: u32,

    pub const no_candidate = std.math.maxInt(u32);
    pub const none: ExitTrack = .{ .candidate = no_candidate, .nearest_id = 0, .enclosing_id = 0, .first_command = 0, .attempted_before = 0, .outer_clip = null, .outer_space = interaction.no_space };
};

/// The `transform_end`s a level pushes when its subtree ends.
pub const TransformEnds = struct {
    own: OwnTransform = .none,
    /// Ancestors' transforms reopened where its context moves a floating
    /// element.
    reopened: u16 = 0,

    pub const OwnTransform = enum(u8) {
        none,
        /// Begun after the element's clip, as a floating element's is: its
        /// clip, holding its target's, is not transformed.
        inside_clip,
        around_clip,
    };
};

/// Background and content are emitted on entering an element, dividers and
/// border on leaving it, so those paint over its children.
pub fn run(comptime Ui: type, ui: *Ui, frame: *Ui.Frame) void {
    if (frame.effect_count == 0) emit(Ui, ui, frame, .without_effects) else @call(.never_inline, emit, .{ Ui, ui, frame, .with_effects });
}

/// Frames without effects run their own copy of the walk, because any change to
/// the walk shifts register allocation by up to 5% of `endFrame`. Its helpers
/// are `inline`: with two callers the compiler stopped inlining them, which
/// cost 4%.
const Walk = enum { without_effects, with_effects };

fn emit(comptime Ui: type, ui: *Ui, frame: *Ui.Frame, comptime walk: Walk) void {
    const emitting = Ui.Tracing.begin(.emit);
    const results = &ui.memory.results;
    results.clear();
    ui.emit_kept_ring = .{ .focused_id = ui.memory.input.focus };
    var emitter: Emitter(Ui) = .{
        .frame = frame,
        .results = results,
        .space_effects = &ui.emit_space_effects,
        .steps_per_unit = frame.pixels_per_unit,
        .units_per_step = .{ 1 / frame.pixels_per_unit[0], 1 / frame.pixels_per_unit[1] },
        .axes_finer_than_a_unit = .{ frame.pixels_per_unit[0] >= 1, frame.pixels_per_unit[1] >= 1 },
        .ghosts = if (Ui.keeps_exit_ghosts) &ui.memory.exit_ghosts else {},
        .on_screen = if (Ui.keeps_exit_ghosts) ui.expectedOnScreen() else {},
        .drawn_corner_radii = if (Ui.nests_corners) &frame.drawn_corner_radii else {},
        .kept_ring = &ui.emit_kept_ring,
        .contexts = &ui.memory.emit_contexts,
    };

    const viewport: style.Rect = .{ .width = frame.params.viewport[0], .height = frame.params.viewport[1] };
    const levels = &ui.memory.emit_levels;
    levels[0] = .{
        .element = Ui.root_index,
        .subtree_end = @intCast(frame.element_count),
        .clip = viewport,
        .outer_clip = viewport,
        .ends_clip = false,
        .z = 0,
        .region = interaction.no_region,
        .focus_scope = 0,
        .space = if (Ui.draws_transforms) interaction.no_space else {},
        .transform_ends = if (Ui.draws_transforms) .{} else {},
        .exit = if (Ui.keeps_exit_ghosts) .none else {},
    };
    results.insert(frame.element_id[Ui.root_index], emitter.rectOf(Ui.root_index), interaction.no_region);

    var depth: usize = 0;
    var next_effect: u32 = 0;
    var next_effect_element: Ui.Index = if (walk == .with_effects) frame.effect_elements[0] else Ui.none_index;
    const exit_list = if (Ui.keeps_exit_ghosts) Ui.exitListOf(frame) else {};
    var next_exit: u32 = 0;
    var next_exit_element: Ui.Index = Ui.none_index;
    if (Ui.keeps_exit_ghosts) {
        ui.memory.exit_ghosts.next().reset();
        if (ui.current_environment.reducedMotion() != .all and exit_list.count != 0) next_exit_element = exit_list.elements[0];
    }
    for (1..frame.element_count) |index| {
        const element: Ui.Index = @intCast(index);
        while (levels[depth].subtree_end <= element) : (depth -= 1) emitter.leave(&levels[depth]);
        const effect_index = next_effect;
        const effects: ?*const Ui.Effects = if (walk == .with_effects and element == next_effect_element) taken: {
            const effects = &frame.effects[next_effect];
            next_effect += 1;
            next_effect_element = if (next_effect < frame.effect_count) frame.effect_elements[next_effect] else Ui.none_index;
            break :taken effects;
        } else null;
        const exit_candidate: ?u32 = if (Ui.keeps_exit_ghosts and element == next_exit_element) taken: {
            const candidate = next_exit;
            next_exit += 1;
            next_exit_element = if (next_exit < exit_list.count) exit_list.elements[next_exit] else Ui.none_index;
            break :taken candidate;
        } else null;
        if (!frame.flags[element].emits() and frame.decorationOf(element) == null and frame.kindOf(element) == .none and effects == null and exit_candidate == null and ((comptime !Ui.has_paths) or Ui.firstPathOf(frame, element) == null)) continue;
        if (emitter.enter(element, levels[depth], viewport, effects, effect_index, exit_candidate)) |level| {
            depth += 1;
            levels[depth] = level;
        }
    }
    while (true) : (depth -= 1) {
        emitter.leave(&levels[depth]);
        if (depth == 0) break;
    }
    if (ui.emit_kept_ring.command != null) emitter.emitKeptRing(&ui.emit_kept_ring, viewport, if (Ui.draws_transforms) interaction.no_space else {});
    if (Ui.keeps_exit_ghosts) emitGhosts(Ui, ui, &emitter);
    if (emitter.attempted_commands != frame.command_count) @call(.never_inline, endOpenNestings, .{ Ui, &emitter });
    frame.diagnostics.needed.set(.max_render_commands, emitter.attempted_commands);
    emitting.end();

    if (emitter.block_count != 0 or emitter.sorts_whole_frame) {
        const sorting = Ui.Tracing.begin(.sort_layers);
        defer sorting.end();
        if (emitter.sorts_whole_frame) {
            frame.diagnostics.sorted_whole_frame = true;
            std.sort.block(Ui.RenderCommand, frame.render_commands[0..frame.command_count], {}, lowerLayer(Ui));
        } else {
            _ = emitter.sortContext(0, 0, emitter.blocks[0..emitter.block_count], .root);
        }
    }
}

/// Draws each ghost still leaving at its `z`, older first, and keeps it for the
/// next frame. A snapshot becomes a ghost when its element is gone, unless an
/// enclosing `exit` element left too. A ghost is dropped when its time is up or
/// its element returns.
fn emitGhosts(comptime Ui: type, ui: *Ui, emitter: *Emitter(Ui)) void {
    const ghosts = &ui.memory.exit_ghosts;
    defer ghosts.advance();
    const frame = emitter.frame;
    defer frame.diagnostics.needed.set(.exit_ghost_commands, emitter.ghost_commands_needed);
    if (ui.current_environment.reducedMotion() == .all) return;
    const previous = ghosts.previous();
    const next = ghosts.next();
    const on_screen = emitter.on_screen;
    var fading = false;
    inline for (.{ true, false }) |exited| {
        for (previous.keptGhosts()) |*ghost| {
            if (ghost.exited != exited) continue;
            if (frame.lookup(ghost.id) != null) continue;
            if (ui.current_environment.dropsMotion(ghost.exit.pace)) continue;
            if (!exited and ghost.enclosing_id != 0 and frame.lookup(ghost.enclosing_id) == null) continue;
            const progress = ghost.progressAt(on_screen);
            if (!(progress < 1)) continue;
            const commands = previous.commandsOf(ghost);
            emitter.ghost_commands_needed += @intCast(commands.len);
            next.begin();
            for (commands) |command| next.append(command, previous.textDecorations());
            var kept = ghost.*;
            kept.exited = true;
            if (!next.finish(kept)) {
                emitter.reportGhostOverflow(ghost.id);
                continue;
            }
            const copied = next.commandsOf(&next.keptGhosts()[next.ghost_count - 1]);
            switch (ghost.exit.fade) {
                .none => {
                    emitter.pushGhost(copied, next.textDecorations(), false, 1);
                    ui.requestFrameAt(ui.now().addNanoseconds(ghost.last_declared_on_screen.addSeconds(ghost.exit.seconds).nanoseconds -| on_screen.nanoseconds));
                },
                else => |curve| {
                    emitter.pushGhost(copied, next.textDecorations(), true, curve.opacityAt(progress));
                    fading = true;
                },
            }
        }
    }
    emitter.ghostRun(0);
    if (fading) ui.requestFrame();
}

/// Past `max_render_commands`, the kept commands can leave clips and transforms
/// open. The last ones make way for their ends, innermost first. The frame is
/// then sorted whole, since the ends belong to no moving block.
fn endOpenNestings(comptime Ui: type, emitter: *Emitter(Ui)) void {
    const frame = emitter.frame;
    const commands = &frame.render_commands;
    var kept = frame.command_count;
    var open: u32 = 0;
    for (commands[0..kept]) |command| switch (nestingOf(Ui.RenderCommand, command.payload)) {
        .begins => open += 1,
        .ends => open -= 1,
        .contained => {},
    };
    if (open == 0) return;
    while (kept + open > commands.len) {
        kept -= 1;
        switch (nestingOf(Ui.RenderCommand, commands[kept].payload)) {
            .begins => open -= 1,
            .ends => open += 1,
            .contained => {},
        }
    }
    if (kept != frame.command_count) frame.diagnostics.first_dropped_id = commands[kept].id;
    var appended = kept;
    var index = kept;
    var ends_after: u32 = 0;
    while (open != 0) {
        index -= 1;
        switch (nestingOf(Ui.RenderCommand, commands[index].payload)) {
            .ends => ends_after += 1,
            .begins => if (ends_after == 0) {
                commands[appended] = endOf(Ui.RenderCommand, commands[index]);
                appended += 1;
                open -= 1;
            } else {
                ends_after -= 1;
            },
            .contained => {},
        }
    }
    frame.command_count = appended;
    emitter.sorts_whole_frame = true;
}

const Nesting = enum { contained, begins, ends };

fn nestingOf(comptime RenderCommand: type, payload: RenderCommand.Payload) Nesting {
    return switch (payload) {
        .clip_begin => .begins,
        .clip_end => .ends,
        inline else => |_, tag| comptime if (std.mem.eql(u8, @tagName(tag), "transform_begin")) .begins else if (std.mem.eql(u8, @tagName(tag), "transform_end")) .ends else .contained,
    };
}

fn endOf(comptime RenderCommand: type, beginning: RenderCommand) RenderCommand {
    var end = beginning;
    end.payload = switch (beginning.payload) {
        .clip_begin => .clip_end,
        inline else => |_, tag| if (comptime std.mem.eql(u8, @tagName(tag), "transform_begin")) @unionInit(RenderCommand.Payload, "transform_end", {}) else unreachable,
    };
    return end;
}

fn lowerLayer(comptime Ui: type) fn (void, Ui.RenderCommand, Ui.RenderCommand) bool {
    return struct {
        fn lessThan(_: void, a: Ui.RenderCommand, b: Ui.RenderCommand) bool {
            return a.z < b.z;
        }
    }.lessThan;
}

/// `of` returns null when the line is drawn whole: no lengths, a length not
/// finite or below 0, or none above 0.
const DashPattern = struct {
    lengths: [2 * paths.Dashes.max_lengths]f32,
    count: u8,
    period: f32,
    offset: f32,

    fn of(dashes: paths.Dashes, offset: f32) ?DashPattern {
        if (dashes.count == 0) return null;
        var pattern: DashPattern = .{ .lengths = undefined, .count = dashes.count, .period = 0, .offset = if (std.math.isFinite(offset)) offset else 0 };
        for (dashes.lengths[0..dashes.count], 0..) |length, index| {
            if (!(length >= 0) or !std.math.isFinite(length)) return null;
            pattern.lengths[index] = length;
            pattern.period += length;
        }
        if (dashes.count % 2 == 1) {
            @memcpy(pattern.lengths[dashes.count..][0..dashes.count], dashes.lengths[0..dashes.count]);
            pattern.count *= 2;
            pattern.period *= 2;
        }
        if (!(pattern.period > 0) or !std.math.isFinite(pattern.period)) return null;
        return pattern;
    }

    fn isOn(self: DashPattern, along: f32) bool {
        var into = @mod(along + self.offset, self.period);
        for (self.lengths[0..self.count], 0..) |length, index| {
            if (into < length) return index % 2 == 0;
            into -= length;
        }
        return false;
    }
};

fn Emitter(comptime Ui: type) type {
    return struct {
        const Self = @This();
        const Level = EmitLevel(Ui.Index, Ui.draws_transforms, Ui.keeps_exit_ghosts);
        const no_space = interaction.no_space;

        frame: *Ui.Frame,
        results: *Ui.Results,
        space_effects: *[Ui.max_spaces]u32,
        /// Physical pixels, or a terminal's cells, per layout unit.
        steps_per_unit: [2]f32,
        /// The reciprocal, so snapping, which runs for every command,
        /// multiplies instead of dividing.
        units_per_step: [2]f32,
        /// The axes on which a step is no wider than a unit; on the others,
        /// such as a terminal's cells, a fixed length keeps its snapped edges.
        axes_finer_than_a_unit: @Vector(2, bool),
        attempted_commands: u32 = 0,
        /// Floating elements each open context moves when it ends: those with a
        /// `z` other than 0, and those escaping with `.stack = .frame`. In
        /// declaration order, a context's own block before its children's.
        blocks: [max_blocks]MovingBlock = undefined,
        block_count: u32 = 0,
        contexts: *[Ui.max_depth + 1]OpenContext(Ui.draws_transforms),
        /// Into `contexts`; 0 is the root's, which is never written.
        context_depth: u32 = 0,
        /// The element starting the innermost open context, or `no_element` at
        /// the root.
        context_element: u32 = no_element,
        /// Sorts the whole frame by `z` instead of by context: set when the
        /// root's blocks overflow or commands were dropped.
        sorts_whole_frame: bool = false,
        ghost_z: if (Ui.keeps_exit_ghosts) i16 else void = if (Ui.keeps_exit_ghosts) 0 else {},
        ghost_block: if (Ui.keeps_exit_ghosts) u32 else void = if (Ui.keeps_exit_ghosts) no_block else {},
        ghosts: if (Ui.keeps_exit_ghosts) *Ui.ExitGhosts else void,
        on_screen: if (Ui.keeps_exit_ghosts) Instant else void,
        ghost_commands_needed: if (Ui.keeps_exit_ghosts) u32 else void = if (Ui.keeps_exit_ghosts) 0 else {},
        drawn_corner_radii: if (Ui.nests_corners) *[Ui.max_elements]style.CornerRadius else void,
        kept_ring: *Ui.KeptRing,

        const max_blocks = 64;
        const no_element = std.math.maxInt(u32);
        const x = 0;
        const y = 1;

        const MovingBlock = struct {
            start: u32,
            end: u32,
            first_region: u32,
            end_region: u32,
            z: i16,
            /// Declares `.stack = .frame`, so each context it is inside
            /// moves it past the context's own commands, toward the root's.
            escapes: bool,
            /// Where sorting put it.
            moved_to: u32 = 0,
        };

        const Scope = enum { root, nested };

        fn rectOf(self: *const Self, element: Ui.Index) style.Rect {
            return .{
                .x = self.frame.position[element][0],
                .y = self.frame.position[element][1],
                .width = self.frame.size[element][0],
                .height = self.frame.size[element][1],
            };
        }

        /// To whole device steps on each axis.
        fn snap(self: *const Self, rect: style.Rect) style.Rect {
            const steps = self.steps_per_unit;
            const units = self.units_per_step;
            const left = @round(rect.x * steps[x]) * units[x];
            const top = @round(rect.y * steps[y]) * units[y];
            const right = @round((rect.x + rect.width) * steps[x]) * units[x];
            const bottom = @round((rect.y + rect.height) * steps[y]) * units[y];
            return .{ .x = left, .y = top, .width = right - left, .height = bottom - top };
        }

        /// To whole device steps. A length declared fixed keeps its rounded
        /// size, so a line, a thumb or an icon is as wide wherever it lands; a
        /// floating element inside a parent fixed on the same axis, such as a
        /// thumb on its track, sits by its nearer inset in the parent's
        /// snapped box, so equal insets on opposite sides round alike. Any
        /// other length keeps its snapped edges, so neighbours still meet.
        inline fn snapElement(self: *const Self, element: Ui.Index, bounds: style.Rect) style.Rect {
            const frame = self.frame;
            const sized = self.fixedAxes(frame.layoutOf(element));
            if (frame.flags[element].floating and @reduce(.Or, sized) and @reduce(.Or, sized & self.fixedAxes(frame.layoutOf(frame.parent[element])))) return @call(.never_inline, snapInFixedParent, .{ self, element });
            const steps: Pair = self.steps_per_unit;
            const units: Pair = self.units_per_step;
            const origin: Pair = .{ bounds.x, bounds.y };
            const size: Pair = .{ bounds.width, bounds.height };
            const start = @round(origin * steps) * units;
            const end_or_size = @round(@select(f32, sized, size, origin + size) * steps) * units;
            const length = @select(f32, sized, end_or_size, end_or_size - start);
            return .{ .x = start[x], .y = start[y], .width = length[x], .height = length[y] };
        }

        inline fn fixedAxes(self: *const Self, layout_of_element: *const style.Layout) @Vector(2, bool) {
            const declared: @Vector(2, bool) = .{ layout_of_element.sizing.width.rule == .fixed, layout_of_element.sizing.height.rule == .fixed };
            return declared & self.axes_finer_than_a_unit;
        }

        const Pair = @Vector(2, f32);

        fn snapInFixedParent(self: *const Self, element: Ui.Index) style.Rect {
            const across_x = self.placedAlong(element, x);
            const across_y = self.placedAlong(element, y);
            const units = self.units_per_step;
            return .{ .x = across_x[0] * units[x], .y = across_y[0] * units[y], .width = across_x[1] * units[x], .height = across_y[1] * units[y] };
        }

        inline fn isFixedAlong(self: *const Self, element: Ui.Index, comptime axis: usize) bool {
            return self.fixedAxes(self.frame.layoutOf(element))[axis];
        }

        /// The start and length in whole steps, as `snapElement` draws the
        /// element. A centred element puts the odd step of its parent's
        /// leftover after it.
        fn placedAlong(self: *const Self, element: Ui.Index, comptime axis: usize) [2]f32 {
            const frame = self.frame;
            const steps = self.steps_per_unit[axis];
            const start = frame.position[element][axis];
            const length = frame.size[element][axis];
            const first = @round(start * steps);
            if (!self.isFixedAlong(element, axis)) return .{ first, @round((start + length) * steps) - first };
            const size = @round(length * steps);
            if (element == Ui.root_index) return .{ first, size };
            const parent = frame.parent[element];
            if (!self.isFixedAlong(parent, axis)) return .{ first, size };
            const parent_span = self.placedAlong(parent, axis);
            const parent_start = frame.position[parent][axis];
            const before = (start - parent_start) * steps;
            const after = (parent_start + frame.size[parent][axis] - start - length) * steps;
            if (@abs(before - after) < rounding_noise) {
                const exactly_half_a_step = @abs(length * steps - (size - 0.5)) < rounding_noise;
                const odd_leftover = @mod(parent_span[1] - size, 2) != 0;
                const centred_size = if (exactly_half_a_step and odd_leftover) size - 1 else size;
                return .{ parent_span[0] + @floor((parent_span[1] - centred_size) / 2), centred_size };
            }
            const leftover = parent_span[1] - size;
            const gap = if (before < after)
                @round(before + rounding_noise)
            else
                leftover - @round(after + rounding_noise);
            return .{ parent_span[0] + gap, size };
        }

        /// Equal insets reached from different positions can differ in their
        /// last bits, and would round half a step apart.
        const rounding_noise = 1.0 / 512.0;

        /// A length along `axis` that grows or shrinks a snapped rectangle,
        /// rounded to whole steps, so both sides on that axis move alike.
        inline fn wholeSteps(self: *const Self, units: f32, axis: usize) f32 {
            return @round(units * self.steps_per_unit[axis]) * self.units_per_step[axis];
        }

        /// Never thinner than one step unless 0, so a hairline at a fractional
        /// scale, or a terminal divider, still shows.
        inline fn lineWidthInWholeSteps(self: *const Self, units: f32, axis: usize) f32 {
            if (units == 0) return 0;
            return @max(@round(units * self.steps_per_unit[axis]), 1) * self.units_per_step[axis];
        }

        fn lineWidthsInWholeSteps(self: *const Self, widths: style.Edges) style.Edges {
            return .{
                .left = self.lineWidthInWholeSteps(widths.left, x),
                .right = self.lineWidthInWholeSteps(widths.right, x),
                .top = self.lineWidthInWholeSteps(widths.top, y),
                .bottom = self.lineWidthInWholeSteps(widths.bottom, y),
            };
        }

        /// `color` itself, unless the renderer draws only `Color`, when an
        /// `ExtendedColor` is clamped and the frame told if that changed it.
        inline fn commandColor(self: *Self, color: Ui.Color) Ui.CommandColor {
            if (comptime !Ui.clamps_colors) return color;
            if (!color.isStandard()) self.frame.diagnostics.clamped_colors = true;
            return color.toColor();
        }

        inline fn commandTextStyle(self: *Self, text_style: Ui.UndecoratedTextStyle) @FieldType(Ui.RenderCommand.Text, "style") {
            if (comptime !Ui.clamps_colors) return text_style;
            return .{
                .font = text_style.font,
                .size = text_style.size,
                .letter_spacing = text_style.letter_spacing,
                .line_height = text_style.line_height,
                .color = self.commandColor(text_style.color),
                .wrap = text_style.wrap,
                .alignment = text_style.alignment,
            };
        }

        fn push(self: *Self, command: Ui.RenderCommand) void {
            const frame = self.frame;
            self.attempted_commands += 1;
            if (frame.command_count >= frame.render_commands.len) {
                frame.diagnostics.exceeded.insert(.max_render_commands);
                if (frame.diagnostics.first_dropped_id == 0) frame.diagnostics.first_dropped_id = command.id;
                return;
            }
            frame.render_commands[frame.command_count] = command;
            frame.command_count += 1;
        }

        /// Returns `no_block` past `max_blocks`: the root then sorts the frame
        /// whole, and a nested context leaves the element where it is declared.
        fn addBlock(self: *Self, z: i16, escapes: bool, in_root: bool) u32 {
            if (in_root and self.sorts_whole_frame) return no_block;
            if (self.block_count == max_blocks) {
                if (!self.sorts_whole_frame) self.giveUpRootBlocks();
                if (in_root) return no_block;
                if (self.block_count == max_blocks) {
                    self.frame.diagnostics.unordered_contexts = true;
                    return no_block;
                }
            }
            const here = self.frame.command_count;
            const regions = self.results.region_count;
            self.blocks[self.block_count] = .{ .start = here, .end = here, .first_region = regions, .end_region = regions, .z = z, .escapes = escapes };
            self.block_count += 1;
            return self.block_count - 1;
        }

        /// The root's blocks come first, ahead of those of the contexts
        /// still open inside it.
        fn giveUpRootBlocks(self: *Self) void {
            self.sorts_whole_frame = true;
            if (Ui.keeps_exit_ghosts) self.ghost_block = no_block;
            if (self.context_depth == 0) {
                self.block_count = 0;
                return;
            }
            const outermost = &self.contexts[1];
            const dropped = outermost.first_child_block;
            outermost.own_block = no_block;
            std.mem.copyForwards(MovingBlock, self.blocks[0..], self.blocks[dropped..self.block_count]);
            self.block_count -= dropped;
            for (self.contexts[1 .. self.context_depth + 1]) |*context| {
                context.first_child_block -= dropped;
                if (context.own_block != no_block) context.own_block -= dropped;
            }
        }

        /// Keeps each run of ghosts' commands at a `z` other than 0 as a
        /// block of the root's.
        fn ghostRun(self: *Self, z: i16) void {
            if (z == self.ghost_z) return;
            if (self.ghost_block != no_block) self.blocks[self.ghost_block].end = self.frame.command_count;
            self.ghost_z = z;
            self.ghost_block = if (z == 0) no_block else self.addBlock(z, false, true);
        }

        fn openContext(self: *Self, element: Ui.Index, first_command: u32, own_block: u32, base_space: if (Ui.draws_transforms) u32 else void) void {
            self.context_depth += 1;
            self.context_element = element;
            self.contexts[self.context_depth] = .{
                .element = element,
                .first_command = first_command,
                .first_region = self.results.region_count,
                .first_child_block = self.block_count,
                .own_block = own_block,
                .base_space = base_space,
            };
        }

        /// Sorts the innermost context's commands, which end here, and
        /// leaves its own block, if it moves, and those escaping it as
        /// blocks of the context around it.
        fn closeContext(self: *Self) void {
            const context = self.contexts[self.context_depth];
            self.context_depth -= 1;
            self.context_element = if (self.context_depth == 0) no_element else self.contexts[self.context_depth].element;
            const children = self.blocks[context.first_child_block..self.block_count];
            const escaping = if (children.len == 0) 0 else self.sortContext(context.first_command, context.first_region, children, .nested);
            self.block_count = context.first_child_block + escaping;
            if (context.own_block != no_block) {
                const own = &self.blocks[context.own_block];
                own.end = if (escaping != 0) self.blocks[context.first_child_block].start else self.frame.command_count;
                own.end_region = self.results.region_count;
                if (own.start == own.end and own.first_region == own.end_region) {
                    std.mem.copyForwards(MovingBlock, self.blocks[context.own_block..], self.blocks[context.first_child_block..self.block_count]);
                    self.block_count -= 1;
                }
            }
            if (self.sorts_whole_frame and self.context_depth == 0) self.block_count = 0;
        }

        /// Inside another context, a block escaping it sorts after
        /// everything else, toward the root's; in the root's, by its `z`.
        inline fn keyOf(block: MovingBlock, comptime scope: Scope) i32 {
            if (scope == .nested and block.escapes) return std.math.maxInt(i32);
            return block.z;
        }

        /// Orders a context's commands: blocks with negative `z`, its own
        /// commands, blocks with positive `z` (each by `z`, then declaration),
        /// then, when nested, escaping blocks. Returns the escaping blocks'
        /// count; they are first in `blocks`. Blocks are gathered in the unused
        /// tail, so own commands move at most twice.
        fn sortContext(self: *Self, range_start: u32, first_region: u32, blocks: []MovingBlock, comptime scope: Scope) u32 {
            const frame = self.frame;
            const range_end = frame.command_count;
            var moved_size: u32 = 0;
            var below_size: u32 = 0;
            var in_order = true;
            var previous_key: i32 = std.math.minInt(i32);
            var previous_end = range_start;
            for (blocks) |block| {
                const key = keyOf(block, scope);
                if (key == 0) continue;
                if (key < previous_key) in_order = false;
                if (block.start != previous_end and !(previous_key < 0 and key > 0)) in_order = false;
                previous_key = key;
                previous_end = block.end;
                moved_size += block.end - block.start;
                if (key < 0) below_size += block.end - block.start;
            }
            if (range_end != previous_end and previous_key > 0) in_order = false;

            if (in_order) {
                for (blocks) |*block| block.moved_to = block.start;
            } else if (frame.render_commands.len - range_end < moved_size) {
                if (scope == .nested) {
                    frame.diagnostics.unordered_contexts = true;
                    return 0;
                }
                frame.diagnostics.sorted_whole_frame = true;
                std.sort.block(Ui.RenderCommand, frame.render_commands[0..range_end], {}, lowerLayer(Ui));
                return 0;
            } else {
                self.moveBlocks(range_start, blocks, scope, moved_size, below_size);
                self.moveRegions(first_region, blocks, scope, below_size);
            }
            if (scope == .root) return 0;
            var escaping: u32 = 0;
            for (blocks) |block| {
                if (!block.escapes) continue;
                blocks[escaping] = block;
                blocks[escaping].start = block.moved_to;
                blocks[escaping].end = block.moved_to + (block.end - block.start);
                escaping += 1;
            }
            return escaping;
        }

        fn moveBlocks(self: *Self, range_start: u32, blocks: []MovingBlock, comptime scope: Scope, moved_size: u32, below_size: u32) void {
            const commands = &self.frame.render_commands;
            const range_end = self.frame.command_count;
            const gathered = commands[commands.len - moved_size ..];
            var gathered_count: u32 = 0;
            var own_end = range_start;
            var unread = range_start;
            for (blocks) |*block| {
                if (keyOf(block.*, scope) == 0) continue;
                if (own_end != unread) std.mem.copyForwards(Ui.RenderCommand, commands[own_end..], commands[unread..block.start]);
                own_end += block.start - unread;
                const size = block.end - block.start;
                @memcpy(gathered[gathered_count..][0..size], commands[block.start..block.end]);
                block.moved_to = gathered_count;
                gathered_count += size;
                unread = block.end;
            }
            if (own_end != unread) std.mem.copyForwards(Ui.RenderCommand, commands[own_end..], commands[unread..range_end]);
            own_end += range_end - unread;
            const own_size = own_end - range_start;
            if (below_size != 0) std.mem.copyBackwards(Ui.RenderCommand, commands[range_start + below_size ..][0..own_size], commands[range_start..][0..own_size]);

            var order: [max_blocks]u8 = undefined;
            var order_count: usize = 0;
            for (blocks, 0..) |block, index| {
                const key = keyOf(block, scope);
                if (key == 0) continue;
                var at = order_count;
                while (at != 0 and keyOf(blocks[order[at - 1]], scope) > key) : (at -= 1) order[at] = order[at - 1];
                order[at] = @intCast(index);
                order_count += 1;
            }
            var below_at = range_start;
            var above_at = range_start + below_size + own_size;
            for (order[0..order_count]) |index| {
                const block = &blocks[index];
                const size = block.end - block.start;
                const to = if (keyOf(block.*, scope) < 0) &below_at else &above_at;
                @memcpy(commands[to.*..][0..size], gathered[block.moved_to..][0..size]);
                block.moved_to = to.*;
                to.* += size;
            }
            for (blocks) |*block| {
                if (keyOf(block.*, scope) == 0) block.moved_to = ownPosition(blocks, block.start, scope, below_size);
            }
        }

        /// Each region of the context moves with the block it is in, the
        /// innermost when blocks nest, or with the context's own commands.
        fn moveRegions(self: *Self, first_region: u32, blocks: []const MovingBlock, comptime scope: Scope, below_size: u32) void {
            const region_count = self.results.region_count;
            const unmoved_before = if (below_size == 0) @max(first_region, blocks[0].first_region) else first_region;
            var enclosing: [max_blocks]u8 = undefined;
            var depth: usize = 0;
            var next: usize = 0;
            for (self.results.regions[unmoved_before..region_count], unmoved_before..) |*region, index| {
                while (depth != 0 and index >= blocks[enclosing[depth - 1]].end_region) depth -= 1;
                while (next < blocks.len and blocks[next].first_region <= index) : (next += 1) {
                    if (index >= blocks[next].end_region) continue;
                    enclosing[depth] = @intCast(next);
                    depth += 1;
                }
                if (depth == 0) {
                    region.paint = ownPosition(blocks, region.paint, scope, below_size);
                } else {
                    const block = blocks[enclosing[depth - 1]];
                    region.paint = region.paint - block.start + block.moved_to;
                }
            }
        }

        /// Where the context's own command at `position` moved to.
        fn ownPosition(blocks: []const MovingBlock, position: u32, comptime scope: Scope, below_size: u32) u32 {
            var moved_before: u32 = 0;
            for (blocks) |block| {
                if (block.end > position) break;
                if (keyOf(block, scope) != 0) moved_before += block.end - block.start;
            }
            return position - moved_before + below_size;
        }

        /// Returns the level the element's subtree is drawn in, or null if
        /// that is the parent's level unchanged.
        inline fn enter(self: *Self, element: Ui.Index, parent: Level, viewport: style.Rect, effects: ?*const Ui.Effects, effect_index: u32, exit_candidate: ?u32) ?Level {
            const frame = self.frame;
            const flags = frame.flags[element];
            const floating = flags.floating;
            const element_id = frame.element_id[element];
            const bounds = self.rectOf(element);
            if (comptime Ui.nests_corners) if (frame.decorationOf(element)) |decoration| self.keepDrawnCorners(element, bounds, decoration);
            const first_command = if (Ui.keeps_exit_ghosts) frame.command_count else {};
            const attempted_before = if (Ui.keeps_exit_ghosts) self.attempted_commands else {};
            var layer: Layer = .{ .clip = parent.clip, .z = parent.z };
            if (flags.floating or flags.isolate) layer = self.startContext(element, parent, viewport);
            var outer_clip = layer.clip;
            var space = if (Ui.draws_transforms) parent.space else {};
            var transform_ends: if (Ui.draws_transforms) TransformEnds else void = if (Ui.draws_transforms) .{ .reopened = layer.reopened } else {};
            if (effects) |declared| if (declared.transform) |*transform| {
                if (comptime Ui.draws_transforms) {
                    const begun = self.beginTransform(element, bounds, transform, effect_index, parent.space, layer.z, outer_clip);
                    outer_clip = begun.clip;
                    space = begun.space;
                    transform_ends.own = if (flags.clips_to_target) .inside_clip else .around_clip;
                } else frame.diagnostics.lowered.insert(.transform);
            };
            var level: Level = .{
                .element = element,
                .subtree_end = frame.subtree_end[element],
                .clip = outer_clip,
                .outer_clip = outer_clip,
                .ends_clip = false,
                .z = layer.z,
                .region = parent.region,
                .focus_scope = if (flags.focus_scope) element_id else parent.focus_scope,
                .space = space,
                .transform_ends = transform_ends,
                .exit = if (Ui.keeps_exit_ghosts) exitTrack(parent, element_id, exit_candidate, first_command, attempted_before, floating, if (floating) self.contexts[self.context_depth].base_space else parent.space) else {},
            };
            const visible = bounds.intersect(outer_clip);
            const drawn = !visible.isEmpty();

            if (effects) |declared| if (declared.shadow) |*shadow| self.emitShadow(element, bounds, outer_clip, level.z, shadow);
            if (drawn) if (effects) |declared| if (declared.backdrop_blur) |*blur| self.emitBackdropBlur(element, bounds, level.z, blur);
            if (drawn) if (frame.decorationOf(element)) |decoration| self.emitBackground(element, element_id, bounds, level.z, decoration);
            if (drawn) if (effects) |declared| if (declared.gradient) |*gradient| self.emitGradient(element, bounds, level.z, gradient);

            switch (frame.kindOf(element)) {
                .none => {},
                .image => if (Ui.RenderCommand.has_image and drawn) {
                    const image = frame.imageOf(element);
                    const snapped = self.snapElement(element, bounds);
                    const corners = self.cornersIn(snapped, image.corner_radius, image.corner_shape);
                    self.push(.{ .bounds = snapped, .id = element_id, .z = level.z, .payload = .{ .image = .{
                        .handle = image.handle,
                        .tint = self.commandColor(image.tint),
                        .corner_radius = corners.radius,
                        .corner_shape = corners.shape,
                    } } });
                },
                .custom => if (Ui.RenderCommand.has_custom and drawn) self.push(.{ .bounds = self.snapElement(element, bounds), .id = element_id, .z = level.z, .payload = .{ .custom = frame.customs[frame.content_index[element]] } }),
                .text => if (Ui.has_text) self.emitText(element, element_id, level),
                .stream => if (Ui.has_streams and drawn) @call(.never_inline, emitStream, .{ self, element, element_id, bounds, visible, level.z, space }),
            }

            if (flags.interactive or flags.scroll_x or flags.scroll_y or flags.disabled or flags.captures_pointer) {
                level.region = self.addRegion(element, visible, &level, parent.region);
            }
            if (flags.explicit_id) self.results.insert(element_id, bounds, if (level.region != parent.region) level.region else interaction.no_region);
            if (flags.focusable and !flags.disabled) {
                self.results.focusables[self.results.focusable_count] = .{ .hash = element_id, .scope = parent.focus_scope };
                self.results.focusable_count += 1;
            }

            if (flags.clipsOrClipsToTarget()) {
                level.ends_clip = true;
                if (!flags.clips_to_target) {
                    level.clip = outer_clip.intersect(clipBox(flags, bounds, outer_clip));
                    self.push(.{ .bounds = self.snap(level.clip), .id = element_id, .z = level.z, .payload = .{ .clip_begin = self.snap(level.clip) } });
                }
            }
            if (comptime Ui.has_paths) if (Ui.firstPathOf(frame, element)) |first_path| {
                self.emitPaths(element, element_id, first_path, bounds, level.clip, level.z, space);
                if (level.region != parent.region) self.keepStrokeHits(element, first_path, bounds, level.clip, level.region, space);
            };
            const has_border = if (frame.decorationOf(element)) |decoration| decoration.border != null else false;
            const transforms = if (comptime Ui.draws_transforms) transform_ends.own != .none else false;
            if (!level.ends_clip and !has_border and !floating and !flags.isolate and level.region == parent.region and !flags.focus_scope and !transforms and exit_candidate == null) return null;
            return level;
        }

        fn emitStream(self: *Self, element: Ui.Index, element_id: u64, bounds: style.Rect, visible: style.Rect, z: i16, space: if (Ui.draws_transforms) u32 else void) void {
            const frame = self.frame;
            const stream = frame.streamOf(element);
            const list = Ui.streamListOf(frame);
            const is_second_element = std.mem.indexOfScalar(streams.StreamId, list.shown[0..list.shown_count], stream.handle.id) != null;
            if (!is_second_element) {
                const diagnostics = &frame.diagnostics;
                diagnostics.needed.set(.max_streams, diagnostics.needed.get(.max_streams) + 1);
                if (list.shown_count == list.shown.len) {
                    diagnostics.exceeded.insert(.max_streams);
                    if (diagnostics.first_dropped_id == 0) diagnostics.first_dropped_id = element_id;
                    return;
                }
                list.shown[list.shown_count] = stream.handle.id;
                list.shown_count += 1;
            }
            const snapped = self.snapElement(element, bounds);
            const corners = self.cornersIn(snapped, stream.corner_radius, stream.corner_shape);
            self.push(.{ .bounds = snapped, .id = element_id, .z = z, .payload = .{ .stream = .{
                .id = stream.handle.id,
                .corner_radius = corners.radius,
                .corner_shape = corners.shape,
                .path = .texture,
                .not_layer = if (is_second_element) .second_element else if (stream.handle.layer == .none) .not_asked else .no_layer_free,
                .clip = self.snap(visible),
                .stretch = if (comptime Ui.draws_transforms) self.stretchOf(space) else 1,
            } } });
        }

        fn exitTrack(parent: Level, element_id: u64, exit_candidate: ?u32, first_command: u32, attempted_before: u32, floating: bool, outer_space: if (Ui.draws_transforms) u32 else void) ExitTrack {
            return .{
                .candidate = exit_candidate orelse ExitTrack.no_candidate,
                .nearest_id = if (exit_candidate != null) element_id else parent.exit.nearest_id,
                .enclosing_id = parent.exit.nearest_id,
                .first_command = first_command,
                .attempted_before = attempted_before,
                .outer_clip = if (floating) null else parent.clip,
                .outer_space = if (Ui.draws_transforms) outer_space else no_space,
            };
        }

        /// Copies the commands the level's subtree pushed, inside the clip
        /// and transforms around it, into the store being written. A subtree
        /// that lost commands to `max_render_commands` is not kept, since
        /// its clips might not end.
        fn keepSnapshot(self: *Self, level: *const Level) void {
            const frame = self.frame;
            const track = &level.exit;
            const pushed = frame.command_count - track.first_command;
            if (pushed == 0 or self.attempted_commands - track.attempted_before != pushed) return;
            const element_id = frame.element_id[level.element];
            const store = self.ghosts.next();
            store.begin();
            const transforms = if (Ui.draws_transforms) self.keepTransformBegins(store, track.outer_space, level.z) else 0;
            if (track.outer_clip) |clip| store.append(.{ .bounds = self.snap(clip), .id = element_id, .z = level.z, .payload = .{ .clip_begin = self.snap(clip) } }, &.{});
            for (frame.render_commands[track.first_command..frame.command_count]) |command| store.append(command, frame.textDecorations());
            if (track.outer_clip) |clip| store.append(.{ .bounds = self.snap(clip), .id = element_id, .z = level.z, .payload = .clip_end }, &.{});
            if (Ui.draws_transforms) for (0..transforms) |_| store.append(.{ .bounds = self.snap(self.rectOf(level.element)), .id = element_id, .z = level.z, .payload = .transform_end }, &.{});
            self.ghost_commands_needed += pushed + 2 * (transforms + @as(u32, @intFromBool(track.outer_clip != null)));
            const kept = store.finish(.{
                .id = element_id,
                .enclosing_id = track.enclosing_id,
                .exit = Ui.exitListOf(frame).exits[track.candidate],
                .last_declared_on_screen = self.on_screen,
                .first_command = 0,
                .command_count = 0,
                .exited = false,
            });
            if (!kept) self.reportGhostOverflow(element_id);
        }

        /// Begins the transforms of `innermost` and every space around it in
        /// `store`, outermost first.
        fn keepTransformBegins(self: *Self, store: *Ui.ExitGhosts.Store, innermost: u32, z: i16) u32 {
            const spaces = &self.results.spaces;
            var count: u32 = 0;
            var space = innermost;
            while (space != no_space) : (space = spaces[space].parent) count += 1;
            var still_to_begin = count;
            while (still_to_begin != 0) : (still_to_begin -= 1) {
                var outermost_left = innermost;
                for (1..still_to_begin) |_| outermost_left = spaces[outermost_left].parent;
                const effect_index = self.space_effects[outermost_left];
                const element = self.frame.effect_elements[effect_index];
                store.append(.{ .bounds = self.snap(self.rectOf(element)), .id = self.frame.element_id[element], .z = z, .payload = .{ .transform_begin = self.frame.effects[effect_index].transform.? } }, &.{});
            }
            return count;
        }

        /// A ghost's text is copied into the frame, which a renderer may
        /// hold after the store it came from is written again.
        fn pushGhost(self: *Self, commands: []const Ui.RenderCommand, text_decorations: []const Ui.RenderCommand.TextDecoration, comptime fades: bool, opacity: f32) void {
            const frame = self.frame;
            for (commands) |command| {
                var drawn = command;
                if (comptime Ui.RenderCommand.draws_paths) if (drawn.payload == .path) continue;
                // Once its element is no longer declared, a stream may be destroyed.
                if (comptime Ui.has_streams) if (drawn.payload == .stream) continue;
                if (fades) exit_module.fadeCommand(Ui.RenderCommand, &drawn, opacity);
                if (Ui.has_text and drawn.payload == .text) {
                    const content = drawn.payload.text.content;
                    const needed = &frame.diagnostics.needed;
                    needed.set(.max_text_bytes, needed.get(.max_text_bytes) + @as(u32, @intCast(content.len)));
                    if (frame.text_bytes.len - frame.text_bytes_used < content.len) {
                        frame.diagnostics.exceeded.insert(.max_text_bytes);
                        if (frame.diagnostics.first_dropped_id == 0) frame.diagnostics.first_dropped_id = drawn.id;
                        continue;
                    }
                    const copy = frame.text_bytes[frame.text_bytes_used..][0..content.len];
                    @memcpy(copy, content);
                    frame.text_bytes_used += @intCast(content.len);
                    drawn.payload.text.content = copy;
                    var decoration = drawn.payload.text.decorationIn(text_decorations);
                    if (decoration.line != .none) {
                        if (fades) if (decoration.color) |*color| {
                            color.* = exit_module.faded(color.*, opacity);
                        };
                        drawn.payload.text.decoration = Ui.appendTextDecoration(frame, decoration);
                    }
                }
                self.ghostRun(drawn.z);
                self.push(drawn);
            }
        }

        fn reportGhostOverflow(self: *Self, element_id: u64) void {
            const diagnostics = &self.frame.diagnostics;
            diagnostics.exceeded.insert(.exit_ghost_commands);
            if (diagnostics.first_dropped_id == 0) diagnostics.first_dropped_id = element_id;
        }

        const TransformBegun = struct { clip: style.Rect, space: u32 };

        /// Begins the element's transform and enters its space, whose clip,
        /// for culling, is the box around `clip` in the space's own units.
        fn beginTransform(self: *Self, element: Ui.Index, bounds: style.Rect, transform: *const style.Transform, effect_index: u32, parent_space: u32, z: i16, clip: style.Rect) TransformBegun {
            self.push(.{ .bounds = self.snap(bounds), .id = self.frame.element_id[element], .z = z, .payload = .{ .transform_begin = transform.* } });
            const results = self.results;
            const space = results.space_count;
            results.space_count += 1;
            self.space_effects[space] = effect_index;
            const parent_from_window: style.Affine = if (parent_space == no_space) .identity else results.spaces[parent_space].from_window;
            const to_local = transform.affine(bounds).inverse() orelse {
                results.spaces[space] = .{ .from_window = .identity, .clip = .{}, .parent = parent_space };
                return .{ .clip = .{}, .space = space };
            };
            results.spaces[space] = .{ .from_window = to_local.after(parent_from_window), .clip = clip, .parent = parent_space };
            return .{ .clip = to_local.boundsOf(clip), .space = space };
        }

        /// A moved floating element lands outside the transforms between it and
        /// `open`, so it begins each again, outermost first.
        fn reopenTransforms(self: *Self, innermost: u32, open: u32, z: i16) u16 {
            const spaces = &self.results.spaces;
            var count: u16 = 0;
            var space = innermost;
            while (space != open) : (space = spaces[space].parent) count += 1;
            var still_to_begin = count;
            while (still_to_begin != 0) : (still_to_begin -= 1) {
                var outermost_left = innermost;
                for (1..still_to_begin) |_| outermost_left = spaces[outermost_left].parent;
                const effect_index = self.space_effects[outermost_left];
                const element = self.frame.effect_elements[effect_index];
                self.push(.{ .bounds = self.snap(self.rectOf(element)), .id = self.frame.element_id[element], .z = z, .payload = .{ .transform_begin = self.frame.effects[effect_index].transform.? } });
            }
            return count;
        }

        const Corners = struct {
            radius: style.CornerRadius,
            shape: Ui.RenderCommand.CornerShape,

            const square: Corners = .{ .radius = .zero, .shape = if (Ui.RenderCommand.carries_corner_shape) .round else {} };
        };

        fn decorationCornersIn(self: *Self, snapped: style.Rect, element: Ui.Index) Corners {
            const decoration = self.frame.decorationOf(element) orelse return .square;
            return self.cornersIn(snapped, self.cornerRadiusOf(element, decoration), decoration.corner_shape);
        }

        /// The declared radius, or the nested one `keepDrawnCorners` resolved.
        inline fn cornerRadiusOf(self: *const Self, element: Ui.Index, decoration: *const Ui.Decoration) style.CornerRadius {
            if (comptime !Ui.nests_corners) return decoration.corner_radius;
            return self.drawn_corner_radii[element];
        }

        /// Relies on pre-order emission: ancestors' corners are kept before
        /// descendants read them, and a part that encloses its children
        /// reads theirs ahead.
        fn keepDrawnCorners(self: *Self, element: Ui.Index, bounds: style.Rect, decoration: *const Ui.Decoration) void {
            const declared = if (decoration.nestedCornersOf()) |nested| switch (nested.lead) {
                .parent => self.nestedCornerRadius(element, bounds, nested, decoration.corner_shape),
                .children => self.enclosingCornerRadius(element, bounds, decoration),
            } else decoration.corner_radius;
            self.drawn_corner_radii[element] = decoration.corner_shape.radiusIn(declared, self.snapElement(element, bounds));
        }

        const ShapedCorners = struct { radius: style.CornerRadius, shape: style.CornerShape };

        /// A child's corners before it is drawn, and the shape they are drawn
        /// in. One that follows its parent counts as its `minimum`, which is
        /// what following its enclosing parent gives it back.
        fn cornersAhead(self: *const Self, child: Ui.Index, decoration: *const Ui.Decoration) ShapedCorners {
            const bounds = self.rectOf(child);
            const declared = if (decoration.nestedCornersOf()) |nested| switch (nested.lead) {
                .parent => style.CornerRadius.all(nested.minimum),
                .children => self.enclosingCornerRadius(child, bounds, decoration),
            } else decoration.corner_radius;
            const snapped = self.snapElement(child, bounds);
            const fitted = decoration.corner_shape.radiusIn(declared, snapped);
            return .{ .radius = fitted, .shape = decoration.corner_shape.drawnAt(fitted, snapped) };
        }

        const Lead = struct { radius: f32, shape: style.CornerShape, gap: f32, through: Ui.Index };
        const corner_tolerance = 0.5;

        /// Each corner around the child that leads it plus the gap, or the
        /// declared radius where none does; then held clear of every other
        /// child. A square corner stays square.
        fn enclosingCornerRadius(self: *const Self, element: Ui.Index, bounds: style.Rect, decoration: *const Ui.Decoration) style.CornerRadius {
            const frame = self.frame;
            const shape = decoration.corner_shape;
            var radii = cornerRadii(decoration.corner_radius);
            var leading_children: [4]Ui.Index = @splat(Ui.none_index);
            for (&radii, &leading_children, 0..) |*radius, *leading_child, corner| {
                if (radius.* == 0) continue;
                const lead = self.leadAt(element, bounds, corner) orelse continue;
                radius.* = shape.radiusAround(lead.shape, lead.radius, lead.gap);
                leading_child.* = lead.through;
            }
            var children = frame.children(element);
            while (children.next()) |child| {
                if (!laidInside(frame, child)) continue;
                const insets = cornerInsets(bounds, self.rectOf(child));
                for (&radii, leading_children, insets) |*radius, leading_child, inset| {
                    if (child == leading_child) continue;
                    const across, const down = inset;
                    if (across < -corner_tolerance or down < -corner_tolerance or across >= radius.* or down >= radius.*) continue;
                    radius.* = @min(radius.*, shape.radiusClearing(across, down));
                }
            }
            return .{ .top_left = radii[0], .top_right = radii[1], .bottom_left = radii[2], .bottom_right = radii[3] };
        }

        /// The decorated child nearest `corner` when it lies against the
        /// padding there, looking through undecorated children; null for
        /// text, an icon, a square corner or no child near.
        fn leadAt(self: *const Self, element: Ui.Index, bounds: style.Rect, corner: usize) ?Lead {
            const frame = self.frame;
            var container = element;
            var reach = largestSide(frame.layoutOf(element).padding);
            var through: Ui.Index = Ui.none_index;
            for (0..frame.element_count) |_| {
                var nearest: Ui.Index = Ui.none_index;
                var nearest_gap = std.math.inf(f32);
                var children = frame.children(container);
                while (children.next()) |child| {
                    if (!laidInside(frame, child)) continue;
                    const across, const down = cornerInsets(bounds, self.rectOf(child))[corner];
                    if (across < -corner_tolerance or down < -corner_tolerance) continue;
                    const gap = @max(across, down);
                    if (gap < nearest_gap) {
                        nearest = child;
                        nearest_gap = gap;
                    }
                }
                if (nearest == Ui.none_index or nearest_gap > reach + corner_tolerance) return null;
                if (through == Ui.none_index) through = nearest;
                if (frame.decorationOf(nearest)) |decoration| {
                    const ahead = self.cornersAhead(nearest, decoration);
                    const radius = cornerRadii(ahead.radius)[corner];
                    return if (radius > 0) .{ .radius = radius, .shape = ahead.shape, .gap = @max(nearest_gap, 0), .through = through } else null;
                }
                if (frame.subtree_end[nearest] == nearest + 1) return null;
                container = nearest;
                reach = nearest_gap + largestSide(frame.layoutOf(nearest).padding);
            }
            return null;
        }

        fn laidInside(frame: *const Ui.Frame, child: Ui.Index) bool {
            return !frame.flags[child].floating and frame.size[child][0] > 0 and frame.size[child][1] > 0;
        }

        fn largestSide(padding: style.Edges) f32 {
            return @max(@max(padding.left, padding.right), @max(padding.top, padding.bottom));
        }

        /// In the order of `CornerRadius`'s fields.
        fn cornerRadii(radius: style.CornerRadius) [4]f32 {
            return .{ radius.top_left, radius.top_right, radius.bottom_left, radius.bottom_right };
        }

        /// How far `inner` lies in from each corner of `outer`, across and
        /// down, in the order of `CornerRadius`'s fields.
        fn cornerInsets(outer: style.Rect, inner: style.Rect) [4][2]f32 {
            const left = inner.x - outer.x;
            const top = inner.y - outer.y;
            const right = (outer.x + outer.width) - (inner.x + inner.width);
            const bottom = (outer.y + outer.height) - (inner.y + inner.height);
            return .{ .{ left, top }, .{ right, top }, .{ left, bottom }, .{ right, bottom } };
        }

        fn nestedCornerRadius(self: *const Self, element: Ui.Index, bounds: style.Rect, nested: style.NestedCorners, shape: style.CornerShape) style.CornerRadius {
            const frame = self.frame;
            var ancestor = frame.parent[element];
            while (ancestor != Ui.root_index and frame.decorationOf(ancestor) == null) ancestor = frame.parent[ancestor];
            if (ancestor == Ui.root_index) return .all(nested.minimum);
            const outer = self.rectOf(ancestor);
            const outer_radius = self.drawn_corner_radii[ancestor];
            const outer_shape = frame.decorationOf(ancestor).?.corner_shape.drawnAt(outer_radius, self.snapElement(ancestor, outer));
            const left = bounds.x - outer.x;
            const top = bounds.y - outer.y;
            const right = (outer.x + outer.width) - (bounds.x + bounds.width);
            const bottom = (outer.y + outer.height) - (bounds.y + bounds.height);
            return .{
                .top_left = concentricRadius(shape, outer_shape, outer_radius.top_left, @max(left, top), nested.minimum),
                .top_right = concentricRadius(shape, outer_shape, outer_radius.top_right, @max(right, top), nested.minimum),
                .bottom_left = concentricRadius(shape, outer_shape, outer_radius.bottom_left, @max(left, bottom), nested.minimum),
                .bottom_right = concentricRadius(shape, outer_shape, outer_radius.bottom_right, @max(right, bottom), nested.minimum),
            };
        }

        fn concentricRadius(shape: style.CornerShape, outer_shape: style.CornerShape, outer_radius: f32, inset: f32, minimum: f32) f32 {
            const inside_inset = @max(inset, 0);
            if (inside_inset > outer_radius) return minimum;
            return @max(shape.radiusWithin(outer_shape, outer_radius, inside_inset), minimum);
        }

        /// Each radius as `CornerShape.radiusIn` fits it to `snapped`, and the
        /// shape round when every rounded corner reaches half its shorter
        /// side, or when the renderer does not draw it, which is reported.
        /// Square corners have no shape to draw or lower.
        inline fn cornersIn(self: *Self, snapped: style.Rect, radius: style.CornerRadius, shape: style.CornerShape) Corners {
            if (isSquare(radius)) return .square;
            const fitted = shape.radiusIn(radius, snapped);
            return .{ .radius = fitted, .shape = self.drawnShape(shape.drawnAt(fitted, snapped)) };
        }

        /// A ring's corners keep the shape its element is drawn in, even
        /// where a ring that grows faster than its gap is held to half its
        /// side, so it never turns round around a part that is not.
        inline fn ringCornersIn(self: *Self, snapped: style.Rect, radius: style.CornerRadius, element_shape: style.CornerShape) Corners {
            if (isSquare(radius)) return .square;
            return .{ .radius = radius.clampedTo(snapped), .shape = self.drawnShape(element_shape) };
        }

        /// By their bits, which tests all four in one instruction.
        inline fn isSquare(radius: style.CornerRadius) bool {
            const radii: @Vector(4, u32) = @bitCast(@Vector(4, f32){ radius.top_left, radius.top_right, radius.bottom_left, radius.bottom_right });
            return @reduce(.Or, radii) == 0;
        }

        inline fn drawnShape(self: *Self, shape: style.CornerShape) Ui.RenderCommand.CornerShape {
            const drawn = comptime Ui.RenderCommand.corner_shapes;
            const carries = comptime Ui.RenderCommand.carries_corner_shape;
            if (comptime drawn.eql(.initFull())) return shape;
            if (drawn.contains(shape)) return if (carries) shape else {};
            self.frame.diagnostics.lowered_corner_shapes.insert(shape);
            return if (carries) .round else {};
        }

        /// Culled by what it paints rather than by the element's box, so the
        /// shadow of an element just outside the clip still shows inside it.
        fn emitShadow(self: *Self, element: Ui.Index, bounds: style.Rect, clip: style.Rect, z: i16, shadow: *const Ui.Shadow) void {
            if (comptime !Ui.RenderCommand.commands.contains(.shadow)) {
                self.frame.diagnostics.lowered.insert(.shadow);
                return;
            }
            if (shadow.paintedBounds(bounds).intersect(clip).isEmpty()) return;
            const snapped = self.snapElement(element, bounds);
            const corners = self.decorationCornersIn(snapped, element);
            self.push(.{ .bounds = snapped, .id = self.frame.element_id[element], .z = z, .payload = .{ .shadow = .{
                .color = self.commandColor(shadow.color),
                .offset = .{ self.wholeSteps(shadow.offset[0], x), self.wholeSteps(shadow.offset[1], y) },
                .blur = shadow.blur,
                .spread = self.wholeSteps(shadow.spread, x),
                .corner_radius = corners.radius,
                .corner_shape = corners.shape,
            } } });
        }

        /// Fill before stroke, each culled by its own bounds. Lowered to
        /// rectangles when the renderer draws no paths.
        fn emitPaths(self: *Self, element: Ui.Index, element_id: u64, first_path: u32, bounds: style.Rect, clip: style.Rect, z: i16, space: if (Ui.draws_transforms) u32 else void) void {
            if (comptime !Ui.RenderCommand.draws_paths) self.frame.diagnostics.lowered.insert(.path);
            const list = Ui.pathListOf(self.frame);
            const origin = self.contentOrigin(element, bounds);
            const tolerance = self.pathTolerance(space);
            var path_index = first_path;
            while (path_index != Ui.no_path) : (path_index = list.records[path_index].next) {
                const record = &list.records[path_index];
                const box = finiteBox(list.points[record.first_point..][0..record.point_count]) orelse continue;
                const placed: style.Rect = .{ .x = origin[x] + box.x, .y = origin[y] + box.y, .width = box.width, .height = box.height };
                if (comptime !Ui.RenderCommand.draws_paths) {
                    self.lowerPath(element_id, list, record, origin, tolerance, placed, clip, z);
                    continue;
                }
                if (record.fill_paint != Ui.no_paint) self.emitPathPaint(element_id, record, record.fill_paint, origin, tolerance, placed, clip, z);
                if (record.stroke_paint != Ui.no_paint) {
                    const reach = strokeReach(list, record, list.paints[record.stroke_paint].stroke);
                    self.emitPathPaint(element_id, record, record.stroke_paint, origin, tolerance, grownByReach(placed, reach), clip, z);
                }
            }
        }

        fn grownByReach(rect: style.Rect, reach: f32) style.Rect {
            return .{ .x = rect.x - reach, .y = rect.y - reach, .width = rect.width + 2 * reach, .height = rect.height + 2 * reach };
        }

        fn flatteningOf(list: anytype, record: *const Ui.PathRecord, options: paths.FlatteningOptions) paths.Flattening {
            return .init(
                list.points[record.first_point..][0..record.point_count],
                list.verbs[record.first_verb..][0..record.verb_count],
                list.weights[record.first_weight..][0..weightCount(list.verbs[record.first_verb..][0..record.verb_count])],
                options,
            );
        }

        fn weightCount(verbs: []const paths.PathVerb) u32 {
            var count: u32 = 0;
            for (verbs) |verb| count += switch (verb) {
                .conic => 1,
                .rational_cubic => 2,
                else => 0,
            };
            return count;
        }

        fn flatteningOptions(self: *const Self, origin: [2]f32, tolerance: f32) paths.FlatteningOptions {
            return .{ .origin = origin, .tolerance = tolerance, .pixels_per_unit = @max(self.steps_per_unit[x], self.steps_per_unit[y]) };
        }

        /// Keeps the element's paths that declare a stroke hit for the next
        /// frame's input, and makes its region hit along them alone.
        fn keepStrokeHits(self: *Self, element: Ui.Index, first_path: u32, bounds: style.Rect, clip: style.Rect, region: u32, space: if (Ui.draws_transforms) u32 else void) void {
            const list = Ui.pathListOf(self.frame);
            const kept = &self.results.stroke_hits;
            var first: u32 = interaction.no_stroke_hit;
            var last: u32 = interaction.no_stroke_hit;
            var declares_stroke_hit = false;
            const origin = self.contentOrigin(element, bounds);
            const options = self.flatteningOptions(origin, self.pathTolerance(space));
            var path_index = first_path;
            while (path_index != Ui.no_path) : (path_index = list.records[path_index].next) {
                const record = &list.records[path_index];
                const reach = switch (record.hit) {
                    .box => continue,
                    .stroke => |declared_reach| declared_reach,
                };
                declares_stroke_hit = true;
                if (!(reach >= 0) or !std.math.isFinite(reach)) continue;
                const box = finiteBox(list.points[record.first_point..][0..record.point_count]) orelse continue;
                const placed: style.Rect = .{ .x = origin[x] + box.x, .y = origin[y] + box.y, .width = box.width, .height = box.height };
                const reachable = grownByReach(placed, reach).intersect(clip);
                if (reachable.isEmpty()) continue;
                const flattening = flatteningOf(list, record, options);
                const index = kept.keep(flattening.points, flattening.verbs, flattening.weights, .{
                    .reachable = reachable,
                    .clip = clip,
                    .reach = reach,
                    .flattening = flattening.options,
                    .first_point = 0,
                    .point_count = 0,
                    .first_verb = 0,
                    .verb_count = 0,
                    .first_weight = 0,
                    .weight_count = 0,
                    .next = interaction.no_stroke_hit,
                }) orelse continue;
                if (last == interaction.no_stroke_hit) first = index else kept.paths[last].next = index;
                last = index;
            }
            if (declares_stroke_hit) self.results.regions[region].stroke_hits = first;
        }

        /// A path as rectangles, for a renderer that does not draw paths:
        /// its fill a rectangle one device step tall for each run of a row
        /// inside it, its stroke dots along each piece. Left out whole when
        /// they do not all fit.
        fn lowerPath(self: *Self, element_id: u64, list: anytype, record: *const Ui.PathRecord, origin: [2]f32, tolerance: f32, placed: style.Rect, clip: style.Rect, z: i16) void {
            const frame = self.frame;
            const first_command = frame.command_count;
            const attempted_before = self.attempted_commands;
            const lowering: Lowering = .{ .emitter = self, .id = element_id, .z = z, .clip = clip };
            var options = self.flatteningOptions(origin, tolerance);
            if (record.fill_paint != Ui.no_paint) {
                const fill = list.paints[record.fill_paint].fill;
                options.closes_subpaths = true;
                lowering.fill(flatteningOf(list, record, options), fill.rule, fill.color, placed);
            }
            if (record.stroke_paint != Ui.no_paint) {
                const stroke = list.paints[record.stroke_paint].stroke;
                const reach = strokeReach(list, record, stroke);
                options.closes_subpaths = false;
                if (!grownByReach(placed, reach).intersect(clip).isEmpty()) lowering.stroke(flatteningOf(list, record, options), stroke, .{
                    .widths = if (stroke.trail == .widths or stroke.trail == .widths_and_colors) list.widths[record.first_point..][0..record.point_count] else &.{},
                    .colors = if (stroke.trail == .colors or stroke.trail == .widths_and_colors) list.colors[record.first_point..][0..record.point_count] else &.{},
                });
            }
            if (self.attempted_commands - attempted_before != frame.command_count - first_command) frame.command_count = first_command;
        }

        const Trail = struct {
            widths: []const f32,
            colors: []const Ui.CommandColor,
        };

        const Lowering = struct {
            emitter: *Self,
            id: u64,
            z: i16,
            clip: style.Rect,

            fn fill(self: Lowering, flattening: paths.Flattening, rule: paths.FillRule, color: Ui.CommandColor, placed: style.Rect) void {
                const top = @max(placed.y, self.clip.y);
                const bottom = @min(placed.y + placed.height, self.clip.y + self.clip.height);
                if (!(bottom > top)) return;
                const steps_per_unit = self.emitter.steps_per_unit[y];
                const units_per_step = self.emitter.units_per_step[y];
                var row = @floor(top * steps_per_unit);
                const end_row = @ceil(bottom * steps_per_unit);
                while (row < end_row) : (row += 1) self.fillRow(flattening, rule, color, row * units_per_step, units_per_step);
            }

            /// Takes the row's crossings in order of x, each found by a walk
            /// of the whole outline, so lowering needs no memory of its own.
            fn fillRow(self: Lowering, flattening: paths.Flattening, rule: paths.FillRule, color: Ui.CommandColor, row_top: f32, row_height: f32) void {
                const middle = row_top + row_height * 0.5;
                var winding: i32 = 0;
                var run_start: f32 = 0;
                var previous: ?Crossing = null;
                while (nextCrossing(flattening, middle, previous)) |crossing| {
                    const was_inside = isInside(winding, rule);
                    winding += crossing.direction;
                    const is_inside = isInside(winding, rule);
                    if (!was_inside and is_inside) run_start = crossing.x;
                    if (was_inside and !is_inside) self.push(.{ .x = run_start, .y = row_top, .width = crossing.x - run_start, .height = row_height }, color, .zero);
                    previous = crossing;
                }
            }

            fn isInside(winding: i32, rule: paths.FillRule) bool {
                return switch (rule) {
                    .non_zero => winding != 0,
                    .even_odd => @mod(winding, 2) != 0,
                };
            }

            const Crossing = struct {
                x: f32,
                /// Which piece of the outline, so crossings at the same x
                /// are each taken once.
                piece: u32,
                direction: i32,

                fn isAfter(self: Crossing, other: Crossing) bool {
                    return self.x > other.x or (self.x == other.x and self.piece > other.piece);
                }
            };

            /// The first crossing of the line `y = middle` after `previous`,
            /// each piece counted from its lower end up to but not including
            /// its upper one.
            fn nextCrossing(template: paths.Flattening, middle: f32, previous: ?Crossing) ?Crossing {
                var flattening = template;
                var from: [2]f32 = undefined;
                var piece: u32 = 0;
                var best: ?Crossing = null;
                while (flattening.next()) |step| switch (step) {
                    .start => |start| from = start.point,
                    .line => |line| {
                        const to = line.point;
                        const direction: i32 = if (from[y] <= middle and to[y] > middle) 1 else if (to[y] <= middle and from[y] > middle) -1 else 0;
                        if (direction != 0) {
                            const crossing: Crossing = .{ .x = from[x] + (middle - from[y]) * (to[x] - from[x]) / (to[y] - from[y]), .piece = piece, .direction = direction };
                            const follows = if (previous) |earlier| crossing.isAfter(earlier) else true;
                            if (follows and (best == null or best.?.isAfter(crossing))) best = crossing;
                        }
                        from = to;
                        piece += 1;
                    },
                    .end => {},
                };
                return best;
            }

            fn stroke(self: Lowering, template: paths.Flattening, paint: Ui.PathPaint.Stroke, trail: Trail) void {
                var flattening = template;
                var walk: StrokeWalk = .{ .lowering = self, .paint = paint, .trail = trail, .dashes = .of(paint.dashes, paint.dash_offset) };
                var previous: paths.FlatPoint = undefined;
                var pending: ?[2]paths.FlatPoint = null;
                while (flattening.next()) |step| switch (step) {
                    .start => |start| {
                        previous = start;
                        pending = null;
                        walk.along = 0;
                    },
                    .line => |line| {
                        if (pending) |piece| walk.piece(piece, false);
                        pending = .{ previous, line };
                        previous = line;
                    },
                    .end => {
                        if (pending) |piece| walk.piece(piece, true) else if (paint.cap == .round) walk.dot(previous.point, walk.widthAt(previous), walk.colorAt(previous));
                        pending = null;
                    },
                };
            }

            fn push(self: Lowering, rect: style.Rect, color: Ui.CommandColor, corner_radius: style.CornerRadius) void {
                const snapped = self.emitter.snap(rect);
                if (!(snapped.width > 0) or !(snapped.height > 0) or snapped.intersect(self.clip).isEmpty()) return;
                self.emitter.push(.{ .bounds = snapped, .id = self.id, .z = self.z, .payload = .{ .rectangle = .{ .color = color, .corner_radius = corner_radius } } });
            }
        };

        /// Dots along a stroke: discs as wide as the stroke there, at least one
        /// device step, each half its own size past the last.
        const StrokeWalk = struct {
            lowering: Lowering,
            paint: Ui.PathPaint.Stroke,
            trail: Trail,
            dashes: ?DashPattern,
            /// From the subpath's start to the piece being walked.
            along: f32 = 0,

            fn piece(self: *StrokeWalk, ends: [2]paths.FlatPoint, includes_end: bool) void {
                const from = ends[0].point;
                const to = ends[1].point;
                const length = @sqrt((to[x] - from[x]) * (to[x] - from[x]) + (to[y] - from[y]) * (to[y] - from[y]));
                defer self.along += length;
                const emitter = self.lowering.emitter;
                const widest_reach = @max(self.widest(), @max(emitter.units_per_step[x], emitter.units_per_step[y])) * 0.5;
                const inside = parameterRangeInside(from, to, grownByReach(self.lowering.clip, widest_reach)) orelse return;
                var distance = inside[0] * length;
                const last_distance = inside[1] * length;
                while (distance < last_distance) {
                    const size = self.dotAt(ends, distance / length, self.along + distance);
                    distance += size * 0.5;
                }
                if (includes_end and inside[1] == 1) _ = self.dotAt(ends, 1, self.along + length);
            }

            /// Draws the dot at `amount` of the way along the piece, if its
            /// dash is on there, and returns its size.
            fn dotAt(self: *StrokeWalk, ends: [2]paths.FlatPoint, amount: f32, along: f32) f32 {
                const from = ends[0].point;
                const to = ends[1].point;
                const width = std.math.lerp(self.widthAt(ends[0]), self.widthAt(ends[1]), amount);
                const size = self.sizeOf(width);
                const on = if (self.dashes) |dashes| dashes.isOn(along) else true;
                if (on) {
                    const color = if (self.trail.colors.len == 0) self.paint.color else self.colorAt(ends[0]).mixOklab(self.colorAt(ends[1]), amount);
                    self.dotOfSize(.{ std.math.lerp(from[x], to[x], amount), std.math.lerp(from[y], to[y], amount) }, size, color);
                }
                return size;
            }

            fn dot(self: *StrokeWalk, centre: [2]f32, width: f32, color: Ui.CommandColor) void {
                self.dotOfSize(centre, self.sizeOf(width), color);
            }

            fn dotOfSize(self: *StrokeWalk, centre: [2]f32, size: f32, color: Ui.CommandColor) void {
                self.lowering.push(.{ .x = centre[x] - size * 0.5, .y = centre[y] - size * 0.5, .width = size, .height = size }, color, .all(size * 0.5));
            }

            fn sizeOf(self: *const StrokeWalk, width: f32) f32 {
                const emitter = self.lowering.emitter;
                return @max(width, @max(emitter.units_per_step[x], emitter.units_per_step[y]));
            }

            /// A width that is not finite or below 0 is 0; a point the trail
            /// has no width for, as the start of a subpath opened at the
            /// origin by a path with no points, takes the stroke's.
            fn widthAt(self: *const StrokeWalk, point: paths.FlatPoint) f32 {
                const widths = self.trail.widths;
                const width = if (widths.len == 0 or point.to >= widths.len)
                    self.paint.width
                else
                    std.math.lerp(widths[point.from], widths[point.to], point.amount);
                return if (width >= 0 and std.math.isFinite(width)) width else 0;
            }

            fn colorAt(self: *const StrokeWalk, point: paths.FlatPoint) Ui.CommandColor {
                const colors = self.trail.colors;
                if (colors.len == 0 or point.to >= colors.len) return self.paint.color;
                return colors[point.from].mixOklab(colors[point.to], point.amount);
            }

            fn widest(self: *const StrokeWalk) f32 {
                if (self.trail.widths.len == 0) return self.sizeOf(self.paint.width);
                var widest_width: f32 = 0;
                for (self.trail.widths) |width| if (width > widest_width and std.math.isFinite(width)) {
                    widest_width = width;
                };
                return widest_width;
            }
        };

        /// The fractions of the piece from `from` to `to` between which it
        /// lies inside `rect`, or null when it misses it.
        fn parameterRangeInside(from: [2]f32, to: [2]f32, rect: style.Rect) ?[2]f32 {
            var first_fraction: f32 = 0;
            var last_fraction: f32 = 1;
            const low: [2]f32 = .{ rect.x, rect.y };
            const high: [2]f32 = .{ rect.x + rect.width, rect.y + rect.height };
            for (0..2) |axis| {
                const change = to[axis] - from[axis];
                if (change == 0) {
                    if (from[axis] < low[axis] or from[axis] > high[axis]) return null;
                    continue;
                }
                const at_low = (low[axis] - from[axis]) / change;
                const at_high = (high[axis] - from[axis]) / change;
                first_fraction = @max(first_fraction, @min(at_low, at_high));
                last_fraction = @min(last_fraction, @max(at_low, at_high));
            }
            return if (first_fraction <= last_fraction) .{ first_fraction, last_fraction } else null;
        }

        fn emitPathPaint(self: *Self, element_id: u64, record: *const Ui.PathRecord, paint: u32, origin: [2]f32, tolerance: f32, bounds: style.Rect, clip: style.Rect, z: i16) void {
            if (bounds.intersect(clip).isEmpty()) return;
            self.push(.{ .bounds = bounds, .id = element_id, .z = z, .payload = .{ .path = .{
                .origin = origin,
                .tolerance = tolerance,
                .first_point = record.first_point,
                .point_count = record.point_count,
                .first_verb = record.first_verb,
                .verb_count = record.verb_count,
                .first_weight = record.first_weight,
                .paint = paint,
            } } });
        }

        /// The element's content box's top left, snapped: where its paths'
        /// points are measured from.
        fn contentOrigin(self: *const Self, element: Ui.Index, bounds: style.Rect) [2]f32 {
            const padding = self.frame.layoutOf(element).padding;
            const left_inset = if (self.frame.flags[element].mirrored) padding.right else padding.left;
            const snapped = self.snap(.{ .x = bounds.x + left_inset, .y = bounds.y + padding.top });
            return .{ snapped.x, snapped.y };
        }

        /// A quarter of a device pixel in the element's own units, through
        /// the transforms around it.
        fn pathTolerance(self: *const Self, space: if (Ui.draws_transforms) u32 else void) f32 {
            const steps_per_unit = @max(self.steps_per_unit[x], self.steps_per_unit[y]);
            const transform_stretch: f32 = if (comptime Ui.draws_transforms) self.stretchOf(space) else 1;
            return 0.25 / (steps_per_unit * transform_stretch);
        }

        fn stretchOf(self: *const Self, space: u32) f32 {
            if (space == no_space) return 1;
            return self.results.spaces[space].stretch();
        }

        /// The box of the finite points, controls included; null when none
        /// is.
        fn finiteBox(points: []const [2]f32) ?style.Rect {
            var low: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
            var high: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
            for (points) |point| {
                if (!std.math.isFinite(point[x]) or !std.math.isFinite(point[y])) continue;
                low = .{ @min(low[x], point[x]), @min(low[y], point[y]) };
                high = .{ @max(high[x], point[x]), @max(high[y], point[y]) };
            }
            if (low[x] > high[x]) return null;
            return .{ .x = low[x], .y = low[y], .width = high[x] - low[x], .height = high[y] - low[y] };
        }

        /// How far past its points a stroke may paint: half its widest width
        /// times √2, or times `mitre_limit` for mitre joins without a trail.
        fn strokeReach(list: anytype, record: *const Ui.PathRecord, stroke: Ui.PathPaint.Stroke) f32 {
            var width = stroke.width;
            if (stroke.trail == .widths or stroke.trail == .widths_and_colors) {
                width = 0;
                for (list.widths[record.first_point..][0..record.point_count]) |point_width| width = @max(width, point_width);
            }
            if (!(width > 0) or !std.math.isFinite(width)) return 0;
            const corner = if (stroke.join == .mitre and stroke.trail == .none) @max(std.math.sqrt2, stroke.mitre_limit) else std.math.sqrt2;
            return width / 2 * corner;
        }

        fn emitGradient(self: *Self, element: Ui.Index, bounds: style.Rect, z: i16, gradient: *const Ui.Gradient) void {
            const element_id = self.frame.element_id[element];
            const snapped = self.snapElement(element, bounds);
            const corners = self.decorationCornersIn(snapped, element);
            if (comptime !Ui.RenderCommand.commands.contains(.gradient)) {
                self.frame.diagnostics.lowered.insert(.gradient);
                self.push(.{ .bounds = snapped, .id = element_id, .z = z, .payload = .{ .rectangle = .{
                    .color = self.commandColor(gradient.meanColor()),
                    .corner_radius = corners.radius,
                    .corner_shape = corners.shape,
                } } });
                return;
            }
            self.push(.{ .bounds = snapped, .id = element_id, .z = z, .payload = .{ .gradient = .{
                .from = self.commandColor(gradient.from),
                .to = self.commandColor(gradient.to),
                .angle = gradient.angle,
                .corner_radius = corners.radius,
                .corner_shape = corners.shape,
            } } });
        }

        inline fn emitBackground(self: *Self, element: Ui.Index, element_id: u64, bounds: style.Rect, z: i16, decoration: *const Ui.Decoration) void {
            if (decoration.materialOf()) |material| {
                if (comptime Ui.RenderCommand.commands.contains(.material)) {
                    const snapped = self.snapElement(element, bounds);
                    const corners = self.cornersIn(snapped, self.cornerRadiusOf(element, decoration), decoration.corner_shape);
                    self.push(.{ .bounds = snapped, .id = element_id, .z = z, .payload = .{ .material = .{
                        .handle = material,
                        .fallback = self.commandColor(decoration.background orelse .transparent),
                        .corner_radius = corners.radius,
                        .corner_shape = corners.shape,
                    } } });
                    return;
                }
                self.frame.diagnostics.lowered.insert(.material);
            }
            if (decoration.background) |color| {
                const snapped = self.snapElement(element, bounds);
                const corners = self.cornersIn(snapped, self.cornerRadiusOf(element, decoration), decoration.corner_shape);
                self.push(.{ .bounds = snapped, .id = element_id, .z = z, .payload = .{ .rectangle = .{
                    .color = self.commandColor(color),
                    .corner_radius = corners.radius,
                    .corner_shape = corners.shape,
                } } });
            }
        }

        fn emitBackdropBlur(self: *Self, element: Ui.Index, bounds: style.Rect, z: i16, blur: *const Ui.BackdropBlur) void {
            const element_id = self.frame.element_id[element];
            const snapped = self.snapElement(element, bounds);
            const corners = self.decorationCornersIn(snapped, element);
            if (comptime !Ui.RenderCommand.commands.contains(.backdrop_blur)) {
                self.frame.diagnostics.lowered.insert(.backdrop_blur);
                self.push(.{ .bounds = snapped, .id = element_id, .z = z, .payload = .{ .rectangle = .{
                    .color = self.commandColor(blur.tint),
                    .corner_radius = corners.radius,
                    .corner_shape = corners.shape,
                } } });
                return;
            }
            self.push(.{ .bounds = snapped, .id = element_id, .z = z, .payload = .{ .backdrop_blur = .{
                .radius = blur.radius,
                .tint = self.commandColor(blur.tint),
                .corner_radius = corners.radius,
                .corner_shape = corners.shape,
            } } });
        }

        const Layer = struct {
            clip: style.Rect,
            /// Its sort key in the root's context.
            z: i16,
            reopened: if (Ui.draws_transforms) u16 else void = if (Ui.draws_transforms) 0 else {},
        };

        inline fn startContext(self: *Self, element: Ui.Index, parent: Level, window: style.Rect) Layer {
            if (self.frame.flags[element].floating) return self.floatingLayer(element, parent, window);
            self.openContext(element, self.frame.command_count, no_block, parent.space);
            return .{ .clip = parent.clip, .z = parent.z };
        }

        /// Clipped to its target, it pushes that clip merged with its own box
        /// first.
        inline fn floatingLayer(self: *Self, floating: Ui.Index, parent: Level, window: style.Rect) Layer {
            const frame = self.frame;
            const first_command = frame.command_count;
            const config = frame.floatingOf(floating);
            const escapes = config.stack == .frame and self.context_depth != 0;
            const moves = config.z != 0 or escapes;
            const in_root = escapes or self.context_depth == 0;
            const own_block = if (moves) self.addBlock(config.z, escapes, in_root) else no_block;
            const scope_space = if (Ui.draws_transforms) (if (in_root) no_space else self.contexts[self.context_depth].base_space) else {};
            var layer: Layer = .{ .clip = window, .z = if (in_root) config.z else parent.z };
            self.openContext(floating, first_command, own_block, if (moves) scope_space else parent.space);
            var viewport = window;
            if (comptime Ui.draws_transforms) if (parent.space != no_space) {
                if (moves) layer.reopened = self.reopenTransforms(parent.space, scope_space, layer.z);
                viewport = self.results.spaces[parent.space].from_window.boundsOf(window);
                layer.clip = viewport;
            };
            if (config.clip == .none) return layer;
            const target_clip = self.floatingTargetClip(floating, parent.clip, viewport);
            layer.clip = target_clip.intersect(clipBox(frame.flags[floating], self.rectOf(floating), target_clip));
            self.push(.{ .bounds = self.snap(layer.clip), .id = frame.element_id[floating], .z = layer.z, .payload = .{ .clip_begin = self.snap(layer.clip) } });
            return layer;
        }

        /// `paint` is where the element's own commands end. Sorting moves it
        /// with them.
        inline fn addRegion(self: *Self, element: Ui.Index, visible: style.Rect, level: *const Level, parent_region: u32) u32 {
            const frame = self.frame;
            const flags = frame.flags[element];
            const index = self.results.region_count;
            self.results.regions[index] = .{
                .hash = frame.element_id[element],
                .bounds = visible,
                .space = level.space,
                .z = level.z,
                .paint = frame.command_count,
                .parent = parent_region,
                .flags = .{
                    .interactive = flags.interactive or flags.disabled,
                    .focusable = flags.focusable,
                    .disabled = flags.disabled,
                    .scroll_x = flags.scroll_x,
                    .scroll_y = flags.scroll_y,
                    .scroll_x_reversed = flags.scroll_x and flags.reversed,
                },
                .gestures = if (!Ui.features.gestures) {} else if (flags.interactive or flags.scroll_x or flags.scroll_y) frame.gestures[element] else .{},
                // `content_size` is only computed for elements with children.
                .max_scroll = if (frame.child_counts[element].all == 0) .{ 0, 0 } else .{
                    style.larger(0, frame.content_size[element][0] - frame.size[element][0]),
                    style.larger(0, frame.content_size[element][1] - frame.size[element][1]),
                },
                .stroke_hits = if (Ui.has_paths) interaction.hit_across_bounds else {},
            };
            self.results.region_count += 1;
            if (flags.grows_hit) @call(.never_inline, growToHitSize, .{ self, index, element, level.outer_clip });
            return index;
        }

        fn growToHitSize(self: *Self, index: u32, element: Ui.Index, clip: style.Rect) void {
            const box = self.rectOf(element);
            const grown = box.grownTo(self.frame.hit_sizes[element]);
            if (grown.width == box.width and grown.height == box.height) return;
            const region = &self.results.regions[index];
            region.bounds = grown.intersect(clip);
            region.flags.grown = true;
            self.results.grown_boxes[index] = box;
        }

        inline fn emitText(self: *Self, element: Ui.Index, element_id: u64, level: Level) void {
            const frame = self.frame;
            const record = frame.texts[frame.content_index[element]];
            const line_height = record.metrics.line_height;
            const alignment = record.style.alignment.fraction();
            const decoration = if (frame.flags[element].decorated_text) Ui.textDecorationIndexOf(frame, element) else Ui.RenderCommand.undecorated;
            for (frame.lines[record.first_line..][0..record.line_count], 0..) |line, line_number| {
                const free = frame.size[element][0] - line.width;
                const line_bounds: style.Rect = .{
                    .x = frame.position[element][0] + if (free > 0) free * alignment else 0,
                    .y = frame.position[element][1] + @as(f32, @floatFromInt(line_number)) * line_height,
                    .width = line.width,
                    .height = line_height,
                };
                if (line_bounds.intersect(level.clip).isEmpty()) continue;
                self.push(.{ .bounds = self.snap(line_bounds), .id = element_id, .z = level.z, .payload = .{ .text = .{
                    .content = frame.text_bytes[line.start..line.end],
                    .style = self.commandTextStyle(record.style),
                    .line = std.math.lossyCast(u16, line_number),
                    .decoration = decoration,
                } } });
            }
        }

        fn leave(self: *Self, level: *const Level) void {
            self.closeSubtree(level);
            if (level.element == self.context_element) {
                if (self.kept_ring.command != null and self.kept_ring.context == level.element) self.emitKeptRing(self.kept_ring, level.clip, level.space);
                self.pushEnds(level);
                self.closeContext();
            } else self.pushEnds(level);
            if (comptime Ui.keeps_exit_ghosts) if (level.exit.candidate != ExitTrack.no_candidate) self.keepSnapshot(level);
        }

        inline fn pushEnds(self: *Self, level: *const Level) void {
            if (comptime Ui.draws_transforms) if (level.transform_ends.own == .inside_clip) self.pushTransformEnd(level);
            if (level.ends_clip) self.push(.{ .bounds = self.snap(level.clip), .id = self.frame.element_id[level.element], .z = level.z, .payload = .clip_end });
            if (comptime Ui.draws_transforms) {
                if (level.transform_ends.own == .around_clip) self.pushTransformEnd(level);
                for (0..level.transform_ends.reopened) |_| self.pushTransformEnd(level);
            }
        }

        fn pushTransformEnd(self: *Self, level: *const Level) void {
            self.push(.{ .bounds = self.snap(self.rectOf(level.element)), .id = self.frame.element_id[level.element], .z = level.z, .payload = .transform_end });
        }

        inline fn closeSubtree(self: *Self, level: *const Level) void {
            const frame = self.frame;
            const element = level.element;
            const found = frame.decorationOf(element) orelse return;
            const border = if (found.border) |*border| border else return;
            if (border.between_children > 0) @call(.never_inline, emitDividers, .{ self, element, border, level });
            if (border.widths.left == 0 and border.widths.right == 0 and border.widths.top == 0 and border.widths.bottom == 0) return;
            @call(.never_inline, emitBorder, .{ self, level, found, border });
        }

        /// Snaps the element before the border grows from it by whole steps, so
        /// the gap beside its fill is even.
        fn emitBorder(self: *Self, level: *const Level, found: *const Ui.Decoration, border: *const Ui.Border) void {
            const frame = self.frame;
            const element = level.element;
            const offset: [2]f32 = .{ self.wholeSteps(border.offset, x), self.wholeSteps(border.offset, y) };
            const offsets_border = offset[x] != 0 or offset[y] != 0;
            const widths = if (offsets_border) self.lineWidthsInWholeSteps(border.widths) else border.widths;
            const element_bounds = self.snapElement(element, self.rectOf(element));
            const growth = ringGrowth(widths, offset);
            const snapped = if (offsets_border) grownBy(element_bounds, growth) else element_bounds;
            if (snapped.intersect(level.outer_clip).isEmpty()) return;
            const element_radius = self.cornerRadiusOf(element, found);
            const corners = if (offsets_border) ringed: {
                const fitted = found.corner_shape.radiusIn(element_radius, element_bounds);
                const element_shape = found.corner_shape.drawnAt(fitted, element_bounds);
                break :ringed self.ringCornersIn(snapped, ringRadius(fitted, growth, element_shape), element_shape);
            } else self.cornersIn(snapped, element_radius, found.corner_shape);
            const element_id = frame.element_id[element];
            const command: Ui.RenderCommand = .{ .bounds = snapped, .id = element_id, .z = level.z, .payload = .{ .border = .{
                .color = self.commandColor(border.color),
                .widths = widths,
                .corner_radius = corners.radius,
                .corner_shape = corners.shape,
            } } };
            const ring = self.kept_ring;
            if (element_id == ring.focused_id and element_id != 0) {
                const context = if (self.context_depth == 0) Ui.root_index else self.contexts[self.context_depth].element;
                ring.* = .{ .focused_id = element_id, .command = command, .clip = level.clip, .space = level.space, .context = context };
                return;
            }
            self.push(command);
        }

        /// Begins again the clip and transforms the ring was declared in,
        /// inside `open_clip` and `open_space`, those still open at the end
        /// of its context.
        fn emitKeptRing(self: *Self, ring: *Ui.KeptRing, open_clip: style.Rect, open_space: if (Ui.draws_transforms) u32 else void) void {
            const command = ring.command.?;
            ring.command = null;
            const z = command.z;
            const id = command.id;
            const transforms: u16 = if (Ui.draws_transforms) self.reopenTransforms(ring.space, open_space, z) else 0;
            const clipped = !std.meta.eql(ring.clip, open_clip);
            if (clipped) self.push(.{ .bounds = self.snap(ring.clip), .id = id, .z = z, .payload = .{ .clip_begin = self.snap(ring.clip) } });
            self.push(command);
            if (clipped) self.push(.{ .bounds = self.snap(ring.clip), .id = id, .z = z, .payload = .clip_end });
            for (0..transforms) |_| self.push(.{ .bounds = command.bounds, .id = id, .z = z, .payload = .transform_end });
        }

        /// How far each side of a ring lies from its element's edge. Outside,
        /// the gap and then the width; inside, its outer edge is the offset
        /// in from the element's, and its width lies further in.
        fn ringGrowth(widths: style.Edges, offset: [2]f32) style.Edges {
            if (offset[x] < 0 or offset[y] < 0) return .{ .left = offset[x], .right = offset[x], .top = offset[y], .bottom = offset[y] };
            return .{ .left = offset[x] + widths.left, .right = offset[x] + widths.right, .top = offset[y] + widths.top, .bottom = offset[y] + widths.bottom };
        }

        fn grownBy(bounds: style.Rect, growth: style.Edges) style.Rect {
            return .{
                .x = bounds.x - growth.left,
                .y = bounds.y - growth.top,
                .width = bounds.width + growth.left + growth.right,
                .height = bounds.height + growth.top + growth.bottom,
            };
        }

        /// Each corner follows the element's at the ring's distance, by the
        /// `radiusPerGap` of the shape the element is drawn in. Square
        /// corners stay square.
        fn ringRadius(element_radius: style.CornerRadius, growth: style.Edges, shape: style.CornerShape) style.CornerRadius {
            const radius_per_growth = shape.radiusPerGap();
            return .{
                .top_left = ringCorner(element_radius.top_left, @max(growth.left, growth.top) * radius_per_growth),
                .top_right = ringCorner(element_radius.top_right, @max(growth.right, growth.top) * radius_per_growth),
                .bottom_left = ringCorner(element_radius.bottom_left, @max(growth.left, growth.bottom) * radius_per_growth),
                .bottom_right = ringCorner(element_radius.bottom_right, @max(growth.right, growth.bottom) * radius_per_growth),
            };
        }

        fn ringCorner(radius: f32, growth: f32) f32 {
            return if (radius > 0) @max(radius + growth, 0) else 0;
        }

        /// What clips the children of a floating element's target. The target
        /// may not be an open level, so this walks up from it, bounded because
        /// floating elements can clip to each other in a cycle.
        fn floatingTargetClip(self: *const Self, floating: Ui.Index, parent_clip: style.Rect, viewport: style.Rect) style.Rect {
            const frame = self.frame;
            switch (frame.floatingOf(floating).attach_to) {
                .parent => return parent_clip,
                .root => return viewport,
                .element => {},
            }
            var clip = viewport;
            var current = layout.targetOf(Ui, frame, floating) orelse return viewport;
            for (0..frame.element_count) |_| {
                const flags = frame.flags[current];
                if (flags.clips()) clip = clip.intersect(clipBox(flags, self.rectOf(current), clip));
                if (current == Ui.root_index) break;
                if (!frame.isFloating(current)) {
                    current = frame.parent[current];
                } else if (flags.clips_to_target) {
                    current = layout.targetOf(Ui, frame, current) orelse break;
                } else break;
            }
            return clip;
        }

        /// Inside the element's own clip, so dividers scroll and clip with its
        /// children.
        fn emitDividers(self: *Self, element: Ui.Index, border: *const Ui.Border, level: *const Level) void {
            if (layout.wraps(Ui, self.frame, element)) return self.emitLineDividers(element, border, level);
            const frame = self.frame;
            const along: usize = @intFromEnum(frame.layoutOf(element).direction.axis());
            const across = 1 - along;
            const bounds = self.snapElement(element, self.rectOf(element));
            const widths = self.lineWidthsInWholeSteps(border.widths);
            const thickness = self.lineWidthInWholeSteps(border.between_children, along);
            const across_start = if (across == 0) bounds.x + widths.left else bounds.y + widths.top;
            const across_length = if (across == 0) bounds.width - widths.left - widths.right else bounds.height - widths.top - widths.bottom;

            var previous: ?[2]f32 = null;
            var child = element + 1;
            while (child < frame.subtree_end[element]) : (child = frame.subtree_end[child]) {
                if (frame.isFloating(child)) continue;
                const extent: [2]f32 = .{ frame.position[child][along], frame.position[child][along] + frame.size[child][along] };
                if (previous) |previous_extent| {
                    var origin: [2]f32 = undefined;
                    var size: [2]f32 = undefined;
                    origin[along] = self.wholeSteps(dividerStart(previous_extent, extent, thickness), along);
                    size[along] = thickness;
                    origin[across] = across_start;
                    size[across] = across_length;
                    self.pushDivider(element, border, level, .{ .x = origin[0], .y = origin[1], .width = size[0], .height = size[1] });
                }
                previous = extent;
            }
        }

        /// In a wrapping row, a divider between two children of a line is
        /// as tall as the line, and one between two lines spans the row.
        fn emitLineDividers(self: *Self, element: Ui.Index, border: *const Ui.Border, level: *const Level) void {
            const frame = self.frame;
            const bounds = self.snapElement(element, self.rectOf(element));
            const widths = self.lineWidthsInWholeSteps(border.widths);
            const thickness_between_lines = self.lineWidthInWholeSteps(border.between_children, y);
            const thickness_within_a_line = self.lineWidthInWholeSteps(border.between_children, x);
            var previous_line: ?[2]f32 = null;
            var lines = layout.Lines(Ui).init(frame, element);
            while (lines.next()) |line| {
                var line_extent: [2]f32 = .{ std.math.inf(f32), -std.math.inf(f32) };
                var children = line;
                while (children.next()) |child| {
                    line_extent[0] = style.smaller(line_extent[0], frame.position[child][1]);
                    line_extent[1] = style.larger(line_extent[1], frame.position[child][1] + frame.size[child][1]);
                }
                if (previous_line) |previous_extent| self.pushDivider(element, border, level, .{
                    .x = bounds.x + widths.left,
                    .y = self.wholeSteps(dividerStart(previous_extent, line_extent, thickness_between_lines), y),
                    .width = bounds.width - widths.left - widths.right,
                    .height = thickness_between_lines,
                });
                var previous_child: ?[2]f32 = null;
                children = line;
                while (children.next()) |child| {
                    const extent: [2]f32 = .{ frame.position[child][0], frame.position[child][0] + frame.size[child][0] };
                    if (previous_child) |previous_extent| self.pushDivider(element, border, level, .{
                        .x = self.wholeSteps(dividerStart(previous_extent, extent, thickness_within_a_line), x),
                        .y = line_extent[0],
                        .width = thickness_within_a_line,
                        .height = line_extent[1] - line_extent[0],
                    });
                    previous_child = extent;
                }
                previous_line = line_extent;
            }
        }

        /// Centered in the gap from the earlier end to the later start, so a
        /// reversed row works too.
        fn dividerStart(previous: [2]f32, next: [2]f32, thickness: f32) f32 {
            const gap_start = style.smaller(previous[1], next[1]);
            const gap_end = style.larger(previous[0], next[0]);
            return (gap_start + gap_end - thickness) / 2;
        }

        fn pushDivider(self: *Self, element: Ui.Index, border: *const Ui.Border, level: *const Level, divider: style.Rect) void {
            if (divider.intersect(level.clip).isEmpty()) return;
            self.push(.{ .bounds = self.snap(divider), .id = self.frame.element_id[element], .z = level.z, .payload = .{ .rectangle = .{ .color = self.commandColor(border.color), .corner_radius = .zero } } });
        }
    };
}

/// An element's own clip: its box on the axes it clips, and `outer`'s
/// extent on the others.
fn clipBox(flags: anytype, bounds: style.Rect, outer: style.Rect) style.Rect {
    return .{
        .x = if (flags.clip_x) bounds.x else outer.x,
        .y = if (flags.clip_y) bounds.y else outer.y,
        .width = if (flags.clip_x) bounds.width else outer.width,
        .height = if (flags.clip_y) bounds.height else outer.height,
    };
}
