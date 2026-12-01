const std = @import("std");
const zui = @import("zui");
const model = @import("model.zig");
const capacity = @import("capacity.zig");

const Piece = model.Piece;
const ToolCall = model.ToolCall;
const TurnId = model.TurnId;
const AnswerSink = model.AnswerSink;

const Tag = enum(u8) { text, tool_call, ended };
const text_header_bytes = 1 + 4;
const tool_call_header_bytes = 1 + 3 * 4;
const ended_bytes = 1 + 1;

/// The model's answers as a source: a model publishes pieces through the
/// `AnswerSink` that `sink` makes, from any thread, and each frame's swap
/// takes those published since the last, so they arrive as deliveries
/// that relay and replay. `answer_bytes` holds the pieces published and
/// not yet swapped; a piece past it is refused, its text kept up to what
/// fits, and the turn ends `.cut_short`. One turn publishes at a time.
///
/// ```zig
/// const AppSources = struct { answers: zui_assist.Answers(256 * 1024) = .{} };
///
/// try model.zuiTurn(io, &conversation, app.sources.answers.sink(conversation.turn, waker));
/// // In a later frame:
/// var pieces = ui.source(.answers).pieces();
/// while (pieces.next()) |piece| switch (piece) { ... };
/// ```
pub fn Answers(comptime answer_bytes: u32) type {
    capacity.checkCapacity("answer_bytes", answer_bytes, 4096, 1 << 24);

    return struct {
        const Self = @This();

        /// What one swap took, encoded, for relay and replay.
        pub const Delivery = struct {
            bytes: [answer_bytes]u8 = undefined,
            len: u32 = 0,

            pub fn slice(self: *const Delivery) []const u8 {
                return self.bytes[0..self.len];
            }

            /// Writes only the bytes taken, for `zui_wire`.
            pub fn zuiSerialize(self: *const Delivery, serializer: anytype) !void {
                try serializer.write(self.slice());
            }

            pub fn zuiDeserialize(deserializer: anytype) !Delivery {
                const bytes = try deserializer.read([]const u8);
                if (bytes.len > answer_bytes) return error.Malformed;
                var delivery: Delivery = .{ .len = @intCast(bytes.len) };
                @memcpy(delivery.bytes[0..bytes.len], bytes);
                return delivery;
            }
        };

        pub const View = struct {
            answers: *const Self,

            /// This frame's pieces, in the order they were published, each
            /// slice valid until the next swap.
            pub fn pieces(self: View) PieceIterator {
                return .{ .bytes = self.answers.taken[0..self.answers.taken_len] };
            }

            pub fn isEmpty(self: View) bool {
                return self.answers.taken_len == 0;
            }
        };

        ring: [answer_bytes]u8 = undefined,
        /// What this frame's swap took from the ring, in one piece.
        taken: [answer_bytes]u8 = undefined,
        taken_len: u32 = 0,
        shared: struct {
            /// Set by the publish that made the source fresh, cleared by a swap.
            fresh: std.atomic.Value(bool) align(std.atomic.cache_line) = .init(false),
            /// The positions in the ring, counted from the first byte ever written.
            published_up_to: std.atomic.Value(usize) = .init(0),
            swapped_up_to: std.atomic.Value(usize) = .init(0),
        } = .{},
        producer: struct {
            head: usize align(std.atomic.cache_line) = 0,
            turn: TurnId = @enumFromInt(0),
            open: bool = false,
            waker: ?zui.Waker = null,
            refused: std.atomic.Value(u32) = .init(0),
        } = .{},

        /// Opens `turn` for publishing, ending any turn before it, and
        /// returns the sink its model publishes through. UI thread, before
        /// the model's `zuiTurn`.
        pub fn sink(self: *Self, turn: TurnId, waker: zui.Waker) AnswerSink {
            self.producer.turn = turn;
            self.producer.open = true;
            self.producer.waker = waker;
            return .{ .context = self, .publishFn = publishErased, .turn = turn };
        }

        fn publishErased(context: *anyopaque, turn: TurnId, piece: Piece) AnswerSink.PublishError!void {
            const self: *Self = @ptrCast(@alignCast(context));
            return self.publish(turn, piece);
        }

        fn publish(self: *Self, turn: TurnId, piece: Piece) AnswerSink.PublishError!void {
            if (!self.producer.open or self.producer.turn != turn) return self.refuse();
            const room = self.freeBytes() -| ended_bytes;
            switch (piece) {
                .ended => |ending| {
                    if (self.freeBytes() < ended_bytes) {
                        self.producer.open = false;
                        return self.refuse();
                    }
                    self.writeEnded(ending);
                    self.producer.open = false;
                },
                .text => |text| {
                    if (text_header_bytes + text.len <= room) {
                        self.writeText(text);
                    } else {
                        const kept = if (room > text_header_bytes) utf8Prefix(text, room - text_header_bytes) else "";
                        if (kept.len > 0) self.writeText(kept);
                        return self.cutShort();
                    }
                },
                .tool_call => |call| {
                    if (tool_call_header_bytes + call.id.len + call.name.len + call.arguments.len > room) return self.cutShort();
                    self.writeToolCall(call);
                },
            }
            self.announce();
        }

        fn freeBytes(self: *const Self) usize {
            return answer_bytes - (self.producer.head -% self.shared.swapped_up_to.load(.acquire));
        }

        /// A turn opened before the last one's pieces were swapped may find
        /// no room even for its end, which is then lost rather than
        /// written over unread pieces.
        fn cutShort(self: *Self) AnswerSink.PublishError {
            if (self.freeBytes() >= ended_bytes) self.writeEnded(.cut_short);
            self.producer.open = false;
            self.announce();
            return self.refuse();
        }

        fn refuse(self: *Self) AnswerSink.PublishError {
            _ = self.producer.refused.fetchAdd(1, .monotonic);
            return error.TurnEnded;
        }

        fn announce(self: *Self) void {
            self.shared.published_up_to.store(self.producer.head, .release);
            if (self.shared.fresh.swap(true, .acq_rel)) return;
            if (self.producer.waker) |waker| waker.wake();
        }

        fn writeText(self: *Self, text: []const u8) void {
            self.writeByte(@intFromEnum(Tag.text));
            self.writeLength(text.len);
            self.writeBytes(text);
        }

        fn writeToolCall(self: *Self, call: ToolCall) void {
            self.writeByte(@intFromEnum(Tag.tool_call));
            for ([_][]const u8{ call.id, call.name, call.arguments }) |part| self.writeLength(part.len);
            for ([_][]const u8{ call.id, call.name, call.arguments }) |part| self.writeBytes(part);
        }

        fn writeEnded(self: *Self, ending: Piece.Ending) void {
            self.writeByte(@intFromEnum(Tag.ended));
            self.writeByte(@intFromEnum(ending));
        }

        fn writeByte(self: *Self, byte: u8) void {
            self.writeBytes(&.{byte});
        }

        fn writeLength(self: *Self, length: usize) void {
            var little_endian: [4]u8 = undefined;
            std.mem.writeInt(u32, &little_endian, @intCast(length), .little);
            self.writeBytes(&little_endian);
        }

        fn writeBytes(self: *Self, bytes: []const u8) void {
            const start = self.producer.head % answer_bytes;
            const first = @min(bytes.len, answer_bytes - start);
            @memcpy(self.ring[start..][0..first], bytes[0..first]);
            @memcpy(self.ring[0 .. bytes.len - first], bytes[first..]);
            self.producer.head +%= bytes.len;
        }

        pub fn zuiSwap(self: *Self) void {
            self.taken_len = 0;
            if (!self.shared.fresh.swap(false, .acq_rel)) return;
            const start = self.shared.swapped_up_to.load(.monotonic);
            const end = self.shared.published_up_to.load(.acquire);
            const length = end -% start;
            const ring_start = start % answer_bytes;
            const first = @min(length, answer_bytes - ring_start);
            @memcpy(self.taken[0..first], self.ring[ring_start..][0..first]);
            @memcpy(self.taken[first..length], self.ring[0 .. length - first]);
            self.taken_len = @intCast(length);
            self.shared.swapped_up_to.store(end, .release);
        }

        pub fn zuiView(self: *Self) View {
            return .{ .answers = self };
        }

        pub fn zuiDelivery(self: *const Self, delivery: *Delivery) void {
            delivery.len = self.taken_len;
            @memcpy(delivery.bytes[0..self.taken_len], self.taken[0..self.taken_len]);
        }

        /// Makes the recorded pieces readable without the ring, so replay
        /// must not run a model alongside.
        pub fn zuiInject(self: *Self, delivery: *const Delivery) void {
            self.taken_len = delivery.len;
            @memcpy(self.taken[0..delivery.len], delivery.slice());
        }

        pub fn zuiPending(self: *const Self) bool {
            return self.shared.fresh.load(.monotonic);
        }

        pub fn zuiRefusedCount(self: *Self) u32 {
            return self.producer.refused.swap(0, .monotonic);
        }
    };
}

