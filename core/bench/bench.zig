const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_stats = @import("zui_stats");
const Io = std.Io;

const bench_options = @import("bench_options");
const counters = @import("counters.zig");
const machine = @import("machine.zig");
const statistics = @import("statistics.zig");
const scenes = @import("scenes.zig");
const GlyphTableText = scenes.GlyphTableText;
const Sentences = scenes.Sentences;
const declareTextWall = scenes.declareTextWall;
const coldSize = scenes.coldSize;
const text_limits = scenes.text_limits;
const BoxTree = scenes.BoxTree;
const StaticBoxTree = scenes.StaticBoxTree;
const TextWall = scenes.TextWall;
const TextWallCold = scenes.TextWallCold;
const SingleLineTexts = scenes.SingleLineTexts;
const ChangingTexts = scenes.ChangingTexts;
const DeepTree = scenes.DeepTree;
const WideTree = scenes.WideTree;
const DocumentsView = scenes.DocumentsView;
const GridWithTooltip = scenes.GridWithTooltip;
const NestedOverlays = scenes.NestedOverlays;
const InteractiveBoxTree = scenes.InteractiveBoxTree;
const PressedInteractiveBoxTree = scenes.PressedInteractiveBoxTree;
const ClickedInteractiveBoxTree = scenes.ClickedInteractiveBoxTree;
const RenderedLabels = scenes.RenderedLabels;
const eventsOf = scenes.eventsOf;

/// Costs about a microsecond for a short word, like a shaping engine.
fn ShapingText(comptime thread_safe: bool) type {
    return struct {
        const Self = @This();
        pub const zui_thread_safe = thread_safe;
        const rounds_per_byte = 160;

        pub fn zuiMeasure(_: *Self, text: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
            var state: u64 = 0x9e3779b97f4a7c15;
            for (text) |byte| {
                for (0..rounds_per_byte) |_| state = (state ^ byte) *% 0x100000001b3;
            }
            std.mem.doNotOptimizeAway(state);
            return .{ @as(f32, @floatFromInt(text.len)) * key.size / 2, key.size };
        }
    };
}

const Spread = statistics.Spread;

const Measurement = struct {
    name: []const u8,
    elements: u32,
    /// Everything before `endFrame`.
    declare: Spread,
    /// `endFrame`: layout and emission.
    layout: Spread,
    /// Only for a scene that declares `readCommands`.
    read: ?Spread = null,
    frame_median_ns: u64,
    /// Each event's fewest per frame, with `--counters`.
    declare_counts: ?counters.Counts = null,
    layout_counts: ?counters.Counts = null,
    read_counts: ?counters.Counts = null,
    layout_target_ns: ?u64 = null,
    declare_target_ns: ?u64 = null,
    measure_calls_per_frame: f64,
};

const max_timed_frames = 400;

/// LLVM emits module assembly before any function, so padding it moves all
/// code: 0 to 4080 bytes, in steps of the 16 bytes functions are aligned to.
const code_padding_bytes = if (bench_options.layout_seed == 0) 0 else (bench_options.layout_seed *% 0x9e3779b97f4a7c15 >> 56) * 16;

comptime {
    if (code_padding_bytes > 0) asm (std.fmt.comptimePrint(".text\n.skip {d}\n", .{code_padding_bytes}));
}

/// Moves the stack and each scenario's `Context` memory, chosen by
/// `ZUI_BENCH_LAYOUT_SEED`, to show how much of a time comes from where
/// things land: a cache set, a 4 KiB alias, a split line.
const Layout = struct {
    /// 64 bytes each.
    stack_steps: u6 = 0,
    /// Where each `Context` starts in a larger allocation.
    heap_offset: usize = 0,
    counter_group: ?*counters.Group = null,

    const environment_variable = "ZUI_BENCH_LAYOUT_SEED";
    const heap_span = 4096;
    /// A multiple of every `Context`'s buffer alignment, the cache line.
    const heap_step = @max(128, std.atomic.cache_line);

    fn fromSeed(seed: u64) Layout {
        var prng: std.Random.DefaultPrng = .init(seed);
        const random = prng.random();
        return .{
            .stack_steps = random.int(u6),
            .heap_offset = random.uintLessThan(usize, heap_span / heap_step) * heap_step,
        };
    }

    fn read(environ: *const std.process.Environ.Map) !Layout {
        const text = environ.get(environment_variable) orelse return .{};
        const seed = std.fmt.parseInt(u64, text, 10) catch {
            std.debug.print("{s} needs a whole number, got \"{s}\"\n", .{ environment_variable, text });
            return error.InvalidArgument;
        };
        return fromSeed(seed);
    }

    fn runShifted(layout: Layout, entry: Entry, io: Io, gpa: std.mem.Allocator) anyerror!Run {
        switch (layout.stack_steps) {
            inline else => |steps| return StackShift(steps).run(entry, layout, io, gpa),
        }
    }

    fn StackShift(comptime steps: u6) type {
        return struct {
            noinline fn run(entry: Entry, layout: Layout, io: Io, gpa: std.mem.Allocator) anyerror!Run {
                var padding: [@as(usize, steps) * 64]u8 = undefined;
                std.mem.doNotOptimizeAway(&padding);
                return @call(.never_inline, entry.run, .{ io, gpa, layout });
            }
        };
    }
};

