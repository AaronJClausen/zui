const std = @import("std");
const format = @import("zui_profile").format;
const analysis_module = @import("analysis.zig");
const Analysis = analysis_module.Analysis;
const facts_module = @import("facts.zig");
const Facts = facts_module.Facts;
const schema = @import("schema.zig");
const symbols = @import("symbols.zig");
const Location = symbols.Location;

/// A zone is slow when one of its calls takes this share of the frame
/// interval, or its calls take this share of each frame on average.
pub const slow_call_share = 0.25;
pub const slow_frame_share = 0.10;
/// A zone misses the caches when its own code misses the last level this
/// often, or, with only L1 counted, L1 this often, per thousand
/// instructions, over at least this many instructions.
pub const llc_misses_per_kilo_instruction = 20.0;
pub const l1d_misses_per_kilo_instruction = 100.0;
pub const least_counted_instructions = 1_000_000;
/// A function is hot when it holds this share of the samples, itself,
/// and its zone runs at least this many times a frame.
pub const hot_self_share = 0.05;
pub const hot_calls_per_frame = 4;
/// Loads in one array or region are a finding when they are this share
/// of the loads sampled, and at least this many.
pub const target_load_share = 0.25;
pub const least_target_loads = 10;
/// A wait or a serial read is a finding past this share of a frame.
pub const least_frame_share = 0.01;
/// A limit is near at this share of its value.
pub const near_share = 0.9;

const Draft = struct {
    kind: schema.FindingKind,
    title: []const u8,
    location: Location,
    ui_thread_ns: f64,
    occurrences: u64,
    saving_ns: f64,
    frames: []const u32,
    evidence: schema.Evidence,
};

const Drafts = struct {
    arena: std.mem.Allocator,
    facts: *const Facts,
    list: std.ArrayList(Draft) = .empty,

    fn add(drafts: *Drafts, draft: Draft) !void {
        try drafts.list.append(drafts.arena, draft);
    }
};

pub fn find(arena: std.mem.Allocator, facts: *Facts) ![]const schema.Finding {
    var drafts: Drafts = .{ .arena = arena, .facts = facts };
    const zone_findings = try findZones(&drafts);
    try findWaits(&drafts);
    try findSerialIo(&drafts);
    try findHotFunctions(&drafts, zone_findings);
    try findLoadTargets(&drafts, zone_findings);
    try findLimits(&drafts);

    std.mem.sort(Draft, drafts.list.items, {}, struct {
        fn lessThan(_: void, a: Draft, b: Draft) bool {
            if (a.ui_thread_ns != b.ui_thread_ns) return a.ui_thread_ns > b.ui_thread_ns;
            return @intFromEnum(a.kind) < @intFromEnum(b.kind);
        }
    }.lessThan);
    const findings = try arena.alloc(schema.Finding, drafts.list.items.len);
    for (findings, drafts.list.items, 1..) |*finding, draft, rank| {
        var missed: u32 = 0;
        for (draft.frames) |frame| {
            if (facts.frameMissed(frame)) missed += 1;
        }
        const ms = 1.0 / @as(f64, std.time.ns_per_ms);
        finding.* = .{
            .id = try idOf(arena, draft.kind, draft.location),
            .kind = draft.kind,
            .rank = @intCast(rank),
            .title = draft.title,
            .cost = .{
                .ui_thread_ms = round(draft.ui_thread_ns * ms),
                .per_occurrence_ms = round(if (draft.occurrences > 0) draft.ui_thread_ns * ms / @as(f64, @floatFromInt(draft.occurrences)) else 0),
                .occurrences = draft.occurrences,
                .frames_missed = missed,
                .saving_estimate_ms = round(draft.saving_ns * ms),
            },
            .location = locationOf(draft.location),
            .frames = draft.frames[0..@min(draft.frames.len, 20)],
            .frames_count = @intCast(draft.frames.len),
            .evidence = draft.evidence,
        };
    }
    return findings;
}

pub fn round(value: f64) f64 {
    return @round(value * 1000) / 1000;
}

pub fn locationOf(location: Location) schema.SourceLocation {
    return .{ .function = location.function, .file = location.file, .line = location.line };
}

/// `<kind>:<function>@<file>:<line>`, so the same finding has the same id
/// in another run of code that did not move.
pub fn idOf(arena: std.mem.Allocator, kind: schema.FindingKind, location: Location) ![]const u8 {
    return std.fmt.allocPrint(arena, "{t}:{s}@{s}:{d}", .{ kind, location.function, location.file orelse "", location.line orelse 0 });
}