/// The pieces one swap took, decoded where they lie. Bytes that are not
/// pieces, as a damaged recording may hold, end the iteration.
pub const PieceIterator = struct {
    bytes: []const u8,
    position: usize = 0,

    pub fn next(self: *PieceIterator) ?Piece {
        const tag = std.enums.fromInt(Tag, self.takeByte() orelse return null) orelse return self.stop();
        switch (tag) {
            .text => {
                const length = self.takeLength() orelse return self.stop();
                return .{ .text = self.takeBytes(length) orelse return self.stop() };
            },
            .tool_call => {
                var lengths: [3]usize = undefined;
                for (&lengths) |*length| length.* = self.takeLength() orelse return self.stop();
                var parts: [3][]const u8 = undefined;
                for (&parts, lengths) |*part, length| part.* = self.takeBytes(length) orelse return self.stop();
                return .{ .tool_call = .{ .id = parts[0], .name = parts[1], .arguments = parts[2] } };
            },
            .ended => {
                const ending = std.enums.fromInt(Piece.Ending, self.takeByte() orelse return self.stop()) orelse return self.stop();
                return .{ .ended = ending };
            },
        }
    }

    fn stop(self: *PieceIterator) ?Piece {
        self.position = self.bytes.len;
        return null;
    }

    fn takeByte(self: *PieceIterator) ?u8 {
        const bytes = self.takeBytes(1) orelse return null;
        return bytes[0];
    }

    fn takeLength(self: *PieceIterator) ?usize {
        const bytes = self.takeBytes(4) orelse return null;
        return std.mem.readInt(u32, bytes[0..4], .little);
    }

    fn takeBytes(self: *PieceIterator, length: usize) ?[]const u8 {
        if (self.bytes.len - self.position < length) return null;
        defer self.position += length;
        return self.bytes[self.position..][0..length];
    }
};

/// The longest prefix of `text` of at most `limit` bytes that does not
/// split a UTF-8 sequence.
fn utf8Prefix(text: []const u8, limit: usize) []const u8 {
    if (text.len <= limit) return text;
    var end = limit;
    while (end > 0 and text[end] & 0b1100_0000 == 0b1000_0000) end -= 1;
    return text[0..end];
}