fn Scenario(comptime limits: zui.Limits, comptime Text: type, comptime Scene: type) type {
    return struct {
        const Ui = zui.Context(.{ .limits = limits, .Text = Text });
        const reads_commands = @hasDecl(Scene, "readCommands");

        fn run(io: Io, gpa: std.mem.Allocator, layout: Layout, warmup_frames: usize, frame_count: usize) !Measurement {
            comptime std.debug.assert(Layout.heap_step % Ui.buffer_alignment == 0);
            var text: Text = .{};
            var counting: zui_testing.CountingAllocator = .{ .backing = gpa };
            const memory = try counting.allocator().alignedAlloc(u8, .fromByteUnits(Ui.buffer_alignment), Ui.required_bytes + Layout.heap_span);
            defer counting.allocator().free(memory);
            var ui = try Ui.initBuffer(@alignCast(memory[layout.heap_offset..]), io, &text);
            defer ui.deinit(undefined);
            const allocations_after_init = counting.allocations;

            var scene: Scene = .{};
            for (0..warmup_frames) |index| {
                ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 1600, 1200 } }, .events = eventsOf(&scene, index) });
                scene.declare(&ui, index);
                ui.release(ui.endFrame());
            }

            var element_count: u32 = 0;
            var declare_times: [max_timed_frames]u64 = undefined;
            var layout_times: [max_timed_frames]u64 = undefined;
            var frame_times: [max_timed_frames]u64 = undefined;
            var read_times: [if (reads_commands) max_timed_frames else 0]u64 = undefined;
            const group = layout.counter_group;
            var declare_counts: counters.Counts = @splat(std.math.maxInt(u64));
            var layout_counts: counters.Counts = @splat(std.math.maxInt(u64));
            var read_counts: counters.Counts = @splat(std.math.maxInt(u64));
            const calls_before = ui.measureCalls();
            for (0..frame_count) |index| {
                if (group) |counting_group| counting_group.start();
                const frame_start = Io.Timestamp.now(io, .awake);
                ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 1600, 1200 } }, .events = eventsOf(&scene, warmup_frames + index) });
                scene.declare(&ui, warmup_frames + index);
                const declare_end = Io.Timestamp.now(io, .awake);
                // Counter reads stay out of both phases' times.
                const layout_start = if (group) |counting_group| started: {
                    counting_group.stop();
                    fewest(&declare_counts, try counting_group.read());
                    counting_group.start();
                    break :started Io.Timestamp.now(io, .awake);
                } else declare_end;
                const frame = ui.endFrame();
                const end = Io.Timestamp.now(io, .awake);
                if (group) |counting_group| {
                    counting_group.stop();
                    fewest(&layout_counts, try counting_group.read());
                }
                if (reads_commands) {
                    if (group) |counting_group| counting_group.start();
                    const read_start = Io.Timestamp.now(io, .awake);
                    scene.readCommands(frame.commands());
                    const read_end = Io.Timestamp.now(io, .awake);
                    if (group) |counting_group| {
                        counting_group.stop();
                        fewest(&read_counts, try counting_group.read());
                    }
                    read_times[index] = @intCast(read_start.durationTo(read_end).nanoseconds);
                }
                element_count = frame.elementCount();
                ui.release(frame);
                declare_times[index] = @intCast(frame_start.durationTo(declare_end).nanoseconds);
                layout_times[index] = @intCast(layout_start.durationTo(end).nanoseconds);
                frame_times[index] = declare_times[index] + layout_times[index];
            }
            const calls = ui.measureCalls() - calls_before;
            if (counting.allocations != allocations_after_init) return error.FramesAllocated;

            std.mem.sortUnstable(u64, declare_times[0..frame_count], {}, std.sort.asc(u64));
            std.mem.sortUnstable(u64, layout_times[0..frame_count], {}, std.sort.asc(u64));
            std.mem.sortUnstable(u64, frame_times[0..frame_count], {}, std.sort.asc(u64));
            if (reads_commands) std.mem.sortUnstable(u64, read_times[0..frame_count], {}, std.sort.asc(u64));
            return .{
                .name = Scene.name,
                .elements = element_count,
                .declare = .of(declare_times[0..frame_count]),
                .layout = .of(layout_times[0..frame_count]),
                .read = if (reads_commands) .of(read_times[0..frame_count]) else null,
                .frame_median_ns = frame_times[frame_count / 2],
                .layout_target_ns = Scene.layout_target_ns,
                .declare_target_ns = if (@hasDecl(Scene, "declare_target_ns")) Scene.declare_target_ns else null,
                .measure_calls_per_frame = @as(f64, @floatFromInt(calls)) / @as(f64, @floatFromInt(frame_count)),
                .declare_counts = if (group != null) declare_counts else null,
                .layout_counts = if (group != null) layout_counts else null,
                .read_counts = if (group != null and reads_commands) read_counts else null,
            };
        }
    };
}

fn fewest(least: *counters.Counts, counts: counters.Counts) void {
    for (least, counts) |*kept, count| kept.* = @min(kept.*, count);
}

const shaping_limits: zui.Limits = .{
    .max_elements = 1200,
    .max_render_commands = 8192,
    .max_text_bytes = 64 * 1024,
    .measure_cache_entries = 16384,
    .parallel_measure_capacity = 8192,
};

fn ShapedTextWall(comptime parallel: bool) type {
    return struct {
        const Self = @This();
        const name = if (parallel) "shaped text, parallel" else "shaped text, one thread";
        const layout_target_ns: ?u64 = null;
        sentences: Sentences(true) = .{},

        fn declare(self: *Self, ui: anytype, frame_index: usize) void {
            declareTextWall(ui, self.sentences.get(), coldSize(frame_index));
        }
    };
}

