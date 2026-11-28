const std = @import("std");
const builtin = @import("builtin");
const format = @import("trace_format.zig");

const is_x86 = builtin.cpu.arch == .x86 or builtin.cpu.arch == .x86_64;
const is_aarch64 = builtin.cpu.arch == .aarch64 or builtin.cpu.arch == .aarch64_be;

/// The processor's counter when it runs at a constant rate, the monotonic
/// clock otherwise.
pub fn detect() format.ClockSource {
    if (is_x86) return if (hasInvariantTimestampCounter()) .rdtsc else .monotonic;
    if (is_aarch64) return .cntvct_el0;
    return .monotonic;
}

/// A reading of `source`; the monotonic clock is read through `io`, in
/// nanoseconds.
pub inline fn read(source: format.ClockSource, io: std.Io) u64 {
    if (is_x86) {
        if (source == .rdtsc) return readTimestampCounter();
    } else if (is_aarch64) {
        return readVirtualCounter();
    }
    return monotonicNanoseconds(io);
}

pub fn monotonicNanoseconds(io: std.Io) u64 {
    return std.math.lossyCast(u64, std.Io.Timestamp.now(io, .awake).toNanoseconds());
}

pub fn wallClockNanoseconds(io: std.Io) i64 {
    return std.math.lossyCast(i64, std.Io.Timestamp.now(io, .real).toNanoseconds());
}

/// A reading of the clock and of the monotonic clock taken together.
pub const Pair = struct {
    ticks: u64,
    nanoseconds: u64,
};

/// Of five readings of the clock, each between two of the monotonic clock,
/// the one whose monotonic readings were closest.
pub fn calibrate(source: format.ClockSource, io: std.Io) Pair {
    var best: Pair = undefined;
    var narrowest: u64 = std.math.maxInt(u64);
    for (0..5) |_| {
        const before = monotonicNanoseconds(io);
        const ticks = read(source, io);
        const after = monotonicNanoseconds(io);
        const width = after -| before;
        if (width < narrowest) {
            narrowest = width;
            best = .{ .ticks = ticks, .nanoseconds = before + width / 2 };
        }
    }
    return best;
}

/// The clock's ticks per nanosecond between two calibrations; 1 when they
/// are too close to tell.
pub fn ticksPerNanosecond(first: Pair, second: Pair) f64 {
    const nanoseconds = second.nanoseconds -| first.nanoseconds;
    const ticks = second.ticks -| first.ticks;
    if (nanoseconds == 0 or ticks == 0) return 1;
    return @as(f64, @floatFromInt(ticks)) / @as(f64, @floatFromInt(nanoseconds));
}

fn readTimestampCounter() u64 {
    var low: u32 = undefined;
    var high: u32 = undefined;
    asm volatile ("rdtsc"
        : [low] "={eax}" (low),
          [high] "={edx}" (high),
    );
    return (@as(u64, high) << 32) | low;
}

fn readVirtualCounter() u64 {
    return asm volatile ("mrs %[ticks], cntvct_el0"
        : [ticks] "=r" (-> u64),
    );
}

pub const CpuidLeaf = struct { eax: u32, ebx: u32, ecx: u32, edx: u32 };

pub fn cpuid(leaf: u32, subleaf: u32) CpuidLeaf {
    var eax: u32 = undefined;
    var ebx: u32 = undefined;
    var ecx: u32 = undefined;
    var edx: u32 = undefined;
    asm volatile ("cpuid"
        : [eax] "={eax}" (eax),
          [ebx] "={ebx}" (ebx),
          [ecx] "={ecx}" (ecx),
          [edx] "={edx}" (edx),
        : [leaf] "{eax}" (leaf),
          [subleaf] "{ecx}" (subleaf),
    );
    return .{ .eax = eax, .ebx = ebx, .ecx = ecx, .edx = edx };
}

pub fn highestExtendedLeaf() u32 {
    return cpuid(0x8000_0000, 0).eax;
}

fn hasInvariantTimestampCounter() bool {
    if (highestExtendedLeaf() < 0x8000_0007) return false;
    const invariant_tsc_bit = 8;
    return (cpuid(0x8000_0007, 0).edx >> invariant_tsc_bit) & 1 == 1;
}
