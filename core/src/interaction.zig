const std = @import("std");
const style = @import("style.zig");
const input = @import("input.zig");
const Instant = @import("record.zig").Instant;
const semantics = @import("semantics.zig");
const paths = @import("paths.zig");

pub const WidgetState = enum { idle, hovered, pressed, focused, disabled };

/// Scroll position of a scroll container, kept in the state table under
/// the container's id.
pub const ScrollState = struct {
    offset: [2]f32 = .{ 0, 0 },
};

pub const RegionFlags = packed struct(u8) {
    interactive: bool = false,
    focusable: bool = false,
    disabled: bool = false,
    scroll_x: bool = false,
    scroll_y: bool = false,
    /// Its horizontal offset grows to the left, as a mirrored row's does.
    scroll_x_reversed: bool = false,
    _: u2 = 0,

    pub fn scrolls(self: RegionFlags, axis: usize) bool {
        return if (axis == 0) self.scroll_x else self.scroll_y;
    }
};

pub const no_region = std.math.maxInt(u32);
pub const no_space = std.math.maxInt(u32);
/// A region's `stroke_hits` when it is hit across its bounds.
pub const hit_across_bounds = std.math.maxInt(u32);
/// The end of a region's list of stroke hits; first, a region hit along
/// paths of which none can be reached.
pub const no_stroke_hit = std.math.maxInt(u32) - 1;

/// The units a transformed element's subtree was laid out in, for finding
/// where a pointer lands in them.
pub const Space = struct {
    /// From the window to the space's own layout units.
    from_window: style.Affine,
    /// What cut off the transformed element, in its parent space's units.
    /// Empty when the transform flattens it, so nothing in it is hit.
    clip: style.Rect,
    parent: u32,

    /// How far the transforms around the space stretch any length in it.
    pub fn stretch(self: *const Space) f32 {
        const to_window = self.from_window.inverse() orelse return 1;
        return paths.stretch(to_window.x_axis[0], to_window.x_axis[1], to_window.y_axis[0], to_window.y_axis[1]);
    }
};

/// What an element accepts from pointers. When elements are nested, a
/// pointer goes to the innermost one that accepts what it does:
///
/// ```zig
/// ui.open(.{ .id = .of("carousel"), .scroll = .{ .horizontal = true, .vertical = false }, .gestures = .{ .pan = .horizontal } });
/// ```
pub const Gestures = packed struct(u8) {
    /// The axes it pans or scrolls on, with any pointer. A scroll container
    /// pans on its scrolled axes with touch and pen without it, and the
    /// mouse scrolls it with the wheel.
    pan: Pan = .none,
    /// Scale and rotation by two pointers or a touchpad's pinch, the pan of
    /// their centroid, and scale by Control and the wheel.
    zoom: bool = false,
    /// Moves a drag-and-drop payload rather than the view: past the drag
    /// threshold, on the axes no element around it pans on for that pointer.
    /// A source in a list that scrolls vertically drags sideways, and with
    /// the mouse, which scrolls the list with the wheel, on both axes.
    drag: bool = false,
    /// A press held still for `Environment.long_press_seconds` asks for
    /// its context menu, `contextRequested`, instead of tapping.
    long_press: bool = false,
    /// A second tap within `Environment.double_click_seconds` is
    /// `doubleTapped`; a single tap is `clicked` only once that window has
    /// passed.
    double_tap: bool = false,
    /// The application's recognizer reads the pointers pressed on it with
    /// `pointerEvents`, and holds every other gesture off each one until
    /// it calls `claim` or `decline`.
    custom: bool = false,
    _: u1 = 0,

    /// The axes an element pans on.
    pub const Pan = enum(u2) {
        none,
        horizontal,
        vertical,
        both,

        pub fn includes(self: Pan, axis: usize) bool {
            return self == .both or self == if (axis == 0) Pan.horizontal else Pan.vertical;
        }
    };

    /// A pan released faster than this, in layout units per second, coasts.
    pub const fling_speed: f32 = 50;
    /// Coasting slows by a factor of e in this time, so it travels about
    /// the release speed times this far.
    pub const momentum_seconds: f32 = 0.325;
    /// Coasting stops below this speed, in layout units per second.
    pub const momentum_stop_speed: f32 = 10;
    /// How far before the release the motion that sets its speed began.
    pub const velocity_window_seconds: f64 = 0.1;
    /// The deadline a coasting element sets for the next frame, after this
    /// one's `now`.
    pub const momentum_frame_seconds: f64 = 1.0 / 120.0;

    pub fn any(self: Gestures) bool {
        return @as(u8, @bitCast(self)) != 0;
    }
};

