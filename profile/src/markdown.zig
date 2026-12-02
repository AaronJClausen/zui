const std = @import("std");
const machine_state = @import("machine_state.zig");
const schema = @import("schema.zig");

const Writer = std.Io.Writer;

const most_rows = 15;

/// `report.md`: the run in a few lines, a warning for what was not steady
/// or missing, then the findings and the parts behind them.
pub fn write(report: *const schema.Report, out: *Writer) Writer.Error!void {
    try writeRun(report, out);
    try writeFindings(report, out);
    try writeFrames(report, out);
    try writeZonesAndFunctions(report, out);
    try writeIoAndWaits(report, out);
    try writeCache(report, out);
    try writeLimits(report, out);
    try writeCollector(report, out);
}

fn writeLocation(location: schema.SourceLocation, out: *Writer) Writer.Error!void {
    try out.print("`{s}`", .{location.function});
    if (location.file) |file| {
        try out.print(" at {s}", .{file});
        if (location.line) |line| try out.print(":{d}", .{line});
    }
}

fn writeOptionalNumber(value: ?f64, out: *Writer) Writer.Error!void {
    if (value) |found| try out.print("{d:.3}", .{found}) else try out.writeAll("–");
}

fn writeRun(report: *const schema.Report, out: *Writer) Writer.Error!void {
    const run = report.run;
    try out.print("# zui-profile report: {s}\n\n", .{if (run.application.len > 0) run.application else run.trace});
    try out.print("- **Application:** {s}", .{if (run.application.len > 0) run.application else "unnamed"});
    if (run.application_source) |source| try out.print(" ({s})", .{source});
    try out.print(", commit {s}", .{run.commit orelse "unknown"});
    if (run.commit_source) |source| try out.print(" ({s})", .{source});
    try out.print(", {s}, {s}, {s}\n", .{ run.build_mode orelse "an unknown build mode", run.target, run.os });
    try out.print("- **Machine:** {s}", .{run.machine.cpu orelse "an unknown CPU"});
    if (run.machine.logical_cores) |cores| try out.print(", {d} logical cores", .{cores});
    if (run.machine.physical_cores) |cores| try out.print(", {d} physical", .{cores});
    try out.writeAll("\n- **Run:** ");
    if (run.started) |at| try out.print("started {s}, ", .{at});
    if (run.duration_ms) |ms| try out.print("{d:.1} ms, ", .{ms});
    try out.print("{d} frames; the trace {s}, format {d}\n\n", .{ report.frames.count, run.trace, run.trace_format });

    if (!run.complete) try out.writeAll("> **Incomplete:** the run ended before zui_profile.deinit: the trace holds what was written until then.\n>\n");
    if (!run.steady) {
        try out.writeAll("> **Not steady:** ");
        for (run.unsteady_reasons, 0..) |reason, index| {
            if (index > 0) try out.writeAll("; ");
            const described = if (std.meta.stringToEnum(machine_state.UnsteadyReason, reason)) |known| known.description() else reason;
            try out.writeAll(described);
        }
        try out.writeAll(". Times from this run may not repeat; `zui-profile setup` makes the machine steady.\n>\n");
    }
    for (run.missing) |missing| try out.print("> **Missing:** {s}\n>\n", .{missing.reason});
    if (!run.complete or !run.steady or run.missing.len > 0) try out.writeAll("> The rest of this report stands on what the run had.\n\n");
}

fn writeFindings(report: *const schema.Report, out: *Writer) Writer.Error!void {
    try out.writeAll("## 1. Findings\n\n");
    if (report.findings.len == 0) {
        try out.writeAll("Nothing was found.\n\n");
        return;
    }
    for (report.findings) |finding| {
        try out.print("{d}. **{t}**: {s}. ", .{ finding.rank, finding.kind, finding.title });
        try writeLocation(finding.location, out);
        try out.print(".\n   It costs {d:.3} ms of the UI thread over {d} occurrences, {d:.3} ms each, and {d} of its frames missed their display frame; fixing it would save about {d:.3} ms.\n", .{
            finding.cost.ui_thread_ms,
            finding.cost.occurrences,
            finding.cost.per_occurrence_ms,
            finding.cost.frames_missed,
            finding.cost.saving_estimate_ms,
        });
        if (finding.frames_count > 0) {
            try out.writeAll("   Frames:");
            for (finding.frames) |frame| try out.print(" {d}", .{frame});
            if (finding.frames_count > finding.frames.len) try out.print(" and {d} more", .{finding.frames_count - finding.frames.len});
            try out.writeAll(".\n");
        }
        try writeEvidence(finding.evidence, out);
        try out.print("   Id: `{s}`.\n\n", .{finding.id});
    }
}

