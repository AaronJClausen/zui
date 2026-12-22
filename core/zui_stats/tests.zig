const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_clock = @import("zui_clock");
const zui_stats = @import("zui_stats.zig");

const testing = std.testing;

fn RingMemory(comptime level: zui.StatsLevel) type {
    return [zui_stats.ringBytes(level, .frames_128)]u8;
}

fn startNamed(comptime level: zui.StatsLevel, name: []const u8) zui_stats.Writer(level).Start {
    var limits: [zui_stats.limit_room]u32 = undefined;
    for (&limits, 1..) |*limit, value| limit.* = @intCast(value);
    return .{
        .name = name,
        .process = 48121,
        .clock = .rdtsc,
        .calibration = .{ .ticks = 1000, .nanoseconds = 500 },
        .started_unix_ns = 7,
        .limits = limits,
        .frames = .frames_128,
    };
}

fn wordsOf(value: anytype) []align(4) const u32 {
    return @alignCast(std.mem.bytesAsSlice(u32, std.mem.asBytes(value)));
}

/// Every word depends on `seed` and its place, so a sample mixed from two shows.
fn sampleOf(comptime level: zui.StatsLevel, seed: u32) zui_stats.Sample(level) {
    var sample: zui_stats.Sample(level) = undefined;
    for (std.mem.bytesAsSlice(u32, std.mem.asBytes(&sample)), 0..) |*word, place| word.* = seed *% 0x9e37_79b1 +% @as(u32, @intCast(place));
    return sample;
}

fn seedOf(sample: *const zui_stats.DetailedSample) u32 {
    return wordsOf(sample)[0] *% inverse_of_multiplier;
}

const inverse_of_multiplier: u32 = inverse: {
    var inverse: u32 = 1;
    for (0..5) |_| inverse *%= 2 -% 0x9e37_79b1 *% inverse;
    break :inverse inverse;
};

fn expectSample(comptime level: zui.StatsLevel, seed: u32, read: ?zui_stats.DetailedSample) !void {
    const sample = read orelse return error.NoSample;
    const written = sampleOf(level, seed);
    const words = wordsOf(&sample);
    try testing.expectEqualSlices(u32, wordsOf(&written), words[0..wordsOf(&written).len]);
    for (words[wordsOf(&written).len..]) |word| try testing.expectEqual(@as(u32, 0), word);
}

test "zui_stats' samples keep their layout" {
    const Offsets = struct { name: []const u8, offset: usize };
    const basic = [_]Offsets{
        .{ .name = "frame", .offset = 0 },                .{ .name = "began", .offset = 8 },
        .{ .name = "begun", .offset = 16 },               .{ .name = "declared", .offset = 24 },
        .{ .name = "ended", .offset = 32 },               .{ .name = "observed", .offset = 40 },
        .{ .name = "handed_over", .offset = 48 },         .{ .name = "loaded", .offset = 56 },
        .{ .name = "now_ns", .offset = 64 },              .{ .name = "next_at_ns", .offset = 72 },
        .{ .name = "first_dropped_id", .offset = 80 },    .{ .name = "window", .offset = 88 },
        .{ .name = "refresh_ns", .offset = 92 },          .{ .name = "submit_ticks", .offset = 96 },
        .{ .name = "wakes", .offset = 100 },              .{ .name = "elements", .offset = 104 },
        .{ .name = "commands", .offset = 108 },           .{ .name = "texts_measured", .offset = 112 },
        .{ .name = "events", .offset = 116 },             .{ .name = "dropped_events", .offset = 120 },
        .{ .name = "dropped_text_bytes", .offset = 124 }, .{ .name = "exceeded", .offset = 128 },
        .{ .name = "refused_publishes", .offset = 132 },  .{ .name = "duplicate_ids", .offset = 136 },
        .{ .name = "reason", .offset = 140 },             .{ .name = "next", .offset = 141 },
        .{ .name = "flags", .offset = 142 },              .{ .name = "missing_icons", .offset = 143 },
        .{ .name = "lowered", .offset = 144 },            .{ .name = "lowered_corner_shapes", .offset = 146 },
        .{ .name = "needed", .offset = 148 },
    };
    try expectOffsets(zui_stats.BasicSample, 248, &basic);
    try expectOffsets(zui_stats.DetailedSample, 376, &[_]Offsets{
        .{ .name = "basic", .offset = 0 },
        .{ .name = "zone_ticks", .offset = 248 },
        .{ .name = "renderer_submit_ticks", .offset = 360 },
        .{ .name = "renderer_submit_ticks_per_second", .offset = 364 },
        .{ .name = "glyph_atlas_overflows", .offset = 368 },
        .{ .name = "layer_overflows", .offset = 372 },
    });
    try testing.expectEqual(@as(u8, 0b10_0001), @as(u8, @bitCast(zui_stats.Flags{ .unbalanced = true, .submits_on_render_thread = true })));
    try testing.expectEqual(@as(u8, 0b1_1110), @as(u8, @bitCast(zui_stats.Flags{ .clamped_colors = true, .sorted_whole_frame = true, .unordered_contexts = true, .zones_timed = true })));
}

