const std = @import("std");
const Alignment = std.mem.Alignment;

/// Keeps what a backend frees, so one that stops and starts again takes no
/// more memory, even from an allocator that never frees. It must not move
/// while anything it allocated is in use.
pub const BackendMemory = struct {
    gpa: std.mem.Allocator,
    blocks: [tracked_blocks_most]Block = undefined,
    block_count: usize = 0,

    /// Allocations past these go to `gpa` and back.
    pub const tracked_blocks_most = 64;

    const Block = struct {
        bytes: [*]u8,
        len: usize,
        alignment: Alignment,
        in_use: bool,
    };

    pub fn allocator(self: *BackendMemory) std.mem.Allocator {
        return .{ .ptr = self, .vtable = &.{
            .alloc = alloc,
            .resize = std.mem.Allocator.noResize,
            .remap = std.mem.Allocator.noRemap,
            .free = free,
        } };
    }

    pub fn releaseUnused(self: *BackendMemory) void {
        var kept: usize = 0;
        for (self.blocks[0..self.block_count]) |block| {
            if (block.in_use) {
                self.blocks[kept] = block;
                kept += 1;
            } else {
                self.gpa.rawFree(block.bytes[0..block.len], block.alignment, @returnAddress());
            }
        }
        self.block_count = kept;
    }

    fn alloc(context: *anyopaque, len: usize, alignment: Alignment, return_address: usize) ?[*]u8 {
        const self: *BackendMemory = @ptrCast(@alignCast(context));
        for (self.blocks[0..self.block_count]) |*block| {
            if (block.in_use or block.len != len or block.alignment != alignment) continue;
            block.in_use = true;
            return block.bytes;
        }
        const bytes = self.gpa.rawAlloc(len, alignment, return_address) orelse return null;
        if (self.block_count < tracked_blocks_most) {
            self.blocks[self.block_count] = .{ .bytes = bytes, .len = len, .alignment = alignment, .in_use = true };
            self.block_count += 1;
        }
        return bytes;
    }

    fn free(context: *anyopaque, memory: []u8, alignment: Alignment, return_address: usize) void {
        const self: *BackendMemory = @ptrCast(@alignCast(context));
        for (self.blocks[0..self.block_count]) |*block| {
            if (block.bytes != memory.ptr) continue;
            block.in_use = false;
            return;
        }
        self.gpa.rawFree(memory, alignment, return_address);
    }
};

const testing = std.testing;

test "what was freed is allocated again, and what stays unused is released" {
    var counting: testing.FailingAllocator = .init(testing.allocator, .{});
    var memory: BackendMemory = .{ .gpa = counting.allocator() };
    const gpa = memory.allocator();
    const first = try gpa.alloc(u64, 32);
    const second = try gpa.alloc(u8, 10);
    gpa.free(first);
    gpa.free(second);
    try testing.expectEqual(0, counting.deallocations);

    const again = try gpa.alloc(u64, 32);
    try testing.expectEqual(first.ptr, again.ptr);
    try testing.expectEqual(2, counting.allocations);
    memory.releaseUnused();
    try testing.expectEqual(1, counting.deallocations);
    gpa.free(again);
    memory.releaseUnused();
    try testing.expectEqual(2, counting.deallocations);
}

test "allocations past the tracked blocks go to the allocator beneath and back" {
    var memory: BackendMemory = .{ .gpa = testing.allocator };
    const gpa = memory.allocator();
    var allocated: [BackendMemory.tracked_blocks_most + 4][]u8 = undefined;
    for (&allocated) |*bytes| bytes.* = try gpa.alloc(u8, 16);
    for (allocated) |bytes| gpa.free(bytes);
    try testing.expectEqual(BackendMemory.tracked_blocks_most, memory.block_count);
    memory.releaseUnused();
    try testing.expectEqual(0, memory.block_count);
}
