const std = @import("std");
const Io = std.Io;
const statistics = @import("zui_bench_statistics");
const Context = @import("context.zig").Context;
const analysis_module = @import("analysis.zig");
const Analysis = analysis_module.Analysis;
const facts_module = @import("facts.zig");
const Facts = facts_module.Facts;
const findings = @import("findings.zig");
const round = findings.round;
const locationOf = findings.locationOf;
const report = @import("report.zig");
const report_command = @import("report_command.zig");
const schema = @import("schema.zig");

pub const usage = "query <trace> <query> [--json]";
pub const queries_list = "the queries are --top, --zone, --frames, --explain-frame and --compare";

/// `--compare` judges a zone only when it ran this often in both runs,
/// and took this share of the frames' work in one of them: a zone of a
/// few microseconds moves by more than the collector's own error.
pub const least_compared_calls = 10;
pub const least_compared_share = 0.01;
/// A change is called when the whole interval lies this far past 1.
pub const called_change = 0.02;

pub const TopBy = enum { time, count, misses, io, waits };

pub const FrameChoice = union(enum) { number: u32, slowest };

pub const Query = union(enum) {
    top: struct { by: TopBy, limit: usize },
    zone: []const u8,
    frames: struct { first: u32, last: u32 },
    explain_frame: FrameChoice,
    compare: []const u8,
};

pub const Parsed = struct {
    trace: []const u8,
    query: Query,
    json: bool,
};

/// Reads a query's arguments, or says what is wrong with them and returns
/// null.
pub fn parse(out: *Io.Writer, arguments: []const []const u8) !?Parsed {
    var trace: ?[]const u8 = null;
    var query: ?Query = null;
    var json = false;
    var limit: usize = 10;
    var index: usize = 0;
    while (index < arguments.len) : (index += 1) {
        const argument = arguments[index];
        if (!std.mem.startsWith(u8, argument, "--")) {
            if (trace != null) return refuse(out, "zui-profile: query takes one trace", .{});
            trace = argument;
            continue;
        }
        if (std.mem.eql(u8, argument, "--json")) {
            json = true;
            continue;
        }
        const known = [_][]const u8{ "--top", "--limit", "--zone", "--frames", "--explain-frame", "--compare" };
        const is_known = for (known) |name| {
            if (std.mem.eql(u8, argument, name)) break true;
        } else false;
        if (!is_known) return refuse(out, "zui-profile: unknown query {s}; " ++ queries_list, .{argument});
        index += 1;
        if (index == arguments.len) return refuse(out, "zui-profile: {s} takes a value", .{argument});
        const value = arguments[index];
        if (std.mem.eql(u8, argument, "--limit")) {
            limit = std.fmt.parseInt(usize, value, 10) catch return refuse(out, "zui-profile: --limit takes a count, got {s}", .{value});
            continue;
        }
        if (query != null) return refuse(out, "zui-profile: query answers one query at a time", .{});
        if (std.mem.eql(u8, argument, "--top")) {
            const by = std.meta.stringToEnum(TopBy, value) orelse return refuse(out, "zui-profile: --top takes time, count, misses, io or waits, got {s}", .{value});
            query = .{ .top = .{ .by = by, .limit = 0 } };
        } else if (std.mem.eql(u8, argument, "--zone")) {
            query = .{ .zone = value };
        } else if (std.mem.eql(u8, argument, "--frames")) {
            const dash = std.mem.indexOfScalar(u8, value, '-') orelse return refuse(out, "zui-profile: --frames takes <from>-<to>, got {s}", .{value});
            const first = std.fmt.parseInt(u32, value[0..dash], 10) catch return refuse(out, "zui-profile: --frames takes <from>-<to>, got {s}", .{value});
            const last = std.fmt.parseInt(u32, value[dash + 1 ..], 10) catch return refuse(out, "zui-profile: --frames takes <from>-<to>, got {s}", .{value});
            if (last < first) return refuse(out, "zui-profile: --frames takes <from>-<to>, got {s}", .{value});
            query = .{ .frames = .{ .first = first, .last = last } };
        } else if (std.mem.eql(u8, argument, "--explain-frame")) {
            if (std.mem.eql(u8, value, "slowest")) {
                query = .{ .explain_frame = .slowest };
            } else {
                query = .{ .explain_frame = .{ .number = std.fmt.parseInt(u32, value, 10) catch return refuse(out, "zui-profile: --explain-frame takes a frame's number or slowest, got {s}", .{value}) } };
            }
        } else if (std.mem.eql(u8, argument, "--compare")) {
            query = .{ .compare = value };
        }
    }
    var found = query orelse return refuse(out, "usage: zui-profile " ++ usage ++ "; " ++ queries_list, .{});
    switch (found) {
        .top => |*top| top.limit = limit,
        else => {},
    }
    return .{ .trace = trace orelse return refuse(out, "usage: zui-profile " ++ usage, .{}), .query = found, .json = json };
}