fn framesOf(arena: std.mem.Allocator, analysis: *const Analysis, instances: []const u32) ![]const u32 {
    var frames: std.ArrayList(u32) = .empty;
    for (instances) |index| {
        const frame = analysis.zones[index].frame orelse continue;
        if (frames.items.len == 0 or frames.items[frames.items.len - 1] != frame) try frames.append(arena, frame);
    }
    return frames.items;
}

fn countersOf(zone: *const facts_module.ZoneFacts) ?schema.Counters {
    if (zone.instructions() == null) return null;
    return .{
        .ipc = roundOptional(zone.ipc()),
        .l1d_misses_per_kilo_instruction = roundOptional(zone.perKiloInstruction(.l1d_read_misses)),
        .llc_misses_per_kilo_instruction = roundOptional(zone.perKiloInstruction(.llc_misses)),
        .branch_misses_per_kilo_instruction = roundOptional(zone.perKiloInstruction(.branch_misses)),
    };
}

pub fn roundOptional(value: ?f64) ?f64 {
    return if (value) |found| round(found) else null;
}

fn missesCaches(zone: *const facts_module.ZoneFacts) bool {
    const instructions = zone.instructions() orelse return false;
    if (instructions < least_counted_instructions) return false;
    if (zone.perKiloInstruction(.llc_misses)) |llc| return llc >= llc_misses_per_kilo_instruction;
    if (zone.perKiloInstruction(.l1d_read_misses)) |l1d| return l1d >= l1d_misses_per_kilo_instruction;
    return false;
}

/// The zones with a finding of their own, whose samples and loads the
/// finding already explains.
const ZoneFindings = std.ArrayList(*const facts_module.ZoneFacts);

fn findZones(drafts: *Drafts) !ZoneFindings {
    const facts = drafts.facts;
    const analysis = facts.analysis;
    const arena = drafts.arena;
    var found: ZoneFindings = .empty;
    const wait_for_frame = if (analysis.trace.zoneNamed("wait_for_frame")) |entry| entry.id else null;
    const frame_count = @max(analysis.frames.len, 1);
    for (facts.zones) |*zone| {
        if (wait_for_frame != null and zone.zone == wait_for_frame.?) continue;
        const on_ui = analysis.ui_ring == zone.ring;
        const location = analysis.zoneLocation(zone.zone);
        const ui_ns = if (on_ui) zone.self_ns else 0;
        if (missesCaches(zone)) {
            try found.append(arena, zone);
            const frames = try framesOf(arena, analysis, zone.instances.items);
            const counters = countersOf(zone).?;
            try drafts.add(.{
                .kind = .cache_misses,
                .title = try std.fmt.allocPrint(arena, "{s} misses the caches: {d:.1} last-level misses per thousand instructions", .{ location.function, counters.llc_misses_per_kilo_instruction orelse counters.l1d_misses_per_kilo_instruction orelse 0 }),
                .location = location,
                .ui_thread_ns = ui_ns,
                .occurrences = zone.count,
                .saving_ns = ui_ns / 2,
                .frames = frames,
                .evidence = .{ .zone = analysis.zoneName(zone.zone), .counters = counters, .region = mostLoadedRegion(facts, zone) },
            });
            continue;
        }
        if (!on_ui) continue;
        var slowest: f64 = 0;
        for (zone.self_durations_ns.items) |own| slowest = @max(slowest, own);
        const per_frame = zone.self_ns / @as(f64, @floatFromInt(frame_count));
        if (slowest < slow_call_share * analysis.frame_interval_ns and per_frame < slow_frame_share * analysis.frame_interval_ns) continue;
        try found.append(arena, zone);
        const frames = try framesOf(arena, analysis, zone.instances.items);
        try drafts.add(.{
            .kind = .slow_zone,
            .title = try std.fmt.allocPrint(arena, "{s} takes {d:.2} ms of the UI thread at its slowest", .{ location.function, slowest / std.time.ns_per_ms }),
            .location = location,
            .ui_thread_ns = ui_ns,
            .occurrences = zone.count,
            .saving_ns = try slowZoneSaving(arena, zone),
            .frames = frames,
            .evidence = .{ .zone = analysis.zoneName(zone.zone), .counters = countersOf(zone) },
        });
    }
    return found;
}

/// What making a slow zone's slow calls as fast as its median call saves;
/// for a zone slow in every call, half its time.
fn slowZoneSaving(arena: std.mem.Allocator, zone: *const facts_module.ZoneFacts) !f64 {
    const sorted = try arena.dupe(f64, zone.self_durations_ns.items);
    std.mem.sortUnstable(f64, sorted, {}, std.sort.asc(f64));
    const median = facts_module.quantile(sorted, 0.5) orelse return 0;
    const p95 = facts_module.quantile(sorted, 0.95) orelse return 0;
    if (p95 < 2 * median) return zone.self_ns / 2;
    var saving: f64 = 0;
    for (sorted) |own| saving += @max(0, own - median);
    return saving;
}