/// The paths regions are hit along, copied out of a frame: at most
/// `max_points` of their points, verbs and weights, as many as the frame
/// can hold, and `max_paths` of them.
pub fn StrokeHitsOf(comptime max_points: u32, comptime max_paths: u32) type {
    return struct {
        const Self = @This();

        points: [max_points][2]f32,
        verbs: [max_points]paths.PathVerb,
        weights: [max_points]f32,
        paths: [max_paths]Path,
        point_count: u32 = 0,
        verb_count: u32 = 0,
        weight_count: u32 = 0,
        path_count: u32 = 0,

        /// One path kept, and where its columns are.
        pub const Path = struct {
            /// Where the pointer can reach it: its points' box, controls
            /// included, grown by `reach` and inside `clip`.
            reachable: style.Rect,
            clip: style.Rect,
            reach: f32,
            flattening: paths.FlatteningOptions,
            first_point: u32,
            point_count: u32,
            first_verb: u32,
            verb_count: u32,
            first_weight: u32,
            weight_count: u32,
            /// Of the same region, or `no_stroke_hit`.
            next: u32,
        };

        /// Forgets every path, before a frame's are kept.
        pub fn clear(self: *Self) void {
            self.point_count = 0;
            self.verb_count = 0;
            self.weight_count = 0;
            self.path_count = 0;
        }

        /// Copies one path's columns, returning its index, or null when
        /// they do not fit.
        pub fn keep(self: *Self, points: []const [2]f32, verbs: []const paths.PathVerb, weights: []const f32, path: Path) ?u32 {
            if (self.path_count == max_paths or points.len > max_points - self.point_count or
                verbs.len > max_points - self.verb_count or weights.len > max_points - self.weight_count) return null;
            var kept = path;
            kept.first_point = self.point_count;
            kept.point_count = @intCast(points.len);
            kept.first_verb = self.verb_count;
            kept.verb_count = @intCast(verbs.len);
            kept.first_weight = self.weight_count;
            kept.weight_count = @intCast(weights.len);
            @memcpy(self.points[self.point_count..][0..points.len], points);
            @memcpy(self.verbs[self.verb_count..][0..verbs.len], verbs);
            @memcpy(self.weights[self.weight_count..][0..weights.len], weights);
            self.point_count += kept.point_count;
            self.verb_count += kept.verb_count;
            self.weight_count += kept.weight_count;
            self.paths[self.path_count] = kept;
            self.path_count += 1;
            return self.path_count - 1;
        }

        /// Whether `point` is within reach of the line of any path in the
        /// list from `first`, inside its clip.
        pub fn reachesAny(self: *const Self, first: u32, point: [2]f32) bool {
            var index = first;
            while (index != no_stroke_hit) : (index = self.paths[index].next) {
                const path = &self.paths[index];
                if (!path.reachable.contains(point) or !path.clip.contains(point)) continue;
                var flattening: paths.Flattening = .init(
                    self.points[path.first_point..][0..path.point_count],
                    self.verbs[path.first_verb..][0..path.verb_count],
                    self.weights[path.first_weight..][0..path.weight_count],
                    path.flattening,
                );
                if (flattening.reaches(point, path.reach)) return true;
            }
            return false;
        }
    };
}

/// A part of the last frame the pointer can hit, in paint order.
pub fn RegionOf(comptime has_gestures: bool, comptime has_spaces: bool, comptime has_stroke_hits: bool) type {
    return struct {
        hash: u64,
        /// The element's rectangle, clipped by its ancestors, in its space's
        /// units.
        bounds: style.Rect,
        /// The innermost transformed element's space around it, or `no_space`.
        space: if (has_spaces) u32 else void,
        /// The `z` of the outermost stacking context around it but the
        /// root's, or 0, and where it is in the commands: together, the
        /// order it is painted in.
        z: i16,
        paint: u32,
        /// The nearest enclosing region in the tree, or `no_region`.
        parent: u32,
        flags: RegionFlags,
        gestures: if (has_gestures) Gestures else void,
        /// For scroll containers: the largest offset per axis.
        max_scroll: [2]f32,
        /// In a context with paths: the first of the paths it is hit along,
        /// in `Results.stroke_hits`, or `hit_across_bounds`.
        stroke_hits: if (has_stroke_hits) u32 else void,

        pub fn zooms(self: *const @This()) bool {
            return has_gestures and self.gestures.zoom and !self.flags.disabled;
        }

        pub fn drags(self: *const @This()) bool {
            return has_gestures and self.gestures.drag and !self.flags.disabled;
        }

        /// The axes a pointer of `kind` can pan it on.
        pub fn panAxes(self: *const @This(), kind: input.PointerKind) Gestures.Pan {
            const horizontal = self.pans(0, kind);
            const vertical = self.pans(1, kind);
            return if (horizontal and vertical) .both else if (horizontal) .horizontal else if (vertical) .vertical else .none;
        }

        /// Whether a pointer of `kind` moving along `axis` can pan it.
        pub fn pans(self: *const @This(), axis: usize, kind: input.PointerKind) bool {
            if (self.flags.disabled) return false;
            if (has_gestures and self.gestures.pan.includes(axis)) return true;
            return kind != .mouse and self.flags.scrolls(axis);
        }
    };
}

pub const Focusable = struct {
    hash: u64,
    /// The innermost `focus_scope` element containing this one, or 0.
    scope: u64,
};

