const std = @import("std");

/// Names one turn of a model, so `zuiCancel` ends that turn and no later one.
pub const TurnId = enum(u32) { _ };

/// What one turn of a model reads. It and every slice it holds stay valid
/// until the turn ends.
pub const Conversation = struct {
    turn: TurnId,
    /// `zui_assist`'s, then the action's prompt.
    instructions: []const u8,
    /// The person's request, the model's turns, and each tool's result.
    messages: []const Message,
    /// What the grant allows: the views, `propose_plan`, and the actions it may name.
    tools: []const Tool,

    /// The first 32 bits of the SHA-256 of the conversation's
    /// instructions, messages and tools, so a changed prompt, tool or view
    /// text changes it and a recording made for another conversation is
    /// told apart. The turn is not hashed. Shown as 8 hex digits:
    ///
    /// ```zig
    /// std.debug.print("conversation {x:0>8}\n", .{conversation.hash()});
    /// ```
    pub fn hash(self: *const Conversation) u32 {
        var sha: std.crypto.hash.sha2.Sha256 = .init(.{});
        hashBytes(&sha, self.instructions);
        hashCount(&sha, self.messages.len);
        for (self.messages) |message| {
            sha.update(&.{@intFromEnum(message.role)});
            hashBytes(&sha, message.text);
            if (message.tool_call) |call| {
                sha.update(&.{1});
                hashBytes(&sha, call.id);
                hashBytes(&sha, call.name);
                hashBytes(&sha, call.arguments);
            } else sha.update(&.{0});
        }
        hashCount(&sha, self.tools.len);
        for (self.tools) |tool| {
            hashBytes(&sha, tool.name);
            hashBytes(&sha, tool.description);
            hashBytes(&sha, tool.parameters);
        }
        const digest = sha.finalResult();
        return std.mem.readInt(u32, digest[0..4], .big);
    }

    /// The tool of this conversation named `name`.
    pub fn toolNamed(self: *const Conversation, name: []const u8) ?*const Tool {
        for (self.tools) |*tool| {
            if (std.mem.eql(u8, tool.name, name)) return tool;
        }
        return null;
    }
};

fn hashCount(sha: *std.crypto.hash.sha2.Sha256, count: usize) void {
    var little_endian: [4]u8 = undefined;
    std.mem.writeInt(u32, &little_endian, @intCast(count), .little);
    sha.update(&little_endian);
}

fn hashBytes(sha: *std.crypto.hash.sha2.Sha256, bytes: []const u8) void {
    hashCount(sha, bytes.len);
    sha.update(bytes);
}

/// One message of a conversation: the person's, the model's, or a tool's
/// result.
pub const Message = struct {
    role: Role,
    text: []const u8 = "",
    /// The model's call, on a message of the model's.
    tool_call: ?ToolCall = null,

    pub const Role = enum(u8) { person, model, tool };
};

/// A tool a model may call.
pub const Tool = struct {
    name: []const u8,
    description: []const u8,
    /// A JSON Schema of the arguments, in what `ToolCallChecker` supports.
    parameters: []const u8,
};

/// A model's call of a tool.
pub const ToolCall = struct {
    /// The model's own name for the call, which its result repeats.
    id: []const u8,
    name: []const u8,
    /// A JSON value.
    arguments: []const u8,
};

/// One piece of a model's answer. A turn publishes text and tool calls in
/// order, and ends with exactly one `.ended`.
pub const Piece = union(enum) {
    text: []const u8,
    tool_call: ToolCall,
    ended: Ending,

    pub const Ending = enum(u8) {
        finished,
        /// Its answer did not fit the memory reserved for it.
        cut_short,
        /// By `zuiCancel`.
        cancelled,
        failed,
    };
};

/// `Busy` while a turn of the model's has not ended; `Unavailable` when it
/// cannot start one, such as without a key or a network.
pub const TurnError = error{ Busy, Unavailable };

/// Where a model publishes one turn's answer, from any thread, one piece
/// after another: `zuiTurn` is handed one, usually made by
/// `zui_assist.Answers.sink`. A sink wakes the host for each piece, so a
/// model publishes and never waits.
///
/// ```zig
/// answer.publish(.{ .text = "Three vessels arrive on Monday." }) catch return;
/// answer.publish(.{ .ended = .finished }) catch {};
/// ```
pub const AnswerSink = struct {
    context: *anyopaque,
    publishFn: *const fn (context: *anyopaque, turn: TurnId, piece: Piece) PublishError!void,
    turn: TurnId,

    /// The turn took no more of the answer: the piece, or the part of it
    /// past what fitted, was refused, and the turn has ended, `.cut_short`
    /// if not by the model's own `.ended`.
    pub const PublishError = error{TurnEnded};

    /// Copies `piece`, so its bytes are the model's again when this returns.
    pub fn publish(self: AnswerSink, piece: Piece) PublishError!void {
        return self.publishFn(self.context, self.turn, piece);
    }
};
