const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const testing = std.testing;
const fixture = @import("fixture");
const format = @import("zui_profile").format;
const Context = @import("context.zig").Context;
const main = @import("main.zig");
const markdown = @import("markdown.zig");
const report = @import("report.zig");
const report_command = @import("report_command.zig");
const schema = @import("schema.zig");
const symbols = @import("symbols.zig");
const test_clock = @import("test_clock.zig");
const view = @import("view.zig");

/// A run of the injected fixture under the profiler, and both reports on
/// its trace, on the clock the run read or on one the test sets.
const InjectedRun = struct {
    arena_state: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    directory: []const u8,
    trace_path: []const u8,
    bytes: []const u8,
    analyzed: report.Analyzed,
    markdown: []const u8,
    json: std.json.Value,

    fn start(run: *InjectedRun, injection: []const u8, extra: []const []const u8) !void {
        try run.record(injection, extra);
        errdefer run.deinit();
        try run.analyze();
    }

    /// Starts a run whose trace is retimed onto `clock` before it is
    /// analyzed, for a test whose verdict rests on how long things took.
    fn startOnClock(run: *InjectedRun, injection: []const u8, extra: []const []const u8, clock: test_clock.Clock) !void {
        try run.record(injection, extra);
        errdefer run.deinit();
        run.bytes = try test_clock.retime(run.arena_state.allocator(), run.bytes, clock);
        try run.tmp.dir.writeFile(testing.io, .{ .sub_path = "injected.trace", .data = run.bytes });
        try run.analyze();
    }

    fn record(run: *InjectedRun, injection: []const u8, extra: []const []const u8) !void {
        run.arena_state = .init(testing.allocator);
        errdefer run.arena_state.deinit();
        run.tmp = testing.tmpDir(.{});
        errdefer run.tmp.cleanup();
        const arena = run.arena_state.allocator();
        run.directory = try run.tmp.dir.realPathFileAlloc(testing.io, ".", arena);
        run.trace_path = try std.fs.path.join(arena, &.{ run.directory, "injected.trace" });
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(arena, &.{ fixture.injected_path, "--trace", run.trace_path, "--data", run.directory, "--inject", injection });
        try argv.appendSlice(arena, extra);
        // Without a PATH, the fixture's deinit finds no zui-profile to open a viewer with.
        var environment: std.process.Environ.Map = .init(arena);
        const result = try std.process.run(arena, testing.io, .{ .argv = argv.items, .environ_map = &environment, .stdout_limit = .limited(1 << 16), .stderr_limit = .limited(1 << 16) });
        if (result.term != .exited or result.term.exited != 0) {
            std.debug.print("the fixture failed: {any}\n{s}\n", .{ result.term, result.stderr });
            return error.FixtureFailed;
        }
        run.bytes = try Io.Dir.cwd().readFileAlloc(testing.io, run.trace_path, arena, .limited(1 << 30));
    }

    fn analyze(run: *InjectedRun) !void {
        const arena = run.arena_state.allocator();
        run.analyzed = try report.analyze(arena, testing.io, run.bytes, "injected.trace");
        var written: Io.Writer.Allocating = .init(arena);
        try markdown.write(&run.analyzed.report, &written.writer);
        run.markdown = written.written();
        var json: Io.Writer.Allocating = .init(arena);
        try report.writeJson(&run.analyzed.report, &json.writer);
        run.json = try std.json.parseFromSliceLeaky(std.json.Value, arena, json.written(), .{});
    }

    fn deinit(run: *InjectedRun) void {
        run.tmp.cleanup();
        run.arena_state.deinit();
    }

    fn has(run: *const InjectedRun, capability: format.Capability) bool {
        return run.analyzed.trace.has(capability);
    }

    /// The line of the application's zone `name`, from the zone table.
    fn zoneLine(run: *const InjectedRun, name: []const u8) !u32 {
        return (run.analyzed.trace.zoneNamed(name) orelse return error.TestExpectedZone).line;
    }

    /// The first finding as `report.md` lists it.
    fn markdownLead(run: *const InjectedRun) ![]const u8 {
        const heading = "## 1. Findings\n\n";
        const start_at = (std.mem.indexOf(u8, run.markdown, heading) orelse return error.TestExpectedFindings) + heading.len;
        const rest = run.markdown[start_at..];
        const end = std.mem.indexOf(u8, rest, "\n\n") orelse rest.len;
        return rest[0..end];
    }

    fn jsonLead(run: *const InjectedRun) !std.json.ObjectMap {
        const findings = run.json.object.get("findings").?.array;
        if (findings.items.len == 0) return error.TestExpectedFindings;
        return findings.items[0].object;
    }

    fn findingOf(run: *const InjectedRun, kind: schema.FindingKind) ?schema.Finding {
        for (run.analyzed.report.findings) |finding| if (finding.kind == kind) return finding;
        return null;
    }
};