fn refuse(out: *Io.Writer, comptime message: []const u8, arguments: anytype) !?Parsed {
    try out.print(message ++ "\n", arguments);
    return null;
}

pub fn run(context: *const Context, arguments: []const []const u8) !u8 {
    const parsed = try parse(context.out, arguments) orelse return 2;
    const bytes = try report_command.readTrace(context, parsed.trace) orelse return 1;
    const analyzed = try report_command.analyzeOrRefuse(context, parsed.trace, bytes) orelse return 1;
    return answer(context, &analyzed, parsed);
}

/// Answers a query over a trace already analyzed.
pub fn answer(context: *const Context, analyzed: *const report.Analyzed, parsed: Parsed) !u8 {
    const arena = context.arena;
    const out = context.out;
    const facts = analyzed.facts;
    switch (parsed.query) {
        .top => |top| try answerTop(arena, out, facts, top.by, top.limit, parsed.json),
        .zone => |name| {
            const found = try zoneAnswer(arena, facts, name) orelse {
                try out.print("zui-profile: {s} has no zone or function named {s}\n", .{ parsed.trace, name });
                return 1;
            };
            if (parsed.json) try writeJson(found, out) else try writeZoneText(found, out);
        },
        .frames => |range| {
            const frames = try framesAnswer(arena, facts, range.first, range.last);
            if (parsed.json) try writeJson(.{ .frames = frames }, out) else try writeFramesText(frames, out);
        },
        .explain_frame => |choice| {
            const frame_number = frameNumberOf(facts, choice) orelse {
                try out.print("zui-profile: {s} has {d} frames; there is no frame {f}\n", .{ parsed.trace, facts.analysis.frames.len, ChoiceText{ .choice = choice } });
                return 1;
            };
            const explained = try explainFrame(arena, facts, frame_number);
            if (parsed.json) try writeJson(explained, out) else try writeExplainedText(explained, out);
        },
        .compare => |other_path| {
            const other_bytes = try report_command.readTrace(context, other_path) orelse return 1;
            const other = try report_command.analyzeOrRefuse(context, other_path, other_bytes) orelse return 1;
            const compared = try compare(arena, facts, other.facts, std.fs.path.basename(other_path));
            if (parsed.json) try writeJson(compared, out) else try writeComparisonText(compared, out);
        },
    }
    return 0;
}

const ChoiceText = struct {
    choice: FrameChoice,

    pub fn format(text: ChoiceText, writer: *Io.Writer) Io.Writer.Error!void {
        switch (text.choice) {
            .number => |number| try writer.print("{d}", .{number}),
            .slowest => try writer.writeAll("slowest"),
        }
    }
};

fn writeJson(value: anytype, out: *Io.Writer) !void {
    try std.json.Stringify.value(value, .{ .whitespace = .indent_2 }, out);
    try out.writeByte('\n');
}

fn writeLocation(location: schema.SourceLocation, out: *Io.Writer) !void {
    try out.writeAll(location.function);
    if (location.file) |file| {
        try out.print(" at {s}", .{file});
        if (location.line) |line| try out.print(":{d}", .{line});
    }
}