test "zui_stats' ring keeps its layout" {
    const Offsets = struct { name: []const u8, offset: usize };
    try expectOffsets(zui_stats.Header, 256, &[_]Offsets{
        .{ .name = "magic", .offset = 0 },
        .{ .name = "version", .offset = 4 },
        .{ .name = "level", .offset = 8 },
        .{ .name = "clock", .offset = 12 },
        .{ .name = "capacity", .offset = 16 },
        .{ .name = "slot_bytes", .offset = 20 },
        .{ .name = "process", .offset = 24 },
        .{ .name = "name_bytes", .offset = 28 },
        .{ .name = "calibration", .offset = 32 },
        .{ .name = "started_unix_ns", .offset = 48 },
        .{ .name = "reserved", .offset = 56 },
        .{ .name = "name", .offset = 64 },
        .{ .name = "limits", .offset = 128 },
        .{ .name = "reserved_limits", .offset = 228 },
    });
    try expectOffsets(zui_stats.Control, 64, &[_]Offsets{
        .{ .name = "head", .offset = 0 },
        .{ .name = "wakes", .offset = 4 },
        .{ .name = "state", .offset = 8 },
        .{ .name = "reserved", .offset = 12 },
    });
    const slot_offsets = [_]Offsets{ .{ .name = "sequence", .offset = 0 }, .{ .name = "reserved", .offset = 4 }, .{ .name = "sample", .offset = 8 } };
    try expectOffsets(zui_stats.Slot(.basic), 256, &slot_offsets);
    try expectOffsets(zui_stats.Slot(.detailed), 384, &slot_offsets);
    try testing.expectEqual(@as(usize, 320 + 512 * 256), zui_stats.ringBytes(.basic, .frames_512));
    try testing.expectEqual(@as(usize, 320 + 8192 * 384), zui_stats.ringBytes(.detailed, .frames_8192));
    try testing.expectEqual(@as(u32, 1), zui_stats.format_version);
    try testing.expectEqual(@as(u32, 0x7a75_6973), zui_stats.ready_magic);
}

fn expectOffsets(comptime Struct: type, size: usize, comptime offsets: anytype) !void {
    try testing.expectEqual(size, @sizeOf(Struct));
    try testing.expectEqual(std.meta.fields(Struct).len, offsets.len);
    inline for (offsets) |field| try testing.expectEqual(field.offset, @offsetOf(Struct, field.name));
}