/// Checks that the injected problem leads both reports, in `function`
/// of the fixture, at `line` or within `lines_after` of it.
fn expectLeads(run: *const InjectedRun, kind: schema.FindingKind, function: []const u8, line: u32, lines_after: u32) !void {
    const findings = run.analyzed.report.findings;
    if (findings.len == 0 or findings[0].kind != kind) {
        std.debug.print("expected {t} to lead; the report reads:\n{s}\n", .{ kind, run.markdown });
        return error.TestExpectedLead;
    }
    const lead = findings[0];
    try testing.expectEqualStrings(function, lead.location.function);
    try testing.expect(std.mem.endsWith(u8, lead.location.file.?, "injected.zig"));
    try testing.expect(lead.location.line.? >= line and lead.location.line.? <= line + lines_after);
    try testing.expect(lead.cost.ui_thread_ms > 0);
    try testing.expect(lead.frames_count > 0);

    const written = try run.markdownLead();
    try testing.expect(std.mem.startsWith(u8, written, "1. **"));
    try testing.expect(std.mem.indexOf(u8, written, @tagName(kind)) != null);
    var location_buffer: [256]u8 = undefined;
    const location = try std.fmt.bufPrint(&location_buffer, "`{s}` at {s}:{d}", .{ function, lead.location.file.?, lead.location.line.? });
    try testing.expect(std.mem.indexOf(u8, written, location) != null);

    const json_lead = try run.jsonLead();
    try testing.expectEqualStrings(@tagName(kind), json_lead.get("kind").?.string);
    try testing.expectEqual(@as(i64, 1), json_lead.get("rank").?.integer);
    const json_location = json_lead.get("location").?.object;
    try testing.expectEqualStrings(function, json_location.get("function").?.string);
    try testing.expectEqualStrings(lead.location.file.?, json_location.get("file").?.string);
    try testing.expectEqual(@as(i64, lead.location.line.?), json_location.get("line").?.integer);
    var id_buffer: [256]u8 = undefined;
    try testing.expectEqualStrings(try std.fmt.bufPrint(&id_buffer, "{t}:{s}@{s}:{d}", .{ kind, function, lead.location.file.?, lead.location.line.? }), json_lead.get("id").?.string);
}

const injected_kinds = [_]schema.FindingKind{ .slow_zone, .ui_thread_wait, .cache_misses, .serial_io, .limit_near };

test "a run with nothing injected has none of the injected problems on the test's clock" {
    var run: InjectedRun = undefined;
    try run.startOnClock("none", &.{}, .{ .counters = .charged });
    defer run.deinit();
    for (run.analyzed.report.findings) |finding| {
        for (injected_kinds) |injected| {
            if (finding.kind != injected) continue;
            std.debug.print("a clean run found {s}\n", .{finding.id});
            return error.TestUnexpectedFinding;
        }
    }
    try testing.expectEqual(@as(u32, 60), run.analyzed.report.frames.count);
    try testing.expect(std.mem.indexOf(u8, run.markdown, "## 1. Findings") != null);
}