fn mostLoadedRegion(facts: *const Facts, zone: *const facts_module.ZoneFacts) ?[]const u8 {
    const analysis = facts.analysis;
    var best: ?[]const u8 = null;
    var best_samples: usize = 0;
    for (facts.targets) |target| {
        if (target.kind == .unlabelled) continue;
        var inside: usize = 0;
        for (target.sampled.items) |sampled| {
            for (zone.instances.items) |index| {
                const instance = analysis.zones[index];
                if (instance.ring == sampled.ring and sampled.sample.ticks >= instance.begin and sampled.sample.ticks <= instance.end) {
                    inside += 1;
                    break;
                }
            }
        }
        if (inside > best_samples) {
            best_samples = inside;
            best = target.name;
        }
    }
    return best;
}

fn findWaits(drafts: *Drafts) !void {
    const facts = drafts.facts;
    const analysis = facts.analysis;
    const arena = drafts.arena;
    for (facts.waits) |wait| {
        if (analysis.ui_ring != wait.ring) continue;
        if (wait.total_ns < least_frame_share * analysis.frame_interval_ns) continue;
        var frames: std.ArrayList(u32) = .empty;
        var tasks: std.ArrayList(u32) = .empty;
        for (wait.awaits.items) |index| {
            const waited = analysis.awaits[index];
            try tasks.append(arena, waited.task);
            if (waited.frame) |frame| if (frames.items.len == 0 or frames.items[frames.items.len - 1] != frame) try frames.append(arena, frame);
        }
        const awaited = facts_module.awaitedIo(analysis, tasks.items);
        const io_name: ?[]const u8 = if (awaited.operation) |zone| analysis.zoneName(zone) else null;
        var stack: std.ArrayList(schema.SourceLocation) = .empty;
        for (wait.stack[0..@min(wait.stack.len, 8)]) |address| try stack.append(arena, locationOf(analysis.symbolizer.locateReturn(address)));
        try drafts.add(.{
            .kind = .ui_thread_wait,
            .title = try std.fmt.allocPrint(arena, "the UI thread waits for {s} in {s}", .{ io_name orelse "a task", wait.location.function }),
            .location = wait.location,
            .ui_thread_ns = wait.total_ns,
            .occurrences = wait.awaits.items.len,
            .saving_ns = wait.total_ns,
            .frames = frames.items,
            .evidence = .{ .io = io_name, .bytes = awaited.bytes, .stack = stack.items },
        });
    }
}

fn findSerialIo(drafts: *Drafts) !void {
    const facts = drafts.facts;
    const analysis = facts.analysis;
    const arena = drafts.arena;
    var seen: std.ArrayList(usize) = .empty;
    for (facts.serial_pairs, 0..) |pair, index| {
        if (std.mem.indexOfScalar(usize, seen.items, index) != null) continue;
        var saving: f64 = 0;
        var occurrences: u64 = 0;
        var frames: std.ArrayList(u32) = .empty;
        for (facts.serial_pairs[index..], index..) |other, other_index| {
            if (other.ring != pair.ring or !other.first.eql(pair.first) or !other.second.eql(pair.second)) continue;
            try seen.append(arena, other_index);
            saving += other.savingNs();
            occurrences += 1;
            if (other.frame) |frame| try frames.append(arena, frame);
        }
        const on_ui = analysis.ui_ring == pair.ring;
        if (on_ui and saving < least_frame_share * analysis.frame_interval_ns * 0.1) continue;
        try drafts.add(.{
            .kind = .serial_io,
            .title = try std.fmt.allocPrint(arena, "two reads in {s} run one after the other, and neither needs the other", .{pair.second.function}),
            .location = pair.second,
            .ui_thread_ns = if (on_ui) saving else 0,
            .occurrences = occurrences,
            .saving_ns = saving,
            .frames = frames.items,
            .evidence = .{ .io = "fileReadPositional", .zone = pair.first.function },
        });
    }
}

fn findHotFunctions(drafts: *Drafts, zone_findings: ZoneFindings) !void {
    const facts = drafts.facts;
    const analysis = facts.analysis;
    const arena = drafts.arena;
    if (facts.cycles_samples == 0) return;
    const frame_count = @max(analysis.frames.len, 1);
    for (facts.functions) |*function| {
        const self_share = @as(f64, @floatFromInt(function.self_samples)) / @as(f64, @floatFromInt(facts.cycles_samples));
        if (self_share < hot_self_share) continue;
        const calls = facts.callsOf(function.location) orelse continue;
        if (calls < hot_calls_per_frame * frame_count) continue;
        if (coveredByZoneFinding(analysis, zone_findings, function.location)) continue;
        const ui_share = if (facts.ui_cycles_samples > 0) @as(f64, @floatFromInt(function.ui_self_samples)) / @as(f64, @floatFromInt(facts.ui_cycles_samples)) else 0;
        const ui_ns = ui_share * facts.ui_work_ns;
        try drafts.add(.{
            .kind = .hot_function,
            .title = try std.fmt.allocPrint(arena, "{s} is a hot path: {d:.0}% of the samples, called {d} times", .{ function.location.function, self_share * 100, calls }),
            .location = function.location,
            .ui_thread_ns = ui_ns,
            .occurrences = calls,
            .saving_ns = ui_ns / 2,
            .frames = function.frames.keys(),
            .evidence = .{ .zone = function.location.function },
        });
    }
}