fn writeEvidence(evidence: schema.Evidence, out: *Writer) Writer.Error!void {
    if (evidence.zone == null and evidence.io == null and evidence.counters == null and evidence.region == null and evidence.stack == null) return;
    try out.writeAll("   Evidence:");
    if (evidence.zone) |zone| try out.print(" the zone `{s}`;", .{zone});
    if (evidence.io) |io| try out.print(" the operation `{s}`", .{io});
    if (evidence.bytes) |bytes| try out.print(", {d} bytes", .{bytes});
    if (evidence.io != null) try out.writeAll(";");
    if (evidence.counters) |counters| {
        try out.writeAll(" IPC ");
        try writeOptionalNumber(counters.ipc, out);
        try out.writeAll(", L1d misses per 1000 instructions ");
        try writeOptionalNumber(counters.l1d_misses_per_kilo_instruction, out);
        try out.writeAll(", last-level ");
        try writeOptionalNumber(counters.llc_misses_per_kilo_instruction, out);
        try out.writeAll(";");
    }
    if (evidence.region) |region| try out.print(" its loads miss in `{s}`;", .{region});
    if (evidence.stack) |stack| {
        try out.writeAll(" its stack:");
        for (stack, 0..) |frame, index| {
            try out.writeAll(if (index == 0) " " else ", ");
            try writeLocation(frame, out);
        }
    }
    try out.writeAll("\n");
}

fn writeFrames(report: *const schema.Report, out: *Writer) Writer.Error!void {
    const frames = report.frames;
    try out.writeAll("## 2. Frame times\n\n");
    if (frames.count == 0) {
        try out.writeAll("No frame was recorded: no thread ran `begin_frame`.\n\n");
        return;
    }
    try out.print("{d} frames against a display frame of {d:.3} ms; {d} missed it.\n\n", .{ frames.count, frames.display_interval_ms, frames.missed });
    try out.writeAll("| Median | 95th | 99th | Slowest |\n|---|---|---|---|\n| ");
    for ([_]?f64{ frames.median_ms, frames.p95_ms, frames.p99_ms, frames.max_ms }, 0..) |value, index| {
        if (index > 0) try out.writeAll(" | ");
        try writeOptionalNumber(value, out);
        try out.writeAll(" ms");
    }
    try out.writeAll(" |\n\nThe slowest frames:");
    for (frames.slowest, 0..) |slow, index| try out.print("{s} {d} ({d:.3} ms)", .{ if (index == 0) "" else ",", slow.frame, slow.ms });
    try out.writeAll(".\n\n");
}

fn writeZoneTable(zones: []const schema.Zone, out: *Writer) Writer.Error!void {
    try out.writeAll("| Zone | Kind | Thread | Count | Total ms | Self ms | Median µs | 95th µs | Max µs | IPC | L1d MPKI | LLC MPKI |\n|---|---|---|---|---|---|---|---|---|---|---|---|\n");
    for (zones[0..@min(zones.len, most_rows)]) |zone| {
        try out.writeAll("| ");
        try writeLocation(zone.location, out);
        try out.print(" | {t} | {s} | {d} | {d:.3} | {d:.3} | {d:.1} | {d:.1} | {d:.1} | ", .{ zone.kind, zone.thread, zone.count, zone.total_ms, zone.self_ms, zone.median_us, zone.p95_us, zone.max_us });
        try writeOptionalNumber(zone.ipc, out);
        try out.writeAll(" | ");
        try writeOptionalNumber(zone.l1d_misses_per_kilo_instruction, out);
        try out.writeAll(" | ");
        try writeOptionalNumber(zone.llc_misses_per_kilo_instruction, out);
        try out.writeAll(" |\n");
    }
    try out.writeAll("\n");
}