/// What zui keeps of the previous frame for interaction queries. It lives in
/// the Context, not in a frame, because with `frames_in_flight = 1` the
/// previous frame's memory is reused before the queries run.
pub fn Results(comptime max_regions: u32, comptime table_slots: u32, comptime has_gestures: bool, comptime max_spaces: u32, comptime max_path_points: u32, comptime max_paths: u32) type {
    return struct {
        const Self = @This();
        const has_stroke_hits = max_path_points != 0;
        pub const Region = RegionOf(has_gestures, max_spaces != 0, has_stroke_hits);
        pub const StrokeHits = StrokeHitsOf(max_path_points, max_paths);

        pub const Entry = struct {
            hash: u64,
            rect: style.Rect,
            region: u32,
            /// The region's own, so `regionFlags` reads no region.
            region_flags: RegionFlags,
        };

        const EntryIndex = std.math.IntFittingRange(0, max_regions);
        const empty_slot = std.math.maxInt(EntryIndex);

        has_frame: bool,
        /// An index into `entries` per slot, so probing reads a couple of
        /// bytes a slot rather than a whole entry.
        entry_of_slot: [table_slots]EntryIndex,
        /// In emission order; at most one per element.
        entries: [max_regions]Entry,
        /// So `clear` empties only the slots in use.
        slot_of_entry: [max_regions]u32,
        entry_count: u32,
        regions: [max_regions]Region,
        region_count: u32,
        focusables: [max_regions]Focusable,
        focusable_count: u32,
        spaces: [max_spaces]Space,
        space_count: u32,
        /// The paths of the frame's regions hit along their strokes, kept
        /// since the frame's own columns may be reused before the next
        /// frame's input is read.
        stroke_hits: if (has_stroke_hits) StrokeHits else void,

        pub fn reset(self: *Self) void {
            @memset(&self.entry_of_slot, empty_slot);
            self.entry_count = 0;
            self.region_count = 0;
            self.focusable_count = 0;
            self.space_count = 0;
            if (has_stroke_hits) self.stroke_hits.clear();
            self.has_frame = false;
        }

        pub fn clear(self: *Self) void {
            for (self.slot_of_entry[0..self.entry_count]) |slot| self.entry_of_slot[slot] = empty_slot;
            self.entry_count = 0;
            self.region_count = 0;
            self.focusable_count = 0;
            self.space_count = 0;
            if (has_stroke_hits) self.stroke_hits.clear();
        }

        /// Whether `point`, in the window, lies on the region where it was
        /// drawn: inside its bounds in its own space, and inside the clip
        /// of every transformed element around it.
        pub fn hits(self: *const Self, region: *const Region, point: [2]f32) bool {
            if (comptime max_spaces == 0) return self.hitsInSpace(region, point);
            if (region.space == no_space) return self.hitsInSpace(region, point);
            if (!self.hitsInSpace(region, self.spaces[region.space].from_window.apply(point))) return false;
            var space = region.space;
            while (space != no_space) {
                const entered = &self.spaces[space];
                const in_parent = if (entered.parent == no_space) point else self.spaces[entered.parent].from_window.apply(point);
                if (!entered.clip.contains(in_parent)) return false;
                space = entered.parent;
            }
            return true;
        }

        /// Within its bounds, or along the paths it is hit along, for
        /// `point` in the region's own space.
        inline fn hitsInSpace(self: *const Self, region: *const Region, point: [2]f32) bool {
            if (comptime has_stroke_hits) if (region.stroke_hits != hit_across_bounds) return self.stroke_hits.reachesAny(region.stroke_hits, point);
            return region.bounds.contains(point);
        }

        /// After the region it names, if any, is added.
        pub fn insert(self: *Self, hash: u64, rect: style.Rect, region: u32) void {
            const entry: Entry = .{
                .hash = hash,
                .rect = rect,
                .region = region,
                .region_flags = if (region == no_region) .{} else self.regions[region].flags,
            };
            var slot: usize = @as(usize, @truncate(hash)) & (table_slots - 1);
            while (true) : (slot = (slot + 1) & (table_slots - 1)) {
                const index = self.entry_of_slot[slot];
                if (index == empty_slot) break;
                if (self.entries[index].hash == hash) {
                    self.entries[index] = entry;
                    return;
                }
            }
            self.entry_of_slot[slot] = @intCast(self.entry_count);
            self.slot_of_entry[self.entry_count] = @intCast(slot);
            self.entries[self.entry_count] = entry;
            self.entry_count += 1;
        }

        pub fn find(self: *const Self, hash: u64) ?*const Entry {
            if (!self.has_frame or hash == 0) return null;
            var slot: usize = @as(usize, @truncate(hash)) & (table_slots - 1);
            while (true) : (slot = (slot + 1) & (table_slots - 1)) {
                const index = self.entry_of_slot[slot];
                if (index == empty_slot) return null;
                if (self.entries[index].hash == hash) return &self.entries[index];
            }
        }

        pub fn regionFlags(self: *const Self, hash: u64) RegionFlags {
            const entry = self.find(hash) orelse return .{};
            return entry.region_flags;
        }

        /// The region the pointer hits: the one painted last, and of an
        /// element and its descendant painted together, the descendant.
        pub fn topmostAt(self: *const Self, point: [2]f32) ?u32 {
            var top: ?u32 = null;
            for (self.regions[0..self.region_count], 0..) |*region, index| {
                if (!self.hits(region, point)) continue;
                if (top == null or paintsOver(region, &self.regions[top.?])) top = @intCast(index);
            }
            return top;
        }

        fn paintsOver(later: *const Region, earlier: *const Region) bool {
            if (later.z != earlier.z) return later.z > earlier.z;
            return later.paint >= earlier.paint;
        }

        /// The next focusable element after `current` in `direction`,
        /// staying inside `current`'s focus scope.
        pub fn nextFocus(self: *const Self, current: u64, forward: bool) u64 {
            const count = self.focusable_count;
            if (count == 0) return 0;
            const current_index = for (self.focusables[0..count], 0..) |focusable, index| {
                if (focusable.hash == current) break index;
            } else return if (forward) self.focusables[0].hash else self.focusables[count - 1].hash;

            const scope = self.focusables[current_index].scope;
            for (1..count) |step| {
                const index = if (forward) (current_index + step) % count else (current_index + count - step) % count;
                if (self.focusables[index].scope == scope) return self.focusables[index].hash;
            }
            return current;
        }

        /// The innermost focus scope holding the focusable element, or 0.
        pub fn focusScopeOf(self: *const Self, hash: u64) u64 {
            for (self.focusables[0..self.focusable_count]) |focusable| {
                if (focusable.hash == hash) return focusable.scope;
            }
            return 0;
        }

        pub fn isFocusable(self: *const Self, hash: u64) bool {
            for (self.focusables[0..self.focusable_count]) |focusable| {
                if (focusable.hash == hash) return true;
            }
            return false;
        }
    };
}