fn framesPerSecond(io: Io, gpa: std.mem.Allocator, render_thread: bool) !f64 {
    const Ui = zui.Context(.{ .limits = text_limits, .Text = GlyphTableText });
    var text: GlyphTableText = .{};
    var ui = try Ui.init(gpa, io, &text);
    defer ui.deinit(gpa);
    var sentences: Sentences(false) = .{};

    const frame_count = 300;
    var queue_buffer: [2]*const Ui.Frame = undefined;
    var queue: Io.Queue(*const Ui.Frame) = .init(&queue_buffer);
    var renderer: ?Io.Future(void) = if (render_thread) try io.concurrent(renderFrames(Ui), .{ io, &ui, &queue }) else null;

    const start = Io.Timestamp.now(io, .awake);
    for (0..frame_count) |_| {
        ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 1600, 1200 } } });
        declareTextWall(&ui, sentences.get(), 16);
        const frame = ui.endFrame();
        if (renderer != null) {
            queue.putOneUncancelable(io, frame) catch unreachable;
        } else {
            simulateRender(Ui, io, frame);
            ui.release(frame);
        }
    }
    if (renderer) |*running| {
        queue.close(io);
        running.await(io);
    }
    const elapsed_ns: f64 = @floatFromInt(start.durationTo(Io.Timestamp.now(io, .awake)).nanoseconds);
    return frame_count * std.time.ns_per_s / elapsed_ns;
}

fn renderFrames(comptime Ui: type) fn (Io, *Ui, *Io.Queue(*const Ui.Frame)) void {
    return struct {
        fn render(io: Io, ui: *Ui, queue: *Io.Queue(*const Ui.Frame)) void {
            while (queue.getOneUncancelable(io)) |frame| {
                simulateRender(Ui, io, frame);
                ui.release(frame);
            } else |_| {}
        }
    }.render;
}

/// Reads every command, then waits 200 µs, about the time to declare and lay
/// out the frame. The wait is bounded by the clock, not by arithmetic the
/// optimizer could shorten.
fn simulateRender(comptime Ui: type, io: Io, frame: *const Ui.Frame) void {
    var checksum: f32 = 0;
    for (frame.commands()) |command| checksum += command.bounds.x;
    std.mem.doNotOptimizeAway(checksum);
    const start = Io.Timestamp.now(io, .awake);
    while (start.durationTo(Io.Timestamp.now(io, .awake)).nanoseconds < 200 * std.time.ns_per_us) {}
}

const StartupMeasurement = struct {
    name: []const u8,
    spread: Spread,
};

const startup_samples = 50;

fn startupMeasurement(name: []const u8, times: *[startup_samples]u64) StartupMeasurement {
    std.mem.sortUnstable(u64, times, {}, std.sort.asc(u64));
    return .{ .name = name, .spread = .of(times) };
}

const DefaultUi = zui.Context(.{ .Text = GlyphTableText });

/// Each sample gets memory the process has never touched, so page faults count
/// as they do when an application starts.
fn timeInit(io: Io, gpa: std.mem.Allocator) !StartupMeasurement {
    var text: GlyphTableText = .{};
    var times: [startup_samples]u64 = undefined;
    for (&times) |*time| {
        const start = Io.Timestamp.now(io, .awake);
        var ui = try DefaultUi.init(gpa, io, &text);
        time.* = @intCast(start.durationTo(Io.Timestamp.now(io, .awake)).nanoseconds);
        ui.deinit(gpa);
    }
    return startupMeasurement("init, default config", &times);
}

var init_buffer: [DefaultUi.required_bytes]u8 align(DefaultUi.buffer_alignment) = undefined;

/// Only the first sample page-faults `init_buffer`, so the fastest sample is
/// the time zui itself spends preparing memory.
fn timeInitBuffer(io: Io, _: std.mem.Allocator) !StartupMeasurement {
    var text: GlyphTableText = .{};
    var times: [startup_samples]u64 = undefined;
    for (&times) |*time| {
        const start = Io.Timestamp.now(io, .awake);
        var ui = try DefaultUi.initBuffer(&init_buffer, io, &text);
        // Nothing else reads `init_buffer`: without this LLVM deletes
        // `initBuffer`'s writes and the sample times nothing.
        std.mem.doNotOptimizeAway(&ui);
        time.* = @intCast(start.durationTo(Io.Timestamp.now(io, .awake)).nanoseconds);
        ui.deinit(undefined);
    }
    return startupMeasurement("initBuffer, default config", &times);
}

/// Every measurement misses the cache and the frame's memory is untouched.
fn FirstFrame(comptime name: []const u8, comptime limits: zui.Limits, comptime Scene: type) type {
    return struct {
        const Ui = zui.Context(.{ .limits = limits, .Text = GlyphTableText });

        fn run(io: Io, gpa: std.mem.Allocator) !StartupMeasurement {
            var text: GlyphTableText = .{};
            var scene: Scene = .{};
            if (@hasField(Scene, "sentences")) _ = scene.sentences.get();
            var times: [startup_samples]u64 = undefined;
            for (&times) |*time| {
                var counting: zui_testing.CountingAllocator = .{ .backing = gpa };
                var ui = try Ui.init(counting.allocator(), io, &text);
                defer ui.deinit(counting.allocator());
                const allocations_after_init = counting.allocations;

                const start = Io.Timestamp.now(io, .awake);
                ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 1600, 1200 } } });
                scene.declare(&ui, 0);
                const frame = ui.endFrame();
                time.* = @intCast(start.durationTo(Io.Timestamp.now(io, .awake)).nanoseconds);
                ui.release(frame);
                if (counting.allocations != allocations_after_init) return error.FramesAllocated;
            }
            return startupMeasurement("first frame, " ++ name, &times);
        }
    };
}

const samples_per_stats_batch = 64;

const StatsMeasurement = struct {
    name: []const u8,
    /// Each time is a batch of `samples_per_stats_batch` samples, since one is
    /// shorter than some clocks' tick.
    batch: Spread,
    sample_target_ns: u64,
};