fn answerTop(arena: std.mem.Allocator, out: *Io.Writer, facts: *Facts, by: TopBy, limit: usize, json: bool) !void {
    switch (by) {
        .time, .count => {
            const zones = try report.allZones(arena, facts);
            const functions = try report.allFunctions(arena, facts);
            if (by == .count) {
                std.mem.sort(schema.Zone, zones, {}, struct {
                    fn lessThan(_: void, a: schema.Zone, b: schema.Zone) bool {
                        return a.count > b.count;
                    }
                }.lessThan);
                std.mem.sort(schema.Function, functions, {}, struct {
                    fn lessThan(_: void, a: schema.Function, b: schema.Function) bool {
                        if ((a.count orelse 0) != (b.count orelse 0)) return (a.count orelse 0) > (b.count orelse 0);
                        return a.samples > b.samples;
                    }
                }.lessThan);
            }
            const listed_zones = zones[0..@min(zones.len, limit)];
            const listed_functions = functions[0..@min(functions.len, limit)];
            if (json) return writeJson(.{ .zones = listed_zones, .functions = listed_functions }, out);
            try out.print("Zones by {s}:\n", .{if (by == .time) "total time" else "count"});
            for (listed_zones) |zone| {
                try out.print("  {d:>10.3} ms  {d:>10.3} ms own  {d:>8} calls  {s} ({t}, {s})", .{ zone.total_ms, zone.self_ms, zone.count, zone.name, zone.kind, zone.thread });
                if (zone.location.file) |file| try out.print(" at {s}:{d}", .{ file, zone.location.line orelse 0 });
                try out.writeByte('\n');
            }
            try out.print("Functions by {s}:\n", .{if (by == .time) "samples" else "count"});
            for (listed_functions) |function| {
                try out.print("  {d:>6.1}%  {d:>6.1}% own  ", .{ function.share * 100, function.self_share * 100 });
                if (function.count) |count| try out.print("{d:>8} calls  ", .{count}) else try out.writeAll("               ");
                try writeLocation(function.location, out);
                try out.writeByte('\n');
            }
        },
        .misses => {
            var counted: std.ArrayList(schema.Zone) = .empty;
            for (try report.allZones(arena, facts)) |zone| {
                if (zone.llc_misses_per_kilo_instruction != null or zone.l1d_misses_per_kilo_instruction != null) try counted.append(arena, zone);
            }
            std.mem.sort(schema.Zone, counted.items, {}, struct {
                fn missesOf(zone: schema.Zone) f64 {
                    return zone.llc_misses_per_kilo_instruction orelse zone.l1d_misses_per_kilo_instruction orelse 0;
                }
                fn lessThan(_: void, a: schema.Zone, b: schema.Zone) bool {
                    return missesOf(a) > missesOf(b);
                }
            }.lessThan);
            const zones = counted.items[0..@min(counted.items.len, limit)];
            const cache = try report.allCache(arena, facts, limit);
            if (json) return writeJson(.{ .zones = zones, .misses_by_target = cache.misses_by_target }, out);
            try out.writeAll("Zones by misses per thousand instructions (last level, L1d):\n");
            if (zones.len == 0) try out.writeAll("  none counted: Config.counters was empty or refused\n");
            for (zones) |zone| try out.print("  {d:>8.3}  {d:>8.3}  {s} ({s})\n", .{ zone.llc_misses_per_kilo_instruction orelse 0, zone.l1d_misses_per_kilo_instruction orelse 0, zone.name, zone.thread });
            try out.print("Sampled loads that missed, {d} in all, by where they fell:\n", .{cache.loads_sampled});
            for (cache.misses_by_target) |target| try out.print("  {d:>8}  {d:>6.0} cycles  {s} ({t})\n", .{ target.samples, target.mean_latency_cycles, target.name, target.kind });
        },
        .io => {
            const io = try report.buildIo(arena, facts);
            const operations = io.operations[0..@min(io.operations.len, limit)];
            if (json) return writeJson(.{ .operations = operations }, out);
            try out.writeAll("Operations by time:\n");
            for (operations) |operation| try out.print("  {d:>10.3} ms  {d:>8}×  {d:>12} bytes  max {d:.3} ms  {s}\n", .{ operation.total_ms, operation.count, operation.bytes, operation.max_ms, operation.kind });
        },
        .waits => {
            const waits = try report.buildWaits(arena, facts);
            const listed = waits[0..@min(waits.len, limit)];
            if (json) return writeJson(.{ .waits = listed }, out);
            try out.writeAll("Waits by time:\n");
            if (listed.len == 0) try out.writeAll("  none: no thread waited for a task\n");
            for (listed) |wait| {
                try out.print("  {d:>10.3} ms  {d:>6}×  max {d:.3} ms  {s}  for {s}  ", .{ wait.total_ms, wait.count, wait.max_ms, wait.thread, wait.waited_for orelse "a task" });
                try writeLocation(wait.location, out);
                try out.writeByte('\n');
            }
        },
    }
}

