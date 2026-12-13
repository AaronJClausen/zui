const std = @import("std");
const contract = @import("contract.zig");

const Allocator = std.mem.Allocator;
const BufferRange = contract.BufferRange;
const BufferUse = contract.BufferUse;
const PixelRegion = contract.PixelRegion;
const TextureFormat = contract.TextureFormat;

/// The kinds of resource a backend holds in tables, each addressed by its handle.
pub const Resource = enum {
    texture,
    buffer,
    pipeline,
    swapchain,
    fence,

    /// The handle that addresses this kind of resource.
    pub fn Handle(comptime resource: Resource) type {
        return switch (resource) {
            .texture => contract.Texture,
            .buffer => contract.Buffer,
            .pipeline => contract.Pipeline,
            .swapchain => contract.Swapchain,
            .fence => contract.Fence,
        };
    }
};

/// Why a call breaks the GPU contract, holding what a backend's panic prints.
///
/// ```zig
/// if (zui_gpu.validation.readBackViolation(texture, held.description.uses)) |reason| violation("{f}", .{reason});
/// ```
pub const Violation = union(enum) {
    past_capacity: struct { resource: Resource, index: u32, capacity: usize },
    not_made: struct { resource: Resource, index: u32 },
    made_twice: struct { resource: Resource, index: u32 },
    buffer_holds_other_use: struct { buffer: u32, holds: BufferUse, wanted: BufferUse },
    range_past_buffer: struct { buffer: u32 },
    region_outside_texture,
    region_byte_count: struct { given: usize, needed: usize },
    write_past_buffer: struct { byte_count: usize, offset: u32, buffer: u32, buffer_size: usize },
    read_back_without_read_back: struct { texture: u32 },
    drawn_into_without_render_target: struct { texture: u32 },
    sampled_without_sampled: struct { texture: u32 },
    sampled_by_its_own_pass: struct { texture: u32 },
    pass_count_past_capacity: struct { count: usize, capacity: usize },
    draw_count_past_capacity: struct { count: usize, capacity: usize },
    uniforms_misplaced: struct { offset: u32, size: u32 },
    scissor_outside_target,
    drawn_into_other_format: struct { pipeline: u32, pipeline_format: TextureFormat, target_format: TextureFormat },
    waits_for_its_own_execute: struct { fence: u32, value: u64 },
    signalled_out_of_order: struct { fence: u32, value: u64, last: u64 },

    pub fn format(violation: Violation, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (violation) {
            .past_capacity => |at| try writer.print("{t} {d} is past its capacity of {d}", .{ at.resource, at.index, at.capacity }),
            .not_made => |at| try writer.print("{t} {d} was not made", .{ at.resource, at.index }),
            .made_twice => |at| try writer.print("{t} {d} is made twice", .{ at.resource, at.index }),
            .buffer_holds_other_use => |at| try writer.print("buffer {d} holds {t}, not {t}", .{ at.buffer, at.holds, at.wanted }),
            .range_past_buffer => |at| try writer.print("a range past buffer {d}", .{at.buffer}),
            .region_outside_texture => try writer.writeAll("a region outside its texture"),
            .region_byte_count => |at| try writer.print("{d} bytes for a region of {d}", .{ at.given, at.needed }),
            .write_past_buffer => |at| try writer.print("a write of {d} bytes at {d} into buffer {d} of {d}", .{ at.byte_count, at.offset, at.buffer, at.buffer_size }),
            .read_back_without_read_back => |at| try writer.print("texture {d} is read back without .read_back", .{at.texture}),
            .drawn_into_without_render_target => |at| try writer.print("texture {d} is drawn into without .render_target", .{at.texture}),
            .sampled_without_sampled => |at| try writer.print("texture {d} is sampled without .sampled", .{at.texture}),
            .sampled_by_its_own_pass => |at| try writer.print("texture {d} is sampled by the pass that draws into it", .{at.texture}),
            .pass_count_past_capacity => |at| try writer.print("an execute of {d} passes, past its capacity of {d}", .{ at.count, at.capacity }),
            .draw_count_past_capacity => |at| try writer.print("an execute of {d} draws, past its capacity of {d}", .{ at.count, at.capacity }),
            .uniforms_misplaced => |at| try writer.print("uniforms at {d}, {d} long", .{ at.offset, at.size }),
            .scissor_outside_target => try writer.writeAll("a scissor outside its target"),
            .drawn_into_other_format => |at| try writer.print("pipeline {d} draws {t} into a {t} target", .{ at.pipeline, at.pipeline_format, at.target_format }),
            .waits_for_its_own_execute => |at| try writer.print("a pass waits for value {d} of fence {d}, which nothing has reached", .{ at.value, at.fence }),
            .signalled_out_of_order => |at| try writer.print("fence {d} is signalled at {d} after {d}", .{ at.fence, at.value, at.last }),
        }
    }
};