/// Each sample of a batch goes into a ring of its own, so its slot has left the
/// nearest caches, as a frame's has, and is not fetched ahead with the last.
fn StatsWriting(comptime level: zui.StatsLevel) type {
    return struct {
        const name = "stats samples, " ++ @tagName(level);
        const frames_kept: zui_stats.RingFrames = .frames_512;
        const bytes_per_ring = std.mem.alignForward(usize, zui_stats.ringBytes(level, frames_kept), zui_stats.ring_alignment);
        /// What the cost of a frame's statistics allows for its slot: 80 ns for each cache line.
        const sample_target_ns = switch (level) {
            .basic => 320,
            .detailed => 480,
            else => unreachable,
        };

        fn run(io: Io, gpa: std.mem.Allocator, _: Layout) anyerror!Run {
            var counting: zui_testing.CountingAllocator = .{ .backing = gpa };
            const allocator = counting.allocator();
            const rings = try allocator.alignedAlloc(u8, .fromByteUnits(zui_stats.ring_alignment), samples_per_stats_batch * bytes_per_ring);
            defer allocator.free(rings);
            var writers: [samples_per_stats_batch]zui_stats.Writer(level) = undefined;
            for (&writers, 0..) |*writer, index| writer.* = try .init(@alignCast(rings[index * bytes_per_ring ..][0..bytes_per_ring]), .{
                .name = "bench",
                .process = 0,
                .clock = .monotonic,
                .calibration = .{ .ticks = 0, .nanoseconds = 0 },
                .started_unix_ns = 0,
                .limits = @splat(0),
                .frames = frames_kept,
            });
            const allocations_after_init = counting.allocations;

            var sample = std.mem.zeroes(zui_stats.Sample(level));
            const basic = if (level == .detailed) &sample.basic else &sample;
            var times: [max_timed_frames]u64 = undefined;
            for (&times) |*time| {
                const start = Io.Timestamp.now(io, .awake);
                for (&writers) |*writer| {
                    basic.frame += 1;
                    std.mem.doNotOptimizeAway(&sample);
                    writer.write(&sample);
                }
                time.* = @intCast(start.durationTo(Io.Timestamp.now(io, .awake)).nanoseconds);
            }
            if (counting.allocations != allocations_after_init) return error.FramesAllocated;
            std.mem.sortUnstable(u64, &times, {}, std.sort.asc(u64));
            return .{ .stats = .{ .name = name, .batch = .of(&times), .sample_target_ns = sample_target_ns } };
        }
    };
}

const RenderThreadRates = struct {
    one_thread: f64,
    render_thread: f64,
};

const Run = union(enum) {
    frames: Measurement,
    startup: StartupMeasurement,
    render_thread: RenderThreadRates,
    stats: StatsMeasurement,
};

const Kind = enum {
    /// Single-threaded, so other cores do not move the times.
    compared_frames,
    reported_frames,
    compared_stats,
    /// Runs after every other scenario: its page faults depend on memory no
    /// scenario has touched yet.
    startup,
    render_thread,

    /// The second column of `--list-scenarios`, which `bench-compare` reads.
    fn listedAs(kind: Kind) []const u8 {
        return switch (kind) {
            .compared_frames, .compared_stats => "compared",
            .reported_frames, .render_thread => "reported",
            .startup => "startup",
        };
    }
};

const Entry = struct {
    name: []const u8,
    kind: Kind,
    run: *const fn (Io, std.mem.Allocator, Layout) anyerror!Run,
};

fn frames(comptime kind: Kind, comptime limits: zui.Limits, comptime Text: type, comptime Scene: type) Entry {
    const warmup_frames, const timed_frames = if (kind == .compared_frames) .{ 20, 400 } else .{ 2, 20 };
    return .{ .name = Scene.name, .kind = kind, .run = struct {
        fn run(io: Io, gpa: std.mem.Allocator, layout: Layout) anyerror!Run {
            return .{ .frames = try Scenario(limits, Text, Scene).run(io, gpa, layout, warmup_frames, timed_frames) };
        }
    }.run };
}

fn stats(comptime level: zui.StatsLevel) Entry {
    return .{ .name = StatsWriting(level).name, .kind = .compared_stats, .run = StatsWriting(level).run };
}

fn startup(comptime name: []const u8, comptime timeStartup: anytype) Entry {
    return .{ .name = name, .kind = .startup, .run = struct {
        fn run(io: Io, gpa: std.mem.Allocator, _: Layout) anyerror!Run {
            return .{ .startup = try timeStartup(io, gpa) };
        }
    }.run };
}

fn timeRenderThread(io: Io, gpa: std.mem.Allocator, _: Layout) anyerror!Run {
    return .{ .render_thread = .{
        .one_thread = try framesPerSecond(io, gpa, false),
        .render_thread = try framesPerSecond(io, gpa, true),
    } };
}

const shaped_one_thread = "shaped text, one thread";
const shaped_parallel = "shaped text, parallel";

const entries = [_]Entry{
    frames(.compared_frames, BoxTree.limits, GlyphTableText, BoxTree),
    frames(.compared_frames, StaticBoxTree.limits, GlyphTableText, StaticBoxTree),
    frames(.compared_frames, text_limits, GlyphTableText, TextWall),
    frames(.compared_frames, text_limits, GlyphTableText, TextWallCold),
    frames(.compared_frames, SingleLineTexts.limits, GlyphTableText, SingleLineTexts),
    frames(.compared_frames, ChangingTexts.limits, GlyphTableText, ChangingTexts),
    frames(.compared_frames, DeepTree.limits, GlyphTableText, DeepTree),
    frames(.compared_frames, WideTree.limits, GlyphTableText, WideTree),
    frames(.compared_frames, DocumentsView.limits, GlyphTableText, DocumentsView),
    frames(.compared_frames, GridWithTooltip(.first).limits, GlyphTableText, GridWithTooltip(.first)),
    frames(.compared_frames, GridWithTooltip(.last).limits, GlyphTableText, GridWithTooltip(.last)),
    frames(.compared_frames, NestedOverlays.limits, GlyphTableText, NestedOverlays),
    frames(.compared_frames, InteractiveBoxTree.limits, GlyphTableText, InteractiveBoxTree),
    frames(.compared_frames, PressedInteractiveBoxTree.limits, GlyphTableText, PressedInteractiveBoxTree),
    frames(.compared_frames, ClickedInteractiveBoxTree.limits, GlyphTableText, ClickedInteractiveBoxTree),
    frames(.compared_frames, RenderedLabels.limits, GlyphTableText, RenderedLabels),
    frames(.reported_frames, shaping_limits, ShapingText(false), ShapedTextWall(false)),
    frames(.reported_frames, shaping_limits, ShapingText(true), ShapedTextWall(true)),
    stats(.basic),
    stats(.detailed),
    .{ .name = "render thread", .kind = .render_thread, .run = timeRenderThread },
    startup("init, default config", timeInit),
    startup("initBuffer, default config", timeInitBuffer),
    startup("first frame, documents view", FirstFrame("documents view", DocumentsView.limits, DocumentsView).run),
    startup("first frame, 1000 texts", FirstFrame("1000 texts", text_limits, TextWall).run),
};

