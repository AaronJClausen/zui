const std = @import("std");

/// Fails to compile unless the capacity `Config.<name>` is from `min` to
/// `max`.
pub fn checkCapacity(comptime name: []const u8, comptime value: u64, comptime min: u64, comptime max: u64) void {
    if (value < min or value > max) {
        @compileError(std.fmt.comptimePrint("zui_assist: Config.{s} must be from {d} to {d}, got {d}", .{ name, min, max, value }));
    }
}

/// The limits of one drafted action's conversation with the model.
pub const ModelLimits = struct {
    /// Turns of one drafted action; 1 to 255.
    max_model_turns: u8 = 16,
    /// Tool calls refused before a turn is cancelled; 1 to 255.
    max_refused_calls: u8 = 4,
};

/// Counts one drafted action's turns and refused tool calls against
/// `limits`; the runner of the action owns one per action.
///
/// ```zig
/// var budget: zui_assist.DraftBudget(.{}) = .{};
/// budget.startTurn() catch return fail("the model took 16 turns and proposed no plan");
/// if (budget.refuseCall() == .cancel_turn) model.zuiCancel(turn);
/// ```
pub fn DraftBudget(comptime limits: ModelLimits) type {
    checkCapacity("max_model_turns", limits.max_model_turns, 1, 255);
    checkCapacity("max_refused_calls", limits.max_refused_calls, 1, 255);
    return struct {
        const Self = @This();

        turns: u8 = 0,
        refused_calls: u8 = 0,

        /// What follows a refused call.
        pub const AfterRefusal = enum {
            /// Give the model the refusal as the tool's result.
            answer,
            /// Past `max_refused_calls`: cancel the turn, and fail the action saying why.
            cancel_turn,
        };

        /// Counts a turn about to start, or refuses one past `max_model_turns`.
        pub fn startTurn(self: *Self) error{TooManyTurns}!void {
            if (self.turns == limits.max_model_turns) return error.TooManyTurns;
            self.turns += 1;
        }

        /// Counts a refused tool call, across every turn of the action.
        pub fn refuseCall(self: *Self) AfterRefusal {
            if (self.refused_calls == limits.max_refused_calls) return .cancel_turn;
            self.refused_calls += 1;
            return .answer;
        }
    };
}
