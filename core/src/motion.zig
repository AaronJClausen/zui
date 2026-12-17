const std = @import("std");
const id = @import("id.zig");
const style = @import("style.zig");
const record = @import("record.zig");

const Id = id.Id;
const Color = style.Color;
const ExtendedColor = style.ExtendedColor;
const Instant = record.Instant;

/// How long a kind of motion takes against the user's duration target, and
/// which goes first as the user reduces motion: `slow` first, `quick`
/// last. A looping animation, such as a spinner's turn, counts as `slow`.
pub const Pace = enum(u8) {
    /// Lands at once.
    instant,
    quick,
    standard,
    slow,
};

/// How a tween's progress, from 0 to 1, becomes the share of the way it has
/// moved. Every easing maps 0 to 0 and 1 to 1 exactly.
pub const Easing = enum {
    linear,
    /// Starts slowly and ends at full speed: cubic.
    ease_in,
    /// Starts at full speed and slows to a stop: cubic.
    ease_out,
    /// Slow at both ends: cubic.
    ease_in_out,
    /// Passes its target by about a tenth of the way and settles back onto
    /// it: a cubic back-out.
    overshoot,

    pub fn apply(easing: Easing, progress: f32) f32 {
        const clamped = std.math.clamp(progress, 0, 1);
        return switch (easing) {
            .linear => clamped,
            .ease_in => clamped * clamped * clamped,
            .ease_out => 1 - cube(1 - clamped),
            .ease_in_out => if (clamped < 0.5) 4 * cube(clamped) else 1 - cube(2 - 2 * clamped) / 2,
            .overshoot => overshootAt(clamped),
        };
    }

    fn cube(value: f32) f32 {
        return value * value * value;
    }

    const overshoot_tension: f32 = 1.70158;

    fn overshootAt(progress: f32) f32 {
        // At 0 the terms cancel only up to rounding.
        if (progress == 0) return 0;
        const remaining = progress - 1;
        return 1 + (overshoot_tension + 1) * cube(remaining) + overshoot_tension * remaining * remaining;
    }
};

pub const TweenOptions = struct {
    /// Seconds from the old value to the new one; 0 or less lands at once.
    duration: f32 = 0.2,
    easing: Easing = .ease_out,
    /// Seconds to hold the old value before moving, during which the tween
    /// asks for a frame at the instant it starts rather than for every frame.
    delay: f32 = 0,
    /// `instant` lands at once, as does a pace the environment's reduced
    /// motion drops.
    pace: Pace = .standard,
};

/// Eases the value for `element_id` toward `target` and returns this frame's
/// value. The first target is where it starts. A new target starts from the
/// current value. It requests frames only while moving. It lands at once
/// when its pace is `instant` or `Environment.dropsMotion` drops it.
///
/// `T` is `f32`, `[N]f32`, `zui.Color` (per sRGB channel),
/// `zui.ExtendedColor` (per linear channel) or a struct of them. When the
/// state table is full, it reports `.state_slots` and returns `target`.
///
/// ```zig
/// const card_offset = zui.motion.tween(ui, card_id, [2]f32, if (app.expanded) .{ 0, 0 } else .{ 0, 40 }, .{ .duration = 0.3, .easing = .ease_in_out });
/// ```
pub fn tween(ui: anytype, element_id: Id, comptime T: type, target: T, options: TweenOptions) T {
    comptime checkAnimatable(T);
    const motion = ui.state(element_id, TweenState(T));
    const on_screen = ui.expectedOnScreen();
    if (motion.phase == .unset or landsAtOnce(ui, options.pace)) {
        motion.* = .{ .from = target, .to = target, .starts_at = on_screen, .phase = .at_rest };
        return target;
    }
    if (!std.meta.eql(motion.to, target)) {
        motion.from = motion.valueAt(on_screen, options);
        motion.to = target;
        motion.starts_at = on_screen.addSeconds(options.delay);
        motion.phase = .moving;
    }
    if (motion.phase == .at_rest) return motion.to;
    if (on_screen.isBefore(motion.starts_at)) {
        ui.requestFrameAt(ui.now().addNanoseconds(motion.starts_at.nanoseconds -| on_screen.nanoseconds));
        return motion.from;
    }
    const progress = motion.progressAt(on_screen, options);
    if (progress >= 1) {
        motion.phase = .at_rest;
        return motion.to;
    }
    ui.requestFrame();
    return interpolate(T, motion.from, motion.to, options.easing.apply(progress));
}