test "zui_stats' enums keep the order format version 1 gives them" {
    try expectTags(zui.StatsLevel, &.{ "off", "basic", "detailed" });
    try expectTags(zui_stats.ClockKind, &.{ "rdtsc", "cntvct_el0", "monotonic", "replaced" });
    try expectTags(zui_stats.State, &.{ "open", "closed" });
    try expectTags(zui_stats.FrameReason, &.{ "first", "redrawn", "input", "resized", "output_format", "source", "requested", "timer", "host", "unjudged" });
    try expectTags(zui_stats.NextKind, &.{ "immediately", "next_display_frame", "at", "on_event" });
    try expectTags(zui.OptionalCommand, &.{ "gradient", "shadow", "backdrop_blur", "transform", "material", "path" });
    try expectTags(zui.CornerShape, &.{ "round", "continuous", "chamfer" });
    try expectTags(zui.TraceZone, &.{
        "begin_frame",       "wait_for_frame", "evict_state", "apply_events",       "swap_sources", "relay", "end_frame",   "measure_text", "fit_widths",
        "distribute_widths", "wrap_text",      "fit_heights", "distribute_heights", "position",     "emit",  "sort_layers",
    });
    try expectTags(zui.Limit, &.{
        "max_elements",              "max_depth",            "max_text_bytes",     "max_render_commands",  "max_effects",          "state_slots",            "state_frames_until_eviction",
        "measure_cache_entries",     "string_cache_entries", "max_input_contacts", "max_events_per_frame", "max_text_input_bytes", "max_dropped_path_bytes", "parallel_measure_threshold",
        "parallel_measure_capacity", "exit_ghost_commands",  "max_path_points",    "max_paths",            "max_service_calls",    "max_streams",
    });
}

fn expectTags(comptime Enum: type, names: []const []const u8) !void {
    try testing.expectEqual(names.len, std.meta.fields(Enum).len);
    inline for (std.meta.fields(Enum), 0..) |field, position| {
        try testing.expectEqualStrings(names[position], field.name);
        try testing.expectEqual(position, field.value);
    }
}

test "zui_stats' build level is one of the option's three" {
    try testing.expectEqual(zui_stats.level != .off, zui_stats.enabled);
    try testing.expect(std.enums.tagName(zui.StatsLevel, zui_stats.level) != null);
}

fn expectRoundTrip(comptime level: zui.StatsLevel) !void {
    var memory: RingMemory(level) align(zui_stats.ring_alignment) = @splat(0xaa);
    var writer: zui_stats.Writer(level) = try .init(&memory, startNamed(level, "Harbor"));
    var reader: zui_stats.Reader = try .open(&memory);
    try testing.expectEqualStrings("Harbor", reader.header.name[0..reader.header.name_bytes]);
    try testing.expectEqual(level, reader.header.level);
    try testing.expectEqual(@as(u32, 48121), reader.header.process);
    try testing.expectEqual(@as(u32, 25), reader.header.limits[24]);
    try testing.expectEqual(@as(?zui_stats.DetailedSample, null), reader.next());

    for (1..4) |seed| writer.write(&sampleOf(level, @intCast(seed)));
    for (1..4) |seed| try expectSample(level, @intCast(seed), reader.next());
    try testing.expectEqual(@as(?zui_stats.DetailedSample, null), reader.next());
    try testing.expectEqual(@as(u64, 0), reader.lost);

    writer.woke();
    writer.woke();
    try testing.expectEqual(@as(u32, 2), reader.wakes());
    try testing.expectEqual(zui_stats.State.open, reader.state());
    writer.close();
    try testing.expectEqual(zui_stats.State.closed, reader.state());
}

test "a zui_stats reader reads what the writer wrote, a basic sample's rest zero" {
    try expectRoundTrip(.basic);
    try expectRoundTrip(.detailed);
}