comptime {
    for (entries, 0..) |entry, index| {
        for (entries[0..index]) |earlier| {
            if (std.mem.eql(u8, entry.name, earlier.name)) @compileError("two scenarios are named \"" ++ entry.name ++ "\"");
        }
    }
}

fn entryIndex(name: []const u8) ?usize {
    for (entries, 0..) |entry, index| {
        if (std.mem.eql(u8, entry.name, name)) return index;
    }
    return null;
}

const Options = struct {
    json_path: ?[]const u8 = null,
    check_targets: bool = false,
    core: ?u32 = null,
    machine_json_path: ?[]const u8 = null,
    print_capabilities: bool = false,
    list_scenarios: bool = false,
    selected_entry_indices: std.ArrayList(usize) = .empty,
    order_seed: ?u64 = null,
    counters: bool = false,
    results_dir: ?[]const u8 = null,
    results_commit: ?[]const u8 = null,
};

/// Tells `bench-compare` which options a commit's benchmark understands; one
/// from before `--capabilities` fails on it with `UnknownArgument`.
/// `bench-install` is the build step that installs this executable.
/// `layout-seed` is `ZUI_BENCH_LAYOUT_SEED`, `code-layout` the
/// `-Dbench-layout-seed` build option.
const capabilities = "core machine-json scenarios bench-install layout-seed code-layout counters";

fn parseOptions(arena: std.mem.Allocator, arguments: []const [:0]const u8) !Options {
    var options: Options = .{};
    var index: usize = 1;
    while (index < arguments.len) : (index += 1) {
        const argument = arguments[index];
        const has_value = index + 1 < arguments.len;
        if (std.mem.eql(u8, argument, "--json") and has_value) {
            index += 1;
            options.json_path = arguments[index];
        } else if (std.mem.eql(u8, argument, "--check-targets")) {
            options.check_targets = true;
        } else if (std.mem.eql(u8, argument, "--core") and has_value) {
            index += 1;
            options.core = try machine.parseCoreArgument(arguments[index]);
        } else if (std.mem.eql(u8, argument, "--machine-json") and has_value) {
            index += 1;
            options.machine_json_path = arguments[index];
        } else if (std.mem.eql(u8, argument, "--capabilities")) {
            options.print_capabilities = true;
        } else if (std.mem.eql(u8, argument, "--list-scenarios")) {
            options.list_scenarios = true;
        } else if (std.mem.eql(u8, argument, "--scenario") and has_value) {
            index += 1;
            const entry_index = entryIndex(arguments[index]) orelse {
                std.debug.print("unknown scenario \"{s}\"; `--list-scenarios` lists them\n", .{arguments[index]});
                return error.UnknownScenario;
            };
            if (std.mem.indexOfScalar(usize, options.selected_entry_indices.items, entry_index) == null) try options.selected_entry_indices.append(arena, entry_index);
        } else if (std.mem.eql(u8, argument, "--order-seed") and has_value) {
            index += 1;
            options.order_seed = std.fmt.parseInt(u64, arguments[index], 10) catch {
                std.debug.print("--order-seed needs a whole number, got \"{s}\"\n", .{arguments[index]});
                return error.InvalidArgument;
            };
        } else if (std.mem.eql(u8, argument, "--results-dir") and has_value) {
            index += 1;
            options.results_dir = arguments[index];
        } else if (std.mem.eql(u8, argument, "--commit") and has_value) {
            index += 1;
            options.results_commit = arguments[index];
        } else if (std.mem.eql(u8, argument, "--counters")) {
            options.counters = true;
        } else if (std.mem.eql(u8, argument, "--compare")) {
            std.debug.print("--compare was removed: compare two commits with `zig build bench-compare -- <base> [<head>]`\n", .{});
            return error.UnknownArgument;
        } else {
            std.debug.print("unknown argument \"{s}\"; expected --json <path>, --check-targets, --core <n>, --machine-json <path>,\n" ++
                "--scenario <name>, --order-seed <n>, --counters, --results-dir <dir>, --commit <name>,\n" ++
                "--list-scenarios or --capabilities\n", .{argument});
            return error.UnknownArgument;
        }
    }
    if (options.selected_entry_indices.items.len == 0) {
        for (0..entries.len) |entry_index| try options.selected_entry_indices.append(arena, entry_index);
    }
    return options;
}

/// Only the other scenarios are shuffled; startup scenarios stay last.
fn runOrder(arena: std.mem.Allocator, selected: []const usize, order_seed: ?u64) ![]const usize {
    var order: std.ArrayList(usize) = .empty;
    for (selected) |entry_index| {
        if (entries[entry_index].kind != .startup) try order.append(arena, entry_index);
    }
    if (order_seed) |seed| {
        var random: std.Random.DefaultPrng = .init(seed);
        random.random().shuffle(usize, order.items);
    }
    for (selected) |entry_index| {
        if (entries[entry_index].kind == .startup) try order.append(arena, entry_index);
    }
    return order.items;
}

