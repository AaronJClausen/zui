const std = @import("std");
const zui = @import("zui");
const zui_clock = @import("zui_clock");
const samples = @import("sample.zig");

const BasicSample = samples.BasicSample;
const DetailedSample = samples.DetailedSample;
const limit_room = samples.limit_room;

pub const format_version: u32 = 1;
pub const ready_magic: u32 = 0x7a75_6973;
/// The alignment of a ring's memory.
pub const ring_alignment = 64;

/// What a ring's ticks count: `zui_clock.Source`'s, or a replaced clock's nanoseconds.
pub const ClockKind = enum(u32) { rdtsc = 0, cntvct_el0 = 1, monotonic = 2, replaced = 3, _ };

/// What a ring says of its application, written once.
pub const Header = extern struct {
    /// `ready_magic`, stored last; 0 until then.
    magic: u32,
    version: u32,
    level: zui.StatsLevel,
    clock: ClockKind,
    /// How many slots, a power of two.
    capacity: u32,
    slot_bytes: u32,
    process: u32,
    name_bytes: u32,
    calibration: zui_clock.Pair,
    started_unix_ns: i64,
    reserved: u64 = 0,
    name: [64]u8,
    /// The main context's value of each `zui.Limit`, by its position.
    limits: [limit_room]u32,
    reserved_limits: [7]u32 = @splat(0),
};

/// What changes in a ring beside its slots, on a cache line of its own.
pub const Control = extern struct {
    /// The number of the newest sample; 0 before the first.
    head: u32,
    /// The turns of the application's loop so far, those that drew nothing too.
    wakes: u32,
    state: State,
    reserved: [13]u32 = @splat(0),
};

pub const State = enum(u32) { open = 0, closed = 1, _ };

/// One sample and its number, in whole cache lines.
pub fn Slot(comptime at: zui.StatsLevel) type {
    return extern struct {
        sequence: u32,
        reserved: u32 = 0,
        sample: samples.SampleOf("Slot", at),
    };
}

/// How many samples a ring keeps.
pub const RingFrames = enum(u32) { frames_128 = 128, frames_512 = 512, frames_2048 = 2048, frames_8192 = 8192 };

const slots_offset = @sizeOf(Header) + @sizeOf(Control);
const being_written: u32 = 0x8000_0000;

/// The bytes a ring needs at `.basic` or `.detailed`.
pub fn ringBytes(at: zui.StatsLevel, frames: RingFrames) usize {
    return slots_offset + @as(usize, @intFromEnum(frames)) * slotBytes(at).?;
}

fn slotBytes(level: zui.StatsLevel) ?u32 {
    return switch (level) {
        .basic => @sizeOf(Slot(.basic)),
        .detailed => @sizeOf(Slot(.detailed)),
        else => null,
    };
}