/// What a table lookup found, or why the handle breaks the contract.
pub fn Lookup(comptime Found: type) type {
    return union(enum) {
        found: Found,
        refused: Violation,

        /// What was found, or `refuse`'s panic with the reason.
        pub inline fn foundOr(lookup: @This(), comptime refuse: fn (Violation) noreturn) Found {
            return switch (lookup) {
                .found => |found| found,
                .refused => |reason| refuse(reason),
            };
        }
    };
}

/// A backend's slots of one kind of resource, reserved at start and addressed by handle.
pub fn Table(comptime resource: Resource, comptime Entry: type) type {
    return struct {
        const Self = @This();
        const Handle = resource.Handle();

        entries: []?Entry = &.{},

        /// Every slot empty, `capacity` of them.
        pub fn reserve(gpa: Allocator, capacity: u32) Allocator.Error!Self {
            const entries = try gpa.alloc(?Entry, capacity);
            @memset(entries, null);
            return .{ .entries = entries };
        }

        /// Frees the slots, leaving the table empty.
        pub fn deinit(self: *Self, gpa: Allocator) void {
            gpa.free(self.entries);
            self.* = .{};
        }

        /// The handle's slot, made or not, unless the handle is past the table's capacity.
        pub inline fn slot(self: Self, handle: Handle) Lookup(*?Entry) {
            const index = @intFromEnum(handle);
            if (index >= self.entries.len) return .{ .refused = .{ .past_capacity = .{ .resource = resource, .index = index, .capacity = self.entries.len } } };
            return .{ .found = &self.entries[index] };
        }

        /// The handle's slot to make its entry in, unless it is past capacity or already made.
        pub inline fn vacantSlot(self: Self, handle: Handle) Lookup(*?Entry) {
            const found = switch (self.slot(handle)) {
                .found => |found| found,
                .refused => |reason| return .{ .refused = reason },
            };
            if (found.* != null) return .{ .refused = .{ .made_twice = .{ .resource = resource, .index = @intFromEnum(handle) } } };
            return .{ .found = found };
        }

        /// The handle's entry, unless it is past capacity or was not made.
        pub inline fn at(self: Self, handle: Handle) Lookup(*Entry) {
            const found = switch (self.slot(handle)) {
                .found => |found| found,
                .refused => |reason| return .{ .refused = reason },
            };
            if (found.*) |*entry| return .{ .found = entry };
            return .{ .refused = .{ .not_made = .{ .resource = resource, .index = @intFromEnum(handle) } } };
        }

        /// Empties the handle's slot and gives back what it held, unless it is past capacity or was not made.
        pub inline fn remove(self: Self, handle: Handle) Lookup(Entry) {
            const entry = switch (self.at(handle)) {
                .found => |entry| entry,
                .refused => |reason| return .{ .refused = reason },
            };
            const removed = entry.*;
            self.entries[@intFromEnum(handle)] = null;
            return .{ .found = removed };
        }
    };
}

/// Why a range of `buffer` may not be bound as `use`, or null.
pub inline fn rangeViolation(range: BufferRange, use: BufferUse, buffer: contract.BufferDescription) ?Violation {
    const index = @intFromEnum(range.buffer);
    if (buffer.use != use) return .{ .buffer_holds_other_use = .{ .buffer = index, .holds = buffer.use, .wanted = use } };
    if (range.offset > buffer.size or range.size > buffer.size - range.offset) return .{ .range_past_buffer = .{ .buffer = index } };
    return null;
}

/// Why `byte_count` bytes may not be written to or read from `region` of a texture, or null.
pub inline fn regionViolation(region: PixelRegion, texture_size: [2]u32, format: contract.TextureFormat, byte_count: usize) ?Violation {
    if (!region.fitsIn(texture_size)) return .region_outside_texture;
    const needed = region.byteCount(format);
    if (byte_count != needed) return .{ .region_byte_count = .{ .given = byte_count, .needed = needed } };
    return null;
}

/// Why `byte_count` bytes may not be written at `offset` into a buffer of `buffer_size`, or null.
pub inline fn writeViolation(buffer: contract.Buffer, buffer_size: usize, offset: u32, byte_count: usize) ?Violation {
    if (offset > buffer_size or byte_count > buffer_size - offset) return .{ .write_past_buffer = .{ .byte_count = byte_count, .offset = offset, .buffer = @intFromEnum(buffer), .buffer_size = buffer_size } };
    return null;
}