fn budgetText(buffer: []u8, fastest_ns: u64, budget_ns: ?u64, missed_any: *bool) []const u8 {
    const budget = budget_ns orelse return "";
    const met = fastest_ns <= budget;
    if (!met) missed_any.* = true;
    return std.fmt.bufPrint(buffer, "{s} {d:.0}us", .{ if (met) "ok" else "MISS", microseconds(budget) }) catch unreachable;
}

fn microseconds(nanoseconds: u64) f64 {
    return @as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_us;
}

fn openCounters() !counters.Group {
    return counters.Group.open() catch |err| {
        switch (err) {
            error.Unsupported => std.debug.print("--counters needs Linux; {s}\n", .{counters.other_ways_to_read_counters}),
            error.CountersNotPermitted => std.debug.print("--counters was refused: /proc/sys/kernel/perf_event_paranoid must be 2 or lower\n", .{}),
            error.CounterUnavailable => std.debug.print("--counters: this machine does not expose its hardware counters; {s}\n", .{counters.other_ways_to_read_counters}),
        }
        return err;
    };
}

fn printCounters(out: *Io.Writer, runs: []const ?Run) !void {
    var printed_header = false;
    for (runs) |maybe_run| {
        const measurement = if (maybe_run) |run| switch (run) {
            .frames => |frames_run| frames_run,
            else => continue,
        } else continue;
        const phases = [_]struct { []const u8, ?counters.Counts }{ .{ "declare", measurement.declare_counts }, .{ "layout", measurement.layout_counts }, .{ "read", measurement.read_counts } };
        for (phases) |phase| {
            const counts = phase[1] orelse continue;
            if (!printed_header) {
                try out.print("\n{s:<38}", .{"fewest per frame"});
                for (std.enums.values(counters.Event)) |event| try out.print(" {s:>15}", .{event.label()});
                try out.print(" {s:>6}\n", .{"IPC"});
                printed_header = true;
            }
            var label_buffer: [64]u8 = undefined;
            try out.print("{s:<38}", .{std.fmt.bufPrint(&label_buffer, "{s}, {s}", .{ measurement.name, phase[0] }) catch measurement.name});
            for (counts) |count| try out.print(" {d:>15}", .{count});
            const cycles: f64 = @floatFromInt(counts[@intFromEnum(counters.Event.cycles)]);
            const instructions: f64 = @floatFromInt(counts[@intFromEnum(counters.Event.instructions)]);
            try out.print(" {d:>6.2}\n", .{instructions / cycles});
        }
    }
}

/// The layout time keeps the scenario's bare name, so it matches results
/// saved before declare times were recorded.
const ComparedTime = struct {
    key_buffer: [96]u8,
    key_len: usize,
    nanoseconds: u64,

    fn key(self: *const ComparedTime) []const u8 {
        return self.key_buffer[0..self.key_len];
    }

    fn init(comptime key_format: []const u8, name: []const u8, nanoseconds: u64) ComparedTime {
        var time: ComparedTime = .{ .key_buffer = undefined, .key_len = undefined, .nanoseconds = nanoseconds };
        time.key_len = (std.fmt.bufPrint(&time.key_buffer, key_format, .{name}) catch unreachable).len;
        return time;
    }

    /// Counts share the times' map; `nanoseconds` holds the count.
    fn initCounter(name: []const u8, phase: []const u8, event: []const u8, count: u64) ComparedTime {
        var time: ComparedTime = .{ .key_buffer = undefined, .key_len = undefined, .nanoseconds = count };
        time.key_len = (std.fmt.bufPrint(&time.key_buffer, "{s}{s}, {s}", .{ name, phase, event }) catch unreachable).len;
        return time;
    }
};

const max_compared_values = (3 + 3 * counters.event_count) * entries.len;

fn comparedTimes(runs: []const ?Run, times: *[max_compared_values]ComparedTime) []const ComparedTime {
    var count: usize = 0;
    for (runs, entries) |maybe_run, entry| {
        const run = maybe_run orelse continue;
        switch (run) {
            .frames => |measurement| if (entry.kind == .compared_frames) {
                times[count] = .init("{s}", measurement.name, measurement.layout.min_ns);
                times[count + 1] = .init("{s}, declare", measurement.name, measurement.declare.min_ns);
                count += 2;
                if (measurement.read) |read| {
                    times[count] = .init("{s}, read", measurement.name, read.min_ns);
                    count += 1;
                }
                // A base without counters reports these as only in head.
                const phases = [_]struct { []const u8, ?counters.Counts }{ .{ "", measurement.layout_counts }, .{ ", declare", measurement.declare_counts }, .{ ", read", measurement.read_counts } };
                for (phases) |phase| {
                    const counts = phase[1] orelse continue;
                    for (std.enums.values(counters.Event), counts) |event, value| {
                        times[count] = .initCounter(measurement.name, phase[0], event.label(), value);
                        count += 1;
                    }
                }
            },
            .startup => |measurement| {
                times[count] = .init("{s}", measurement.name, measurement.spread.min_ns);
                count += 1;
            },
            .stats => |measurement| {
                times[count] = .init("{s}", measurement.name, measurement.batch.min_ns);
                count += 1;
            },
            .render_thread => {},
        }
    }
    return times[0..count];
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    const arena = init.arena.allocator();
    const options = try parseOptions(arena, try init.minimal.args.toSlice(arena));
    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = Io.File.stdout().writer(io, &stdout_buffer);
    const out = &stdout_writer.interface;
    if (options.print_capabilities) {
        try out.writeAll(capabilities ++ "\n");
        return out.flush();
    }
    if (options.list_scenarios) {
        for (entries) |entry| try out.print("{s}\t{s}\n", .{ entry.name, entry.kind.listedAs() });
        return out.flush();
    }
    var layout = try Layout.read(init.environ_map);
    var counter_group: ?counters.Group = if (options.counters) try openCounters() else null;
    defer if (counter_group) |*group| group.close();
    if (counter_group) |*group| layout.counter_group = group;
    if (options.core) |core| try machine.pinAndRaisePriority(core);
    if (options.machine_json_path) |path| try writeMachineJson(io, arena, path, options.core);

    var runs: [entries.len]?Run = @splat(null);
    for (try runOrder(arena, options.selected_entry_indices.items, options.order_seed)) |entry_index| {
        runs[entry_index] = try layout.runShifted(entries[entry_index], io, gpa);
    }

    const missed_frame_target = try printFrames(out, &runs);
    const missed_stats_target = try printStats(out, &runs);
    const missed_target = missed_frame_target or missed_stats_target;
    try printReads(out, &runs);
    try printRates(out, &runs);
    try printStartup(out, &runs);
    try printCounters(out, &runs);
    try printClusterWarnings(out, &runs);
    try out.flush();

    var compared_time_buffer: [max_compared_values]ComparedTime = undefined;
    const compared = comparedTimes(&runs, &compared_time_buffer);
    if (options.json_path) |path| try writeJson(io, path, compared);
    if (options.results_dir) |directory| try writeResults(io, arena, directory, options, compared);
    if (options.check_targets and missed_target) return error.TargetMissed;
}

