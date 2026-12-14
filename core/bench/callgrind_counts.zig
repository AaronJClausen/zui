const std = @import("std");
const Io = std.Io;

pub const warmup_frames = 4;
pub const counted_frames = 10;
/// A gated count fails the comparison when it grows past this ratio of its baseline.
pub const growth_tolerance = 1.02;

/// Without a fixed geometry Valgrind simulates the host's caches, and miss counts differ between runners.
pub const cache_geometry = [_][]const u8{ "--I1=32768,8,64", "--D1=32768,8,64", "--LL=8388608,16,64" };

/// One line of the counts: its key in the JSON, its value per counted frame, and whether it can fail the comparison.
pub const Count = struct {
    key: []const u8,
    per_frame: u64,
    /// Only instructions can fail: the simulated misses come from a model too simple to price them.
    can_fail_compare: bool,
};

/// What Callgrind counted per frame in one scenario's phase.
pub const Events = struct {
    instructions: u64,
    i1_misses: u64,
    d1_misses: u64,
    last_level_misses: u64,
    branch_misses: u64,
};

/// Runs the scenario's phase in this executable again under Callgrind and returns its events per counted frame.
pub fn countUnderCallgrind(io: Io, arena: std.mem.Allocator, self_path: []const u8, name: []const u8, phase: []const u8) !Events {
    // The environment and the executable's path are copied onto the initial
    // stack, so their lengths shift every stack address and the simulated D1
    // misses. An empty environment and a path relative to the executable's
    // directory keep the stack the same on every runner.
    const self_name = try std.fmt.allocPrint(arena, "./{s}", .{std.fs.path.basename(self_path)});
    var empty_environment: std.process.Environ.Map = .init(arena);
    const argv: []const []const u8 = &(.{
        "valgrind",        "--tool=callgrind", "--collect-atstart=no", "--callgrind-out-file=/dev/null",
        "--cache-sim=yes", "--branch-sim=yes",
    } ++ cache_geometry ++ .{ self_name, "--run", name, phase });
    const result = std.process.run(arena, io, .{
        .argv = argv,
        .cwd = .{ .path = std.fs.path.dirname(self_path) orelse "." },
        .environ_map = &empty_environment,
    }) catch |err| {
        if (err == error.FileNotFound) std.debug.print("valgrind was not found; counts need x86_64 Linux with Valgrind installed\n", .{});
        return err;
    };
    if (!(result.term == .exited and result.term.exited == 0)) {
        std.debug.print("counting \"{s}\" ({s}) failed with {any}:\n{s}{s}", .{ name, phase, result.term, result.stdout, result.stderr });
        return error.CountFailed;
    }
    const names = summaryLine(result.stderr, "Events    : ") orelse {
        std.debug.print("Callgrind printed no event names:\n{s}", .{result.stderr});
        return error.CountMissing;
    };
    const values = summaryLine(result.stderr, "Collected : ") orelse {
        std.debug.print("Callgrind printed no count:\n{s}", .{result.stderr});
        return error.CountMissing;
    };
    var collected: std.StringHashMapUnmanaged(u64) = .empty;
    var name_tokens = std.mem.tokenizeScalar(u8, names, ' ');
    var value_tokens = std.mem.tokenizeScalar(u8, values, ' ');
    // Callgrind leaves trailing zeros off the collected values.
    while (name_tokens.next()) |event_name| {
        const value = if (value_tokens.next()) |token| try std.fmt.parseInt(u64, token, 10) else 0;
        try collected.put(arena, event_name, value);
    }
    const event = struct {
        fn sum(events: *const std.StringHashMapUnmanaged(u64), event_names: []const []const u8) !u64 {
            var total: u64 = 0;
            for (event_names) |event_name| total += events.get(event_name) orelse return error.CountMissing;
            return total / counted_frames;
        }
    };
    return .{
        .instructions = try event.sum(&collected, &.{"Ir"}),
        .i1_misses = try event.sum(&collected, &.{"I1mr"}),
        .d1_misses = try event.sum(&collected, &.{ "D1mr", "D1mw" }),
        .last_level_misses = try event.sum(&collected, &.{ "ILmr", "DLmr", "DLmw" }),
        .branch_misses = try event.sum(&collected, &.{ "Bcm", "Bim" }),
    };
}