/// Why `texture` may not be read back, or null.
pub inline fn readBackViolation(texture: contract.Texture, uses: contract.TextureUses) ?Violation {
    if (!uses.contains(.read_back)) return .{ .read_back_without_read_back = .{ .texture = @intFromEnum(texture) } };
    return null;
}

/// Why `texture` may not be a pass's target, or null.
pub inline fn renderTargetViolation(texture: contract.Texture, uses: contract.TextureUses) ?Violation {
    if (!uses.contains(.render_target)) return .{ .drawn_into_without_render_target = .{ .texture = @intFromEnum(texture) } };
    return null;
}

/// Why `texture` may not be sampled by a draw, or null; whether it is the pass's own target is the backend's to compare.
pub inline fn samplingViolation(texture: contract.Texture, uses: contract.TextureUses, is_the_pass_target: bool) ?Violation {
    if (!uses.contains(.sampled)) return .{ .sampled_without_sampled = .{ .texture = @intFromEnum(texture) } };
    if (is_the_pass_target) return .{ .sampled_by_its_own_pass = .{ .texture = @intFromEnum(texture) } };
    return null;
}

/// Why an execute of `pass_count` passes is refused, or null.
pub inline fn passCountViolation(pass_count: usize, capacities: contract.Capacities) ?Violation {
    if (pass_count > capacities.passes) return .{ .pass_count_past_capacity = .{ .count = pass_count, .capacity = capacities.passes } };
    return null;
}

/// Why an execute of `draw_count` draws, across its passes, is refused, or null.
pub inline fn drawCountViolation(draw_count: usize, capacities: contract.Capacities) ?Violation {
    if (draw_count > capacities.draws) return .{ .draw_count_past_capacity = .{ .count = draw_count, .capacity = capacities.draws } };
    return null;
}

/// Why `range` may not be bound as a draw's uniforms, or null; its buffer is checked by `rangeViolation`.
pub inline fn uniformsViolation(range: BufferRange) ?Violation {
    if (range.offset % contract.uniform_alignment != 0 or range.size > contract.max_uniform_range) return .{ .uniforms_misplaced = .{ .offset = range.offset, .size = range.size } };
    return null;
}

/// Why `scissor` may not clip a draw into a target of `target_size`, or null.
pub inline fn scissorViolation(scissor: PixelRegion, target_size: [2]u32) ?Violation {
    if (!scissor.fitsIn(target_size)) return .scissor_outside_target;
    return null;
}

/// Why `pipeline`, made for `pipeline_format`, may not draw into a target of `target_format`, or null.
pub inline fn targetFormatViolation(pipeline: contract.Pipeline, pipeline_format: TextureFormat, target_format: TextureFormat) ?Violation {
    if (pipeline_format != target_format) return .{ .drawn_into_other_format = .{ .pipeline = @intFromEnum(pipeline), .pipeline_format = pipeline_format, .target_format = target_format } };
    return null;
}

/// Why the passes of one execute wait for or signal their fences out of order, or null:
/// a pass waits for a value only a pass of the same execute signals, or signals a value
/// not more than the fence's last. `lastSignalled(context, fence)` is the value the
/// fence was last signalled at before this execute.
pub inline fn fenceOrderViolation(passes: []const contract.Pass, context: anytype, comptime lastSignalled: fn (@TypeOf(context), contract.Fence) u64) ?Violation {
    for (passes, 0..) |pass, pass_index| {
        for (pass.waits) |wait| {
            const highest = highestSignalled(passes, wait.fence) orelse continue;
            if (wait.value <= highest and wait.value > lastSignalled(context, wait.fence)) return .{ .waits_for_its_own_execute = .{ .fence = @intFromEnum(wait.fence), .value = wait.value } };
        }
        for (pass.signals, 0..) |signal, signal_index| {
            const signalled_earlier_in_execute = highestSignalledBy(pass.signals[0..signal_index], signal.fence, highestSignalled(passes[0..pass_index], signal.fence));
            const last = signalled_earlier_in_execute orelse lastSignalled(context, signal.fence);
            if (signal.value <= last) return .{ .signalled_out_of_order = .{ .fence = @intFromEnum(signal.fence), .value = signal.value, .last = last } };
        }
    }
    return null;
}

fn highestSignalled(passes: []const contract.Pass, fence: contract.Fence) ?u64 {
    var highest: ?u64 = null;
    for (passes) |pass| highest = highestSignalledBy(pass.signals, fence, highest);
    return highest;
}

fn highestSignalledBy(signals: []const contract.FenceValue, fence: contract.Fence, highest_so_far: ?u64) ?u64 {
    var highest = highest_so_far;
    for (signals) |signal| {
        if (signal.fence == fence) highest = @max(highest orelse 0, signal.value);
    }
    return highest;
}