test "a run that waits for events between frames leaves the waits out of its frames, which neither miss nor lead to a finding" {
    const waited_ms = 100;
    const charges = test_clock.fixture_charges ++ [_]test_clock.Charge{.{ .name = "wait_for_events", .nanoseconds = waited_ms * std.time.ns_per_ms }};
    var run: InjectedRun = undefined;
    try run.startOnClock("idle", &.{}, .{ .charges = &charges });
    defer run.deinit();
    const frames = run.analyzed.report.frames;
    try testing.expectEqual(@as(u32, 60), frames.count);
    try testing.expectEqual(@as(u32, 0), frames.missed);
    try testing.expect(frames.max_ms.? < 2);
    try testing.expect(frames.p99_ms.? < 2);
    for (run.analyzed.report.findings) |finding| {
        if (finding.cost.frames_missed > 0 or finding.kind == .slow_zone) {
            std.debug.print("an idle run found {s}\n", .{finding.id});
            return error.TestUnexpectedFinding;
        }
    }
    const waits = for (run.analyzed.report.io.operations) |operation| {
        if (std.mem.eql(u8, operation.kind, "wait_for_events")) break operation;
    } else return error.TestExpectedWaitForEvents;
    try testing.expectEqual(@as(u64, 6), waits.count);
    try testing.expectEqual(@as(f64, 6 * waited_ms), waits.total_ms);
}

test "threads of an Io's pool that come and go, many more than the rings, all record, and nothing is dropped" {
    var run: InjectedRun = undefined;
    try run.start("pool_threads", &.{});
    defer run.deinit();
    const report_of_run = run.analyzed.report;
    try testing.expectEqual(@as(u64, 0), report_of_run.collector.dropped.threads);
    try testing.expectEqual(null, run.findingOf(.collector_dropped));
    const tug = run.analyzed.trace.zoneNamed("moorTug").?;
    try testing.expectEqual(@as(u64, 40), tug.calls);
    var moorings_begun: usize = 0;
    var handovers: usize = 0;
    for (run.analyzed.trace.rings) |ring| {
        handovers += ring.handovers.items.len;
        for (ring.records.items) |record| moorings_begun += @intFromBool(record.kind == .begin and record.zone == tug.id);
    }
    try testing.expectEqual(@as(usize, 40), moorings_begun);
    try testing.expect(handovers > 0);
}

test "an injected slow function leads both reports with its source location" {
    var run: InjectedRun = undefined;
    try run.startOnClock("slow_function", &.{}, .{});
    defer run.deinit();
    try expectLeads(&run, .slow_zone, "chartCourse", try run.zoneLine("chartCourse"), 0);
    const lead = run.analyzed.report.findings[0];
    try testing.expectEqual(@as(u64, 6), lead.cost.occurrences);
    try testing.expectEqual(@as(f64, 12), lead.cost.per_occurrence_ms);
    try testing.expectEqualSlices(u32, &.{ 9, 19, 29, 39, 49, 59 }, lead.frames);
}

test "a blocking read on the UI thread leads both reports with the call site of its await" {
    var run: InjectedRun = undefined;
    try run.startOnClock("ui_thread_read", &.{}, .{});
    defer run.deinit();
    if (!run.has(.io_wrapped) or !symbols.reads_debug_information) return error.SkipZigTest;
    try expectLeads(&run, .ui_thread_wait, "awaitTideReport", try run.zoneLine("awaitTideReport"), 4);
    const lead = run.analyzed.report.findings[0];
    try testing.expectEqualStrings("fileReadPositional", lead.evidence.io.?);
    try testing.expect(lead.evidence.bytes.? >= 6 * (32 << 20));
    try testing.expectEqual(@as(usize, 1), run.analyzed.report.waits.len);
    try testing.expectEqualStrings("ui", run.analyzed.report.waits[0].thread);
    try testing.expectEqualStrings("fileReadPositional", run.analyzed.report.waits[0].waited_for.?);
}

test "a cache-hostile loop leads both reports with its miss rate and the region it reads" {
    var run: InjectedRun = undefined;
    try run.startOnClock("cache_hostile", &.{}, .{});
    defer run.deinit();
    if (!run.has(.counters)) {
        std.debug.print("skipped: the run had no counters\n", .{});
        return error.SkipZigTest;
    }
    try expectLeads(&run, .cache_misses, "sumTideTable", try run.zoneLine("sumTideTable"), 0);
    const counters = run.analyzed.report.findings[0].evidence.counters.?;
    try testing.expect(counters.llc_misses_per_kilo_instruction.? >= 20);
    if (run.has(.precise_loads)) try testing.expectEqualStrings("tide table", run.analyzed.report.findings[0].evidence.region.?);
}

