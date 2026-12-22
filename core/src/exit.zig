const std = @import("std");
const style = @import("style.zig");
const Instant = @import("record.zig").Instant;
const Pace = @import("motion.zig").Pace;

/// How an element leaves once it is no longer declared: its last commands
/// keep drawing for `seconds`, taking no space and no hits. It needs an id,
/// and `Config.limits.exit_ghost_commands` above 0; without that limit it is
/// ignored.
///
/// ```zig
/// if (app.toast) |message| {
///     ui.open(.{ .id = .of("toast"), .floating = toast_place, .exit = .{ .seconds = 0.25, .fade = .ease_out } });
///     defer ui.close();
///     ui.text(message, styles.toast);
/// }
/// ```
pub const Exit = struct {
    seconds: f32,
    fade: ExitFade = .linear,
    /// The element leaves at once when the environment's reduced motion
    /// drops this pace.
    pace: Pace = .standard,
};

/// How a ghost's opacity falls over its seconds.
pub const ExitFade = enum(u8) {
    /// Full opacity until it is gone.
    none,
    linear,
    /// Fades slowly at first: cubic.
    ease_in,
    /// Fades quickly at first: cubic.
    ease_out,
    /// Slow at both ends: cubic.
    ease_in_out,

    /// 1 at `progress` 0 and 0 at `progress` 1, exactly. `.none` holds 1.
    pub fn opacityAt(fade: ExitFade, progress: f32) f32 {
        const clamped = std.math.clamp(progress, 0, 1);
        return 1 - switch (fade) {
            .none => 0,
            .linear => clamped,
            .ease_in => cube(clamped),
            .ease_out => 1 - cube(1 - clamped),
            .ease_in_out => if (clamped < 0.5) 4 * cube(clamped) else 1 - cube(2 - 2 * clamped) / 2,
        };
    }

    fn cube(value: f32) f32 {
        return value * value * value;
    }
};

/// One element's commands in a `GhostStore`: a candidate's snapshot, or a
/// ghost that has exited.
pub const Ghost = struct {
    id: u64,
    /// The nearest enclosing element that also declares `exit`, whose own
    /// ghost holds this one's commands; 0 for none.
    enclosing_id: u64,
    exit: Exit,
    last_declared_on_screen: Instant,
    first_command: u32,
    command_count: u32,
    exited: bool,

    pub fn progressAt(self: *const Ghost, on_screen: Instant) f32 {
        return on_screen.secondsSince(self.last_declared_on_screen) / self.exit.seconds;
    }
};

