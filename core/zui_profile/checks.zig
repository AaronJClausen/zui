const std = @import("std");
const Config = @import("config.zig").Config;

pub fn zoneSource(comptime Source: type) void {
    if (Source != std.builtin.SourceLocation) @compileError("zui_profile: zone takes @src(), a std.builtin.SourceLocation, got " ++ @typeName(Source));
}

pub fn label(comptime function: []const u8, comptime Label: type) void {
    if (!isString(Label)) @compileError("zui_profile: " ++ function ++ " takes a comptime-known string as its label, got " ++ @typeName(Label));
}

fn isString(comptime T: type) bool {
    const pointer = switch (@typeInfo(T)) {
        .pointer => |pointer| pointer,
        else => return false,
    };
    return switch (pointer.size) {
        .slice => pointer.child == u8,
        .one => switch (@typeInfo(pointer.child)) {
            .array => |array| array.child == u8,
            else => false,
        },
        else => false,
    };
}

pub fn tracerOver(comptime Inner: type) void {
    const is_tracer = Inner == void or (@typeInfo(Inner) == .@"struct" and @hasDecl(Inner, "zuiBegin") and @hasDecl(Inner, "zuiEnd"));
    if (!is_tracer) @compileError("zui_profile: TracerOver passes its zones on to a tracer or to void, got " ++ @typeName(Inner));
}

pub fn io(comptime Inner: type) void {
    if (Inner != std.Io) @compileError("zui_profile: Io wraps a std.Io, got " ++ @typeName(Inner));
}

pub fn context(comptime Ui: type) void {
    const is_context = @typeInfo(Ui) == .@"struct" and @hasDecl(Ui, "beginFrame") and @hasDecl(Ui, "endFrame") and @hasDecl(Ui, "FrameRecord") and @hasDecl(Ui, "limits");
    if (!is_context) @compileError("zui_profile: observe takes a zui.Context type, got " ++ @typeName(Ui));
}

pub fn config(comptime checked: Config) void {
    inRange("max_threads", checked.max_threads, 1, 1024);
    inRange("max_zones", checked.max_zones, 1, 60000);
    inRange("wait_frames", checked.wait_frames, 0, 32);
    inRange("max_pending_tasks", checked.max_pending_tasks, 1, 65535);
    inRange("max_modules", checked.max_modules, 1, 4096);
    inRange("max_regions", checked.max_regions, 0, 4096);
    inRange("sampling.stack_depth", checked.sampling.stack_depth, 1, 127);
    inRange("sampling.frequency_hz", checked.sampling.frequency_hz, 0, 10000);
    if (!std.math.isPowerOfTwo(@max(checked.records_per_ring, 1)) or checked.records_per_ring < 64 or checked.records_per_ring > 1 << 24) {
        @compileError(std.fmt.comptimePrint("zui_profile: Config.records_per_ring must be a power of two from 64 to 16777216, got {d}", .{checked.records_per_ring}));
    }
    if (checked.chunk_records == 0 or !std.math.isPowerOfTwo(checked.chunk_records) or checked.chunk_records > checked.records_per_ring) {
        @compileError(std.fmt.comptimePrint("zui_profile: Config.chunk_records must be a power of two no larger than records_per_ring, got {d} with records_per_ring {d}", .{ checked.chunk_records, checked.records_per_ring }));
    }
    const bytes_per_thread = checked.sampling.bytes_per_thread;
    if (bytes_per_thread < 4096 or !std.math.isPowerOfTwo(bytes_per_thread)) {
        @compileError(std.fmt.comptimePrint("zui_profile: Config.sampling.bytes_per_thread must be a power of two of at least 4096, got {d}", .{bytes_per_thread}));
    }
}

fn inRange(comptime field: []const u8, comptime value: anytype, comptime least: comptime_int, comptime most: comptime_int) void {
    if (value < least or value > most) {
        @compileError(std.fmt.comptimePrint("zui_profile: Config.{s} must be from {d} to {d}, got {d}", .{ field, least, most, value }));
    }
}