/// What keeps an element moving after a fling, in the state table under
/// its id.
pub const Momentum = struct {
    /// Layout units per second, as the content moves.
    velocity: [2]f32,
    last_moved: Instant,

    /// Moves on to `now`, slowing exponentially, and returns how far.
    pub fn advance(self: *Momentum, now: Instant) [2]f32 {
        const elapsed = now.secondsSince(self.last_moved);
        self.last_moved = now;
        const kept = @exp(-elapsed / Gestures.momentum_seconds);
        const travel = Gestures.momentum_seconds * (1 - kept);
        const moved: [2]f32 = .{ self.velocity[0] * travel, self.velocity[1] * travel };
        self.velocity = .{ self.velocity[0] * kept, self.velocity[1] * kept };
        return moved;
    }

    pub fn stopped(self: *const Momentum) bool {
        return self.velocity[0] * self.velocity[0] + self.velocity[1] * self.velocity[1] < Gestures.momentum_stop_speed * Gestures.momentum_stop_speed;
    }
};

/// A drag's payload in the state table under its source: a type of its
/// own, so it never shares a slot with the application's state of `T`.
pub fn DragPayload(comptime T: type) type {
    return struct { value: T };
}

/// What a custom recognizer decided about a pointer pressed on it.
pub const Recognition = enum(u8) { undecided, claimed, declined };

/// Where a pointer was, and when, for its speed at release.
pub const MotionSample = struct {
    position: [2]f32,
    at: Instant,
};

/// What a pressed pointer is doing to the elements under it.
pub const PointerGesture = struct {
    press_position: [2]f32,
    /// Where the pan last moved its owner to.
    panned_to: [2]f32,
    /// The element the pointer pans, or 0.
    pan_owner: u64,
    /// The axes the owner takes: the one the pointer locked to, or both
    /// when the owner pans on both.
    pan_axes: Gestures.Pan,
    /// Past the drag threshold, so the pan has been arbitrated, whether or not
    /// an element took it.
    past_slop: bool,
    /// One of two pointers zooming `pan_owner`.
    zooming: bool,
    pressed_at: Instant,
    /// The element that asks for its context menu if the press is held
    /// still, or 0.
    long_press_owner: u64,
    /// The press was held long enough, so its release is not a tap.
    long_pressed: bool,
    /// The latest positions, oldest first.
    recent: [4]MotionSample,
    recent_count: u8,
    /// The element whose custom recognizer the pointer was pressed on, or 0.
    recognizer: u64,
    recognition: Recognition,
    /// What the recognizer decided this frame, applied at the next
    /// `beginFrame`.
    decided: Recognition,
    /// The drag source the pointer drags, or 0.
    drag_source: u64,
    /// The `typeHash` of the payload `startDrag` gave the drag, or 0.
    drag_payload: u64,

    pub fn pressedAt(pointer: input.Pointer) PointerGesture {
        var gesture: PointerGesture = .{ .press_position = pointer.position, .panned_to = pointer.position, .pan_owner = 0, .pan_axes = .none, .past_slop = false, .zooming = false, .pressed_at = pointer.at, .long_press_owner = 0, .long_pressed = false, .recent = undefined, .recent_count = 0, .recognizer = 0, .recognition = .undecided, .decided = .undecided, .drag_source = 0, .drag_payload = 0 };
        gesture.sample(pointer);
        return gesture;
    }

    pub fn sample(self: *PointerGesture, pointer: input.Pointer) void {
        if (self.recent_count == self.recent.len) {
            std.mem.copyForwards(MotionSample, self.recent[0 .. self.recent.len - 1], self.recent[1..]);
            self.recent_count -= 1;
        }
        self.recent[self.recent_count] = .{ .position = pointer.position, .at = pointer.at };
        self.recent_count += 1;
    }

    /// Over the samples within the velocity window before the latest, in
    /// layout units per second; zero without time between them.
    pub fn velocity(self: *const PointerGesture) [2]f32 {
        const latest = self.recent[self.recent_count - 1];
        const earliest = for (self.recent[0..self.recent_count]) |recent| {
            if (latest.at.secondsSince(recent.at) <= Gestures.velocity_window_seconds) break recent;
        } else latest;
        const elapsed = latest.at.secondsSince(earliest.at);
        if (elapsed <= 0) return .{ 0, 0 };
        return .{ (latest.position[0] - earliest.position[0]) / elapsed, (latest.position[1] - earliest.position[1]) / elapsed };
    }

    pub fn longPressDue(self: *const PointerGesture, long_press_seconds: f32) Instant {
        return self.pressed_at.addSeconds(long_press_seconds);
    }

    /// Whether this pointer has done anything but tap.
    pub fn claimed(self: *const PointerGesture) bool {
        return self.pan_owner != 0 or self.long_pressed or self.drag_source != 0 or (self.recognizer != 0 and self.recognition == .claimed);
    }

    /// Held off every built-in gesture by a recognizer, which has not
    /// declined it.
    pub fn held(self: *const PointerGesture) bool {
        return self.recognizer != 0 and self.recognition != .declined;
    }
};