/// Writes one application's samples into a ring, never waiting for a reader.
///
/// ```zig
/// var writer: zui_stats.Writer(.basic) = try .init(ring, start);
/// writer.woke();
/// writer.write(&sample);
/// writer.close();
/// ```
pub fn Writer(comptime at: zui.StatsLevel) type {
    const WrittenSample = samples.SampleOf("Writer", at);
    return struct {
        const Self = @This();

        control: *Control,
        slots: []Slot(at),
        newest: u32 = 0,
        turns: u32 = 0,

        pub const Start = struct {
            /// The application's name, cut to 64 bytes at a character.
            name: []const u8,
            process: u32,
            clock: ClockKind,
            calibration: zui_clock.Pair,
            started_unix_ns: i64,
            /// The main context's value of each `zui.Limit`, by its position.
            limits: [limit_room]u32,
            frames: RingFrames,
        };

        /// Zeroes `ring` and makes it ready for readers.
        pub fn init(ring: []align(ring_alignment) u8, start: Start) error{RingTooSmall}!Self {
            const bytes = ringBytes(at, start.frames);
            if (ring.len < bytes) return error.RingTooSmall;
            for (wordsIn(ring[0..bytes])) |*word| @atomicStore(u32, word, 0, .monotonic);

            const name = cutAtCharacter(start.name, @FieldType(Header, "name"));
            var header: Header = .{
                .magic = 0,
                .version = format_version,
                .level = at,
                .clock = start.clock,
                .capacity = @intFromEnum(start.frames),
                .slot_bytes = @sizeOf(Slot(at)),
                .process = start.process,
                .name_bytes = @intCast(name.len),
                .calibration = start.calibration,
                .started_unix_ns = start.started_unix_ns,
                .name = @splat(0),
                .limits = start.limits,
            };
            @memcpy(header.name[0..name.len], name);
            storeWords(wordsIn(ring[0..@sizeOf(Header)]), wordsOf(&header), .monotonic);
            const published: *Header = @ptrCast(ring.ptr);
            @atomicStore(u32, &published.magic, ready_magic, .release);

            const slots: [*]Slot(at) = @ptrCast(@alignCast(ring.ptr + slots_offset));
            return .{
                .control = @ptrCast(@alignCast(ring.ptr + @sizeOf(Header))),
                .slots = slots[0..@intFromEnum(start.frames)],
            };
        }

        /// Counts one turn of the application's loop.
        pub fn woke(self: *Self) void {
            self.turns +%= 1;
            @atomicStore(u32, &self.control.wakes, self.turns, .monotonic);
        }

        /// Publishes one frame's sample over the oldest.
        pub fn write(self: *Self, sample: *const WrittenSample) void {
            self.newest +%= 1;
            const number = self.newest;
            const slot = &self.slots[number & (self.slots.len - 1)];
            @atomicStore(u32, &slot.sequence, number ^ being_written, .monotonic);
            // A reader that loads one of these words also sees the slot marked, so it refuses the slot.
            storeWords(wordsOf(&slot.sample), wordsOf(sample), .release);
            @atomicStore(u32, &slot.sequence, number, .release);
            @atomicStore(u32, &self.control.head, number, .release);
        }

        /// Tells readers that no more samples come.
        pub fn close(self: *Self) void {
            @atomicStore(State, &self.control.state, .closed, .release);
        }
    };
}