pub const Distribution = struct {
    count: u64,
    min_us: f64,
    median_us: f64,
    p95_us: f64,
    p99_us: f64,
    max_us: f64,
};

pub const ZoneAnswer = struct {
    name: []const u8,
    zones: []const schema.Zone,
    distribution: ?Distribution,
    callers: []const schema.Caller,
    calls: []const schema.Caller,
    function: ?schema.Function,
};

fn sharesOf(arena: std.mem.Allocator, counts: *const std.StringArrayHashMapUnmanaged(u64), total: u64) ![]const schema.Caller {
    var shares: std.ArrayList(schema.Caller) = .empty;
    for (counts.keys(), counts.values()) |name, count| {
        try shares.append(arena, .{ .function = name, .share = round(@as(f64, @floatFromInt(count)) / @as(f64, @floatFromInt(@max(total, 1)))) });
    }
    std.mem.sort(schema.Caller, shares.items, {}, struct {
        fn lessThan(_: void, a: schema.Caller, b: schema.Caller) bool {
            return a.share > b.share;
        }
    }.lessThan);
    return shares.items;
}

pub fn zoneAnswer(arena: std.mem.Allocator, facts: *Facts, name: []const u8) !?ZoneAnswer {
    const analysis = facts.analysis;
    var zones: std.ArrayList(schema.Zone) = .empty;
    for (try report.allZones(arena, facts)) |zone| {
        if (std.mem.eql(u8, zone.name, name)) try zones.append(arena, zone);
    }
    const function: ?schema.Function = for (try report.allFunctions(arena, facts)) |candidate| {
        if (std.mem.eql(u8, candidate.location.function, name)) break candidate;
    } else null;
    if (zones.items.len == 0 and function == null) return null;

    var durations: std.ArrayList(f64) = .empty;
    var callers: std.StringArrayHashMapUnmanaged(u64) = .empty;
    var calls: std.StringArrayHashMapUnmanaged(u64) = .empty;
    var instances: u64 = 0;
    for (analysis.zones) |instance| {
        const is_this = std.mem.eql(u8, analysis.zoneName(instance.zone), name);
        if (is_this) {
            instances += 1;
            try durations.append(arena, analysis.inclusiveNanoseconds(instance));
            if (instance.parent) |parent| {
                const entry = try callers.getOrPutValue(arena, analysis.zoneName(analysis.zones[parent].zone), 0);
                entry.value_ptr.* += 1;
            }
        }
        if (instance.parent) |parent| {
            if (std.mem.eql(u8, analysis.zoneName(analysis.zones[parent].zone), name)) {
                const entry = try calls.getOrPutValue(arena, analysis.zoneName(instance.zone), 0);
                entry.value_ptr.* += 1;
            }
        }
    }
    var sampled_calls: std.StringArrayHashMapUnmanaged(u64) = .empty;
    var sampled: u64 = 0;
    for (facts.functions) |candidate| {
        if (std.mem.eql(u8, candidate.location.function, name)) sampled = candidate.samples;
        if (candidate.callers.get(name)) |count| try sampled_calls.put(arena, candidate.location.function, count);
    }
    var distribution: ?Distribution = null;
    if (durations.items.len > 0) {
        std.mem.sortUnstable(f64, durations.items, {}, std.sort.asc(f64));
        const us = 1.0 / @as(f64, std.time.ns_per_us);
        const sorted = durations.items;
        distribution = .{
            .count = sorted.len,
            .min_us = round(sorted[0] * us),
            .median_us = round(facts_module.quantile(sorted, 0.5).? * us),
            .p95_us = round(facts_module.quantile(sorted, 0.95).? * us),
            .p99_us = round(facts_module.quantile(sorted, 0.99).? * us),
            .max_us = round(sorted[sorted.len - 1] * us),
        };
    }
    return .{
        .name = name,
        .zones = zones.items,
        .distribution = distribution,
        .callers = if (callers.count() > 0) try sharesOf(arena, &callers, instances) else if (function) |found| found.callers else &.{},
        .calls = if (calls.count() > 0) try sharesOf(arena, &calls, instances) else try sharesOf(arena, &sampled_calls, sampled),
        .function = function,
    };
}

