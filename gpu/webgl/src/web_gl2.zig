const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const records = @import("records.zig");
const executor = @import("executor.zig");
const Message = @import("message.zig").Message;

const Allocator = std.mem.Allocator;
const pipelines = zui_gpu.pipelines;
const Texture = zui_gpu.Texture;
const Buffer = zui_gpu.Buffer;
const Pipeline = zui_gpu.Pipeline;
const Swapchain = zui_gpu.Swapchain;
const PixelRegion = zui_gpu.PixelRegion;
const ImageTable = records.ImageTable;

const backend_name = "zui_gpu_webgl.WebGl2";

/// zui's GPU backend on WebGL 2, for WebAssembly in a page. It keeps the
/// contract's tables, capacities and lost device itself, and hands each
/// call to the page's executor, whose imports `webgl2Imports` makes, and
/// which runs each execute from records packed into memory reserved at
/// `zuiStart`. Its one context is made on the canvas `StartOptions.surface`
/// names, once the host has registered it with the executor
/// (`registerCanvas`), and otherwise on an `OffscreenCanvas` of its own.
/// Each pipeline is compiled from its `glsl_es` code when it is made, its
/// textures and uniform blocks bound by `zui_gpu.pipelines.opengl_names`.
/// It draws into a half-float target only with `EXT_color_buffer_float`,
/// and into a 32-bit float one only with `EXT_float_blend` too, as its
/// `Capabilities` say. A `.web` canvas's swapchain is the drawing buffer
/// of the canvas it started on, its rows counting up from the bottom; an
/// `offscreen` surface's is a texture. Off WebAssembly it never starts,
/// returning `error.DriverMissing`.
///
/// ```zig
/// var gpu: zui_gpu.Gpu(.{ zui_gpu_webgl.WebGl2, zui_gpu.Recording(.{}) }) = .{};
/// try gpu.start(gpa, .{ .pipelines = &.{zui_gpu.pipelines.primitives(.{})} });
/// ```
pub const WebGl2 = struct {
    pub const zui_api: zui_gpu.Api = .webgl2;
    pub const zui_surfaces: zui.SurfaceKinds = .initMany(&.{ .offscreen, .web });

    gpa: ?Allocator = null,
    device: enum { stopped, running, lost } = .stopped,
    /// The executor's name for this backend's context; 0 for none.
    context: u32 = 0,
    /// The registered canvas the context was made on, the one a `.web`
    /// swapchain draws into; `records.none` for an `OffscreenCanvas` of
    /// its own.
    canvas: u32 = records.none,
    capacities: zui_gpu.Capacities = .{},
    max_texture_side: u32 = 0,
    render_target_formats: zui_gpu.TextureFormats = .initMany(&.{ .rgba8_unorm, .rg8_unorm }),
    /// Those sampled bilinearly; the rest, which WebGL cannot filter, from
    /// the nearest texel, which a texel fetch reads alike.
    filtered_formats: zui_gpu.TextureFormats = .initMany(&.{ .rgba8_unorm, .rg8_unorm, .rgba16_float }),
    adapter: [128]u8 = undefined,
    adapter_length: usize = 0,
    textures: []?zui_gpu.TextureDescription = &.{},
    buffers: []?zui_gpu.BufferDescription = &.{},
    programs: []?Program = &.{},
    swapchains: []?SwapchainImage = &.{},
    pass_records: []records.PassRecord = &.{},
    draw_records: []records.DrawRecord = &.{},
    /// Of `capacities.frames_in_flight`, the fence the next execute waits
    /// for and then signals.
    next_frame: u8 = 0,
    staged_bytes: u32 = 0,
    /// Why the last call that failed did: a shader's compile or link log
    /// among them.
    message: Message = .{},

    const Program = struct {
        attributes: records.AttributeSet,
    };

    const SwapchainImage = struct {
        description: zui_gpu.SwapchainDescription,
        on_canvas: bool,
        presented: u32 = 0,
    };

    const RenderTarget = struct {
        table: ImageTable,
        index: u32,
        size: [2]u32,
        rows_count_up: bool,
    };

    pub fn zuiStart(self: *WebGl2, gpa: Allocator, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
        const capacities = options.capacities;
        self.* = .{ .gpa = gpa, .capacities = capacities };
        errdefer self.release();
        if (!executor.available) {
            self.message.set("WebGL 2 is reached only from WebAssembly in a page", .{});
            return error.DriverMissing;
        }
        const named_canvas = if (options.surface) |surface| canvasOf(surface) else null;
        var report: records.StartReport = undefined;
        switch (executor.start(@intFromEnum(options.power), self.frameSlots(), named_canvas orelse records.none, &report)) {
            .ok => {
                self.context = report.context;
                self.canvas = report.canvas;
            },
            .missing => {
                if (named_canvas != null and executor.canvasRegistered(named_canvas.?)) {
                    self.message.set("canvas {d} gives no WebGL 2 context", .{named_canvas.?});
                } else {
                    self.message.set("the page gives no WebGL 2 context on an OffscreenCanvas", .{});
                }
                return error.DriverMissing;
            },
            .out_of_memory => return error.OutOfMemory,
            else => |status| {
                self.message.set("setting up the context answered {t}", .{status});
                return error.DeviceLost;
            },
        }
        try self.expectLimits(&report);
        if (report.has(.EXT_color_buffer_float)) {
            self.render_target_formats.insert(.rgba16_float);
            if (report.has(.EXT_float_blend)) self.render_target_formats.insert(.rgba32_float);
        }
        if (report.has(.OES_texture_float_linear)) self.filtered_formats.insert(.rgba32_float);
        self.adapter_length = report.adapterName().len;
        @memcpy(self.adapter[0..self.adapter_length], report.adapterName());

        self.textures = try reserveTable(zui_gpu.TextureDescription, gpa, capacities.textures);
        self.buffers = try reserveTable(zui_gpu.BufferDescription, gpa, capacities.buffers);
        self.programs = try reserveTable(Program, gpa, capacities.pipelines);
        self.swapchains = try reserveTable(SwapchainImage, gpa, capacities.swapchains);
        self.pass_records = try gpa.alloc(records.PassRecord, capacities.passes);
        self.draw_records = try gpa.alloc(records.DrawRecord, capacities.draws);
        self.device = .running;
    }

    fn frameSlots(self: *const WebGl2) u8 {
        return @max(1, self.capacities.frames_in_flight);
    }

    fn expectLimits(self: *WebGl2, report: *const records.StartReport) zui_gpu.StartError!void {
        const alignment = report.uniform_buffer_offset_alignment;
        if (alignment == 0 or zui_gpu.uniform_alignment % alignment != 0) {
            self.message.set("uniform blocks are bound at multiples of {d} bytes, which {d} is not", .{ alignment, zui_gpu.uniform_alignment });
            return error.FeatureMissing;
        }
        if (report.max_uniform_block_size < zui_gpu.max_uniform_range) {
            self.message.set("a uniform block holds {d} bytes, fewer than {d}", .{ report.max_uniform_block_size, zui_gpu.max_uniform_range });
            return error.FeatureMissing;
        }
        if (report.max_texture_side < 2048) {
            self.message.set("textures are at most {d} texels on a side, fewer than 2048", .{report.max_texture_side});
            return error.FeatureMissing;
        }
        self.max_texture_side = report.max_texture_side;
    }

    fn reserveTable(comptime Entry: type, gpa: Allocator, capacity: u32) Allocator.Error![]?Entry {
        const table = try gpa.alloc(?Entry, capacity);
        @memset(table, null);
        return table;
    }

    pub fn zuiStop(self: *WebGl2) void {
        self.release();
    }

    /// Frees everything and leaves the backend stopped, its message kept,
    /// so a start that failed says why and a second release does nothing.
    fn release(self: *WebGl2) void {
        defer {
            const message = self.message;
            self.* = .{ .message = message };
        }
        const gpa = self.gpa orelse return;
        if (self.context != 0) executor.stop(self.context);
        gpa.free(self.textures);
        gpa.free(self.buffers);
        gpa.free(self.programs);
        gpa.free(self.swapchains);
        gpa.free(self.pass_records);
        gpa.free(self.draw_records);
    }

    /// Why the last call that failed did: start's reason, or a pipeline's
    /// compile or link log. Valid until the next call.
    pub fn failureMessage(self: *const WebGl2) []const u8 {
        return self.message.text();
    }

    pub fn zuiCapabilities(self: *const WebGl2) zui_gpu.Capabilities {
        std.debug.assert(self.device != .stopped);
        return .{
            .api = zui_api,
            .adapter = self.adapter[0..self.adapter_length],
            .max_texture_side = self.max_texture_side,
            .sampled_formats = .initFull(),
            .render_target_formats = self.render_target_formats,
            .output_formats = if (self.render_target_formats.contains(.rgba16_float)) .initFull() else .initOne(.sdr),
            .read_back = true,
            .prefers_narrow_programs = true,
        };
    }

    pub fn zuiCreatePipeline(self: *WebGl2, pipeline: Pipeline, description: *const zui_gpu.PipelineDescription) zui_gpu.PipelineError!void {
        try self.expectRunning();
        const index = @intFromEnum(pipeline);
        if (index >= self.programs.len) violation("pipeline {d} is past its capacity of {d}", .{ index, self.programs.len });
        const slot = &self.programs[index];
        if (slot.* != null) violation("pipeline {d} is made twice", .{index});
        const code = description.codeFor(.glsl_es) orelse return error.ShaderMissing;
        const attributes: records.AttributeSet = switch (description.instance_stride) {
            0 => .none,
            pipelines.instanceStride(.color) => .color,
            pipelines.instanceStride(.extended_color) => .extended_color,
            else => {
                self.message.set("{s}: instances of {d} bytes are no primitive's", .{ description.name, description.instance_stride });
                return error.PipelineRejected;
            },
        };
        var failed_stage: records.FailedStage = undefined;
        const status = executor.createProgram(self.context, index, code.vertex.code, code.fragment.code, @intFromEnum(description.blend), attributes, description.instance_stride, &failed_stage);
        switch (status) {
            .ok => {},
            .rejected => {
                switch (failed_stage) {
                    .vertex, .fragment => self.message.set("{s}: its {t} stage does not compile:\n", .{ description.name, failed_stage }),
                    .link => self.message.set("{s}: its stages do not link:\n", .{description.name}),
                }
                self.message.commit(executor.takeLog(self.context, self.message.unused()));
                return error.PipelineRejected;
            },
            .out_of_memory => return error.OutOfMemory,
            else => return self.lose(status),
        }
        slot.* = .{ .attributes = attributes };
    }

    pub fn zuiCreateTexture(self: *WebGl2, texture: Texture, description: zui_gpu.TextureDescription) zui_gpu.ResourceError!void {
        try self.expectRunning();
        const slot = self.textureSlot(texture);
        if (slot.* != null) violation("texture {d} is made twice", .{@intFromEnum(texture)});
        if (!self.zuiCapabilities().allows(description)) return error.Unsupported;
        try self.makeImage(.texture, @intFromEnum(texture), description);
        slot.* = description;
    }

    fn makeImage(self: *WebGl2, table: ImageTable, index: u32, description: zui_gpu.TextureDescription) zui_gpu.ResourceError!void {
        const framebuffer = description.uses.contains(.render_target) or description.uses.contains(.read_back);
        const filtered = self.filtered_formats.contains(description.format);
        switch (executor.createImage(self.context, table, index, description.size, @intFromEnum(description.format), framebuffer, filtered)) {
            .ok => {},
            .unsupported => {
                self.message.set("a {t} texture of {d} × {d} cannot be drawn into or read", .{ description.format, description.size[0], description.size[1] });
                return error.Unsupported;
            },
            .out_of_memory => return error.OutOfMemory,
            else => |status| return self.lose(status),
        }
    }

    pub fn zuiWriteTexture(self: *WebGl2, texture: Texture, region: PixelRegion, texels: []const u8) zui_gpu.WriteError!void {
        try self.expectRunning();
        const description = self.textureAt(texture);
        expectRegion(description, region, texels.len);
        try self.countStaged(texels.len);
        try self.expectDone(executor.writeTexture(self.context, @intFromEnum(texture), region.x, region.y, region.width, region.height, @intFromEnum(description.format), texels));
    }

    pub fn zuiDestroyTexture(self: *WebGl2, texture: Texture) void {
        _ = self.textureAt(texture);
        if (self.device != .lost) executor.destroyImage(self.context, .texture, @intFromEnum(texture));
        self.textureSlot(texture).* = null;
    }

    pub fn zuiCreateBuffer(self: *WebGl2, buffer: Buffer, description: zui_gpu.BufferDescription) zui_gpu.ResourceError!void {
        try self.expectRunning();
        const slot = self.bufferSlot(buffer);
        if (slot.* != null) violation("buffer {d} is made twice", .{@intFromEnum(buffer)});
        if (description.size == 0) return error.Unsupported;
        switch (executor.createBuffer(self.context, @intFromEnum(buffer), description.size, @intFromEnum(description.use))) {
            .ok => {},
            .out_of_memory => return error.OutOfMemory,
            else => |status| return self.lose(status),
        }
        slot.* = description;
    }

    pub fn zuiWriteBuffer(self: *WebGl2, buffer: Buffer, offset: u32, bytes: []const u8) zui_gpu.WriteError!void {
        try self.expectRunning();
        const description = self.bufferAt(buffer);
        const size = description.size;
        if (offset > size or bytes.len > size - offset) violation("a write of {d} bytes at {d} into buffer {d} of {d}", .{ bytes.len, offset, @intFromEnum(buffer), size });
        try self.countStaged(bytes.len);
        try self.expectDone(executor.writeBuffer(self.context, @intFromEnum(buffer), @intFromEnum(description.use), offset, bytes));
    }

    pub fn zuiDestroyBuffer(self: *WebGl2, buffer: Buffer) void {
        _ = self.bufferAt(buffer);
        if (self.device != .lost) executor.destroyBuffer(self.context, @intFromEnum(buffer));
        self.bufferSlot(buffer).* = null;
    }

    /// A `.web` canvas's swapchain is its drawing buffer, sized to the
    /// description, and is made only for the canvas the backend started
    /// on, in `sdr`, once; an `offscreen` surface's is a texture. Any
    /// other is refused, `failureMessage()` saying why.
    pub fn zuiCreateSwapchain(self: *WebGl2, swapchain: Swapchain, surface: zui.Surface, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        if (!zui_surfaces.contains(surface.kind())) {
            self.message.set("a {t} surface is not one WebGL 2 presents to", .{surface.kind()});
            return error.SurfaceUnsupported;
        }
        const index = @intFromEnum(swapchain);
        if (index >= self.swapchains.len) violation("swapchain {d} is past its capacity of {d}", .{ index, self.swapchains.len });
        if (self.swapchains[index] != null) violation("swapchain {d} is made twice", .{index});
        if (canvasOf(surface)) |canvas| {
            try self.expectCanvasPresentable(canvas, description);
            try self.sizeCanvas(index, description.size);
            self.swapchains[index] = .{ .description = description, .on_canvas = true };
            return;
        }
        try self.makeSwapchainImage(index, description);
        self.swapchains[index] = .{ .description = description, .on_canvas = false };
    }

    fn canvasOf(surface: zui.Surface) ?u32 {
        return switch (surface.nativeWindow() orelse return null) {
            .web => |web| web.canvas,
            .win32, .cocoa, .wayland, .x11 => null,
        };
    }

    /// WebGL 2 draws a canvas only from the context made on it, which
    /// holds every object the backend made, so no other is presented to.
    fn expectCanvasPresentable(self: *WebGl2, canvas: u32, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {
        if (canvas != self.canvas) {
            if (executor.canvasRegistered(canvas)) {
                self.message.set("canvas {d} is not the one the backend started on, whose context alone draws it", .{canvas});
            } else {
                self.message.set("canvas {d} is not registered with the executor", .{canvas});
            }
            return error.SurfaceUnsupported;
        }
        if (description.format != .sdr) {
            self.message.set("a canvas's swapchain is sdr, not {t}", .{description.format});
            return error.SurfaceUnsupported;
        }
        for (self.swapchains, 0..) |held, index| if (held) |image| if (image.on_canvas) {
            self.message.set("canvas {d} is already swapchain {d}'s", .{ canvas, index });
            return error.SurfaceUnsupported;
        };
    }

    fn sizeCanvas(self: *WebGl2, index: u32, size: [2]u32) zui_gpu.SwapchainError!void {
        switch (executor.sizeCanvas(self.context, index, size)) {
            .ok => {},
            .unsupported => {
                self.message.set("the browser does not draw canvas {d} at {d} × {d}", .{ self.canvas, size[0], size[1] });
                return error.SurfaceUnsupported;
            },
            .out_of_memory => return error.OutOfMemory,
            else => |status| return self.lose(status),
        }
    }

    fn makeSwapchainImage(self: *WebGl2, index: u32, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {
        const texture = swapchainTexture(description);
        if (!self.zuiCapabilities().allows(texture)) {
            self.message.set("a {t} swapchain of {d} × {d} is not one this device draws into", .{ description.format, description.size[0], description.size[1] });
            return error.SurfaceUnsupported;
        }
        self.makeImage(.swapchain, index, texture) catch |err| return switch (err) {
            error.Unsupported => error.SurfaceUnsupported,
            error.OutOfMemory => error.OutOfMemory,
            error.DeviceLost => error.DeviceLost,
        };
    }

    pub fn zuiResizeSwapchain(self: *WebGl2, swapchain: Swapchain, size: [2]u32) zui_gpu.SwapchainError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        held.description.size = size;
        const index = @intFromEnum(swapchain);
        if (held.on_canvas) return self.sizeCanvas(index, size);
        executor.destroyImage(self.context, .swapchain, index);
        try self.makeSwapchainImage(index, held.description);
    }

    fn swapchainTexture(description: zui_gpu.SwapchainDescription) zui_gpu.TextureDescription {
        const format: zui_gpu.TextureFormat = switch (description.format) {
            .sdr => .rgba8_unorm,
            .scrgb_fp16 => .rgba16_float,
        };
        return .{ .size = description.size, .format = format, .uses = .initMany(&.{ .render_target, .read_back }) };
    }

    pub fn zuiDestroySwapchain(self: *WebGl2, swapchain: Swapchain) void {
        _ = self.swapchainAt(swapchain);
        if (self.device != .lost) executor.destroyImage(self.context, .swapchain, @intFromEnum(swapchain));
        self.swapchains[@intFromEnum(swapchain)] = null;
    }

    /// A canvas's frame is flushed, and the browser shows it once the task
    /// that drew it returns: a worker's `OffscreenCanvas` from
    /// `transferControlToOffscreen` commits then, and its drawing buffer
    /// is cleared for the next. So a frame is drawn and presented within
    /// one task. An `offscreen` swapchain's image is drawn as soon as its
    /// execute runs, so presenting it only counts it.
    pub fn zuiPresent(self: *WebGl2, swapchain: Swapchain) zui_gpu.PresentError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        if (held.on_canvas) try self.expectDone(executor.present(self.context));
        held.presented += 1;
    }

    pub fn presentedCount(self: *const WebGl2, swapchain: Swapchain) u32 {
        return self.swapchainAt(swapchain).presented;
    }

    /// What was last drawn into `swapchain`'s image, as `zuiReadTexture`
    /// reads a texture, rows from the top: for a canvas, its drawing
    /// buffer, read before the task that drew it returns.
    pub fn readSwapchain(self: *WebGl2, swapchain: Swapchain, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        try self.expectRunning();
        const held = self.swapchainAt(swapchain);
        const index = @intFromEnum(swapchain);
        if (held.on_canvas) return self.readCanvas(index, held.description.size, region, into);
        try self.readTexels(.swapchain, index, swapchainTexture(held.description), region, into);
    }

    fn readCanvas(self: *WebGl2, index: u32, size: [2]u32, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        expectRegion(.{ .size = size, .format = .rgba8_unorm }, region, into.len);
        const rows_from_bottom: PixelRegion = .{ .x = region.x, .y = size[1] - region.y - region.height, .width = region.width, .height = region.height };
        try self.readPixels(.swapchain, index, rows_from_bottom, .unsigned_byte, into);
        const row_bytes = region.width * 4;
        for (0..region.height / 2) |row| {
            const top = into[row * row_bytes ..][0..row_bytes];
            const bottom = into[(region.height - 1 - row) * row_bytes ..][0..row_bytes];
            for (top, bottom) |*upper, *lower| std.mem.swap(u8, upper, lower);
        }
    }

    pub fn zuiReadTexture(self: *WebGl2, texture: Texture, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        try self.expectRunning();
        const description = self.textureAt(texture);
        if (!description.uses.contains(.read_back)) violation("texture {d} is read back without .read_back", .{@intFromEnum(texture)});
        try self.readTexels(.texture, @intFromEnum(texture), description, region, into);
    }

    fn readTexels(self: *WebGl2, table: ImageTable, index: u32, description: zui_gpu.TextureDescription, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
        expectRegion(description, region, into.len);
        switch (description.format) {
            .rgba8_unorm => try self.readPixels(table, index, region, .unsigned_byte, into),
            .rgba32_float => try self.readPixels(table, index, region, .float, into),
            .rg8_unorm, .rgba16_float => try self.readWidened(table, index, description.format, region, into),
        }
    }

    fn readPixels(self: *WebGl2, table: ImageTable, index: u32, region: PixelRegion, read_type: records.ReadType, into: []u8) error{DeviceLost}!void {
        try self.expectDone(executor.readPixels(self.context, table, index, region.x, region.y, region.width, region.height, read_type, into));
    }

    /// `region` read as RGBA a piece of a row at a time, each texel
    /// narrowed into `format`'s bytes.
    fn readWidened(self: *WebGl2, table: ImageTable, index: u32, format: zui_gpu.TextureFormat, region: PixelRegion, into: []u8) error{DeviceLost}!void {
        const wide: struct { read_type: records.ReadType, bytes: u32 } = switch (format) {
            .rg8_unorm => .{ .read_type = .unsigned_byte, .bytes = 4 },
            .rgba16_float => .{ .read_type = .float, .bytes = 16 },
            .rgba8_unorm, .rgba32_float => unreachable,
        };
        var widened: [4096]u8 align(@alignOf(f32)) = undefined;
        const piece_width: u32 = @as(u32, widened.len) / wide.bytes;
        const narrow_bytes = format.bytesPerTexel();
        var narrowed = into;
        for (0..region.height) |row| {
            var column: u32 = 0;
            while (column < region.width) : (column += piece_width) {
                const width = @min(piece_width, region.width - column);
                const piece: PixelRegion = .{ .x = region.x + column, .y = region.y + @as(u32, @intCast(row)), .width = width, .height = 1 };
                try self.readPixels(table, index, piece, wide.read_type, widened[0 .. width * wide.bytes]);
                for (0..width) |texel| {
                    const narrow = narrowed[texel * narrow_bytes ..][0..narrow_bytes];
                    switch (format) {
                        .rg8_unorm => @memcpy(narrow, widened[texel * 4 ..][0..2]),
                        .rgba16_float => {
                            const channels: *const [4]f32 = @ptrCast(@alignCast(widened[texel * 16 ..][0..16]));
                            const halves: [4]f16 = .{ @floatCast(channels[0]), @floatCast(channels[1]), @floatCast(channels[2]), @floatCast(channels[3]) };
                            @memcpy(narrow, std.mem.asBytes(&halves));
                        },
                        .rgba8_unorm, .rgba32_float => unreachable,
                    }
                }
                narrowed = narrowed[width * narrow_bytes ..];
            }
        }
    }

    pub fn zuiExecute(self: *WebGl2, passes: []const zui_gpu.Pass) zui_gpu.ExecuteError!void {
        try self.expectRunning();
        if (passes.len > self.capacities.passes) violation("an execute of {d} passes, past its capacity of {d}", .{ passes.len, self.capacities.passes });
        var draw_count: usize = 0;
        for (passes) |*pass| draw_count += pass.draws.len;
        if (draw_count > self.capacities.draws) violation("an execute of {d} draws, past its capacity of {d}", .{ draw_count, self.capacities.draws });
        var first_draw: u32 = 0;
        for (passes, self.pass_records[0..passes.len]) |*pass, *record| {
            if (pass.waits.len != 0 or pass.signals.len != 0) violation("a pass waits for or signals a fence, which a backend without zui_sharing has none of", .{});
            const target = self.targetOf(pass.target);
            record.* = .{
                .target_table = target.table,
                .target_index = target.index,
                .load = switch (pass.load) {
                    .keep => .keep,
                    .clear => .clear,
                },
                .clear_color = switch (pass.load) {
                    .keep => @splat(0),
                    .clear => |color| color,
                },
                .first_draw = first_draw,
                .draw_count = @intCast(pass.draws.len),
            };
            for (pass.draws, self.draw_records[first_draw..][0..pass.draws.len]) |*draw, *draw_record| draw_record.* = self.recordOf(draw, target);
            first_draw += @intCast(pass.draws.len);
        }
        try self.expectDone(executor.waitForFrame(self.context, self.next_frame));
        const status = executor.execute(self.context, self.pass_records[0..passes.len], self.draw_records.ptr, self.next_frame);
        self.next_frame = (self.next_frame + 1) % self.frameSlots();
        self.staged_bytes = 0;
        switch (status) {
            .ok => {},
            .out_of_memory => return error.OutOfMemory,
            else => return self.lose(status),
        }
    }

    fn recordOf(self: *const WebGl2, draw: *const zui_gpu.Draw, target: RenderTarget) records.DrawRecord {
        const pipeline_index = @intFromEnum(draw.pipeline);
        if (pipeline_index >= self.programs.len) violation("pipeline {d} is past its capacity of {d}", .{ pipeline_index, self.programs.len });
        const program = self.programs[pipeline_index] orelse violation("pipeline {d} was not made", .{pipeline_index});
        var record: records.DrawRecord = .{
            .pipeline = pipeline_index,
            .vertex_count = draw.vertex_count,
            .instance_count = draw.instance_count,
            .instances = .{},
            .uniforms = @splat(.{}),
            .textures = @splat(records.none),
            .scissor = .{},
        };
        if (draw.scissor) |scissor| {
            if (!scissor.fitsIn(target.size)) violation("a scissor outside its target", .{});
            const y = if (target.rows_count_up) target.size[1] - scissor.y - scissor.height else scissor.y;
            record.scissor = .{ .x = scissor.x, .y = y, .width = scissor.width, .height = scissor.height };
        }
        for (draw.uniforms, &record.uniforms) |bound_range, *range_record| {
            const range = bound_range orelse continue;
            self.expectRange(range, .uniforms);
            if (range.offset % zui_gpu.uniform_alignment != 0 or range.size > zui_gpu.max_uniform_range) violation("uniforms at {d}, {d} long", .{ range.offset, range.size });
            range_record.* = .{ .buffer = @intFromEnum(range.buffer), .offset = range.offset, .size = range.size };
        }
        for (draw.textures, &record.textures) |bound_texture, *texture_record| {
            const texture = bound_texture orelse continue;
            const description = self.textureAt(texture);
            if (!description.uses.contains(.sampled)) violation("texture {d} is sampled without .sampled", .{@intFromEnum(texture)});
            if (target.table == .texture and target.index == @intFromEnum(texture)) violation("texture {d} is sampled by the pass that draws into it", .{@intFromEnum(texture)});
            texture_record.* = @intFromEnum(texture);
        }
        if (program.attributes != .none) if (draw.instances) |range| {
            self.expectRange(range, .instances);
            record.instances = .{ .buffer = @intFromEnum(range.buffer), .offset = range.offset, .size = range.size };
        };
        return record;
    }

    fn targetOf(self: *const WebGl2, target: zui_gpu.Target) RenderTarget {
        return switch (target) {
            .swapchain => |swapchain| target: {
                const held = self.swapchainAt(swapchain);
                break :target .{ .table = .swapchain, .index = @intFromEnum(swapchain), .size = held.description.size, .rows_count_up = held.on_canvas };
            },
            .texture => |texture| target: {
                const description = self.textureAt(texture);
                if (!description.uses.contains(.render_target)) violation("texture {d} is drawn into without .render_target", .{@intFromEnum(texture)});
                break :target .{ .table = .texture, .index = @intFromEnum(texture), .size = description.size, .rows_count_up = false };
            },
        };
    }

    fn expectRunning(self: *WebGl2) error{DeviceLost}!void {
        switch (self.device) {
            .running => {},
            .lost => return error.DeviceLost,
            .stopped => violation("called before zuiStart", .{}),
        }
    }

    fn expectDone(self: *WebGl2, status: records.Status) error{DeviceLost}!void {
        if (status != .ok) return self.lose(status);
    }

    /// A lost context, or memory running out where the call has no other
    /// way to say so, after which WebGL's state is undefined, loses the
    /// device; any other error is a call this backend made wrongly.
    fn lose(self: *WebGl2, status: records.Status) error{DeviceLost} {
        switch (status) {
            .context_lost => self.message.set("the WebGL context was lost", .{}),
            .out_of_memory => self.message.set("WebGL ran out of memory", .{}),
            .raised_error => std.debug.panic(backend_name ++ ": WebGL raised 0x{x}", .{executor.raisedError(self.context)}),
            else => std.debug.panic(backend_name ++ ": the executor answered {t}", .{status}),
        }
        self.device = .lost;
        return error.DeviceLost;
    }

    fn countStaged(self: *WebGl2, byte_count: usize) error{StagingFull}!void {
        if (byte_count > self.capacities.staging_bytes - self.staged_bytes) return error.StagingFull;
        self.staged_bytes += @intCast(byte_count);
    }

    fn textureSlot(self: *const WebGl2, texture: Texture) *?zui_gpu.TextureDescription {
        const index = @intFromEnum(texture);
        if (index >= self.textures.len) violation("texture {d} is past its capacity of {d}", .{ index, self.textures.len });
        return &self.textures[index];
    }

    fn textureAt(self: *const WebGl2, texture: Texture) zui_gpu.TextureDescription {
        return self.textureSlot(texture).* orelse violation("texture {d} was not made", .{@intFromEnum(texture)});
    }

    fn bufferSlot(self: *const WebGl2, buffer: Buffer) *?zui_gpu.BufferDescription {
        const index = @intFromEnum(buffer);
        if (index >= self.buffers.len) violation("buffer {d} is past its capacity of {d}", .{ index, self.buffers.len });
        return &self.buffers[index];
    }

    fn bufferAt(self: *const WebGl2, buffer: Buffer) zui_gpu.BufferDescription {
        return self.bufferSlot(buffer).* orelse violation("buffer {d} was not made", .{@intFromEnum(buffer)});
    }

    fn swapchainAt(self: *const WebGl2, swapchain: Swapchain) *SwapchainImage {
        const index = @intFromEnum(swapchain);
        if (index >= self.swapchains.len) violation("swapchain {d} is past its capacity of {d}", .{ index, self.swapchains.len });
        if (self.swapchains[index]) |*held| return held;
        violation("swapchain {d} was not made", .{index});
    }

    fn expectRange(self: *const WebGl2, range: zui_gpu.BufferRange, use: zui_gpu.BufferUse) void {
        const description = self.bufferAt(range.buffer);
        if (description.use != use) violation("buffer {d} holds {t}, not {t}", .{ @intFromEnum(range.buffer), description.use, use });
        if (range.offset > description.size or range.size > description.size - range.offset) violation("a range past buffer {d}", .{@intFromEnum(range.buffer)});
    }

    /// A region within the texture, with exactly its texels' bytes.
    fn expectRegion(description: zui_gpu.TextureDescription, region: PixelRegion, byte_count: usize) void {
        if (!region.fitsIn(description.size)) violation("a region outside its texture", .{});
        if (byte_count != region.byteCount(description.format)) violation("{d} bytes for a region of {d}", .{ byte_count, region.byteCount(description.format) });
    }

    fn violation(comptime format: []const u8, arguments: anytype) noreturn {
        std.debug.panic(backend_name ++ ": " ++ format ++ ", which the GPU contract forbids", arguments);
    }
};
