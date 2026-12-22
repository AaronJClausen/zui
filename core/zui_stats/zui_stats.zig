//! An application's frame statistics, one sample a frame in a ring another
//! thread or process reads while the application runs.
//!
//! ```zig
//! const ring = try gpa.alignedAlloc(u8, .fromByteUnits(zui_stats.ring_alignment), zui_stats.ringBytes(.basic, .frames_512));
//! var writer: zui_stats.Writer(.basic) = try .init(ring, start);
//! writer.write(&sample);
//!
//! var reader: zui_stats.Reader = try .open(ring);
//! while (reader.next()) |read| chart.add(read);
//! ```

const std = @import("std");
const zui = @import("zui");
const zui_clock = @import("zui_clock");
const build_options = @import("zui_stats_options");
const samples = @import("sample.zig");
const rings = @import("ring.zig");

/// The build's level, from `-Dzui-stats`.
pub const level: zui.StatsLevel = @field(zui.StatsLevel, @tagName(build_options.level));
pub const enabled = level != .off;

pub const limit_room = samples.limit_room;
pub const zone_room = samples.zone_room;
pub const checkRooms = samples.checkRooms;
pub const BasicSample = samples.BasicSample;
pub const DetailedSample = samples.DetailedSample;
pub const Sample = samples.Sample;
pub const FrameReason = samples.FrameReason;
pub const NextKind = samples.NextKind;
pub const Flags = samples.Flags;

pub const format_version = rings.format_version;
pub const ready_magic = rings.ready_magic;
pub const ring_alignment = rings.ring_alignment;
pub const ClockKind = rings.ClockKind;
pub const Header = rings.Header;
pub const Control = rings.Control;
pub const State = rings.State;
pub const Slot = rings.Slot;
pub const RingFrames = rings.RingFrames;
pub const ringBytes = rings.ringBytes;
pub const Writer = rings.Writer;
pub const Reader = rings.Reader;

/// What a sample's times are read from.
pub const Clock = union(enum) {
    machine: struct { source: zui_clock.Source, io: std.Io },
    /// Nanoseconds, never decreasing.
    replaced: *const fn () u64,

    pub inline fn read(self: Clock) u64 {
        return switch (self) {
            .machine => |machine| zui_clock.read(machine.source, machine.io),
            .replaced => |nanoseconds| nanoseconds(),
        };
    }
};

/// A tracer that sums each zone's ticks for a frame and passes the zone on to
/// `Inner`, a tracer or `void`. Nothing is timed before `useClock`.
///
/// ```zig
/// const Timer = zui_stats.ZoneTimer(zui_tracy.Tracer);
/// const Ui = zui.Context(.{ .Text = Fonts, .features = .{ .Tracer = Timer } });
///
/// Timer.useClock(.{ .machine = .{ .source = zui_clock.detect(), .io = io } });
/// ```
pub fn ZoneTimer(comptime Inner: type) type {
    const inner_is_tracer = Inner == void or (@typeInfo(Inner) == .@"struct" and @hasDecl(Inner, "zuiBegin") and @hasDecl(Inner, "zuiEnd"));
    if (!inner_is_tracer) @compileError("zui_stats: ZoneTimer passes its zones on to a tracer or to void, got " ++ @typeName(Inner));
    return struct {
        const InnerSpan = if (Inner == void) void else @TypeOf(Inner.zuiBegin(zui.TraceZone.begin_frame));

        var frame_clock: ?Clock = null;
        threadlocal var frame_ticks: std.EnumArray(zui.TraceZone, u64) = .initFill(0);

        pub const Span = struct {
            zone: zui.TraceZone,
            began: ?u64,
            inner: InnerSpan,
        };

        /// Times zones by `clock`. Call it before the first frame.
        pub fn useClock(clock: Clock) void {
            frame_clock = clock;
        }

        /// The ticks this thread spent in each zone since its last `begin_frame`.
        pub fn frameTicks() std.EnumArray(zui.TraceZone, u64) {
            return frame_ticks;
        }

        pub fn zuiBegin(comptime zone: zui.TraceZone) Span {
            if (zone == .begin_frame) frame_ticks = .initFill(0);
            const inner = if (Inner == void) {} else Inner.zuiBegin(zone);
            return .{ .zone = zone, .began = if (frame_clock) |clock| clock.read() else null, .inner = inner };
        }

        pub fn zuiEnd(span: Span) void {
            if (span.began) |began| frame_ticks.getPtr(span.zone).* +|= frame_clock.?.read() -| began;
            if (Inner != void) Inner.zuiEnd(span.inner);
        }
    };
}

test {
    _ = @import("tests.zig");
}