test "a loop counted just under 20 last-level misses per thousand instructions is no finding" {
    var charges = test_clock.fixture_charges;
    for (&charges) |*charge| {
        if (std.mem.eql(u8, charge.name, "sumTideTable")) charge.counted = .initDefault(0, .{ .instructions = 200_000, .llc_misses = 3_998 });
    }
    var run: InjectedRun = undefined;
    try run.startOnClock("none", &.{}, .{ .charges = &charges, .counters = .charged });
    defer run.deinit();
    if (!run.has(.counters)) return error.SkipZigTest;
    const zone = for (run.analyzed.report.zones) |zone| {
        if (std.mem.eql(u8, zone.name, "sumTideTable")) break zone;
    } else return error.TestExpectedZone;
    try testing.expectEqual(@as(?f64, 19.99), zone.llc_misses_per_kilo_instruction);
    try testing.expect(run.findingOf(.cache_misses) == null);
}

test "a function no zone marks appears with its share of the samples, its callers and its source location" {
    var run: InjectedRun = undefined;
    try run.start("slow_function", &.{});
    defer run.deinit();
    if (!symbols.reads_debug_information) return error.SkipZigTest;
    if (!run.has(.sampling) or !run.has(.call_stacks)) {
        std.debug.print("skipped: the run had no sampling\n", .{});
        return error.SkipZigTest;
    }
    const function = for (run.analyzed.report.functions) |function| {
        if (std.mem.eql(u8, function.location.function, "spinFor")) break function;
    } else {
        std.debug.print("{s}\n", .{run.markdown});
        return error.TestExpectedFunction;
    };
    try testing.expect(run.analyzed.trace.zoneNamed("spinFor") == null);
    try testing.expect(function.share > 0.1);
    try testing.expectEqual(null, function.count);
    try testing.expect(std.mem.endsWith(u8, function.location.file.?, "injected.zig"));
    try testing.expect(function.location.line != null);
    var called_by_chart_course = false;
    for (function.callers) |caller| {
        if (std.mem.eql(u8, caller.function, "chartCourse")) called_by_chart_course = true;
    }
    try testing.expect(called_by_chart_course);
}

test "a run without counters says so at the top of both reports, and the rest stands" {
    var run: InjectedRun = undefined;
    try run.startOnClock("slow_function", &.{"--no-counters"}, .{});
    defer run.deinit();
    try testing.expect(!run.has(.counters));
    const missing = for (run.analyzed.report.run.missing) |missing| {
        if (std.mem.eql(u8, missing.capability, "counters")) break missing;
    } else return error.TestExpectedMissing;
    try testing.expectEqualStrings("counters: Config.counters is empty", missing.reason);
    const top = run.markdown[0..std.mem.indexOf(u8, run.markdown, "## 1. Findings").?];
    try testing.expect(std.mem.indexOf(u8, top, "**Missing:** counters: Config.counters is empty") != null);
    try testing.expect(run.analyzed.report.collector.zone_cost_with_counters_ns == null);
    try expectLeads(&run, .slow_zone, "chartCourse", try run.zoneLine("chartCourse"), 0);
    try testing.expectEqual(null, run.analyzed.report.findings[0].evidence.counters);
}

test "two reads one after the other with no dependency are a serial_io finding" {
    var run: InjectedRun = undefined;
    try run.startOnClock("serial_reads", &.{}, .{});
    defer run.deinit();
    if (!run.has(.io_wrapped)) return error.SkipZigTest;
    const finding = run.findingOf(.serial_io) orelse {
        std.debug.print("{s}\n", .{run.markdown});
        return error.TestExpectedFinding;
    };
    try testing.expectEqualStrings("loadBerthsAndCranes", finding.location.function);
    try testing.expectEqual(@as(u64, 6), finding.cost.occurrences);
    try testing.expectEqual(@as(usize, 1), run.analyzed.report.io.could_overlap.len);
    try testing.expect(std.mem.indexOf(u8, run.markdown, "Work that could have overlapped") != null);
}

