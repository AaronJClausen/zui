const std = @import("std");
const linux = std.os.linux;

/// Memory the renderer maps once for a window and shares with the
/// compositor or X server by its file descriptor.
pub const SharedMemory = struct {
    descriptor: i32,
    bytes: []align(std.heap.page_size_min) u8,

    /// Pages are committed only where they are written, so reserving a
    /// window of the largest size costs a small one little.
    pub fn map(name: [:0]const u8, length: usize) error{SharedMemoryUnavailable}!SharedMemory {
        const created = linux.memfd_create(name, linux.MFD.CLOEXEC);
        if (linux.errno(created) != .SUCCESS) return error.SharedMemoryUnavailable;
        const descriptor: i32 = @intCast(created);
        errdefer _ = linux.close(descriptor);
        if (linux.errno(linux.ftruncate(descriptor, @intCast(length))) != .SUCCESS) return error.SharedMemoryUnavailable;
        const bytes = std.posix.mmap(null, length, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, descriptor, 0) catch return error.SharedMemoryUnavailable;
        return .{ .descriptor = descriptor, .bytes = bytes };
    }

    /// The descriptor, closed by whoever it was handed to.
    pub fn handOverDescriptor(memory: *SharedMemory) i32 {
        defer memory.descriptor = -1;
        return memory.descriptor;
    }

    pub fn unmap(memory: *SharedMemory) void {
        if (memory.descriptor >= 0) _ = linux.close(memory.descriptor);
        std.posix.munmap(memory.bytes);
    }
};

/// Waits until `descriptor` has something to read or `milliseconds` pass;
/// true when it has.
pub fn waitReadable(descriptor: i32, milliseconds: i32) bool {
    var descriptors = [_]std.posix.pollfd{.{ .fd = descriptor, .events = std.posix.POLL.IN, .revents = 0 }};
    const ready = std.posix.poll(&descriptors, milliseconds) catch return false;
    return ready > 0;
}

/// A bound on a wait, by the monotonic clock.
pub const Deadline = struct {
    nanoseconds: i128,

    pub fn after(milliseconds: u32) Deadline {
        return .{ .nanoseconds = now() + @as(i128, milliseconds) * std.time.ns_per_ms };
    }

    pub fn passed(deadline: Deadline) bool {
        return now() >= deadline.nanoseconds;
    }

    /// What is left of it, at most `step` milliseconds.
    pub fn remainingMilliseconds(deadline: Deadline, step: i32) i32 {
        const left = @divFloor(deadline.nanoseconds - now(), std.time.ns_per_ms);
        return @intCast(std.math.clamp(left, 0, step));
    }

    fn now() i128 {
        var time: linux.timespec = undefined;
        _ = linux.clock_gettime(.MONOTONIC, &time);
        return @as(i128, time.sec) * std.time.ns_per_s + time.nsec;
    }
};
