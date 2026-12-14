//! ```sh
//! zig build counts                             # each scenario's instructions per frame for building its primitives, under Callgrind
//! zig build counts -- --json counts.json       # also save them
//! zig build counts -- --compare parent.json    # fail on more than 2% growth over a saved run
//! ```
//!
//! Needs x86_64 Linux with Valgrind. One CPU model, so counts match on
//! every machine. Only instructions can fail `--compare`: the simulated
//! misses only show direction.

const std = @import("std");
const callgrind = std.valgrind.callgrind;
const Io = std.Io;
const scenarios = @import("scenarios.zig");
const callgrind_counts = @import("zui_bench_callgrind_counts");

pub const Scenarios = scenarios.Scenarios;

pub const Phase = enum { build };

/// Callgrind collects only while the counted frames build.
pub fn runCounted(comptime Scenario: type, io: Io, gpa: std.mem.Allocator, _: Phase) !void {
    const frames = try gpa.create(scenarios.Frames(Scenario));
    defer gpa.destroy(frames);
    try frames.init(gpa, io);
    defer frames.deinit(gpa);
    for (0..callgrind_counts.warmup_frames + callgrind_counts.counted_frames) |frame_index| {
        const counted = frame_index >= callgrind_counts.warmup_frames;
        const frame = frames.nextFrame();
        if (counted) callgrind.toggleCollect();
        frames.build(frame);
        if (counted) callgrind.toggleCollect();
        frames.release(frame);
    }
}

pub fn main(init: std.process.Init) !void {
    return callgrind_counts.main(@This(), init);
}