test "a frame near a limit is a limit_near finding" {
    var run: InjectedRun = undefined;
    try run.start("near_limit", &.{});
    defer run.deinit();
    const finding = run.findingOf(.limit_near) orelse return error.TestExpectedFinding;
    try testing.expectEqualStrings("max_elements", finding.location.function);
    try testing.expectEqualStrings("limit_near:max_elements@zui:0", finding.id);
    const limit = for (run.analyzed.report.limits) |limit| {
        if (std.mem.eql(u8, limit.name, "max_elements")) break limit;
    } else return error.TestExpectedLimit;
    try testing.expectEqual(@as(u64, 64), limit.value);
    try testing.expect(limit.high_water >= 58 and limit.high_water <= 64);
}

test "both reports state the collector's cost, the capabilities missing and the machine's state" {
    var run: InjectedRun = undefined;
    try run.start("none", &.{});
    defer run.deinit();
    const written = run.analyzed.report;
    try testing.expect(written.collector.zone_cost_ns > 0);
    try testing.expect(written.collector.subtracted);
    if (run.has(.counters)) try testing.expect(written.collector.zone_cost_with_counters_ns.? > 0);
    try testing.expect(std.mem.indexOf(u8, run.markdown, "## 7. The collector") != null);
    try testing.expect(std.mem.indexOf(u8, run.markdown, "A zone costs the collector") != null);
    try testing.expectEqual(@as(i64, schema.version), run.json.object.get("schema").?.integer);
    const expected_keys = [_][]const u8{ "schema", "run", "collector", "findings", "frames", "zones", "functions", "io", "waits", "cache", "limits", "startup", "closing", "steps" };
    try testing.expectEqual(expected_keys.len, run.json.object.count());
    for (expected_keys, run.json.object.keys()) |expected, found| try testing.expectEqualStrings(expected, found);
    for (written.run.missing) |missing| {
        try testing.expect(std.mem.indexOf(u8, run.markdown, missing.reason) != null);
    }
    try testing.expectEqual(written.run.steady, std.mem.indexOf(u8, run.markdown, "**Not steady:**") == null);
    try testing.expect(std.mem.indexOf(u8, run.markdown, "**Application:** injected (Config.name), commit fixture (Config.commit), ") != null);
    const json_run = run.json.object.get("run").?.object;
    try testing.expectEqualStrings("Config.name", json_run.get("application_source").?.string);
    try testing.expectEqualStrings("Config.commit", json_run.get("commit_source").?.string);
    if (builtin.os.tag == .linux) try testing.expect(run.has(.timestamp_counter) or run.analyzed.trace.run.clock == .monotonic);
}

test "a run in an unsteady state is flagged at the top of both reports, with each reason" {
    var run: InjectedRun = undefined;
    try run.start("none", &.{});
    defer run.deinit();
    const arena = run.arena_state.allocator();
    var machine = run.analyzed.trace.machine.?;
    machine.turbo = .on;
    machine.governor = "powersave";
    machine.power_source = .battery;
    const state = try report.machineStateOf(arena, machine);
    const reasons = state.steadiness();
    try testing.expect(reasons.contains(.turbo_on) and reasons.contains(.governor_not_performance) and reasons.contains(.on_battery));

    run.analyzed.trace.machine = machine;
    run.analyzed.report = try report.build(arena, run.analyzed.facts, run.analyzed.report.findings, "injected.trace");
    try testing.expect(!run.analyzed.report.run.steady);
    var written: Io.Writer.Allocating = .init(arena);
    try markdown.write(&run.analyzed.report, &written.writer);
    const top = written.written()[0..std.mem.indexOf(u8, written.written(), "## 1. Findings").?];
    try testing.expect(std.mem.indexOf(u8, top, "**Not steady:** Turbo Boost is on; a core's governor is not performance; the machine runs on battery.") != null);
    var json: Io.Writer.Allocating = .init(arena);
    try report.writeJson(&run.analyzed.report, &json.writer);
    try testing.expect(std.mem.indexOf(u8, json.written(), "\"steady\": false") != null);
    try testing.expect(std.mem.indexOf(u8, json.written(), "\"turbo_on\",") != null);
}