fn writeZoneText(found: ZoneAnswer, out: *Io.Writer) !void {
    try out.print("{s}\n", .{found.name});
    for (found.zones) |zone| {
        try out.print("  zone ({t}, {s}): {d} calls, {d:.3} ms, {d:.3} ms own", .{ zone.kind, zone.thread, zone.count, zone.total_ms, zone.self_ms });
        if (zone.location.file) |file| try out.print(", at {s}:{d}", .{ file, zone.location.line orelse 0 });
        try out.writeByte('\n');
        if (zone.ipc) |ipc| try out.print("  counters: IPC {d:.3}, last-level misses per 1000 instructions {d:.3}\n", .{ ipc, zone.llc_misses_per_kilo_instruction orelse 0 });
    }
    if (found.distribution) |distribution| {
        try out.print("  times: min {d:.1} µs, median {d:.1}, 95th {d:.1}, 99th {d:.1}, max {d:.1}\n", .{ distribution.min_us, distribution.median_us, distribution.p95_us, distribution.p99_us, distribution.max_us });
    }
    if (found.function) |function| {
        try out.print("  sampled: {d} samples, {d:.1}% of all, {d:.1}% its own, at ", .{ function.samples, function.share * 100, function.self_share * 100 });
        try writeLocation(function.location, out);
        try out.writeByte('\n');
    }
    try out.writeAll("  called by:");
    for (found.callers) |caller| try out.print(" {s} {d:.2}", .{ caller.function, caller.share });
    try out.writeAll("\n  calls:");
    for (found.calls) |callee| try out.print(" {s} {d:.2}", .{ callee.function, callee.share });
    try out.writeByte('\n');
}

pub const NamedTime = struct { name: []const u8, ms: f64 };
pub const FrameWait = struct { location: schema.SourceLocation, ms: f64 };

pub const FrameDetail = struct {
    frame: u32,
    ms: f64,
    missed: bool,
    slowest_zones: []const NamedTime,
    waits: []const FrameWait,
};