fn printFrames(out: *Io.Writer, runs: []const ?Run) !bool {
    var missed_target = false;
    var printed_header = false;
    for (runs) |maybe_run| {
        const measurement = if (maybe_run) |run| switch (run) {
            .frames => |frames_run| frames_run,
            else => continue,
        } else continue;
        if (!printed_header) {
            try out.print("{s:<28} {s:>8} {s:>11} {s:>11} {s:>11} {s:>11} {s:>11} {s:>11} {s:>11} {s:>8} {s:>14} {s:>14} {s:>9}\n", .{ "scenario", "elements", "declare min", "declare med", "declare p95", "layout min", "layout med", "layout p95", "frame med", "ns/elem", "declare budget", "layout budget", "measures" });
            printed_header = true;
        }
        const per_element = @as(f64, @floatFromInt(measurement.layout.min_ns)) / @as(f64, @floatFromInt(measurement.elements));
        var declare_budget_buffer: [32]u8 = undefined;
        var layout_budget_buffer: [32]u8 = undefined;
        const declare_budget = budgetText(&declare_budget_buffer, measurement.declare.min_ns, measurement.declare_target_ns, &missed_target);
        const layout_budget = budgetText(&layout_budget_buffer, measurement.layout.min_ns, measurement.layout_target_ns, &missed_target);
        try out.print("{s:<28} {d:>8} {d:>9.1}us {d:>9.1}us {d:>9.1}us {d:>9.1}us {d:>9.1}us {d:>9.1}us {d:>9.1}us {d:>8.1} {s:>14} {s:>14} {d:>9.0}\n", .{
            measurement.name,
            measurement.elements,
            microseconds(measurement.declare.min_ns),
            microseconds(measurement.declare.median_ns),
            microseconds(measurement.declare.p95_ns),
            microseconds(measurement.layout.min_ns),
            microseconds(measurement.layout.median_ns),
            microseconds(measurement.layout.p95_ns),
            microseconds(measurement.frame_median_ns),
            per_element,
            declare_budget,
            layout_budget,
            measurement.measure_calls_per_frame,
        });
    }
    if (printed_header) try out.writeAll("allocations after init: 0 in every scenario\n");
    return missed_target;
}

fn printStats(out: *Io.Writer, runs: []const ?Run) !bool {
    var missed_target = false;
    var printed_header = false;
    for (runs) |maybe_run| {
        const measurement = if (maybe_run) |run| switch (run) {
            .stats => |stats_run| stats_run,
            else => continue,
        } else continue;
        if (!printed_header) {
            try out.print("\n{s:<28} {s:>11} {s:>11} {s:>11} {s:>14}\n", .{ "writing one sample", "min", "median", "p95", "budget" });
            printed_header = true;
        }
        const met = measurement.batch.min_ns <= measurement.sample_target_ns * samples_per_stats_batch;
        if (!met) missed_target = true;
        try out.print("{s:<28} {d:>9.1}ns {d:>9.1}ns {d:>9.1}ns {s:>7} {d:>4}ns\n", .{
            measurement.name,
            nanosecondsPerSample(measurement.batch.min_ns),
            nanosecondsPerSample(measurement.batch.median_ns),
            nanosecondsPerSample(measurement.batch.p95_ns),
            if (met) "ok" else "MISS",
            measurement.sample_target_ns,
        });
    }
    return missed_target;
}

fn nanosecondsPerSample(batch_ns: u64) f64 {
    return @as(f64, @floatFromInt(batch_ns)) / samples_per_stats_batch;
}

fn printReads(out: *Io.Writer, runs: []const ?Run) !void {
    var printed_header = false;
    for (runs) |maybe_run| {
        const measurement = if (maybe_run) |run| switch (run) {
            .frames => |frames_run| frames_run,
            else => continue,
        } else continue;
        const read = measurement.read orelse continue;
        if (!printed_header) {
            try out.print("\n{s:<38} {s:>11} {s:>11} {s:>11}\n", .{ "a renderer reading the commands", "min", "median", "p95" });
            printed_header = true;
        }
        try out.print("{s:<38} {d:>9.1}us {d:>9.1}us {d:>9.1}us\n", .{
            measurement.name,
            microseconds(read.min_ns),
            microseconds(read.median_ns),
            microseconds(read.p95_ns),
        });
    }
}