test "a zui_stats reader that falls behind skips to the oldest sample safe to read and counts the rest" {
    var memory: RingMemory(.basic) align(zui_stats.ring_alignment) = undefined;
    var writer: zui_stats.Writer(.basic) = try .init(&memory, startNamed(.basic, "Harbor"));
    var reader: zui_stats.Reader = try .open(&memory);
    for (1..301) |seed| writer.write(&sampleOf(.basic, @intCast(seed)));
    var late_reader: zui_stats.Reader = try .open(&memory);
    for (174..301) |seed| {
        try expectSample(.basic, @intCast(seed), reader.next());
        try expectSample(.basic, @intCast(seed), late_reader.next());
    }
    try testing.expectEqual(@as(?zui_stats.DetailedSample, null), reader.next());
    try testing.expectEqual(@as(u64, 173), reader.lost);
    try testing.expectEqual(@as(u64, 0), late_reader.lost);
}

test "a torn zui_stats slot is refused and counted, and the next one read" {
    var memory: RingMemory(.basic) align(zui_stats.ring_alignment) = undefined;
    var writer: zui_stats.Writer(.basic) = try .init(&memory, startNamed(.basic, "Harbor"));
    var reader: zui_stats.Reader = try .open(&memory);
    for (1..5) |seed| writer.write(&sampleOf(.basic, @intCast(seed)));
    writer.slots[1].sequence = 1 ^ 0x8000_0000;
    writer.slots[3].sequence = 3 + 128;
    try expectSample(.basic, 2, reader.next());
    try testing.expectEqual(@as(u64, 1), reader.lost);
    try expectSample(.basic, 4, reader.next());
    try testing.expectEqual(@as(u64, 2), reader.lost);
}

test "zui_stats' numbers wrap past zero without a loss" {
    var memory: RingMemory(.basic) align(zui_stats.ring_alignment) = undefined;
    var writer: zui_stats.Writer(.basic) = try .init(&memory, startNamed(.basic, "Harbor"));
    writer.newest = std.math.maxInt(u32) - 200;
    for (0..190) |_| writer.write(&sampleOf(.basic, writer.newest +% 1));
    var reader: zui_stats.Reader = try .open(&memory);
    while (reader.next()) |_| {}
    for (0..20) |_| {
        writer.write(&sampleOf(.basic, writer.newest +% 1));
        try expectSample(.basic, writer.newest, reader.next());
    }
    try testing.expect(writer.newest < 20);
    try testing.expectEqual(@as(u64, 0), reader.lost);

    var reader_after_wrap: zui_stats.Reader = try .open(&memory);
    var number = writer.newest -% 126;
    for (0..127) |_| {
        try expectSample(.basic, number, reader_after_wrap.next());
        number +%= 1;
    }
    try testing.expectEqual(@as(u64, 0), reader_after_wrap.lost);
}

const HeaderEdit = struct {
    field: []const u8,
    value: u32,
    refused_as: zui_stats.Reader.OpenError,
};

test "a zui_stats reader refuses a ring whose header it cannot trust" {
    const edits = [_]HeaderEdit{
        .{ .field = "magic", .value = 0, .refused_as = error.NotReady },
        .{ .field = "magic", .value = @byteSwap(zui_stats.ready_magic), .refused_as = error.NotARing },
        .{ .field = "version", .value = zui_stats.format_version + 1, .refused_as = error.UnsupportedVersion },
        .{ .field = "level", .value = 0, .refused_as = error.Malformed },
        .{ .field = "level", .value = 3, .refused_as = error.Malformed },
        .{ .field = "level", .value = 2, .refused_as = error.Malformed },
        .{ .field = "capacity", .value = 0, .refused_as = error.Malformed },
        .{ .field = "capacity", .value = 127, .refused_as = error.Malformed },
        .{ .field = "capacity", .value = 512, .refused_as = error.Malformed },
        .{ .field = "capacity", .value = 0x8000_0000, .refused_as = error.Malformed },
        .{ .field = "slot_bytes", .value = 0, .refused_as = error.Malformed },
        .{ .field = "slot_bytes", .value = 384, .refused_as = error.Malformed },
        .{ .field = "slot_bytes", .value = 0xffff_ff00, .refused_as = error.Malformed },
        .{ .field = "name_bytes", .value = 65, .refused_as = error.Malformed },
    };
    inline for (edits) |header_edit| {
        var memory: RingMemory(.basic) align(zui_stats.ring_alignment) = undefined;
        _ = try zui_stats.Writer(.basic).init(&memory, startNamed(.basic, "Harbor"));
        const word: *u32 = @ptrCast(@alignCast(memory[@offsetOf(zui_stats.Header, header_edit.field)..][0..4]));
        word.* = header_edit.value;
        try testing.expectError(header_edit.refused_as, zui_stats.Reader.open(&memory));
    }
}