/// One slot of the pointer table: a contact touching or hovering over the
/// surface.
pub fn Contact(comptime max_chain: usize, comptime has_gestures: bool) type {
    return struct {
        const Self = @This();

        pointer: input.Pointer,
        buttons: std.EnumSet(input.Button),
        /// The element the primary button's press began on, or 0.
        press_target: u64,
        /// When its primary press began, counted across contacts, so the
        /// first touch still down can be found.
        press_order: u64,
        /// Moved since its hover was last hit-tested. Moves coalesce: only
        /// the last one before another event of this pointer is tested.
        hover_stale: bool,
        /// Interactive elements under the pointer, innermost first. Empty
        /// for touch, which never hovers.
        hover_chain: [max_chain]u64,
        hover_count: u16,
        /// A touch that lifted this frame. It stays until the next frame
        /// begins, so the frame that sees a tap can still ask where it was.
        lifted: bool,
        /// The element the secondary button's press began on, or 0.
        secondary_target: u64,
        /// Held at the primary button's press.
        press_modifiers: input.Modifiers,
        /// The element the latest press of a button but the primary began
        /// on, or 0, with that button and the modifiers held at it.
        auxiliary_target: u64,
        auxiliary_button: input.Button,
        auxiliary_modifiers: input.Modifiers,
        /// Escape cancelled its primary press, so its release neither
        /// clicks nor hides the focus.
        press_cancelled: bool,
        gesture: if (has_gestures) PointerGesture else void,

        pub fn init(pointer: input.Pointer) Self {
            return .{ .pointer = pointer, .buttons = .initEmpty(), .press_target = 0, .press_order = 0, .hover_stale = false, .hover_chain = undefined, .hover_count = 0, .lifted = false, .secondary_target = 0, .press_modifiers = .{}, .auxiliary_target = 0, .auxiliary_button = .secondary, .auxiliary_modifiers = .{}, .press_cancelled = false, .gesture = if (has_gestures) .pressedAt(pointer) else {} };
        }

        /// The element any of its buttons pressed, or 0.
        pub fn pressedElement(self: *const Self) u64 {
            return if (self.press_target != 0) self.press_target else self.auxiliary_target;
        }

        pub fn hovers(self: *const Self) bool {
            return self.pointer.kind != .touch;
        }

        pub fn isHovering(self: *const Self, hash: u64) bool {
            return std.mem.indexOfScalar(u64, self.hover_chain[0..self.hover_count], hash) != null;
        }
    };
}