test "a trace cut short is read as far as its last whole section, and both reports say so" {
    var run: InjectedRun = undefined;
    try run.start("none", &.{});
    defer run.deinit();
    run.bytes = run.bytes[0 .. run.bytes.len / 2];
    try run.analyze();
    try testing.expect(!run.analyzed.report.run.complete);
    try testing.expect(!run.json.object.get("run").?.object.get("complete").?.bool);
    try testing.expect(std.mem.indexOf(u8, run.markdown, "the run ended before zui_profile.deinit: the trace holds what was written until then") != null);
}

test "a module rebuilt since the run is refused, and the reports say why" {
    var run: InjectedRun = undefined;
    try run.startOnClock("ui_thread_read", &.{}, .{});
    defer run.deinit();
    if (!run.has(.io_wrapped) or !symbols.reads_debug_information) return error.SkipZigTest;
    const arena = run.arena_state.allocator();
    var rewritten: Io.Writer.Allocating = .init(arena);
    try rewritten.writer.writeAll(run.bytes[0..@sizeOf(format.Header)]);
    var reader = try format.open(run.bytes);
    const executable = run.analyzed.trace.run.executable_path;
    while (reader.next()) |section| {
        if (section.known() != .modules) {
            try format.writeSectionHeader(&rewritten.writer, section.known() orelse continue, section.payload.len);
            try rewritten.writer.writeAll(section.payload);
            try format.writePadding(&rewritten.writer, section.payload.len);
            continue;
        }
        var modules: std.ArrayList(format.Module) = .empty;
        var found = format.Modules.parse(section.payload);
        while (found.next()) |module| {
            var changed = module;
            if (std.mem.eql(u8, module.path, executable)) changed.build_id = "\xde\xad\xbe\xef";
            try modules.append(arena, changed);
        }
        var length: u64 = 0;
        for (modules.items) |module| length += module.length();
        try format.writeSectionHeader(&rewritten.writer, .modules, length);
        for (modules.items) |module| try module.write(&rewritten.writer);
        try format.writePadding(&rewritten.writer, length);
    }
    run.bytes = rewritten.written();
    try run.analyze();
    const missing = for (run.analyzed.report.run.missing) |missing| {
        if (std.mem.eql(u8, missing.capability, "debug_information")) break missing;
    } else return error.TestExpectedMissing;
    try testing.expect(std.mem.indexOf(u8, missing.reason, "deadbeef") != null);
    try testing.expect(std.mem.indexOf(u8, missing.reason, "rebuilt since") != null);
    try testing.expect(std.mem.indexOf(u8, run.markdown, missing.reason) != null);
    try testing.expectEqualStrings("?", run.analyzed.report.findings[0].location.function);
}

/// A context for the analyzer's commands, writing into `out`.
fn commandContext(arena: std.mem.Allocator, out: *Io.Writer, answers: *Io.Reader) Context {
    return .{
        .io = testing.io,
        .arena = arena,
        .root = "/",
        .restore_path = "",
        .elevation = .{ .tee = &.{"tee"} },
        .answers = answers,
        .out = out,
        .process_watch = .fromSeconds(0),
        .own_pid = null,
    };
}

test "report writes report.md and report.json beside the trace, or in --out, and keeps the trace" {
    var run: InjectedRun = undefined;
    try run.start("slow_function", &.{});
    defer run.deinit();
    const arena = run.arena_state.allocator();
    var out: Io.Writer.Allocating = .init(arena);
    var answers: Io.Reader = .fixed("");
    const context = commandContext(arena, &out.writer, &answers);
    try testing.expectEqual(@as(u8, 0), try report_command.run(&context, &.{run.trace_path}));
    const beside = try run.tmp.dir.readFileAlloc(testing.io, "report.md", arena, .limited(1 << 20));
    try testing.expect(std.mem.startsWith(u8, beside, "# zui-profile report: injected"));
    const json = try run.tmp.dir.readFileAlloc(testing.io, "report.json", arena, .limited(1 << 20));
    try testing.expect(std.mem.indexOf(u8, json, "\"schema\": 2") != null);
    try run.tmp.dir.access(testing.io, "injected.trace", .{});

    const elsewhere = try std.fs.path.join(arena, &.{ run.directory, "reports" });
    try testing.expectEqual(@as(u8, 0), try report_command.run(&context, &.{ run.trace_path, "--out", elsewhere }));
    try run.tmp.dir.access(testing.io, "reports/report.md", .{});
    try run.tmp.dir.access(testing.io, "reports/report.json", .{});
    try testing.expectEqual(@as(u8, 2), try report_command.run(&context, &.{}));
}