test "a zui_stats ring shorter than its header says is refused by both sides" {
    var memory: RingMemory(.basic) align(zui_stats.ring_alignment) = undefined;
    try testing.expectError(error.RingTooSmall, zui_stats.Writer(.basic).init(memory[0 .. memory.len - 1], startNamed(.basic, "Harbor")));
    _ = try zui_stats.Writer(.basic).init(&memory, startNamed(.basic, "Harbor"));
    for ([_]usize{ 0, 4, 319, 320, memory.len - 1 }) |length| {
        try testing.expectError(error.Malformed, zui_stats.Reader.open(memory[0..length]));
    }
}

test "a zui_stats reader stays bounded and in the ring whatever head another process stores" {
    var memory: RingMemory(.basic) align(zui_stats.ring_alignment) = undefined;
    var writer: zui_stats.Writer(.basic) = try .init(&memory, startNamed(.basic, "Harbor"));
    writer.write(&sampleOf(.basic, 1));
    var reader: zui_stats.Reader = try .open(&memory);
    for ([_]u32{ std.math.maxInt(u32), 5, 0x8000_0000, 1 }) |head| {
        writer.control.head = head;
        while (reader.next()) |_| {}
        try testing.expectEqual(head, reader.last_number);
        _ = try zui_stats.Reader.open(&memory);
    }
}

test "zui_stats cuts an application's name at a character" {
    var memory: RingMemory(.basic) align(zui_stats.ring_alignment) = undefined;
    const names = [_]struct { given: []const u8, kept: usize }{
        .{ .given = "", .kept = 0 },
        .{ .given = "a" ** 64, .kept = 64 },
        .{ .given = "a" ** 70, .kept = 64 },
        .{ .given = "a" ** 63 ++ "é", .kept = 63 },
        .{ .given = "a" ** 62 ++ "é!", .kept = 64 },
        .{ .given = "a" ** 61 ++ "\u{1f6a2}", .kept = 61 },
    };
    for (names) |name| {
        _ = try zui_stats.Writer(.basic).init(&memory, startNamed(.basic, name.given));
        const reader: zui_stats.Reader = try .open(&memory);
        try testing.expectEqualStrings(name.given[0..name.kept], reader.header.name[0..reader.header.name_bytes]);
    }
}

test "a zui_stats reader converts ticks by the rate since the header's calibration" {
    var memory: RingMemory(.basic) align(zui_stats.ring_alignment) = undefined;
    var start = startNamed(.basic, "Harbor");
    _ = try zui_stats.Writer(.basic).init(&memory, start);
    const counter_reader: zui_stats.Reader = try .open(&memory);
    try testing.expectEqual(@as(u64, 25), counter_reader.nanoseconds(100, .{ .ticks = 5000, .nanoseconds = 1500 }));
    try testing.expectEqual(@as(u64, 100), counter_reader.nanoseconds(100, .{ .ticks = 0, .nanoseconds = 0 }));
    try testing.expectEqual(@as(u64, std.math.maxInt(u64)), counter_reader.nanoseconds(std.math.maxInt(u64), .{ .ticks = 1001, .nanoseconds = std.math.maxInt(u64) }));

    start.clock = .replaced;
    _ = try zui_stats.Writer(.basic).init(&memory, start);
    const nanosecond_reader: zui_stats.Reader = try .open(&memory);
    try testing.expectEqual(@as(u64, 100), nanosecond_reader.nanoseconds(100, .{ .ticks = 5000, .nanoseconds = 1500 }));
}