fn framesAnswer(arena: std.mem.Allocator, facts: *Facts, first: u32, last: u32) ![]const FrameDetail {
    const analysis = facts.analysis;
    var details: std.ArrayList(FrameDetail) = .empty;
    const ms = 1.0 / @as(f64, std.time.ns_per_ms);
    for (analysis.frames) |frame| {
        if (frame.number < first or frame.number > last) continue;
        var zones: std.ArrayList(NamedTime) = .empty;
        for (analysis.zones) |instance| {
            if (instance.frame != frame.number or instance.ring != analysis.ui_ring) continue;
            if (analysis.zoneKind(instance.zone) == .collector) continue;
            try zones.append(arena, .{ .name = analysis.zoneName(instance.zone), .ms = round(analysis.selfNanoseconds(instance) * ms) });
        }
        std.mem.sort(NamedTime, zones.items, {}, struct {
            fn lessThan(_: void, a: NamedTime, b: NamedTime) bool {
                return a.ms > b.ms;
            }
        }.lessThan);
        var waits: std.ArrayList(FrameWait) = .empty;
        for (analysis.awaits) |waited| {
            if (waited.frame != frame.number or !waited.waited) continue;
            try waits.append(arena, .{ .location = locationOf(analysis.callSite(waited.addresses)), .ms = round(analysis.nanoseconds(waited.end -| waited.begin) * ms) });
        }
        try details.append(arena, .{
            .frame = frame.number,
            .ms = round(frame.work_ns * ms),
            .missed = facts.frameMissed(frame.number),
            .slowest_zones = zones.items[0..@min(zones.items.len, 3)],
            .waits = waits.items,
        });
    }
    return details.items;
}

fn writeFramesText(frames: []const FrameDetail, out: *Io.Writer) !void {
    if (frames.len == 0) try out.writeAll("no frame in the range\n");
    for (frames) |frame| {
        try out.print("frame {d}: {d:.3} ms{s}; slowest:", .{ frame.frame, frame.ms, if (frame.missed) ", missed" else "" });
        for (frame.slowest_zones) |zone| try out.print(" {s} {d:.3} ms", .{ zone.name, zone.ms });
        for (frame.waits) |wait| {
            try out.print("; waited {d:.3} ms in ", .{wait.ms});
            try writeLocation(wait.location, out);
        }
        try out.writeByte('\n');
    }
}

fn frameNumberOf(facts: *const Facts, choice: FrameChoice) ?u32 {
    const frames = facts.analysis.frames;
    switch (choice) {
        .number => |number| return if (number < frames.len) number else null,
        .slowest => {
            if (frames.len == 0) return null;
            var slowest = frames[0];
            for (frames[1..]) |frame| {
                if (frame.work_ns > slowest.work_ns) slowest = frame;
            }
            return slowest.number;
        },
    }
}

pub const EventKind = enum { zone, io, wait, mark, sample };

pub const Event = struct {
    at_ms: f64,
    kind: EventKind,
    thread: []const u8,
    name: []const u8,
    depth: ?u16 = null,
    ms: ?f64 = null,
    bytes: ?u64 = null,
    location: ?schema.SourceLocation = null,
};

pub const ExplainedFrame = struct {
    frame: u32,
    ms: f64,
    missed: bool,
    events: []const Event,
};