fn coveredByZoneFinding(analysis: *const Analysis, zone_findings: ZoneFindings, location: Location) bool {
    for (zone_findings.items) |zone| {
        if (std.mem.eql(u8, analysis.zoneName(zone.zone), location.function)) return true;
    }
    return false;
}

fn findLoadTargets(drafts: *Drafts, zone_findings: ZoneFindings) !void {
    const facts = drafts.facts;
    const analysis = facts.analysis;
    const arena = drafts.arena;
    if (facts.loads_sampled == 0) return;
    for (facts.targets) |target| {
        if (target.kind == .unlabelled) continue;
        if (target.samples < least_target_loads) continue;
        if (@as(f64, @floatFromInt(target.samples)) < target_load_share * @as(f64, @floatFromInt(facts.loads_sampled))) continue;
        const explained = for (zone_findings.items) |zone| {
            if (std.mem.eql(u8, mostLoadedRegion(facts, zone) orelse "", target.name)) break true;
        } else false;
        if (explained) continue;
        const location = hottestLoad(analysis, &target);
        var frames: std.ArrayList(u32) = .empty;
        for (target.sampled.items) |sampled| {
            if (sampled.frame) |frame| if (frames.items.len == 0 or frames.items[frames.items.len - 1] != frame) try frames.append(arena, frame);
        }
        try drafts.add(.{
            .kind = .cache_misses,
            .title = try std.fmt.allocPrint(arena, "loads that miss fall in {s}: {d} of the {d} sampled", .{ target.name, target.samples, facts.loads_sampled }),
            .location = location,
            .ui_thread_ns = 0,
            .occurrences = target.samples,
            .saving_ns = 0,
            .frames = frames.items,
            .evidence = .{ .region = target.name },
        });
    }
}

pub fn hottestLoad(analysis: *Analysis, target: *const facts_module.TargetFacts) Location {
    var best: ?u64 = null;
    var best_count: u64 = 0;
    for (target.instructions.keys(), target.instructions.values()) |address, count| {
        if (count > best_count) {
            best = address;
            best_count = count;
        }
    }
    return if (best) |address| analysis.symbolizer.locateInstruction(address) else .unknown;
}

fn findLimits(drafts: *Drafts) !void {
    const facts = drafts.facts;
    const arena = drafts.arena;
    for (facts.limits) |limit| {
        const location: Location = .{ .function = limit.name, .file = limit.owner, .line = 0 };
        const frames: []const u32 = if (limit.frame) |frame| try arena.dupe(u32, &.{frame}) else &.{};
        if (limit.of_collector and limit.dropped > 0) {
            try drafts.add(.{
                .kind = .collector_dropped,
                .title = try std.fmt.allocPrint(arena, "the collector dropped {d} past {s}, {d}", .{ limit.dropped, limit.name, limit.value }),
                .location = location,
                .ui_thread_ns = 0,
                .occurrences = limit.dropped,
                .saving_ns = 0,
                .frames = frames,
                .evidence = .{},
            });
            continue;
        }
        if (limit.value == 0) continue;
        const value: f64 = @floatFromInt(limit.value);
        const high_water: f64 = @floatFromInt(limit.high_water);
        if (limit.high_water > limit.value) {
            try drafts.add(.{
                .kind = .limit_exceeded,
                .title = try std.fmt.allocPrint(arena, "{s} was exceeded: a frame needed {d} of {d}", .{ limit.name, limit.high_water, limit.value }),
                .location = location,
                .ui_thread_ns = 0,
                .occurrences = 1,
                .saving_ns = 0,
                .frames = frames,
                .evidence = .{},
            });
        } else if (high_water >= near_share * value) {
            try drafts.add(.{
                .kind = .limit_near,
                .title = try std.fmt.allocPrint(arena, "{s} came near its value: {d} of {d}", .{ limit.name, limit.high_water, limit.value }),
                .location = location,
                .ui_thread_ns = 0,
                .occurrences = 1,
                .saving_ns = 0,
                .frames = frames,
                .evidence = .{},
            });
        }
    }
}