pub const SpringOptions = struct {
    /// How quickly the value follows, in radians per second: it covers
    /// about 99% of the way in `6.6 / angular_frequency` seconds.
    angular_frequency: f32 = 20,
    /// Within this distance of the target, and moving slower than this
    /// distance per `1 / angular_frequency` seconds, the value lands on it.
    rest_distance: f32 = 0.001,
    /// 1 approaches the target without passing it; below 1 the value passes
    /// it and swings back, more the lower. Held between 0.1 and 1.
    damping_ratio: f32 = 1,
    /// `instant` lands at once, as does a pace the environment's reduced
    /// motion drops.
    pace: Pace = .standard,

    /// A critically damped spring covers 99% of the way in this many
    /// periods of `1 / angular_frequency`.
    const critical_settling_periods: f32 = 6.6;
    /// An underdamped spring's swings shrink to 1% in this many periods,
    /// over its damping ratio.
    const swing_settling_periods: f32 = 4.6;

    /// A spring of `damping_ratio` that comes to rest in about `seconds`.
    pub fn settlingIn(seconds: f32, damping_ratio: f32, pace: Pace) SpringOptions {
        const ratio = clampedDampingRatio(damping_ratio);
        const periods = if (ratio >= 1) critical_settling_periods else swing_settling_periods / ratio;
        return .{ .angular_frequency = periods / seconds, .damping_ratio = ratio, .pace = pace };
    }

    /// About how long the spring takes to come to rest from a standing start.
    pub fn settlingSeconds(self: SpringOptions) f32 {
        const ratio = clampedDampingRatio(self.damping_ratio);
        const periods = if (ratio >= 1) critical_settling_periods else swing_settling_periods / ratio;
        return periods / self.angular_frequency;
    }

    fn clampedDampingRatio(ratio: f32) f32 {
        return std.math.clamp(ratio, 0.1, 1);
    }
};

/// Follows `target` with a damped spring, which keeps its velocity when the
/// target moves. The first target is where it starts. It requests frames
/// only while moving. It lands at once when its pace is `instant` or
/// `Environment.dropsMotion` drops it.
///
/// `T` is as `tween` takes; its state holds a position and a velocity for
/// each number, so fewer fit a slot.
///
/// ```zig
/// const thumb_x = zui.motion.spring(ui, thumb_id, f32, app.volume * track_width, .{ .angular_frequency = 30 });
/// ```
pub fn spring(ui: anytype, element_id: Id, comptime T: type, target: T, options: SpringOptions) T {
    comptime checkAnimatable(T);
    const motion = ui.state(element_id, SpringState(T));
    if (motion.phase == .unset or landsAtOnce(ui, options.pace)) {
        motion.settle(target);
        return target;
    }
    if (!std.meta.eql(motion.target, target)) {
        motion.target = target;
        if (motion.phase == .at_rest) {
            // No `dt` step: the time since the last frame was spent at rest.
            motion.phase = .moving;
            ui.requestFrame();
            return fromComponents(T, &motion.position);
        }
    }
    if (motion.phase == .at_rest) return target;
    if (motion.advance(ui.dt(), options)) {
        motion.settle(target);
        return target;
    }
    ui.requestFrame();
    return fromComponents(T, &motion.position);
}

fn landsAtOnce(ui: anytype, pace: Pace) bool {
    return pace == .instant or ui.environment().dropsMotion(pace);
}

const Phase = enum(u8) { unset, moving, at_rest };

fn TweenState(comptime T: type) type {
    return struct {
        const Self = @This();

        from: T,
        to: T,
        starts_at: Instant,
        phase: Phase,

        fn progressAt(self: *const Self, on_screen: Instant, options: TweenOptions) f32 {
            if (options.duration <= 0) return 1;
            return on_screen.secondsSince(self.starts_at) / options.duration;
        }

        fn valueAt(self: *const Self, on_screen: Instant, options: TweenOptions) T {
            if (self.phase == .at_rest) return self.to;
            if (on_screen.isBefore(self.starts_at)) return self.from;
            const progress = self.progressAt(on_screen, options);
            if (progress >= 1) return self.to;
            return interpolate(T, self.from, self.to, options.easing.apply(progress));
        }
    };
}

