const std = @import("std");
const zui_draw = @import("zui_draw");
const zui_gpu = @import("zui_gpu");

/// How many images a renderer keeps at once, and the pixels they hold
/// together, reserved at `init`.
pub const ImageCapacities = struct {
    count: u16 = 64,
    texels: u32 = 1 << 20,
};

/// An application's images, their pixels kept in memory reserved at
/// `init`: a slot each, and a run of the table's texels, the first that
/// fits. Its slices outlive any copy of it, so it resolves handles for the
/// CPU reference as the table it was copied from does.
pub const ImageTable = struct {
    pub const Handle = zui_gpu.Image;

    texels: [][4]u8,
    slots: []Slot,

    pub const Slot = struct {
        first_texel: u32 = 0,
        size: [2]u32 = .{ 0, 0 },
        live: bool = false,

        fn texelCount(slot: Slot) u32 {
            return slot.size[0] * slot.size[1];
        }

        fn endTexel(slot: Slot) u32 {
            return slot.first_texel + slot.texelCount();
        }
    };

    const transparent_texel = [1][4]u8{.{ 0, 0, 0, 0 }};

    pub fn init(gpa: std.mem.Allocator, capacities: ImageCapacities) error{OutOfMemory}!ImageTable {
        const texels = try gpa.alloc([4]u8, capacities.texels);
        errdefer gpa.free(texels);
        const slots = try gpa.alloc(Slot, capacities.count);
        @memset(slots, .{});
        return .{ .texels = texels, .slots = slots };
    }

    pub fn deinit(table: *ImageTable, gpa: std.mem.Allocator) void {
        gpa.free(table.slots);
        gpa.free(table.texels);
    }

    /// An image holding `pixels`, sRGB-encoded with straight alpha;
    /// `error.CapacityExceeded` when every slot is taken or no run of free
    /// texels is long enough.
    pub fn make(table: ImageTable, pixels: zui_gpu.ImagePixels) error{CapacityExceeded}!Handle {
        std.debug.assert(pixels.rgba.len == @as(usize, pixels.size[0]) * pixels.size[1] * 4);
        const slot_index = for (table.slots, 0..) |slot, index| {
            if (!slot.live) break index;
        } else return error.CapacityExceeded;
        const texel_count = std.math.mul(u32, pixels.size[0], pixels.size[1]) catch return error.CapacityExceeded;
        const first_texel = table.firstFreeRun(texel_count) orelse return error.CapacityExceeded;
        table.slots[slot_index] = .{ .first_texel = first_texel, .size = pixels.size, .live = true };
        @memcpy(std.mem.sliceAsBytes(table.texels[first_texel..][0..texel_count]), pixels.rgba);
        return .{ .texture = @enumFromInt(slot_index), .size = pixels.size };
    }

    /// Replaces `region` of `image` with `rgba`, as `make` takes it.
    pub fn update(table: ImageTable, image: Handle, region: zui_gpu.PixelRegion, rgba: []const u8) error{UnknownImage}!void {
        const slot = table.liveSlot(image) orelse return error.UnknownImage;
        std.debug.assert(region.fitsIn(slot.size));
        std.debug.assert(rgba.len == @as(usize, region.width) * region.height * 4);
        const row_bytes = @as(usize, region.width) * 4;
        for (0..region.height) |row| {
            const first = slot.first_texel + (region.y + row) * slot.size[0] + region.x;
            @memcpy(std.mem.sliceAsBytes(table.texels[first..][0..region.width]), rgba[row * row_bytes ..][0..row_bytes]);
        }
    }

    pub fn destroy(table: ImageTable, image: Handle) void {
        if (table.liveSlot(image) == null) return;
        table.slots[@intFromEnum(image.texture)] = .{};
    }

    pub fn liveCount(table: ImageTable) usize {
        var count: usize = 0;
        for (table.slots) |slot| count += @intFromBool(slot.live);
        return count;
    }

    /// `image`'s texels, or one transparent texel for an image destroyed
    /// or never made.
    pub fn imageOf(table: ImageTable, image: Handle) zui_draw.reference.Image {
        const slot = table.liveSlot(image) orelse return .{ .width = 1, .height = 1, .texels = &transparent_texel };
        return .{ .width = slot.size[0], .height = slot.size[1], .texels = table.texels[slot.first_texel..slot.endTexel()] };
    }

    fn liveSlot(table: ImageTable, image: Handle) ?Slot {
        const index = @intFromEnum(image.texture);
        if (index >= table.slots.len) return null;
        const slot = table.slots[index];
        if (!slot.live or !std.mem.eql(u32, &slot.size, &image.size)) return null;
        return slot;
    }

    /// The lowest texel from which `count` texels overlap no live image.
    fn firstFreeRun(table: ImageTable, count: u32) ?u32 {
        var best: ?u32 = null;
        if (table.runIsFree(0, count)) best = 0;
        for (table.slots) |slot| {
            if (!slot.live) continue;
            const candidate = slot.endTexel();
            if (best != null and candidate >= best.?) continue;
            if (table.runIsFree(candidate, count)) best = candidate;
        }
        return best;
    }

    fn runIsFree(table: ImageTable, first: u32, count: u32) bool {
        if (count > table.texels.len or first > table.texels.len - count) return false;
        for (table.slots) |slot| {
            if (slot.live and first < slot.endTexel() and slot.first_texel < first + count) return false;
        }
        return true;
    }
};