/// Reads a ring another thread or process writes, trusting none of its bytes
/// and writing nothing to it.
///
/// ```zig
/// var reader: zui_stats.Reader = try .open(ring);
/// while (reader.next()) |sample| chart.add(sample);
/// if (reader.lost > 0) chart.showGap(reader.lost);
/// ```
pub const Reader = struct {
    /// Copied when the ring was opened.
    header: Header,
    /// Samples overwritten before they were read.
    lost: u64 = 0,
    ring: []align(ring_alignment) const u8,
    last_number: u32,

    pub const OpenError = error{ NotReady, NotARing, UnsupportedVersion, Malformed };

    /// Begins at the oldest sample kept.
    pub fn open(ring: []align(ring_alignment) const u8) OpenError!Reader {
        if (ring.len < slots_offset) return error.Malformed;
        const published: *const Header = @ptrCast(ring.ptr);
        switch (@atomicLoad(u32, &published.magic, .acquire)) {
            0 => return error.NotReady,
            ready_magic => {},
            else => return error.NotARing,
        }
        var header: Header = undefined;
        loadWords(wordsOf(&header), wordsIn(ring[0..@sizeOf(Header)]), .monotonic);

        if (header.version != format_version) return error.UnsupportedVersion;
        const slot_bytes = slotBytes(header.level) orelse return error.Malformed;
        const frames = std.enums.fromInt(RingFrames, header.capacity) orelse return error.Malformed;
        if (header.slot_bytes != slot_bytes or header.name_bytes > header.name.len) return error.Malformed;
        if (ring.len < ringBytes(header.level, frames)) return error.Malformed;

        var reader: Reader = .{ .header = header, .ring = ring, .last_number = 0 };
        const head = reader.newestNumber();
        const readable = header.capacity - 1;
        // Until the numbers wrap, a head this small means the older slots were never written.
        const last_slot = reader.sequenceOf(readable);
        const numbers_wrapped = @atomicLoad(u32, last_slot, .acquire) == std.math.maxInt(u32);
        if (head >= readable or numbers_wrapped) reader.last_number = head -% readable;
        return reader;
    }

    /// The next sample, oldest first; at `basic`, what only a detailed sample holds is zero.
    pub fn next(self: *Reader) ?DetailedSample {
        const head = self.newestNumber();
        const readable = self.header.capacity - 1;
        if (head -% self.last_number > readable) {
            const newest_skipped = head -% readable;
            self.lost +|= newest_skipped -% self.last_number;
            self.last_number = newest_skipped;
        }
        while (self.last_number != head) {
            self.last_number +%= 1;
            if (self.copySample(self.last_number)) |sample| return sample;
            self.lost +|= 1;
        }
        return null;
    }

    /// The turns of the application's loop so far, those that drew nothing too.
    pub fn wakes(self: *const Reader) u32 {
        return @atomicLoad(u32, &self.control().wakes, .monotonic);
    }

    /// `closed` once the application stopped writing in good order.
    pub fn state(self: *const Reader) State {
        return @atomicLoad(State, &self.control().state, .acquire);
    }

    /// A duration in the ring's ticks as nanoseconds, by the rate between the
    /// header's pair and `now`, a pair the viewer takes from the same clocks.
    pub fn nanoseconds(self: *const Reader, ticks: u64, now: zui_clock.Pair) u64 {
        switch (self.header.clock) {
            .monotonic, .replaced => return ticks,
            else => {},
        }
        const elapsed_ticks = now.ticks -| self.header.calibration.ticks;
        const elapsed_nanoseconds = now.nanoseconds -| self.header.calibration.nanoseconds;
        if (elapsed_ticks == 0 or elapsed_nanoseconds == 0) return ticks;
        return std.math.lossyCast(u64, @as(u128, ticks) * elapsed_nanoseconds / elapsed_ticks);
    }

    fn copySample(self: *const Reader, number: u32) ?DetailedSample {
        const sequence = self.sequenceOf(number);
        if (@atomicLoad(u32, sequence, .acquire) != number) return null;
        var sample = std.mem.zeroes(DetailedSample);
        const sample_bytes = self.header.slot_bytes - @offsetOf(Slot(.basic), "sample");
        const sample_offset = self.slotOffset(number) + @offsetOf(Slot(.basic), "sample");
        const stored: []align(@alignOf(BasicSample)) const u8 = @alignCast(self.ring[sample_offset..][0..sample_bytes]);
        loadWords(wordsOf(&sample)[0 .. sample_bytes / @sizeOf(u32)], wordsIn(stored), .acquire);
        if (@atomicLoad(u32, sequence, .monotonic) != number) return null;
        return sample;
    }

    fn newestNumber(self: *const Reader) u32 {
        return @atomicLoad(u32, &self.control().head, .acquire);
    }

    fn control(self: *const Reader) *const Control {
        return @ptrCast(@alignCast(self.ring.ptr + @sizeOf(Header)));
    }

    fn sequenceOf(self: *const Reader, number: u32) *const u32 {
        return @ptrCast(@alignCast(self.ring.ptr + self.slotOffset(number)));
    }

    fn slotOffset(self: *const Reader, number: u32) usize {
        return slots_offset + @as(usize, number & (self.header.capacity - 1)) * self.header.slot_bytes;
    }
};

comptime {
    std.debug.assert(@offsetOf(Slot(.basic), "sample") == @offsetOf(Slot(.detailed), "sample"));
}

fn wordsIn(bytes: anytype) @TypeOf(std.mem.bytesAsSlice(u32, bytes)) {
    return std.mem.bytesAsSlice(u32, bytes);
}

fn wordsOf(value: anytype) @TypeOf(wordsIn(std.mem.asBytes(value))) {
    return wordsIn(std.mem.asBytes(value));
}

inline fn storeWords(into: anytype, from: anytype, comptime order: std.builtin.AtomicOrder) void {
    for (into, from) |*word, value| @atomicStore(u32, word, value, order);
}

inline fn loadWords(into: anytype, from: anytype, comptime order: std.builtin.AtomicOrder) void {
    for (into, from) |*word, *stored| word.* = @atomicLoad(u32, stored, order);
}

fn cutAtCharacter(text: []const u8, comptime Room: type) []const u8 {
    const room = @typeInfo(Room).array.len;
    if (text.len <= room) return text;
    var end: usize = room;
    while (end > 0 and text[end] & 0xc0 == 0x80) end -= 1;
    return text[0..end];
}
