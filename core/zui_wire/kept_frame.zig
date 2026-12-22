const std = @import("std");
const zui = @import("zui");
const wire = @import("zui_wire.zig");

/// A copy of a frame that outlives it.
pub fn KeptFrame(comptime Ui: type) type {
    return struct {
        const Self = @This();
        const Command = Ui.RenderCommand;

        commands: []Command,
        count: usize = 0,
        chrome_region_memory: []zui.ChromeRegion,
        chrome_regions: []const zui.ChromeRegion = &.{},
        text_decoration_memory: []Command.TextDecoration,
        text_decorations: []const Command.TextDecoration = &.{},
        host_requests: zui.HostRequests = .{},
        storage: wire.Storage,
        request_storage: wire.Storage,
        /// False when the frame did not fit, so the next is written whole.
        complete: bool = true,

        pub fn init(gpa: std.mem.Allocator, capacity: wire.Capacity) std.mem.Allocator.Error!Self {
            const commands = try gpa.alloc(Command, capacity.commands);
            errdefer gpa.free(commands);
            const chrome_region_memory = try gpa.alloc(zui.ChromeRegion, capacity.chrome_regions);
            errdefer gpa.free(chrome_region_memory);
            const text_decoration_memory = try gpa.alloc(Command.TextDecoration, capacity.text_decorations);
            errdefer gpa.free(text_decoration_memory);
            const bytes = try gpa.alloc(u8, capacity.frame_bytes);
            errdefer gpa.free(bytes);
            const request_bytes = try gpa.alloc(u8, zui.TextInputSession.surrounding_capacity);
            return .{ .commands = commands, .chrome_region_memory = chrome_region_memory, .text_decoration_memory = text_decoration_memory, .storage = .{ .bytes = bytes }, .request_storage = .{ .bytes = request_bytes } };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            gpa.free(self.request_storage.bytes);
            gpa.free(self.storage.bytes);
            gpa.free(self.text_decoration_memory);
            gpa.free(self.chrome_region_memory);
            gpa.free(self.commands);
        }

        pub fn reset(self: *Self) void {
            self.count = 0;
            self.chrome_regions = &.{};
            self.text_decorations = &.{};
            self.host_requests = .{};
            self.storage.used = 0;
            self.request_storage.used = 0;
            self.complete = true;
        }

        pub fn items(self: *const Self) []const Command {
            return self.commands[0..self.count];
        }

        pub fn keep(self: *Self, frame: anytype) wire.ReadError!void {
            self.reset();
            errdefer self.complete = false;
            try self.keepRequests(frame.requests());
            try self.keepChromeRegions(chromeRegionsOf(Ui, frame));
            try self.keepTextDecorations(frame.textDecorations());
            for (frame.commands()) |command| try self.appendCopy(command);
        }

        pub fn keepRequests(self: *Self, requests: zui.HostRequests) wire.ReadError!void {
            self.host_requests = wire.withoutServiceCalls(requests);
            if (self.host_requests.text_input) |*session| session.surrounding = try copyInto(&self.request_storage, session.surrounding);
        }

        pub fn keepChromeRegions(self: *Self, regions: []const zui.ChromeRegion) wire.ReadError!void {
            @memcpy(try self.roomForChromeRegions(regions.len), regions);
        }

        pub fn roomForChromeRegions(self: *Self, count: usize) wire.ReadError![]zui.ChromeRegion {
            if (count > self.chrome_region_memory.len) return error.CapacityExceeded;
            const room = self.chrome_region_memory[0..count];
            self.chrome_regions = room;
            return room;
        }

        pub fn keepTextDecorations(self: *Self, decorations: []const Command.TextDecoration) wire.ReadError!void {
            @memcpy(try self.roomForTextDecorations(decorations.len), decorations);
        }

        pub fn roomForTextDecorations(self: *Self, count: usize) wire.ReadError![]Command.TextDecoration {
            if (count > self.text_decoration_memory.len) return error.CapacityExceeded;
            const decorations = self.text_decoration_memory[0..count];
            self.text_decorations = decorations;
            return decorations;
        }

        /// `command`'s text must already be in `storage`.
        pub fn append(self: *Self, command: Command) wire.ReadError!void {
            if (self.count == self.commands.len) return error.CapacityExceeded;
            self.commands[self.count] = command;
            self.count += 1;
        }

        pub fn appendCopy(self: *Self, command: Command) wire.ReadError!void {
            var copy = command;
            switch (copy.payload) {
                .text => |*text| text.content = try copyInto(&self.storage, text.content),
                else => {},
            }
            try self.append(copy);
        }

        fn copyInto(storage: *wire.Storage, bytes: []const u8) wire.ReadError![]const u8 {
            const copy = try storage.take(u8, bytes.len);
            @memcpy(copy, bytes);
            return copy;
        }
    };
}

pub fn chromeRegionsOf(comptime Ui: type, frame: anytype) []const zui.ChromeRegion {
    return if (Ui.features.chrome_regions) frame.chromeRegions() else &.{};
}