fn printRates(out: *Io.Writer, runs: []const ?Run) !void {
    const one_thread = runs[entryIndex(shaped_one_thread).?];
    const parallel = runs[entryIndex(shaped_parallel).?];
    if (one_thread != null and parallel != null) {
        const one_thread_ns: f64 = @floatFromInt(one_thread.?.frames.layout.median_ns);
        const parallel_ns: f64 = @floatFromInt(parallel.?.frames.layout.median_ns);
        try out.print("\nparallel measurement: {d:.2}x as fast as one thread\n", .{one_thread_ns / parallel_ns});
    }
    for (runs) |maybe_run| {
        const rates = if (maybe_run) |run| switch (run) {
            .render_thread => |render_thread_rates| render_thread_rates,
            else => continue,
        } else continue;
        try out.print("render thread: {d:.0} frames/s against {d:.0} on one thread ({d:.2}x)\n", .{ rates.render_thread, rates.one_thread, rates.render_thread / rates.one_thread });
    }
}

fn printStartup(out: *Io.Writer, runs: []const ?Run) !void {
    var printed_header = false;
    for (runs) |maybe_run| {
        const measurement = if (maybe_run) |run| switch (run) {
            .startup => |startup_run| startup_run,
            else => continue,
        } else continue;
        if (!printed_header) {
            try out.print("\n{s:<28} {s:>11} {s:>11} {s:>11}\n", .{ "startup", "min", "median", "p95" });
            printed_header = true;
        }
        try out.print("{s:<28} {d:>9.1}us {d:>9.1}us {d:>9.1}us\n", .{
            measurement.name,
            microseconds(measurement.spread.min_ns),
            microseconds(measurement.spread.median_ns),
            microseconds(measurement.spread.p95_ns),
        });
    }
    if (printed_header) try out.print("init allocates {d:.2} MiB at the default config\n", .{@as(f64, @floatFromInt(DefaultUi.required_bytes)) / (1024 * 1024)});
}

/// Two clusters mean the scenario measured two things; its fastest frame shows
/// only which was faster.
fn printClusterWarnings(out: *Io.Writer, runs: []const ?Run) !void {
    for (runs) |maybe_run| {
        switch (maybe_run orelse continue) {
            .frames => |measurement| {
                try printClusterWarning(out, measurement.name, ", declare", measurement.declare);
                try printClusterWarning(out, measurement.name, ", layout", measurement.layout);
                if (measurement.read) |read| try printClusterWarning(out, measurement.name, ", read", read);
            },
            .startup => |measurement| try printClusterWarning(out, measurement.name, "", measurement.spread),
            .stats => |measurement| try printClusterWarning(out, measurement.name, "", measurement.batch),
            .render_thread => {},
        }
    }
}

fn printClusterWarning(out: *Io.Writer, name: []const u8, phase: []const u8, spread: Spread) !void {
    const clusters = spread.clusters orelse return;
    try out.print("warning: {s}{s} times fell in two clusters, around {d:.1}us and {d:.1}us ({d:.0}% in the slower)\n", .{
        name,
        phase,
        microseconds(clusters.lower_median),
        microseconds(clusters.upper_median),
        clusters.upper_share * 100,
    });
}

fn writeMachineJson(io: Io, arena: std.mem.Allocator, path: []const u8, core: ?u32) !void {
    const state = try machine.read(io, arena, core);
    const file = try Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [1024]u8 = undefined;
    var file_writer = file.writer(io, &buffer);
    try state.writeJson(&file_writer.interface);
    try file_writer.interface.flush();
}

fn writeResults(io: Io, arena: std.mem.Allocator, directory: []const u8, options: Options, times: []const ComparedTime) !void {
    var state = try machine.read(io, arena, options.core);
    state.commit = options.results_commit orelse try currentCommit(io, arena);
    var results: struct { machine: machine.Machine, times: std.json.ArrayHashMap(u64) } = .{ .machine = state, .times = .{} };
    for (times) |*time| try results.times.map.put(arena, time.key(), time.nanoseconds);

    const machine_directory = try std.fs.path.join(arena, &.{ directory, try std.fmt.allocPrint(arena, "{x:0>16}", .{state.fingerprint()}) });
    try Io.Dir.cwd().createDirPath(io, machine_directory);
    const path = try std.fs.path.join(arena, &.{ machine_directory, try std.fmt.allocPrint(arena, "{s}.json", .{state.commit.?}) });
    const file = try Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [4096]u8 = undefined;
    var file_writer = file.writer(io, &buffer);
    try std.json.Stringify.value(results, .{ .whitespace = .indent_2, .emit_null_optional_fields = false }, &file_writer.interface);
    try file_writer.interface.writeByte('\n');
    try file_writer.interface.flush();
    std.debug.print("wrote {s}\n", .{path});
}

fn currentCommit(io: Io, arena: std.mem.Allocator) ![]const u8 {
    const head = std.process.run(arena, io, .{ .argv = &.{ "git", "rev-parse", "--short", "HEAD" } }) catch null;
    if (head == null or !(head.?.term == .exited and head.?.term.exited == 0)) {
        std.debug.print("--results-dir: git could not name the commit here; pass --commit <name>\n", .{});
        return error.UnknownCommit;
    }
    const commit = std.mem.trimEnd(u8, head.?.stdout, "\r\n");
    const status = try std.process.run(arena, io, .{ .argv = &.{ "git", "status", "--porcelain", "--untracked-files=no" } });
    return if (status.stdout.len > 0) std.fmt.allocPrint(arena, "{s}-dirty", .{commit}) else commit;
}

fn writeJson(io: Io, path: []const u8, times: []const ComparedTime) !void {
    const file = try Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [1024]u8 = undefined;
    var file_writer = file.writer(io, &buffer);
    const writer = &file_writer.interface;
    try writer.writeAll("{\n");
    for (times, 0..) |*time, index| {
        try writer.print("  \"{s}\": {d}{s}\n", .{ time.key(), time.nanoseconds, if (index + 1 < times.len) "," else "" });
    }
    try writer.writeAll("}\n");
    try writer.flush();
}