/// The text after `marker` on its line, past Valgrind's `==pid==` prefix.
pub fn summaryLine(stderr: []const u8, marker: []const u8) ?[]const u8 {
    const start = (std.mem.indexOf(u8, stderr, marker) orelse return null) + marker.len;
    const end = std.mem.indexOfScalarPos(u8, stderr, start, '\n') orelse stderr.len;
    return std.mem.trim(u8, stderr[start..end], " \r");
}

/// Writes the counts as one flat JSON object, a key per line in their order.
pub fn writeJson(writer: *Io.Writer, counts: []const Count) !void {
    try writer.writeAll("{\n");
    for (counts, 0..) |count, index| {
        try writer.print("  \"{s}\": {d}{s}\n", .{ count.key, count.per_frame, if (index + 1 < counts.len) "," else "" });
    }
    try writer.writeAll("}\n");
}

fn saveJson(io: Io, path: []const u8, counts: []const Count) !void {
    const file = try Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [1024]u8 = undefined;
    var file_writer = file.writer(io, &buffer);
    try writeJson(&file_writer.interface, counts);
    try file_writer.interface.flush();
}

/// Prints each change against the baseline; true when a count that can fail grew past `growth_tolerance`.
/// A count absent from the baseline is printed as new.
pub fn compareWithBaseline(out: *Io.Writer, baseline: *const std.StringArrayHashMapUnmanaged(u64), counts: []const Count) !bool {
    try out.writeAll("\nagainst the baseline (only instructions can fail the check):\n");
    var grew = false;
    for (counts) |count| {
        const before = baseline.get(count.key) orelse {
            try out.print("  {s:<62} {d:>14}  new\n", .{ count.key, count.per_frame });
            continue;
        };
        const ratio = if (before == 0)
            (if (count.per_frame == 0) @as(f64, 1) else std.math.inf(f64))
        else
            @as(f64, @floatFromInt(count.per_frame)) / @as(f64, @floatFromInt(before));
        const too_much = count.can_fail_compare and ratio > growth_tolerance;
        if (too_much) grew = true;
        try out.print("  {s:<62} {d:>14} -> {d:>14}  {s}{d:.2}%{s}\n", .{
            count.key,
            before,
            count.per_frame,
            if (ratio >= 1) "+" else "",
            (ratio - 1) * 100,
            if (too_much) "  GREW" else "",
        });
    }
    return grew;
}

fn compare(io: Io, arena: std.mem.Allocator, out: *Io.Writer, path: []const u8, counts: []const Count) !bool {
    const contents = try Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(256 * 1024));
    const baseline = try std.json.parseFromSliceLeaky(std.json.ArrayHashMap(u64), arena, contents, .{});
    return compareWithBaseline(out, &baseline.map, counts);
}

fn Options(comptime Phase: type) type {
    return struct {
        run_scenario: ?struct { name: []const u8, phase: Phase } = null,
        json_path: ?[]const u8 = null,
        compare_path: ?[]const u8 = null,
    };
}

fn parseOptions(comptime Phase: type, arguments: []const [:0]const u8) !Options(Phase) {
    var options: Options(Phase) = .{};
    var index: usize = 1;
    while (index < arguments.len) : (index += 1) {
        const argument = arguments[index];
        if (std.mem.eql(u8, argument, "--run") and index + 2 < arguments.len) {
            const phase = std.meta.stringToEnum(Phase, arguments[index + 2]) orelse return error.UnknownPhase;
            options.run_scenario = .{ .name = arguments[index + 1], .phase = phase };
            index += 2;
        } else if (std.mem.eql(u8, argument, "--json") and index + 1 < arguments.len) {
            index += 1;
            options.json_path = arguments[index];
        } else if (std.mem.eql(u8, argument, "--compare") and index + 1 < arguments.len) {
            index += 1;
            options.compare_path = arguments[index];
        } else {
            std.debug.print("unknown argument \"{s}\"; expected --json <path> or --compare <path>\n", .{argument});
            return error.UnknownArgument;
        }
    }
    return options;
}

fn hasPhase(comptime Package: type, comptime Scene: type, phase: Package.Phase) bool {
    return if (@hasDecl(Package, "hasPhase")) Package.hasPhase(Scene, phase) else true;
}

fn runScenario(comptime Package: type, name: []const u8, phase: Package.Phase, io: Io, gpa: std.mem.Allocator) !void {
    inline for (Package.Scenarios) |Scene| {
        if (std.mem.eql(u8, name, Scene.name)) {
            if (!hasPhase(Package, Scene, phase)) return error.UnknownPhase;
            return Package.runCounted(Scene, io, gpa, phase);
        }
    }
    std.debug.print("unknown scenario \"{s}\"\n", .{name});
    return error.UnknownScenario;
}