test "report refuses a file that is not a trace, and a trace of a format version it does not read" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const directory = try tmp.dir.realPathFileAlloc(testing.io, ".", arena);
    var version_two: [16]u8 = format.magic ++ [_]u8{ 2, 0 } ++ [_]u8{0} ** 6;
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "harbor.trace", .data = &version_two });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "notes.trace", .data = "not a trace at all" });
    var answers: Io.Reader = .fixed("");
    for ([_][2][]const u8{
        .{ "harbor.trace", " is format version 2; this zui-profile reads versions 1 to 1\n" },
        .{ "notes.trace", " is not a zui_profile trace\n" },
    }) |case| {
        var out: Io.Writer.Allocating = .init(arena);
        const context = commandContext(arena, &out.writer, &answers);
        const path = try std.fs.path.join(arena, &.{ directory, case[0] });
        try testing.expectEqual(@as(u8, 1), try report_command.run(&context, &.{path}));
        try testing.expectEqualStrings(try std.mem.concat(arena, u8, &.{ "zui-profile: ", path, case[1] }), out.written());
    }
}

test "view writes the reports, then starts the viewer on the trace and report.json and exits as it does" {
    var run: InjectedRun = undefined;
    try run.start("slow_function", &.{});
    defer run.deinit();
    const arena = run.arena_state.allocator();
    var answers: Io.Reader = .fixed("");
    const report_path = try std.fs.path.join(arena, &.{ run.directory, "report.json" });

    var missing_out: Io.Writer.Allocating = .init(arena);
    var missing = commandContext(arena, &missing_out.writer, &answers);
    missing.viewer = try std.fs.path.join(arena, &.{ run.directory, "no-viewer-here" });
    try testing.expectEqual(@as(u8, 1), try view.run(&missing, &.{run.trace_path}));
    try testing.expect(std.mem.indexOf(u8, missing_out.written(), "zig build profile-viewer") != null);
    try testing.expect(std.mem.indexOf(u8, missing_out.written(), try std.mem.concat(arena, u8, &.{ view.viewer_name, " ", run.trace_path, " ", report_path, "\n" })) != null);
    const written = try Io.Dir.cwd().readFileAlloc(testing.io, report_path, arena, .limited(1 << 24));
    try testing.expect(std.mem.indexOf(u8, written, "\"schema\": 2") != null);

    if (builtin.os.tag == .windows) return;
    var found_out: Io.Writer.Allocating = .init(arena);
    var found = commandContext(arena, &found_out.writer, &answers);
    found.viewer = "true";
    try testing.expectEqual(@as(u8, 0), try view.run(&found, &.{run.trace_path}));
    found.viewer = "false";
    try testing.expectEqual(@as(u8, 1), try view.run(&found, &.{run.trace_path}));
    try testing.expectEqual(@as(u8, 2), try view.run(&found, &.{}));
}

test "the planned commands each name the item that builds them and exit with status 2" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var answers: Io.Reader = .fixed("");
    for ([_][2][]const u8{ .{ "record", "26-profile:09-scripted-runs" }, .{ "run", "26-profile:09-scripted-runs" } }) |case| {
        var out: Io.Writer.Allocating = .init(arena);
        const context = commandContext(arena, &out.writer, &answers);
        const command = for (main.commands) |command| {
            if (std.mem.eql(u8, command.name, case[0])) break command;
        } else return error.TestExpectedCommand;
        try testing.expectEqual(@as(u8, 2), try command.run(&context, &.{}));
        try testing.expect(std.mem.indexOf(u8, out.written(), case[1]) != null);
    }
}
