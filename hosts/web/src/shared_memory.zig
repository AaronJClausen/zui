const std = @import("std");

pub const thread_stack_bytes = 256 * 1024;
pub const thread_local_bytes_most = 4096;

/// Each worker sets `__stack_pointer` to `stackTop` and passes
/// `threadLocalStorage` to `__wasm_init_tls`. They are the same address: the
/// stack grows down from it, the storage up.
pub const ThreadMemory = struct {
    memory: []align(16) u8 = &.{},

    const bytes_per_thread = thread_stack_bytes + thread_local_bytes_most;

    pub fn init(gpa: std.mem.Allocator, thread_count: u32) error{ OutOfMemory, ThreadLocalStorageTooLarge }!ThreadMemory {
        if (threadLocalBytes() > thread_local_bytes_most) return error.ThreadLocalStorageTooLarge;
        return .{ .memory = try gpa.alignedAlloc(u8, .@"16", thread_count * bytes_per_thread) };
    }

    pub fn stackTop(self: ThreadMemory, index: u32) usize {
        return @intFromPtr(self.of(index).ptr) + thread_stack_bytes;
    }

    pub fn threadLocalStorage(self: ThreadMemory, index: u32) usize {
        return @intFromPtr(self.of(index).ptr) + thread_stack_bytes;
    }

    fn of(self: ThreadMemory, index: u32) []u8 {
        return self.memory[index * bytes_per_thread ..][0..bytes_per_thread];
    }
};

fn threadLocalBytes() usize {
    return asm (
        \\ .globaltype __tls_size, i32, immutable
        \\ global.get __tls_size
        \\ local.set %[ret]
        : [ret] "=r" (-> usize),
    );
}

/// Only a worker may wait on this futex.
pub const futex_io: std.Io = .{ .userdata = null, .vtable = &futex_vtable };

const futex_vtable: std.Io.VTable = vtable: {
    var table = std.Io.failing.vtable.*;
    table.futexWaitUncancelable = futexWaitUncancelable;
    table.futexWake = futexWake;
    break :vtable table;
};

fn futexWaitUncancelable(_: ?*anyopaque, futex: *const u32, expected: u32) void {
    _ = asm volatile (
        \\local.get %[futex]
        \\local.get %[expected]
        \\i64.const -1
        \\memory.atomic.wait32 0
        \\local.set %[ret]
        : [ret] "=r" (-> u32),
        : [futex] "r" (futex),
          [expected] "r" (expected),
    );
}

fn futexWake(_: ?*anyopaque, futex: *const u32, max_waiters: u32) void {
    _ = asm volatile (
        \\local.get %[futex]
        \\local.get %[max_waiters]
        \\memory.atomic.notify 0
        \\local.set %[ret]
        : [ret] "=r" (-> u32),
        : [futex] "r" (futex),
          [max_waiters] "r" (max_waiters),
    );
}

/// Grows the module's memory and frees nothing, for a module that allocates
/// only as it starts, on the one worker that starts it.
pub const never_freeing_allocator: std.mem.Allocator = .{ .ptr = undefined, .vtable = &.{
    .alloc = neverFreeingAlloc,
    .resize = std.mem.Allocator.noResize,
    .remap = std.mem.Allocator.noRemap,
    .free = std.mem.Allocator.noFree,
} };

/// For the root of a module that also uses `std.heap.page_allocator`, so
/// nothing else grows the memory under `never_freeing_allocator`.
pub const os = struct {
    pub const heap = struct {
        pub const page_allocator = never_freeing_allocator;
    };
};

var never_freeing_end: usize = 0;

fn neverFreeingAlloc(_: *anyopaque, len: usize, alignment: std.mem.Alignment, _: usize) ?[*]u8 {
    const page_bytes = std.wasm.page_size;
    if (never_freeing_end == 0) never_freeing_end = @wasmMemorySize(0) * page_bytes;
    const start = alignment.forward(never_freeing_end);
    const end = start + len;
    const pages_held = @wasmMemorySize(0);
    const pages_needed = std.math.divCeil(usize, end, page_bytes) catch unreachable;
    if (pages_needed > pages_held and @wasmMemoryGrow(0, pages_needed - pages_held) < 0) return null;
    never_freeing_end = end;
    return @ptrFromInt(start);
}