/// One frame's commands for exit animations, with their text. A ghost is
/// written whole or not at all, so its clips always end.
pub fn GhostStore(comptime RenderCommand: type, comptime command_capacity: u32, comptime text_capacity: u32) type {
    return struct {
        const Self = @This();

        commands: [command_capacity]RenderCommand,
        /// Each decorated text command's, at the command's own index.
        text_decorations: [command_capacity]RenderCommand.TextDecoration,
        command_count: u32,
        text: [text_capacity]u8,
        text_count: u32,
        /// Each holds at least one command.
        ghosts: [command_capacity]Ghost,
        ghost_count: u32,
        pending_first_command: u32,
        pending_text_start: u32,
        pending_ghost_abandoned: bool,

        pub fn reset(self: *Self) void {
            self.command_count = 0;
            self.text_count = 0;
            self.ghost_count = 0;
        }

        pub fn begin(self: *Self) void {
            self.pending_first_command = self.command_count;
            self.pending_text_start = self.text_count;
            self.pending_ghost_abandoned = false;
        }

        /// Copies `command`, the text it draws and that text's decoration
        /// in `text_decorations`.
        pub fn append(self: *Self, command: RenderCommand, text_decorations: []const RenderCommand.TextDecoration) void {
            if (self.pending_ghost_abandoned) return;
            if (self.command_count == command_capacity) {
                self.pending_ghost_abandoned = true;
                return;
            }
            var kept = command;
            if (kept.payload == .text) {
                const content = kept.payload.text.content;
                if (text_capacity - self.text_count < content.len) {
                    self.pending_ghost_abandoned = true;
                    return;
                }
                const copy = self.text[self.text_count..][0..content.len];
                @memcpy(copy, content);
                self.text_count += @intCast(content.len);
                kept.payload.text.content = copy;
                const decoration = command.payload.text.decorationIn(text_decorations);
                if (decoration.line != .none) {
                    self.text_decorations[self.command_count] = decoration;
                    kept.payload.text.decoration = @intCast(self.command_count);
                }
            }
            self.commands[self.command_count] = kept;
            self.command_count += 1;
        }

        /// Keeps what was appended since `begin` as one ghost, or drops it
        /// all and returns false if any of it did not fit.
        pub fn finish(self: *Self, ghost: Ghost) bool {
            if (self.pending_ghost_abandoned) {
                self.command_count = self.pending_first_command;
                self.text_count = self.pending_text_start;
                return false;
            }
            const count = self.command_count - self.pending_first_command;
            if (count == 0) return true;
            var kept = ghost;
            kept.first_command = self.pending_first_command;
            kept.command_count = count;
            self.ghosts[self.ghost_count] = kept;
            self.ghost_count += 1;
            return true;
        }

        pub fn commandsOf(self: *const Self, ghost: *const Ghost) []const RenderCommand {
            return self.commands[ghost.first_command..][0..ghost.command_count];
        }

        pub fn textDecorations(self: *const Self) []const RenderCommand.TextDecoration {
            return self.text_decorations[0..self.command_count];
        }

        pub fn keptGhosts(self: *const Self) []const Ghost {
            return self.ghosts[0..self.ghost_count];
        }
    };
}

/// Two stores, one written each frame while the other holds the last
/// frame's snapshots and ghosts.
pub fn Ghosts(comptime RenderCommand: type, comptime command_capacity: u32, comptime text_capacity: u32) type {
    return struct {
        const Self = @This();
        pub const Store = GhostStore(RenderCommand, command_capacity, text_capacity);

        stores: [2]Store,
        latest: u1,

        pub fn reset(self: *Self) void {
            for (&self.stores) |*store| store.reset();
            self.latest = 0;
        }

        pub fn previous(self: *Self) *Store {
            return &self.stores[self.latest];
        }

        pub fn next(self: *Self) *Store {
            return &self.stores[1 - self.latest];
        }

        /// Makes the store just written the previous one for the next frame.
        pub fn advance(self: *Self) void {
            self.latest = 1 - self.latest;
        }
    };
}

pub inline fn faded(color: anytype, opacity: f32) @TypeOf(color) {
    var result = color;
    if (@TypeOf(color) == style.Color) {
        result.a = @intFromFloat(@round(@as(f32, @floatFromInt(color.a)) * opacity));
    } else {
        result.a = @floatCast(@as(f32, color.a) * opacity);
    }
    return result;
}

pub fn fadeCommand(comptime RenderCommand: type, command: *RenderCommand, opacity: f32) void {
    switch (command.payload) {
        .rectangle => |*rectangle| rectangle.color = faded(rectangle.color, opacity),
        .border => |*border| border.color = faded(border.color, opacity),
        .text => |*text| text.style.color = faded(text.style.color, opacity),
        inline else => |*payload, tag| {
            const name = @tagName(tag);
            if (comptime std.mem.eql(u8, name, "image")) {
                payload.tint = faded(payload.tint, opacity);
            } else if (comptime std.mem.eql(u8, name, "gradient")) {
                payload.from = faded(payload.from, opacity);
                payload.to = faded(payload.to, opacity);
            } else if (comptime std.mem.eql(u8, name, "shadow")) {
                payload.color = faded(payload.color, opacity);
            } else if (comptime std.mem.eql(u8, name, "backdrop_blur")) {
                payload.tint = faded(payload.tint, opacity);
            } else if (comptime std.mem.eql(u8, name, "material")) {
                payload.fallback = faded(payload.fallback, opacity);
            }
        },
    }
}