fn writeWhileRead(comptime level: zui.StatsLevel, writer: *zui_stats.Writer(level), count: u32) void {
    for (1..count + 1) |seed| {
        writer.woke();
        writer.write(&sampleOf(level, @intCast(seed)));
    }
    writer.close();
}

fn expectEverySampleReadOrLost(comptime level: zui.StatsLevel) !void {
    const count = 50_000;
    var memory: RingMemory(level) align(zui_stats.ring_alignment) = undefined;
    var writer: zui_stats.Writer(level) = try .init(&memory, startNamed(level, "Harbor"));
    var reader: zui_stats.Reader = try .open(&memory);
    const thread = try std.Thread.spawn(.{}, writeWhileRead, .{ level, &writer, count });
    defer thread.join();

    var received: u64 = 0;
    var latest: u32 = 0;
    var writer_finished = false;
    while (true) {
        while (reader.next()) |sample| {
            const seed = seedOf(&sample);
            try testing.expect(seed > latest);
            try expectSample(level, seed, sample);
            latest = seed;
            received += 1;
            try testing.expectEqual(@as(u64, latest), received + reader.lost);
        }
        if (writer_finished) break;
        writer_finished = reader.state() == .closed;
    }
    try testing.expectEqual(@as(u32, count), latest);
    try testing.expectEqual(@as(u64, count), received + reader.lost);
    try testing.expectEqual(@as(u32, count), reader.wakes());
}

test "zui_stats' reader on another thread returns or counts every sample and never a torn one" {
    if (builtin.single_threaded) return error.SkipZigTest;
    try expectEverySampleReadOrLost(.basic);
    try expectEverySampleReadOrLost(.detailed);
}

const SteppedClock = struct {
    threadlocal var now: u64 = 0;

    fn read() u64 {
        now += 10;
        return now;
    }
};

const CountingTracer = struct {
    var begun: u32 = 0;
    var open: i32 = 0;

    pub fn zuiBegin(comptime _: zui.TraceZone) void {
        begun += 1;
        open += 1;
    }

    pub fn zuiEnd(_: void) void {
        open -= 1;
    }
};

test "zui_stats' ZoneTimer sums each zone's ticks for a frame and passes it on" {
    const Timer = zui_stats.ZoneTimer(CountingTracer);
    const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 }, .features = .{ .Tracer = Timer } });
    var ui = try Ui.init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);

    for (0..2) |pass| {
        if (pass == 1) Timer.useClock(.{ .replaced = SteppedClock.read });
        ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 100, 100 } } });
        ui.release(ui.endFrame());
        const ticks = Timer.frameTicks();
        if (pass == 0) {
            for (ticks.values) |zone_ticks| try testing.expectEqual(@as(u64, 0), zone_ticks);
        } else {
            try testing.expect(ticks.get(.end_frame) > ticks.get(.emit));
            try testing.expectEqual(@as(u64, 0), ticks.get(.relay));
        }
    }
    try testing.expect(CountingTracer.begun > 0);
    try testing.expectEqual(@as(i32, 0), CountingTracer.open);

    const span = Timer.zuiBegin(.emit);
    const before = Timer.frameTicks().get(.emit);
    Timer.zuiEnd(span);
    try testing.expectEqual(before + 10, Timer.frameTicks().get(.emit));
}

test "zui_stats' clock reads the machine's counter or the function that replaces it" {
    const machine: zui_stats.Clock = .{ .machine = .{ .source = zui_clock.detect(), .io = testing.io } };
    const earlier = machine.read();
    try testing.expect(machine.read() >= earlier);
    const replaced: zui_stats.Clock = .{ .replaced = SteppedClock.read };
    const first = replaced.read();
    try testing.expectEqual(first + 10, replaced.read());
}
