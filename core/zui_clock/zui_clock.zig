//! The processor's counter where it runs at a constant rate, the monotonic
//! clock elsewhere, and their calibration.
//!
//! ```zig
//! const source = zui_clock.detect();
//! const first = zui_clock.calibrate(source, io);
//! const began = zui_clock.read(source, io);
//! work();
//! const ticks = zui_clock.read(source, io) - began;
//! const rate = zui_clock.ticksPerNanosecond(first, zui_clock.calibrate(source, io));
//! ```

const std = @import("std");
const builtin = @import("builtin");

const is_x86 = builtin.cpu.arch == .x86 or builtin.cpu.arch == .x86_64;
const is_aarch64 = builtin.cpu.arch == .aarch64 or builtin.cpu.arch == .aarch64_be;

/// What a clock's ticks count; a tick of `monotonic` is a nanosecond.
pub const Source = enum(u8) { rdtsc = 0, cntvct_el0 = 1, monotonic = 2 };

/// One instant on a clock and on the monotonic clock.
pub const Pair = extern struct {
    ticks: u64,
    nanoseconds: u64,
};

/// The best source this machine has.
pub fn detect() Source {
    if (is_x86) return if (hasInvariantTimestampCounter()) .rdtsc else .monotonic;
    if (is_aarch64) return .cntvct_el0;
    return .monotonic;
}

/// The clock's ticks now; a source this processor lacks reads the monotonic clock through `io`.
pub inline fn read(source: Source, io: std.Io) u64 {
    if (is_x86) {
        if (source == .rdtsc) return readTimestampCounter();
    } else if (is_aarch64) {
        if (source == .cntvct_el0) return readVirtualCounter();
    }
    return monotonicNanoseconds(io);
}

/// The monotonic clock, which every process of the machine shares.
pub fn monotonicNanoseconds(io: std.Io) u64 {
    return std.math.lossyCast(u64, std.Io.Timestamp.now(io, .awake).toNanoseconds());
}

/// Reads both clocks together, keeping the closest of five tries.
pub fn calibrate(source: Source, io: std.Io) Pair {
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

/// The clock's rate between two pairs, or 1 when either clock stood still.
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

/// The four registers of one CPUID call.
pub const CpuidLeaf = struct { eax: u32, ebx: u32, ecx: u32, edx: u32 };

/// Runs CPUID for `leaf` and `subleaf`; x86 only.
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

/// The last of CPUID's extended leaves this processor answers; x86 only.
pub fn highestExtendedLeaf() u32 {
    return cpuid(0x8000_0000, 0).eax;
}

fn hasInvariantTimestampCounter() bool {
    if (highestExtendedLeaf() < 0x8000_0007) return false;
    const invariant_tsc_bit = 8;
    return (cpuid(0x8000_0007, 0).edx >> invariant_tsc_bit) & 1 == 1;
}

test {
    _ = @import("tests.zig");
}