fn writeZonesAndFunctions(report: *const schema.Report, out: *Writer) Writer.Error!void {
    try out.writeAll("## 3. Zones and functions\n\nBy total time:\n\n");
    try writeZoneTable(report.zones, out);
    var by_count: [most_rows * 4]schema.Zone = undefined;
    const counted = by_count[0..@min(report.zones.len, by_count.len)];
    @memcpy(counted, report.zones[0..counted.len]);
    std.mem.sort(schema.Zone, counted, {}, struct {
        fn lessThan(_: void, a: schema.Zone, b: schema.Zone) bool {
            return a.count > b.count;
        }
    }.lessThan);
    try out.writeAll("By count:\n\n");
    try writeZoneTable(counted, out);
    if (report.functions.len == 0) {
        try out.writeAll("No function was sampled.\n\n");
        return;
    }
    try out.writeAll("Functions, by the samples of the processor's cycles:\n\n| Function | Samples | Share | Own share | Count | Callers | Hot path | SIMD candidate |\n|---|---|---|---|---|---|---|---|\n");
    for (report.functions[0..@min(report.functions.len, most_rows)]) |function| {
        try out.writeAll("| ");
        try writeLocation(function.location, out);
        try out.print(" | {d} | {d:.3} | {d:.3} | ", .{ function.samples, function.share, function.self_share });
        if (function.count) |count| try out.print("{d}", .{count}) else try out.writeAll("–");
        try out.writeAll(" | ");
        for (function.callers, 0..) |caller, index| try out.print("{s}`{s}` {d:.2}", .{ if (index == 0) "" else ", ", caller.function, caller.share });
        try out.print(" | {s} | {s} |\n", .{ if (function.hot_path) "yes" else "no", if (function.simd_candidate) "yes" else "no" });
    }
    try out.writeAll("\n");
}

fn writeIoAndWaits(report: *const schema.Report, out: *Writer) Writer.Error!void {
    try out.writeAll("## 4. I/O and waits\n\n");
    if (report.io.operations.len == 0) {
        try out.writeAll("No I/O was recorded: the run wrapped no `Io`, or made no operation through it.\n\n");
    } else {
        try out.writeAll("| Operation | Count | Bytes | Total ms | Max ms |\n|---|---|---|---|---|\n");
        for (report.io.operations[0..@min(report.io.operations.len, most_rows)]) |operation| {
            try out.print("| `{s}` | {d} | {d} | {d:.3} | {d:.3} |\n", .{ operation.kind, operation.count, operation.bytes, operation.total_ms, operation.max_ms });
        }
        try out.writeAll("\n");
    }
    if (report.waits.len == 0) {
        try out.writeAll("No thread waited for a task.\n\n");
    } else {
        try out.writeAll("| Wait | Thread | Count | Total ms | Max ms | Waited for | Frames |\n|---|---|---|---|---|---|---|\n");
        for (report.waits[0..@min(report.waits.len, most_rows)]) |wait| {
            try out.writeAll("| ");
            try writeLocation(wait.location, out);
            try out.print(" | {s} | {d} | {d:.3} | {d:.3} | {s} |", .{ wait.thread, wait.count, wait.total_ms, wait.max_ms, wait.waited_for orelse "–" });
            for (wait.frames) |frame| try out.print(" {d}", .{frame});
            try out.writeAll(" |\n");
        }
        try out.writeAll("\n");
    }
    if (report.io.could_overlap.len > 0) {
        try out.writeAll("Work that could have overlapped:\n\n");
        for (report.io.could_overlap) |overlap| {
            try out.writeAll("- a read in ");
            try writeLocation(overlap.first, out);
            try out.writeAll(", then one in ");
            try writeLocation(overlap.second, out);
            try out.print(", neither waiting for the other: about {d:.3} ms\n", .{overlap.saving_estimate_ms});
        }
        try out.writeAll("\n");
    }
}

