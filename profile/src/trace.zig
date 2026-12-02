const std = @import("std");
const format = @import("zui_profile").format;

/// One ring's records and samples, in the order its thread wrote them.
pub const Ring = struct {
    index: u16,
    /// The first thread that recorded into it.
    os_id: ?u64 = null,
    /// Where in `records` another thread took the ring over, each by a
    /// later `THRD`, its records after it.
    handovers: std.ArrayList(usize) = .empty,
    records: std.ArrayList(format.Record) = .empty,
    samples: std.ArrayList(format.Sample) = .empty,
};

/// A trace read whole: each section's contents, the rings' records
/// joined in order.
pub const Trace = struct {
    run: format.RunInfo,
    machine: ?format.MachineInfo = null,
    capabilities: ?format.Capabilities = null,
    calibration_at_init: ?format.Calibration = null,
    calibration_at_deinit: ?format.Calibration = null,
    cost: ?format.Cost = null,
    modules_at_init: []const format.Module = &.{},
    modules_at_deinit: []const format.Module = &.{},
    rings: []Ring = &.{},
    zones: []const ?format.ZoneEntry = &.{},
    limits: []const format.LimitRow = &.{},
    /// Whether the trace has `END `, which `deinit` writes last.
    complete: bool = false,

    pub const ReadError = format.OpenError || error{ NoRunSection, OutOfMemory };

    /// Reads `bytes`, which the trace keeps pointing into.
    pub fn read(arena: std.mem.Allocator, bytes: []const u8) ReadError!Trace {
        var reader = try format.open(bytes);
        const first = reader.next() orelse return error.NoRunSection;
        if (first.known() != .run) return error.NoRunSection;
        var trace: Trace = .{ .run = format.RunInfo.parse(first.payload) orelse return error.NoRunSection };
        var rings: std.ArrayList(Ring) = .empty;
        var modules_at_init: std.ArrayList(format.Module) = .empty;
        var modules_at_deinit: std.ArrayList(format.Module) = .empty;
        var modules_sections: usize = 0;
        var zones: std.ArrayList(?format.ZoneEntry) = .empty;
        var limits: std.ArrayList(format.LimitRow) = .empty;
        while (reader.next()) |section| switch (section.known() orelse continue) {
            .run => {},
            .machine => trace.machine = format.MachineInfo.parse(section.payload),
            .capabilities => trace.capabilities = format.Capabilities.parse(section.payload),
            .calibration_at_init => trace.calibration_at_init = format.Calibration.parse(section.payload),
            .calibration_at_deinit => trace.calibration_at_deinit = format.Calibration.parse(section.payload),
            .cost => trace.cost = format.Cost.parse(section.payload),
            .modules => {
                const into = if (modules_sections == 0) &modules_at_init else &modules_at_deinit;
                modules_sections += 1;
                into.clearRetainingCapacity();
                var found = format.Modules.parse(section.payload);
                while (found.next()) |module| try into.append(arena, module);
            },
            .thread => {
                const thread = format.Thread.parse(section.payload) orelse continue;
                const ring = try ringOf(arena, &rings, thread.ring);
                if (ring.os_id == null) {
                    ring.os_id = thread.os_id;
                } else {
                    try ring.handovers.append(arena, ring.records.items.len);
                }
            },
            .chunk => {
                const chunk = format.Chunk.parse(section.payload) orelse continue;
                const ring = try ringOf(arena, &rings, chunk.ring);
                try ring.records.ensureUnusedCapacity(arena, chunk.count);
                for (0..chunk.count) |index| ring.records.appendAssumeCapacity(chunk.record(index));
            },
            .samples => {
                var samples = format.Samples.parse(section.payload) orelse continue;
                const ring = try ringOf(arena, &rings, samples.ring);
                while (samples.next()) |sample| try ring.samples.append(arena, sample);
            },
            .zone_table => {
                var table = format.ZoneTable.parse(section.payload) orelse continue;
                while (table.next()) |entry| {
                    if (entry.id >= zones.items.len) try zones.appendNTimes(arena, null, entry.id + 1 - zones.items.len);
                    zones.items[entry.id] = entry;
                }
            },
            .limits => {
                var rows = format.LimitRows.parse(section.payload);
                while (rows.next()) |row| try limits.append(arena, row);
            },
            .end => trace.complete = true,
        };
        std.mem.sortUnstable(Ring, rings.items, {}, struct {
            fn lessThan(_: void, a: Ring, b: Ring) bool {
                return a.index < b.index;
            }
        }.lessThan);
        trace.rings = rings.items;
        trace.modules_at_init = modules_at_init.items;
        trace.modules_at_deinit = modules_at_deinit.items;
        trace.zones = zones.items;
        trace.limits = limits.items;
        return trace;
    }

    pub fn zone(trace: *const Trace, id: u16) ?format.ZoneEntry {
        return if (id < trace.zones.len) trace.zones[id] else null;
    }

    pub fn zoneNamed(trace: *const Trace, name: []const u8) ?format.ZoneEntry {
        for (trace.zones) |entry| {
            if (entry) |found| if (std.mem.eql(u8, found.name, name)) return found;
        }
        return null;
    }

    /// The modules as `deinit` found them, or as `init` did when the
    /// run ended early.
    pub fn modules(trace: *const Trace) []const format.Module {
        return if (trace.modules_at_deinit.len > 0) trace.modules_at_deinit else trace.modules_at_init;
    }

    pub fn limitRow(trace: *const Trace, row: format.CapacityRow, ring: u16) ?format.LimitRow {
        for (trace.limits) |found| if (found.row == row and found.ring == ring) return found;
        return null;
    }

    pub fn has(trace: *const Trace, capability: format.Capability) bool {
        const capabilities = trace.capabilities orelse return false;
        return capabilities.has(capability);
    }
};

fn ringOf(arena: std.mem.Allocator, rings: *std.ArrayList(Ring), index: u16) !*Ring {
    for (rings.items) |*ring| if (ring.index == index) return ring;
    try rings.append(arena, .{ .index = index });
    return &rings.items[rings.items.len - 1];
}