fn SpringState(comptime T: type) type {
    const count = componentCount(T);
    return struct {
        const Self = @This();

        position: [count]f32,
        velocity: [count]f32,
        target: T,
        phase: Phase,

        fn settle(self: *Self, target: T) void {
            self.* = .{ .position = undefined, .velocity = @splat(0), .target = target, .phase = .at_rest };
            writeComponents(T, target, &self.position);
        }

        /// Steps the spring exactly by `dt`, and reports whether it came to rest.
        fn advance(self: *Self, dt: f32, options: SpringOptions) bool {
            const omega = options.angular_frequency;
            const ratio = SpringOptions.clampedDampingRatio(options.damping_ratio);
            var target: [count]f32 = undefined;
            writeComponents(T, self.target, &target);
            var at_rest = true;
            if (ratio >= 1) {
                const decay = @exp(-omega * dt);
                for (&self.position, &self.velocity, target) |*position, *velocity, goal| {
                    const offset = position.* - goal;
                    const momentum = velocity.* + omega * offset;
                    position.* = goal + (offset + momentum * dt) * decay;
                    velocity.* = (velocity.* - omega * momentum * dt) * decay;
                    if (@abs(position.* - goal) > options.rest_distance or @abs(velocity.*) > options.rest_distance * omega) at_rest = false;
                }
            } else {
                const decay_rate = ratio * omega;
                const swing = omega * @sqrt(1 - ratio * ratio);
                const decay = @exp(-decay_rate * dt);
                const cosine = @cos(swing * dt);
                const sine = @sin(swing * dt);
                for (&self.position, &self.velocity, target) |*position, *velocity, goal| {
                    const offset = position.* - goal;
                    const speed = velocity.*;
                    position.* = goal + decay * (offset * cosine + (speed + decay_rate * offset) / swing * sine);
                    velocity.* = decay * (speed * cosine - (decay_rate * speed + omega * omega * offset) / swing * sine);
                    if (@abs(position.* - goal) > options.rest_distance or @abs(velocity.*) > options.rest_distance * omega) at_rest = false;
                }
            }
            return at_rest;
        }
    };
}

fn checkAnimatable(comptime T: type) void {
    _ = componentCount(T);
}

fn componentCount(comptime T: type) usize {
    if (T == f32) return 1;
    if (T == Color or T == ExtendedColor) return 4;
    switch (@typeInfo(T)) {
        .array => |array| if (array.child == f32) return array.len,
        .@"struct" => |structure| if (structure.fields.len > 0) {
            var count: usize = 0;
            for (structure.fields) |field| count += componentCount(field.type);
            return count;
        },
        else => {},
    }
    @compileError("zui_motion: cannot animate " ++ @typeName(T) ++ "; animate f32, [N]f32, zui.Color, zui.ExtendedColor or a struct of them");
}

fn interpolate(comptime T: type, from: T, to: T, amount: f32) T {
    const count = comptime componentCount(T);
    var from_components: [count]f32 = undefined;
    var to_components: [count]f32 = undefined;
    writeComponents(T, from, &from_components);
    writeComponents(T, to, &to_components);
    for (&from_components, to_components) |*component, to_component| component.* += (to_component - component.*) * amount;
    return fromComponents(T, &from_components);
}

fn writeComponents(comptime T: type, value: T, components: *[componentCount(T)]f32) void {
    if (T == f32) {
        components[0] = value;
    } else if (T == Color) {
        components.* = .{ channelOf(value.r), channelOf(value.g), channelOf(value.b), channelOf(value.a) };
    } else if (T == ExtendedColor) {
        components.* = .{ value.r, value.g, value.b, value.a };
    } else switch (@typeInfo(T)) {
        .array => components.* = value,
        .@"struct" => |structure| {
            comptime var offset: usize = 0;
            inline for (structure.fields) |field| {
                const field_count = comptime componentCount(field.type);
                writeComponents(field.type, @field(value, field.name), components[offset..][0..field_count]);
                offset += field_count;
            }
        },
        else => comptime unreachable,
    }
}

fn fromComponents(comptime T: type, components: *const [componentCount(T)]f32) T {
    if (T == f32) return components[0];
    if (T == Color) return .{ .r = byteOf(components[0]), .g = byteOf(components[1]), .b = byteOf(components[2]), .a = byteOf(components[3]) };
    if (T == ExtendedColor) return .{ .r = @floatCast(components[0]), .g = @floatCast(components[1]), .b = @floatCast(components[2]), .a = @floatCast(components[3]) };
    switch (@typeInfo(T)) {
        .array => return components.*,
        .@"struct" => |structure| {
            var value: T = undefined;
            comptime var offset: usize = 0;
            inline for (structure.fields) |field| {
                const field_count = comptime componentCount(field.type);
                @field(value, field.name) = fromComponents(field.type, components[offset..][0..field_count]);
                offset += field_count;
            }
            return value;
        },
        else => comptime unreachable,
    }
}

fn channelOf(byte: u8) f32 {
    return @as(f32, @floatFromInt(byte)) / 255;
}

fn byteOf(channel: f32) u8 {
    return @intFromFloat(@round(std.math.clamp(channel, 0, 1) * 255));
}
