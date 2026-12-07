const std = @import("std");
const zui_wire = @import("zui_wire");

/// The most bytes one frame is written in: at least a key frame of every
/// command.
pub const largest_frame_bytes = 4 << 20;

/// The browser's end of a wire stream of `Ui`'s frames, received in pieces of
/// any size.
///
/// ```zig
/// var stream: FrameStream(Ui) = try .init(gpa, .{});
/// // As each piece arrives:
/// try stream.receive(piece);
/// // Before drawing:
/// var newest: ?*const FrameStream(Ui).Frame = null;
/// while (try stream.nextFrame()) |frame| newest = frame;
/// ```
pub fn FrameStream(comptime Ui: type) type {
    return struct {
        const Self = @This();

        pub const Decoder = zui_wire.Decoder(Ui);
        /// Valid until the next frame is decoded.
        pub const Frame = Decoder.Frame;

        pub const Options = struct {
            capacity: zui_wire.Capacity = .of(Ui),
            /// The most bytes held of messages that have not arrived whole,
            /// so at least the largest message the stream carries.
            max_pending_bytes: usize = largest_frame_bytes,
            /// `zui_wire.fingerprintOf(&text)` of the fonts this end draws with. A
            /// stream measured with others is refused.
            fingerprint: ?u64 = null,
        };

        pub const ReceiveError = error{
            /// More bytes arrived than `max_pending_bytes` holds. `nextFrame` makes
            /// room, unless one message is larger than that.
            CapacityExceeded,
        };

        pub const FrameError = zui_wire.HeaderError || error{
            UnexpectedRecord,
        };

        decoder: Decoder,
        pending: []u8,
        pending_end: usize = 0,
        read_start: usize = 0,
        fingerprint: ?u64,
        header_read: bool = false,

        pub fn init(gpa: std.mem.Allocator, options: Options) std.mem.Allocator.Error!Self {
            var decoder: Decoder = try .init(gpa, options.capacity);
            errdefer decoder.deinit(gpa);
            return .{ .decoder = decoder, .pending = try gpa.alloc(u8, options.max_pending_bytes), .fingerprint = options.fingerprint };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            gpa.free(self.pending);
            self.decoder.deinit(gpa);
        }

        pub fn receive(self: *Self, bytes: []const u8) ReceiveError!void {
            const room = try self.roomFor(bytes.len);
            @memcpy(room, bytes);
            self.received(bytes.len);
        }

        /// For a transport that writes the bytes in place, then calls
        /// `received(count)`.
        pub fn roomFor(self: *Self, count: usize) ReceiveError![]u8 {
            self.dropRead();
            if (count > self.pending.len - self.pending_end) return error.CapacityExceeded;
            return self.pending[self.pending_end..][0..count];
        }

        pub fn received(self: *Self, count: usize) void {
            std.debug.assert(count <= self.pending.len - self.pending_end);
            self.pending_end += count;
        }

        /// Null until a whole frame has arrived. Decode every frame, even to
        /// draw only the newest: each is written as changes from the one before.
        pub fn nextFrame(self: *Self) FrameError!?*const Frame {
            if (!self.header_read) {
                var header: std.Io.Reader = .fixed(self.unread());
                zui_wire.readHeader(&header, self.fingerprint) catch |err| return self.waitingFor(err);
                self.read_start += header.seek;
                self.header_read = true;
            }
            var reader: std.Io.Reader = .fixed(self.unread());
            const message = (self.decoder.next(&reader) catch |err| return self.waitingFor(err)) orelse return null;
            self.read_start += reader.seek;
            return switch (message) {
                .frame => |frame| frame,
                .record => error.UnexpectedRecord,
            };
        }

        fn unread(self: *const Self) []const u8 {
            return self.pending[self.read_start..self.pending_end];
        }

        /// At `EndOfStream` the decoder is left as it was, to read the message
        /// again whole.
        fn waitingFor(self: *const Self, err: zui_wire.HeaderError) FrameError!?*const Frame {
            if (err != error.EndOfStream) return err;
            const message_fills_every_byte_held = self.unread().len == self.pending.len;
            return if (message_fills_every_byte_held) error.CapacityExceeded else null;
        }

        fn dropRead(self: *Self) void {
            if (self.read_start == 0) return;
            const unread_count = self.pending_end - self.read_start;
            std.mem.copyForwards(u8, self.pending[0..unread_count], self.pending[self.read_start..self.pending_end]);
            self.pending_end = unread_count;
            self.read_start = 0;
        }
    };
}
