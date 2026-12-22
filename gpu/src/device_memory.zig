const std = @import("std");
const builtin = @import("builtin");
const contract = @import("contract.zig");

/// A backend's count of the device memory it holds, kept within
/// `StartOptions.memory_budget_bytes`, and the system's budget, read at
/// most once a second.
///
/// ```zig
/// try self.memory.take(requirements.size, .textures);
/// errdefer self.memory.give(requirements.size);
/// ```
pub const DeviceMemory = struct {
    limit_bytes: ?u64 = null,
    held_bytes: u64 = 0,
    /// The capacity whose memory was last refused for passing the limit.
    over_budget: ?contract.Capacity = null,
    system_budget_bytes: ?u64 = null,
    next_reading_ms: u64 = 0,

    const reading_interval_ms = std.time.ms_per_s;

    pub fn take(memory: *DeviceMemory, byte_count: u64, capacity: contract.Capacity) error{OutOfMemory}!void {
        if (memory.limit_bytes) |limit| if (byte_count > limit -| memory.held_bytes) {
            memory.over_budget = capacity;
            return error.OutOfMemory;
        };
        memory.held_bytes += byte_count;
    }

    pub fn give(memory: *DeviceMemory, byte_count: u64) void {
        memory.held_bytes -= byte_count;
    }

    /// Whether the system's budget is to be read now; true at most once a
    /// second.
    pub fn takeReading(memory: *DeviceMemory, now_ms: u64) bool {
        if (now_ms < memory.next_reading_ms) return false;
        memory.next_reading_ms = now_ms + reading_interval_ms;
        return true;
    }

    pub fn report(memory: *const DeviceMemory) contract.MemoryReport {
        return .{ .held_bytes = memory.held_bytes, .system_budget_bytes = memory.system_budget_bytes };
    }
};

/// On a clock that never goes back; 0 on a system no backend reads a
/// budget on.
pub fn monotonicMilliseconds() u64 {
    return switch (builtin.os.tag) {
        .windows => kernel32.GetTickCount64(),
        .linux => linux: {
            var now: std.os.linux.timespec = undefined;
            _ = std.os.linux.clock_gettime(.MONOTONIC, &now);
            break :linux @as(u64, @intCast(now.sec)) * std.time.ms_per_s + @as(u64, @intCast(now.nsec)) / std.time.ns_per_ms;
        },
        else => 0,
    };
}

const kernel32 = struct {
    extern "kernel32" fn GetTickCount64() callconv(.winapi) u64;
};