fn writeCache(report: *const schema.Report, out: *Writer) Writer.Error!void {
    try out.writeAll("## 5. Cache behavior\n\n");
    var zones: [most_rows * 4]schema.Zone = undefined;
    var counted: usize = 0;
    for (report.zones) |zone| {
        if (zone.l1d_misses_per_kilo_instruction == null and zone.llc_misses_per_kilo_instruction == null) continue;
        if (counted == zones.len) break;
        zones[counted] = zone;
        counted += 1;
    }
    if (counted == 0) {
        try out.writeAll("No zone's misses were counted: `Config.counters` was empty or its counters were refused.\n\n");
    } else {
        std.mem.sort(schema.Zone, zones[0..counted], {}, struct {
            fn lessThan(_: void, a: schema.Zone, b: schema.Zone) bool {
                return (a.llc_misses_per_kilo_instruction orelse a.l1d_misses_per_kilo_instruction orelse 0) > (b.llc_misses_per_kilo_instruction orelse b.l1d_misses_per_kilo_instruction orelse 0);
            }
        }.lessThan);
        try out.writeAll("The zones with the most misses per thousand instructions:\n\n");
        try writeZoneTable(zones[0..counted], out);
    }
    if (report.cache.loads_sampled == 0) {
        try out.writeAll("No load was sampled.\n\n");
        return;
    }
    try out.print("{d} loads that missed were sampled. Where they fell:\n\n| Target | Kind | Samples | Mean latency (cycles) | Read by |\n|---|---|---|---|---|\n", .{report.cache.loads_sampled});
    for (report.cache.misses_by_target) |target| {
        try out.print("| `{s}` | {t} | {d} | {d:.0} | ", .{ target.name, target.kind, target.samples, target.mean_latency_cycles });
        if (target.location) |location| try writeLocation(location, out) else try out.writeAll("–");
        try out.writeAll(" |\n");
    }
    try out.writeAll("\n");
}

fn writeLimits(report: *const schema.Report, out: *Writer) Writer.Error!void {
    try out.writeAll("## 6. Limits\n\n| Limit | Owner | Value | High-water mark | Frame | Dropped |\n|---|---|---|---|---|---|\n");
    for (report.limits) |limit| {
        try out.print("| `{s}` | {s} | {d} | {d} | ", .{ limit.name, limit.owner, limit.value, limit.high_water });
        if (limit.frame) |frame| try out.print("{d}", .{frame}) else try out.writeAll("–");
        try out.print(" | {d} |\n", .{limit.dropped});
    }
    try out.writeAll("\n");
}

fn writeCollector(report: *const schema.Report, out: *Writer) Writer.Error!void {
    const collector = report.collector;
    try out.writeAll("## 7. The collector\n\n");
    try out.print("A zone costs the collector {d:.3} ns, its begin and end recorded", .{collector.zone_cost_ns});
    if (collector.zone_cost_with_counters_ns) |with_counters| try out.print(", and {d:.3} ns with its counters read", .{with_counters});
    try out.print("; {s} subtracted from the zones around it. The clock is {s}", .{ if (collector.subtracted) "it is" else "nothing is", collector.clock });
    if (collector.ticks_per_second) |rate| try out.print(", at {d:.0} ticks a second", .{rate});
    try out.print(". Dropped: {d} records, {d} threads' records, {d} zones' records, {d} Ios, {d} samples.\n\n", .{ collector.dropped.records, collector.dropped.threads, collector.dropped.zones, collector.dropped.ios, collector.dropped.samples });
    try out.writeAll("| Thread | Role | OS id | Records | Dropped |\n|---|---|---|---|---|\n");
    for (report.run.threads) |thread| {
        try out.print("| {d} | {s} | ", .{ thread.index, thread.role });
        if (thread.os_id) |id| try out.print("{d}", .{id}) else try out.writeAll("–");
        try out.print(" | {d} | {d} |\n", .{ thread.records, thread.dropped });
    }
}