pub fn explainFrame(arena: std.mem.Allocator, facts: *Facts, number: u32) !ExplainedFrame {
    const analysis = facts.analysis;
    const frame = analysis.frames[number];
    const ms = 1.0 / @as(f64, std.time.ns_per_ms);
    var events: std.ArrayList(Event) = .empty;
    const at = struct {
        fn of(a: *const Analysis, begin: u64, ticks: u64) f64 {
            return round(a.nanoseconds(ticks -| begin) / std.time.ns_per_ms);
        }
    }.of;
    const inside = struct {
        fn of(f: analysis_module.Frame, ticks: u64) bool {
            return ticks >= f.begin and ticks < f.end;
        }
    }.of;
    for (analysis.zones) |instance| {
        if (!inside(frame, instance.begin)) continue;
        try events.append(arena, .{ .at_ms = at(analysis, frame.begin, instance.begin), .kind = .zone, .thread = try roleText(arena, analysis, instance.ring), .name = analysis.zoneName(instance.zone), .depth = instance.depth, .ms = round(analysis.inclusiveNanoseconds(instance) * ms) });
    }
    for (analysis.ios) |done| {
        if (!inside(frame, done.begin)) continue;
        try events.append(arena, .{ .at_ms = at(analysis, frame.begin, done.begin), .kind = .io, .thread = try roleText(arena, analysis, done.ring), .name = analysis.zoneName(done.zone), .ms = round(analysis.nanoseconds(done.end -| done.begin) * ms), .bytes = done.bytes });
    }
    for (analysis.awaits) |waited| {
        if (!inside(frame, waited.begin) or !waited.waited) continue;
        try events.append(arena, .{ .at_ms = at(analysis, frame.begin, waited.begin), .kind = .wait, .thread = try roleText(arena, analysis, waited.ring), .name = analysis.zoneName(waited.zone), .ms = round(analysis.nanoseconds(waited.end -| waited.begin) * ms), .location = locationOf(analysis.callSite(waited.addresses)) });
    }
    for (analysis.marks) |mark| {
        if (!inside(frame, mark.ticks)) continue;
        try events.append(arena, .{ .at_ms = at(analysis, frame.begin, mark.ticks), .kind = .mark, .thread = try roleText(arena, analysis, mark.ring), .name = analysis.zoneName(mark.zone) });
    }
    for (analysis.samples) |sampled| {
        const sample = sampled.sample;
        if (sample.kind != .cycles or sample.depth == 0 or !inside(frame, sample.ticks)) continue;
        const location = analysis.symbolizer.locateInstruction(sample.returnAddress(0));
        try events.append(arena, .{ .at_ms = at(analysis, frame.begin, sample.ticks), .kind = .sample, .thread = try roleText(arena, analysis, sampled.ring), .name = location.function, .location = locationOf(location) });
    }
    std.mem.sort(Event, events.items, {}, struct {
        fn lessThan(_: void, a: Event, b: Event) bool {
            return a.at_ms < b.at_ms;
        }
    }.lessThan);
    return .{ .frame = number, .ms = round(frame.work_ns * ms), .missed = facts.frameMissed(number), .events = events.items };
}

fn roleText(arena: std.mem.Allocator, analysis: *const Analysis, ring: u16) ![]const u8 {
    return std.fmt.allocPrint(arena, "{f}", .{analysis.roleOf(ring)});
}

fn writeExplainedText(explained: ExplainedFrame, out: *Io.Writer) !void {
    try out.print("frame {d}: {d:.3} ms of work{s}\n", .{ explained.frame, explained.ms, if (explained.missed) ", missed its display frame" else "" });
    for (explained.events) |event| {
        try out.print("  {d:>9.3} ms  {s:<6}  ", .{ event.at_ms, event.thread });
        try out.splatByteAll(' ', 2 * @as(usize, event.depth orelse 0));
        try out.print("{t} {s}", .{ event.kind, event.name });
        if (event.ms) |took| try out.print(" {d:.3} ms", .{took});
        if (event.bytes) |bytes| if (bytes > 0) try out.print(", {d} bytes", .{bytes});
        if (event.location) |location| if (event.kind != .sample) {
            try out.writeAll(" in ");
            try writeLocation(location, out);
        };
        try out.writeByte('\n');
    }
}

pub const Change = enum { none, slower, faster };

pub const Comparison = struct {
    name: []const u8,
    thread: []const u8,
    pairs: u64,
    median_ratio: f64,
    lower: f64,
    upper: f64,
    change: Change,
};

pub const NotJudged = struct { name: []const u8, thread: []const u8 };

pub const Compared = struct {
    against: []const u8,
    frames: ?Comparison,
    zones: []const Comparison,
    not_judged: []const NotJudged,
};

