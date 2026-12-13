const std = @import("std");
const Io = std.Io;
const Turbo = @import("machine_state.zig").Turbo;

pub const high_performance_plan = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c";

pub const Setting = enum {
    boost_mode,
    processor_cap,

    pub fn alias(setting: Setting) []const u8 {
        return switch (setting) {
            .boost_mode => "PERFBOOSTMODE",
            .processor_cap => "PROCTHROTTLEMAX",
        };
    }
};

pub const Plan = struct {
    guid: []const u8,
    name: []const u8,
    active: bool,
};

/// A `powercfg /list` line reads
/// `Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced) *`,
/// the star marking the active plan. Only the GUID, the parentheses and the
/// star are read, so a translated Windows parses the same.
pub const PlanIterator = struct {
    lines: std.mem.TokenIterator(u8, .any),

    pub fn next(iterator: *PlanIterator) ?Plan {
        while (iterator.lines.next()) |line| {
            if (parsePlan(line)) |plan| return plan;
        }
        return null;
    }
};

pub fn plans(list_output: []const u8) PlanIterator {
    return .{ .lines = std.mem.tokenizeAny(u8, list_output, "\r\n") };
}

fn parsePlan(line: []const u8) ?Plan {
    var words = std.mem.tokenizeAny(u8, line, " \t");
    const guid = while (words.next()) |word| {
        if (isGuid(word)) break word;
    } else return null;
    const after_guid = line[words.index..];
    const open = std.mem.indexOfScalar(u8, after_guid, '(') orelse return .{ .guid = guid, .name = "", .active = false };
    const close = std.mem.lastIndexOfScalar(u8, after_guid, ')') orelse return null;
    if (close < open) return null;
    return .{
        .guid = guid,
        .name = after_guid[open + 1 .. close],
        .active = std.mem.endsWith(u8, std.mem.trimEnd(u8, after_guid, " \t"), "*"),
    };
}

pub fn isGuid(text: []const u8) bool {
    if (text.len != 36) return false;
    for (text, 0..) |character, index| {
        const ok = switch (index) {
            8, 13, 18, 23 => character == '-',
            else => std.ascii.isHex(character),
        };
        if (!ok) return false;
    }
    return true;
}

/// AC is mains and DC is battery.
pub const Indices = struct {
    ac: u32,
    dc: u32,

    pub fn forSource(indices: Indices, on_battery: bool) u32 {
        return if (on_battery) indices.dc else indices.ac;
    }
};

/// The last two hexadecimal numbers of `powercfg /qh` output are the AC
/// index and then the DC index, whatever language the labels are in.
pub fn parseIndices(query_output: []const u8) ?Indices {
    var last: ?u32 = null;
    var before_last: ?u32 = null;
    var rest = query_output;
    while (std.mem.indexOf(u8, rest, "0x")) |at| {
        const digits_start = at + 2;
        var digits_end = digits_start;
        while (digits_end < rest.len and std.ascii.isHex(rest[digits_end])) digits_end += 1;
        if (digits_end > digits_start) {
            if (std.fmt.parseInt(u32, rest[digits_start..digits_end], 16)) |number| {
                before_last = last;
                last = number;
            } else |_| {}
        }
        rest = rest[digits_end..];
    }
    return .{ .ac = before_last orelse return null, .dc = last orelse return null };
}

/// Below a 100% cap, Windows keeps the clock at or under its base frequency.
pub fn turboOf(boost_mode: ?u32, processor_cap_percent: ?u32) Turbo {
    if (boost_mode) |mode| {
        if (mode == 0) return .off;
    }
    if (processor_cap_percent) |cap| {
        if (cap < 100) return .off;
    }
    if (boost_mode != null and processor_cap_percent != null) return .on;
    return .unknown;
}