/// The pointer table plus what this frame's events delivered, which the
/// interaction queries read until the next `beginFrame`.
pub fn State(comptime max_contacts: u8, comptime max_chain: usize, comptime max_events: u16, comptime max_text_bytes: u16, comptime max_path_bytes: u32, comptime has_gestures: bool, comptime has_semantics: bool) type {
    return struct {
        const Self = @This();
        pub const Slot = Contact(max_chain, has_gestures);
        /// Each takes an event or a coasting element.
        const max_manipulations = if (has_gestures) @as(u32, max_events) + max_coasting else 0;
        pub const max_coasting = if (has_gestures) max_contacts else 0;
        /// Each takes an event or a long press, one per contact.
        const max_context_requests = @as(u32, max_events) + max_contacts;
        const max_double_taps = if (has_gestures) max_events else 0;
        const max_pending_taps = if (has_gestures) max_contacts else 0;
        /// An event presses and focuses, or clicks and focuses, one
        /// element at most, and a tap that waited clicks one.
        const max_acted_on = 2 * @as(u32, max_events) + max_pending_taps;

        /// A tap on an element that accepts double taps, waiting to see
        /// whether a second one follows.
        pub const PendingTap = struct {
            hash: u64,
            released_at: Instant,
            click: input.Click,

            pub fn due(self: PendingTap, double_click_seconds: f32) Instant {
                return self.released_at.addSeconds(double_click_seconds);
            }
        };

        /// A touchpad's pinch under way, and how much of its scale and
        /// rotation `owner` has been given.
        pub const OsPinch = struct {
            owner: u64,
            scale: f32 = 1,
            rotation: f32 = 0,
        };

        /// The keys a standard pad's buttons stand for.
        pub const PadKey = enum { up, down, left, right, enter, escape };

        /// A drag released this frame, with a payload, where it was released.
        pub const Drop = struct {
            source: u64,
            payload: u64,
            position: [2]f32,
        };

        /// A click this frame, of any button, on the element `hash`.
        pub const ClickOf = struct {
            hash: u64,
            click: input.Click,
        };

        /// The last click of a pointer, which a second within the
        /// double-click interval and distance counts on from.
        pub const LastClick = struct {
            hash: u64,
            button: input.Button,
            count: u8,
            at: Instant,
            position: [2]f32,
        };

        pub const ManipulatedElement = struct {
            hash: u64,
            manipulation: input.Manipulation,
        };

        contacts: [max_contacts]?Slot,
        /// The slots of `contacts` that hold one, so the queries every
        /// element asks look at those alone.
        occupied: std.bit_set.StaticBitSet(max_contacts),
        presses_begun: u64,
        /// What made the last press of any button or key, kept across frames.
        last_press_device: ?input.PressDevice,

        key_events: [max_events]input.KeyEvent,
        key_event_count: u16,
        /// Typed text from the start, the edits' text from the end.
        text: [max_text_bytes]u8,
        text_len: u16,
        edit_text_len: u16,
        text_edits: [max_events]input.TextEdit,
        text_edit_count: u16,
        composition: ?input.Composition,
        composition_text: [max_text_bytes]u8,
        clicks: [@as(u32, max_events) + max_pending_taps]ClickOf,
        click_count: u32,
        last_click: ?LastClick,
        /// Whose event is being applied.
        applying_origin: input.EventOrigin,
        /// The elements this frame's events pressed, clicked, focused,
        /// typed into or acted on, and whose events they were.
        acted_on: [max_acted_on]u64,
        acted_on_origins: [max_acted_on]input.EventOrigins,
        acted_on_count: u32,
        dropped_paths: [max_path_bytes]u8,
        dropped_path_len: u32,
        data_drops: [if (max_path_bytes == 0) 0 else max_events]input.DataDropped,
        data_drop_count: u16,
        gamepad_events: [max_events]input.GamepadEvent,
        gamepad_event_count: u16,
        os_gestures: [max_events]input.OsGesture,
        os_gesture_count: u16,
        os_pinch: if (has_gestures) ?OsPinch else void,
        /// Pads that reported the standard layout when they connected.
        standard_pads: std.StaticBitSet(256),
        /// The keys each pad's D-pad, `south` and `east` hold down, so each
        /// press is one key.
        pad_keys_held: [256]std.EnumSet(PadKey),
        lifecycle: input.LifecycleSet,
        manipulated: [max_manipulations]ManipulatedElement,
        manipulated_count: u32,
        /// This frame's events of pointers that recognizers hold, with the
        /// recognizer of each.
        recognized: [if (has_gestures) max_events else 0]input.Event,
        recognized_by: [if (has_gestures) max_events else 0]u64,
        recognized_count: u16,
        /// A recognizer claimed or declined a pointer since the last
        /// `beginFrame`, which applies it.
        decisions_pending: bool,
        /// Elements moving on after a fling, each with `Momentum` in the
        /// state table.
        coasting: [max_coasting]u64,
        coasting_count: u8,
        /// A pointer may drag, so `beginFrame` keeps drag payloads from
        /// being evicted; otherwise it looks at nothing.
        drags_active: bool,
        /// Each takes a release, one of the record's events.
        dropped_drags: [if (has_gestures) max_events else 0]Drop,
        dropped_drag_count: u16,
        context_requested: [max_context_requests]u64,
        context_request_count: u32,
        double_tapped: [max_double_taps]u64,
        double_tap_count: u16,
        /// Kept across frames until each is clicked or tapped again.
        pending_taps: [max_pending_taps]?PendingTap,
        /// A long press or a delayed tap may be waiting, so `beginFrame`
        /// looks for those that are due; otherwise it looks at nothing.
        timers_armed: bool,

        /// This frame's `adjust` and `dismiss` actions, which the queries
        /// look through. Each is one of the record's events.
        kept_actions: [if (has_semantics) max_events else 0]semantics.ActionEvent,
        kept_action_count: if (has_semantics) u16 else void,

        focus: u64,
        pending_focus: ?u64,
        /// The last input was one that navigates without a pointer, so the
        /// focused element shows its ring.
        focus_visible: bool,

        pub fn reset(self: *Self) void {
            self.contacts = @splat(null);
            self.occupied = .initEmpty();
            self.presses_begun = 0;
            self.last_press_device = null;
            self.last_click = null;
            self.composition = null;
            self.standard_pads = .initEmpty();
            self.pad_keys_held = @splat(.initEmpty());
            self.pending_taps = @splat(null);
            if (has_gestures) self.os_pinch = null;
            self.timers_armed = false;
            self.coasting_count = 0;
            self.decisions_pending = false;
            self.drags_active = false;
            self.focus = 0;
            self.pending_focus = null;
            self.focus_visible = false;
            self.clearFrameEvents();
        }

        pub fn clearFrameEvents(self: *Self) void {
            for (&self.contacts, 0..) |*slot, index| {
                if (slot.*) |*contact| if (contact.lifted) {
                    slot.* = null;
                    self.occupied.unset(index);
                };
            }
            self.key_event_count = 0;
            self.text_len = 0;
            self.edit_text_len = 0;
            self.text_edit_count = 0;
            self.click_count = 0;
            self.acted_on_count = 0;
            self.applying_origin = .host;
            self.dropped_path_len = 0;
            self.data_drop_count = 0;
            self.gamepad_event_count = 0;
            self.os_gesture_count = 0;
            self.lifecycle = .initEmpty();
            self.manipulated_count = 0;
            self.context_request_count = 0;
            self.double_tap_count = 0;
            self.recognized_count = 0;
            self.dropped_drag_count = 0;
            if (has_semantics) self.kept_action_count = 0;
        }

        pub fn keepAction(self: *Self, request: semantics.ActionEvent) void {
            self.kept_actions[self.kept_action_count] = request;
            self.kept_action_count += 1;
        }

        pub fn actions(self: *const Self) []const semantics.ActionEvent {
            return self.kept_actions[0..self.kept_action_count];
        }

        /// Each recognized event is one of the record's, so this cannot
        /// overflow.
        pub fn recognize(self: *Self, recognizer: u64, event: input.Event) void {
            self.recognized[self.recognized_count] = event;
            self.recognized_by[self.recognized_count] = recognizer;
            self.recognized_count += 1;
        }

        pub fn find(self: *Self, id: input.PointerId) ?*Slot {
            for (&self.contacts) |*slot| {
                if (slot.*) |*contact| if (contact.pointer.id == id) return contact;
            }
            return null;
        }

        /// The contact for `pointer`, taking a free slot for a new one.
        /// Null when the table is full: like a digitizer, the extra contact
        /// is ignored until a slot frees.
        pub fn findOrAdd(self: *Self, pointer: input.Pointer) ?*Slot {
            if (self.find(pointer.id)) |contact| {
                contact.lifted = false;
                return contact;
            }
            for (&self.contacts, 0..) |*slot, index| {
                if (slot.* == null) {
                    slot.* = .init(pointer);
                    self.occupied.set(index);
                    return &slot.*.?;
                }
            }
            return null;
        }

        pub fn remove(self: *Self, contact: *Slot) void {
            for (&self.contacts, 0..) |*slot, index| {
                if (slot.*) |*held| if (held == contact) {
                    slot.* = null;
                    self.occupied.unset(index);
                    return;
                };
            }
        }

        pub fn isHovered(self: *const Self, hash: u64) bool {
            var held = self.occupied.iterator(.{});
            while (held.next()) |index| {
                if (self.contacts[index].?.isHovering(hash)) return true;
            }
            return false;
        }

        pub fn isPressed(self: *const Self, hash: u64) bool {
            var held = self.occupied.iterator(.{});
            while (held.next()) |index| {
                const contact = &self.contacts[index].?;
                if (contact.press_target == hash and contact.buttons.contains(.primary)) return true;
            }
            return false;
        }

        pub fn isClicked(self: *const Self, hash: u64) bool {
            for (self.clicks[0..self.click_count]) |*entry| {
                if (entry.hash == hash and entry.click.button == .primary) return true;
            }
            return false;
        }

        /// The latest click of any button on `hash` this frame.
        pub fn clickOf(self: *const Self, hash: u64) ?input.Click {
            var index = self.click_count;
            while (index > 0) {
                index -= 1;
                if (self.clicks[index].hash == hash) return self.clicks[index].click;
            }
            return null;
        }

        /// Notes that `origin`'s input acted on `hash` this frame.
        pub fn actOn(self: *Self, hash: u64, origin: input.EventOrigin) void {
            if (hash == 0) return;
            for (self.acted_on[0..self.acted_on_count], self.acted_on_origins[0..self.acted_on_count]) |acted, *origins| {
                if (acted == hash) return origins.insert(origin);
            }
            self.acted_on[self.acted_on_count] = hash;
            self.acted_on_origins[self.acted_on_count] = .initOne(origin);
            self.acted_on_count += 1;
        }

        pub fn originsActingOn(self: *const Self, hash: u64) input.EventOrigins {
            for (self.acted_on[0..self.acted_on_count], self.acted_on_origins[0..self.acted_on_count]) |acted, origins| {
                if (acted == hash) return origins;
            }
            return .initEmpty();
        }

        /// Each click takes an event or a tap that waited, one per
        /// pending slot, so `clicks` cannot overflow. A second click of one
        /// button on one element replaces the first.
        pub fn addClick(self: *Self, hash: u64, click: input.Click) void {
            self.actOn(hash, click.origin);
            for (self.clicks[0..self.click_count]) |*entry| {
                if (entry.hash == hash and entry.click.button == click.button) {
                    entry.click = click;
                    return;
                }
            }
            self.clicks[self.click_count] = .{ .hash = hash, .click = click };
            self.click_count += 1;
        }

        /// The click a pointer's release makes on `hash`, counted on from
        /// the last within `interval_seconds` and `distance` of it.
        pub fn countClick(self: *Self, hash: u64, click: input.Click, released: input.Pointer, interval_seconds: f32, distance: f32) input.Click {
            var counted = click;
            if (self.last_click) |last| {
                const offset: [2]f32 = .{ released.position[0] - last.position[0], released.position[1] - last.position[1] };
                const near = offset[0] * offset[0] + offset[1] * offset[1] <= distance * distance;
                const soon = released.at.secondsSince(last.at) <= interval_seconds and !released.at.isBefore(last.at);
                if (last.hash == hash and last.button == click.button and near and soon) counted.count = last.count +| 1;
            }
            self.last_click = .{ .hash = hash, .button = click.button, .count = counted.count, .at = released.at, .position = released.position };
            return counted;
        }

        /// The mouse or a pen over the surface, whose hover the cursor follows.
        pub fn hoveringContact(self: *const Self) ?*const Slot {
            for (&self.contacts) |*slot| {
                if (slot.*) |*contact| if (contact.hovers()) return contact;
            }
            return null;
        }

        /// The mouse or a pen while over the surface, or else the first
        /// touch still down.
        pub fn primaryPointer(self: *const Self) ?input.Pointer {
            var first_touch: ?*const Slot = null;
            for (&self.contacts) |*slot| {
                if (slot.*) |*contact| {
                    if (contact.hovers()) return contact.pointer;
                    if (first_touch == null or contact.press_order < first_touch.?.press_order) first_touch = contact;
                }
            }
            return if (first_touch) |touch| touch.pointer else null;
        }

        pub fn isContextRequested(self: *const Self, hash: u64) bool {
            return std.mem.indexOfScalar(u64, self.context_requested[0..self.context_request_count], hash) != null;
        }

        pub fn addContextRequest(self: *Self, hash: u64) void {
            if (self.isContextRequested(hash)) return;
            self.context_requested[self.context_request_count] = hash;
            self.context_request_count += 1;
        }

        pub fn isDoubleTapped(self: *const Self, hash: u64) bool {
            return std.mem.indexOfScalar(u64, self.double_tapped[0..self.double_tap_count], hash) != null;
        }

        /// A tap on an element that accepts double taps: the second within
        /// the window is a double tap, and a first waits to become a click.
        /// With every slot waiting, the one that has waited longest clicks
        /// now to make room.
        pub fn tapDelayed(self: *Self, hash: u64, released_at: Instant, click: input.Click, double_click_seconds: f32) void {
            for (&self.pending_taps) |*slot| {
                const pending = slot.* orelse continue;
                if (pending.hash != hash) continue;
                slot.* = null;
                if (!pending.due(double_click_seconds).isBefore(released_at)) {
                    if (!self.isDoubleTapped(hash)) {
                        self.double_tapped[self.double_tap_count] = hash;
                        self.double_tap_count += 1;
                    }
                    return;
                }
                self.addClick(hash, pending.click);
                break;
            }
            var free: *?PendingTap = &self.pending_taps[0];
            for (&self.pending_taps) |*slot| {
                const pending = slot.* orelse {
                    free = slot;
                    break;
                };
                if (pending.released_at.isBefore(free.*.?.released_at)) free = slot;
            } else self.addClick(free.*.?.hash, free.*.?.click);
            free.* = .{ .hash = hash, .released_at = released_at, .click = click };
            self.timers_armed = true;
        }

        pub fn manipulationOf(self: *const Self, hash: u64) ?input.Manipulation {
            for (self.manipulated[0..self.manipulated_count]) |*entry| {
                if (entry.hash == hash) return entry.manipulation;
            }
            return null;
        }

        /// The element's manipulation this frame, started as the identity.
        pub fn manipulate(self: *Self, hash: u64) *input.Manipulation {
            for (self.manipulated[0..self.manipulated_count]) |*entry| {
                if (entry.hash == hash) return &entry.manipulation;
            }
            const entry = &self.manipulated[self.manipulated_count];
            entry.* = .{ .hash = hash, .manipulation = .{} };
            self.manipulated_count += 1;
            return &entry.manipulation;
        }

        pub fn keyPressed(self: *const Self, key: input.Key) bool {
            for (self.key_events[0..self.key_event_count]) |event| {
                if (isPressOf(key, event)) return true;
            }
            return false;
        }

        pub fn chordPressed(self: *const Self, chord: input.Chord) bool {
            for (self.key_events[0..self.key_event_count]) |event| {
                if (isPressOf(chord.key, event) and event.modifiers.held() == chord.modifiers.held()) return true;
            }
            return false;
        }

        fn isPressOf(key: input.Key, event: input.KeyEvent) bool {
            return event.key == key or (key == .enter and event.key == .numpad_enter);
        }

        pub fn physicalKeyPressed(self: *const Self, key: input.PhysicalKey) bool {
            for (self.key_events[0..self.key_event_count]) |event| {
                if (event.physical == key) return true;
            }
            return false;
        }
    };
}