/// This run's times against `other`'s, as `bench-compare` judges them:
/// the median of the ratios of the times paired in order, with its
/// bootstrap 95% interval, a change called only when the whole interval
/// lies more than 2% past 1.
pub fn compare(arena: std.mem.Allocator, facts: *Facts, other: *Facts, other_name: []const u8) !Compared {
    var frame_ratios: std.ArrayList(f64) = .empty;
    const paired_frames = @min(other.analysis.frames.len, facts.analysis.frames.len);
    for (facts.analysis.frames[0..paired_frames], other.analysis.frames[0..paired_frames]) |frame, other_frame| {
        if (frame.work_ns > 0 and other_frame.work_ns > 0) try frame_ratios.append(arena, frame.work_ns / other_frame.work_ns);
    }
    const frames: ?Comparison = if (frame_ratios.items.len > 0) try judge(arena, "frames", "ui", frame_ratios.items) else null;

    var zones: std.ArrayList(Comparison) = .empty;
    var not_judged: std.ArrayList(NotJudged) = .empty;
    for (facts.zones) |*zone| {
        const name = facts.analysis.zoneName(zone.zone);
        const thread = try roleText(arena, facts.analysis, zone.ring);
        const matching = matchingZone(other, name, thread) orelse continue;
        const share = @max(zone.total_ns / @max(facts.ui_work_ns, 1), matching.total_ns / @max(other.ui_work_ns, 1));
        if (zone.count < least_compared_calls or matching.count < least_compared_calls or share < least_compared_share) {
            try not_judged.append(arena, .{ .name = name, .thread = thread });
            continue;
        }
        var ratios: std.ArrayList(f64) = .empty;
        const paired = @min(zone.instances.items.len, matching.instances.items.len);
        for (zone.instances.items[0..paired], matching.instances.items[0..paired]) |index, other_index| {
            const time = facts.analysis.inclusiveNanoseconds(facts.analysis.zones[index]);
            const other_time = other.analysis.inclusiveNanoseconds(other.analysis.zones[other_index]);
            if (time > 0 and other_time > 0) try ratios.append(arena, time / other_time);
        }
        if (ratios.items.len == 0) continue;
        try zones.append(arena, try judge(arena, name, thread, ratios.items));
    }
    std.mem.sort(Comparison, zones.items, {}, struct {
        fn lessThan(_: void, a: Comparison, b: Comparison) bool {
            return @abs(a.median_ratio - 1) > @abs(b.median_ratio - 1);
        }
    }.lessThan);
    return .{ .against = other_name, .frames = frames, .zones = zones.items, .not_judged = not_judged.items };
}

fn matchingZone(facts: *Facts, name: []const u8, thread: []const u8) ?*facts_module.ZoneFacts {
    for (facts.zones) |*zone| {
        if (!std.mem.eql(u8, facts.analysis.zoneName(zone.zone), name)) continue;
        var buffer: [32]u8 = undefined;
        const role = std.fmt.bufPrint(&buffer, "{f}", .{facts.analysis.roleOf(zone.ring)}) catch continue;
        if (std.mem.eql(u8, role, thread)) return zone;
    }
    return null;
}

fn judge(arena: std.mem.Allocator, name: []const u8, thread: []const u8, ratios: []const f64) !Comparison {
    const interval = try statistics.bootstrapMedian(arena, &.{ratios});
    const change: Change = if (interval.lower > 1 + called_change) .slower else if (interval.upper < 1 - called_change) .faster else .none;
    return .{
        .name = name,
        .thread = thread,
        .pairs = ratios.len,
        .median_ratio = round(interval.estimate),
        .lower = round(interval.lower),
        .upper = round(interval.upper),
        .change = change,
    };
}

fn writeComparisonText(compared: Compared, out: *Io.Writer) !void {
    try out.print("against {s}, the median of the ratios with its 95% interval; a change is called only past 2%:\n", .{compared.against});
    if (compared.frames) |frames| try writeComparisonLine(frames, out);
    for (compared.zones) |zone| try writeComparisonLine(zone, out);
    if (compared.not_judged.len > 0) {
        try out.writeAll("not judged, too few calls or too little time:");
        for (compared.not_judged) |zone| try out.print(" {s} ({s})", .{ zone.name, zone.thread });
        try out.writeByte('\n');
    }
}

fn writeComparisonLine(comparison: Comparison, out: *Io.Writer) !void {
    try out.print("  {s} ({s}): {d:.3}× ({d:.3} to {d:.3}) over {d} pairs: {s}\n", .{
        comparison.name,
        comparison.thread,
        comparison.median_ratio,
        comparison.lower,
        comparison.upper,
        comparison.pairs,
        switch (comparison.change) {
            .none => "no change",
            .slower => "slower",
            .faster => "faster",
        },
    });
}