/// Counts every scenario's phases under Callgrind, prints them, and saves or compares them as the arguments ask.
/// `Package` declares `Scenarios`, a tuple of types each with a `name`, a `Phase` enum,
/// `runCounted(Scene, io, gpa, phase)`, and optionally `hasPhase(Scene, phase)`.
pub fn main(comptime Package: type, init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const arguments = try init.minimal.args.toSlice(arena);
    const options = try parseOptions(Package.Phase, arguments);
    if (options.run_scenario) |run| return runScenario(Package, run.name, run.phase, io, init.gpa);

    var counts: std.ArrayList(Count) = .empty;
    inline for (Package.Scenarios) |Scene| {
        for (std.enums.values(Package.Phase)) |phase| {
            if (!hasPhase(Package, Scene, phase)) continue;
            const key = try std.fmt.allocPrint(arena, "{s}, {s}", .{ Scene.name, @tagName(phase) });
            const events = try countUnderCallgrind(io, arena, arguments[0], Scene.name, @tagName(phase));
            // The instruction key has no suffix, so a baseline saved before the miss counts still gates on it.
            try counts.append(arena, .{ .key = key, .per_frame = events.instructions, .can_fail_compare = true });
            const misses = [_]struct { []const u8, u64 }{
                .{ "I1 misses", events.i1_misses },
                .{ "D1 misses", events.d1_misses },
                .{ "LL misses", events.last_level_misses },
                .{ "branch misses", events.branch_misses },
            };
            for (misses) |miss| {
                try counts.append(arena, .{ .key = try std.fmt.allocPrint(arena, "{s}, {s}", .{ key, miss[0] }), .per_frame = miss[1], .can_fail_compare = false });
            }
        }
    }

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = Io.File.stdout().writer(io, &stdout_buffer);
    const out = &stdout_writer.interface;
    try out.print("{s:<62} {s:>14}\n", .{ "scenario, phase, event", "per frame" });
    for (counts.items) |count| try out.print("{s:<62} {d:>14}\n", .{ count.key, count.per_frame });
    try out.flush();

    if (options.json_path) |path| try saveJson(io, path, counts.items);
    const grew = if (options.compare_path) |path| try compare(io, arena, out, path, counts.items) else false;
    try out.flush();
    if (grew) return error.InstructionsGrew;
}

const test_counts = [_]Count{
    .{ .key = "box tree, build", .per_frame = 103, .can_fail_compare = true },
    .{ .key = "box tree, build, D1 misses", .per_frame = 200, .can_fail_compare = false },
};

fn baselineOf(arena: std.mem.Allocator, json: []const u8) !std.json.ArrayHashMap(u64) {
    return std.json.parseFromSliceLeaky(std.json.ArrayHashMap(u64), arena, json, .{});
}

test "the JSON is one flat object, a key per line" {
    var buffer: [256]u8 = undefined;
    var writer: Io.Writer = .fixed(&buffer);
    try writeJson(&writer, &test_counts);
    try std.testing.expectEqualStrings(
        \\{
        \\  "box tree, build": 103,
        \\  "box tree, build, D1 misses": 200
        \\}
        \\
    , writer.buffered());
}

test "a gated count within the tolerance passes, and one past it fails" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    var buffer: [1024]u8 = undefined;

    var within: Io.Writer = .fixed(&buffer);
    const within_baseline = try baselineOf(arena_state.allocator(), "{\"box tree, build\": 101, \"box tree, build, D1 misses\": 100}");
    try std.testing.expect(!try compareWithBaseline(&within, &within_baseline.map, &test_counts));

    var past: Io.Writer = .fixed(&buffer);
    const past_baseline = try baselineOf(arena_state.allocator(), "{\"box tree, build\": 100, \"box tree, build, D1 misses\": 100}");
    try std.testing.expect(try compareWithBaseline(&past, &past_baseline.map, &test_counts));
    try std.testing.expect(std.mem.indexOf(u8, past.buffered(), "+3.00%  GREW\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, past.buffered(), "+100.00%\n") != null);
}

test "a count missing from the baseline is printed as new and passes" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    var buffer: [1024]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    const baseline = try baselineOf(arena_state.allocator(), "{\"box tree, build, D1 misses\": 200}");
    try std.testing.expect(!try compareWithBaseline(&out, &baseline.map, &test_counts));
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "box tree, build") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "103  new\n") != null);
}