/// `active_plan` is made active; `changed_plan` has its boost mode and
/// processor cap set.
pub const PowerSettings = struct {
    active_plan: []const u8,
    changed_plan: []const u8,
    boost_mode_ac: u32,
    boost_mode_dc: u32,
    processor_cap_ac: u32,
    processor_cap_dc: u32,

    pub fn eql(a: PowerSettings, b: PowerSettings) bool {
        return std.ascii.eqlIgnoreCase(a.active_plan, b.active_plan) and std.ascii.eqlIgnoreCase(a.changed_plan, b.changed_plan) and
            a.boost_mode_ac == b.boost_mode_ac and a.boost_mode_dc == b.boost_mode_dc and
            a.processor_cap_ac == b.processor_cap_ac and a.processor_cap_dc == b.processor_cap_dc;
    }

    /// The plan is made active last, so the changed values take effect.
    pub fn commands(settings: PowerSettings, arena: std.mem.Allocator) ![]const []const []const u8 {
        var list: std.ArrayList([]const []const u8) = .empty;
        const values = [_]struct { Setting, u32, u32 }{
            .{ .boost_mode, settings.boost_mode_ac, settings.boost_mode_dc },
            .{ .processor_cap, settings.processor_cap_ac, settings.processor_cap_dc },
        };
        for (values) |entry| {
            const setting, const ac, const dc = entry;
            try list.append(arena, try arena.dupe([]const u8, &.{ "powercfg", "/setacvalueindex", settings.changed_plan, "SUB_PROCESSOR", setting.alias(), try std.fmt.allocPrint(arena, "{d}", .{ac}) }));
            try list.append(arena, try arena.dupe([]const u8, &.{ "powercfg", "/setdcvalueindex", settings.changed_plan, "SUB_PROCESSOR", setting.alias(), try std.fmt.allocPrint(arena, "{d}", .{dc}) }));
        }
        try list.append(arena, try arena.dupe([]const u8, &.{ "powercfg", "/setactive", settings.active_plan }));
        return list.items;
    }
};

fn runPowercfg(io: Io, arena: std.mem.Allocator, argv: []const []const u8) ![]const u8 {
    const result = try std.process.run(arena, io, .{ .argv = argv, .stdout_limit = .limited(1 << 20), .stderr_limit = .limited(1 << 20) });
    if (result.term != .exited or result.term.exited != 0) return error.PowercfgFailed;
    return result.stdout;
}

pub fn listPlans(io: Io, arena: std.mem.Allocator) ![]const Plan {
    var found: std.ArrayList(Plan) = .empty;
    var iterator = plans(try runPowercfg(io, arena, &.{ "powercfg", "/list" }));
    while (iterator.next()) |plan| try found.append(arena, plan);
    return found.items;
}

pub fn activePlan(io: Io, arena: std.mem.Allocator) !?Plan {
    for (try listPlans(io, arena)) |plan| {
        if (plan.active) return plan;
    }
    return null;
}

pub fn querySetting(io: Io, arena: std.mem.Allocator, plan_guid: []const u8, setting: Setting) !?Indices {
    return parseIndices(try runPowercfg(io, arena, &.{ "powercfg", "/qh", plan_guid, "SUB_PROCESSOR", setting.alias() }));
}

pub fn readSettings(io: Io, arena: std.mem.Allocator, active_plan: []const u8, changed_plan: []const u8) !?PowerSettings {
    const boost = (try querySetting(io, arena, changed_plan, .boost_mode)) orelse return null;
    const cap = (try querySetting(io, arena, changed_plan, .processor_cap)) orelse return null;
    return .{
        .active_plan = active_plan,
        .changed_plan = changed_plan,
        .boost_mode_ac = boost.ac,
        .boost_mode_dc = boost.dc,
        .processor_cap_ac = cap.ac,
        .processor_cap_dc = cap.dc,
    };
}

/// Runs in the elevated copy of zui-profile.
pub fn apply(io: Io, arena: std.mem.Allocator, settings: PowerSettings) !void {
    for (try settings.commands(arena)) |argv| _ = try runPowercfg(io, arena, argv);
}
