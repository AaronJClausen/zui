const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const gl = @import("gl.zig");
const egl = @import("egl.zig");
const Message = @import("message.zig").Message;

const Allocator = std.mem.Allocator;
const pipelines = zui_gpu.pipelines;
const Texture = zui_gpu.Texture;
const Buffer = zui_gpu.Buffer;
const Pipeline = zui_gpu.Pipeline;
const Swapchain = zui_gpu.Swapchain;
const PixelRegion = zui_gpu.PixelRegion;

/// The texture unit textures are bound to while they are made and
/// written, past every slot a draw binds, so a draw's bindings stay as
/// they were.
const setup_unit = zui_gpu.max_texture_bindings;
/// How long an execute waits for the oldest in flight before the device
/// is taken as lost.
const frame_wait_nanoseconds = 5 * std.time.ns_per_s;

const color_attributes = pipelines.instanceAttributes(.color);
const extended_color_attributes = pipelines.instanceAttributes(.extended_color);
const InstanceAttributes = @TypeOf(color_attributes);

/// zui's GPU backend on OpenGL 3.3 core, through the system's EGL, which
/// it opens at run time with everything of OpenGL it calls: nothing of
/// either is linked. It draws into textures of its own, and presents to
/// the Wayland or X11 window `StartOptions.surface` names, on whose
/// display it starts; an `offscreen` surface's swapchain is a texture.
/// Each pipeline is compiled from its `glsl` code when it is made, its
/// textures and uniform blocks bound by `zui_gpu.pipelines.opengl_names`.
/// It is called only on the thread that started it, where its context is
/// current.
///
/// ```zig
/// var gpu: zui_gpu.Gpu(.{ zui_gpu_gl.OpenGl, zui_gpu.Recording(.{}) }) = .{};
/// try gpu.start(gpa, .{ .pipelines = &.{zui_gpu.pipelines.primitives(.{})} });
/// ```
pub const OpenGl = OpenGlOn(.opengl);

/// `OpenGl` on an OpenGL ES 3.0 context, its pipelines compiled from their
/// `glsl_es` code. It draws into a half-float target only where the
/// driver offers `EXT_color_buffer_float` or `EXT_color_buffer_half_float`,
/// and into a 32-bit float one only with `EXT_color_buffer_float` and
/// `EXT_float_blend`, as its `Capabilities` say. A build that names both
/// starts the second where the first does not start:
///
/// ```zig
/// var gpu: zui_gpu.Gpu(.{ zui_gpu_gl.OpenGl, zui_gpu_gl.OpenGlEs }) = .{};
/// ```
pub const OpenGlEs = OpenGlOn(.opengl_es);

fn OpenGlOn(comptime client_api: egl.ClientApi) type {
    return struct {
        const Self = @This();

        pub const zui_api: zui_gpu.Api = switch (client_api) {
            .opengl => .opengl,
            .opengl_es => .opengl_es,
        };
        pub const zui_surfaces: zui.SurfaceKinds = .initMany(&.{ .offscreen, .wayland, .x11 });
        pub const zui_sharing: zui_gpu.SharingKinds = .initOne(.within_device);

        const backend_name = switch (client_api) {
            .opengl => "zui_gpu_gl.OpenGl",
            .opengl_es => "zui_gpu_gl.OpenGlEs",
        };
        const api_name = switch (client_api) {
            .opengl => "OpenGL",
            .opengl_es => "OpenGL ES",
        };
        const shader_language: zui_gpu.ShaderLanguage = switch (client_api) {
            .opengl => .glsl,
            .opengl_es => .glsl_es,
        };
        /// Desktop OpenGL's `glDrawBuffers` refuses `GL_BACK` and takes
        /// `GL_BACK_LEFT`; OpenGL ES takes `GL_BACK` alone.
        const window_draw_buffer: [1]gl.Enum = .{switch (client_api) {
            .opengl => gl.BACK_LEFT,
            .opengl_es => gl.BACK,
        }};

        gpa: ?Allocator = null,
        device: enum { stopped, running, lost } = .stopped,
        context: ?egl.Context = null,
        functions: gl.Functions = undefined,
        capacities: zui_gpu.Capacities = .{},
        max_texture_side: u32 = 0,
        render_target_formats: zui_gpu.TextureFormats = .initFull(),
        /// Those sampled bilinearly; the rest, which the driver cannot filter,
        /// from the nearest texel, which a texel fetch reads alike.
        filtered_formats: zui_gpu.TextureFormats = .initFull(),
        adapter: []const u8 = "",
        textures: []?TextureObject = &.{},
        buffers: []?BufferObject = &.{},
        programs: []?Program = &.{},
        swapchains: []?SwapchainImage = &.{},
        /// The fence of each execute that may still run, oldest at
        /// `next_frame`.
        frames: []?gl.Sync = &.{},
        next_frame: usize = 0,
        /// What a stream's producer draws with on its own thread; null
        /// unless the start asked to share.
        producer_context: ?egl.SharedContext = null,
        fences: []?FenceState = &.{},
        /// For each fence, the value each of `frames` signals, or 0.
        signalled_by_frame: []u64 = &.{},
        staged_bytes: u32 = 0,
        vertex_array: gl.Uint = 0,
        bound: Bound = .{},
        /// Why the last call that failed did, in the driver's words where it
        /// gave any: a shader's compile or link log among them.
        message: Message = .{},

        const TextureObject = struct {
            description: zui_gpu.TextureDescription,
            name: gl.Uint,
            /// Draws into the texture and reads it back; 0 for a texture only
            /// sampled.
            framebuffer: gl.Uint,
        };

        const FenceState = struct { completed: u64 = 0 };

        const BufferObject = struct {
            description: zui_gpu.BufferDescription,
            name: gl.Uint,
        };

        const Program = struct {
            name: gl.Uint,
            blend: zui_gpu.Blend,
            stride: u32,
            attributes: ?*const InstanceAttributes,
        };

        const SwapchainImage = struct {
            description: zui_gpu.SwapchainDescription,
            image: union(enum) {
                texture: TextureObject,
                window: egl.WindowSurface,
            },
            presented: u32 = 0,
        };

        /// What a pass draws into: a texture's framebuffer, or a window's
        /// default framebuffer, 0, whose rows count up from the bottom.
        const RenderTarget = struct {
            framebuffer: gl.Uint,
            size: [2]u32,
            /// 0 for a window, which no draw samples.
            texture_name: gl.Uint,
            window: ?*const egl.WindowSurface,
        };

        /// What the context holds bound, so a draw changes only what differs.
        const Bound = struct {
            program: gl.Uint = 0,
            blend: ?zui_gpu.Blend = null,
            scissor_enabled: bool = false,
            textures: [zui_gpu.max_texture_bindings]gl.Uint = @splat(0),
            instances: ?InstanceBinding = null,
            attributes_enabled: bool = false,
        };

        const InstanceBinding = struct { buffer: gl.Uint, offset: u32, stride: u32, attributes: *const InstanceAttributes };

        pub fn zuiStart(self: *Self, gpa: Allocator, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
            const capacities = options.capacities;
            self.* = .{ .gpa = gpa, .capacities = capacities };
            errdefer self.release();
            self.context = try egl.Context.create(&self.message, client_api, options.validation, nativeDisplayOf(options.surface));
            self.functions = switch (gl.Functions.load(&self.context.?)) {
                .loaded => |functions| functions,
                .missing => |name| {
                    self.message.set("the driver has no {s}", .{name});
                    return error.FeatureMissing;
                },
            };
            try self.expectVersion();
            if (client_api == .opengl_es) self.findFormatsOfExtensions();
            self.textures = try reserveTable(TextureObject, gpa, capacities.textures);
            self.buffers = try reserveTable(BufferObject, gpa, capacities.buffers);
            self.programs = try reserveTable(Program, gpa, capacities.pipelines);
            self.swapchains = try reserveTable(SwapchainImage, gpa, capacities.swapchains);
            self.frames = try reserveTable(gl.Sync, gpa, @max(1, capacities.frames_in_flight));
            if (options.sharing.contains(.within_device)) {
                self.fences = try reserveTable(FenceState, gpa, capacities.fences);
                self.signalled_by_frame = try gpa.alloc(u64, self.fences.len * self.frames.len);
                @memset(self.signalled_by_frame, 0);
                self.producer_context = self.context.?.createShared();
            }

            const f = &self.functions;
            f.glGenVertexArrays(1, @ptrCast(&self.vertex_array));
            f.glBindVertexArray(self.vertex_array);
            for (0..color_attributes.len) |location| f.glVertexAttribDivisor(@intCast(location), 1);
            f.glPixelStorei(gl.UNPACK_ALIGNMENT, 1);
            f.glPixelStorei(gl.PACK_ALIGNMENT, 1);
            f.glDisable(gl.DITHER);
            f.glEnable(gl.BLEND);
            switch (self.takeError()) {
                gl.NO_ERROR => {},
                gl.OUT_OF_MEMORY => return error.OutOfMemory,
                else => |code| {
                    self.message.set("setting up the context raised {s}", .{gl.errorName(code)});
                    return error.DeviceLost;
                },
            }
            self.device = .running;
        }

        fn expectVersion(self: *Self) zui_gpu.StartError!void {
            const f = &self.functions;
            var major: gl.Int = 0;
            var minor: gl.Int = 0;
            f.glGetIntegerv(gl.MAJOR_VERSION, &major);
            f.glGetIntegerv(gl.MINOR_VERSION, &minor);
            const least_minor = switch (client_api) {
                .opengl => 3,
                .opengl_es => 0,
            };
            if (major < 3 or (major == 3 and minor < least_minor)) {
                self.message.set("the context is " ++ api_name ++ " {d}.{d}, not 3.{d}", .{ major, minor, least_minor });
                return error.FeatureMissing;
            }
            var uniform_offset_alignment: gl.Int = 0;
            f.glGetIntegerv(gl.UNIFORM_BUFFER_OFFSET_ALIGNMENT, &uniform_offset_alignment);
            if (uniform_offset_alignment <= 0 or @rem(zui_gpu.uniform_alignment, uniform_offset_alignment) != 0) {
                self.message.set("uniform blocks are bound at multiples of {d} bytes, which {d} is not", .{ uniform_offset_alignment, zui_gpu.uniform_alignment });
                return error.FeatureMissing;
            }
            var max_uniform_block_size: gl.Int = 0;
            f.glGetIntegerv(gl.MAX_UNIFORM_BLOCK_SIZE, &max_uniform_block_size);
            if (max_uniform_block_size < zui_gpu.max_uniform_range) {
                self.message.set("a uniform block holds {d} bytes, fewer than {d}", .{ max_uniform_block_size, zui_gpu.max_uniform_range });
                return error.FeatureMissing;
            }
            var max_texture_size: gl.Int = 0;
            f.glGetIntegerv(gl.MAX_TEXTURE_SIZE, &max_texture_size);
            if (max_texture_size < 2048) {
                self.message.set("textures are at most {d} texels on a side, fewer than 2048", .{max_texture_size});
                return error.FeatureMissing;
            }
            self.max_texture_side = @intCast(max_texture_size);
            self.adapter = std.mem.span(f.glGetString(gl.RENDERER) orelse "");
        }

        /// OpenGL ES 3.0 draws into no float texture, and filters no 32-bit
        /// float one, without an extension.
        fn findFormatsOfExtensions(self: *Self) void {
            const f = &self.functions;
            var extension_count: gl.Int = 0;
            f.glGetIntegerv(gl.NUM_EXTENSIONS, &extension_count);
            var color_buffer_float = false;
            var color_buffer_half_float = false;
            var float_blend = false;
            var float_linear = false;
            for (0..@intCast(@max(extension_count, 0))) |index| {
                const name = std.mem.span(f.glGetStringi(gl.EXTENSIONS, @intCast(index)) orelse continue);
                if (std.mem.eql(u8, name, "GL_EXT_color_buffer_float")) color_buffer_float = true;
                if (std.mem.eql(u8, name, "GL_EXT_color_buffer_half_float")) color_buffer_half_float = true;
                if (std.mem.eql(u8, name, "GL_EXT_float_blend")) float_blend = true;
                if (std.mem.eql(u8, name, "GL_OES_texture_float_linear")) float_linear = true;
            }
            self.render_target_formats = .initMany(&.{ .rgba8_unorm, .rg8_unorm });
            if (color_buffer_float or color_buffer_half_float) self.render_target_formats.insert(.rgba16_float);
            if (color_buffer_float and float_blend) self.render_target_formats.insert(.rgba32_float);
            if (!float_linear) self.filtered_formats.remove(.rgba32_float);
        }

        fn reserveTable(comptime Entry: type, gpa: Allocator, capacity: u32) Allocator.Error![]?Entry {
            const table = try gpa.alloc(?Entry, capacity);
            @memset(table, null);
            return table;
        }

        pub fn zuiStop(self: *Self) void {
            self.release();
        }

        /// Frees everything and leaves the backend stopped, its message kept,
        /// so a start that failed says why and a second release does nothing.
        fn release(self: *Self) void {
            defer {
                const message = self.message;
                self.* = .{ .message = message };
            }
            const gpa = self.gpa orelse return;
            if (self.context) |*context| {
                if (self.device != .lost and context.makeCurrent()) self.deleteObjects();
                if (self.producer_context) |shared| context.destroyShared(shared);
                for (self.swapchains) |*held| if (held.*) |*swapchain| switch (swapchain.image) {
                    .texture => {},
                    .window => |*window| context.destroyWindowSurface(window),
                };
                context.destroy();
                self.context = null;
            }
            gpa.free(self.textures);
            gpa.free(self.buffers);
            gpa.free(self.programs);
            gpa.free(self.swapchains);
            gpa.free(self.frames);
            gpa.free(self.fences);
            gpa.free(self.signalled_by_frame);
        }

        fn deleteObjects(self: *Self) void {
            const f = &self.functions;
            for (self.frames) |frame| if (frame) |sync| f.glDeleteSync(sync);
            for (self.textures) |held| if (held) |texture| self.deleteTexture(texture);
            for (self.swapchains) |*held| if (held.*) |*swapchain| self.deleteSwapchainImage(swapchain);
            for (self.buffers) |held| if (held) |buffer| f.glDeleteBuffers(1, @ptrCast(&buffer.name));
            for (self.programs) |held| if (held) |program| f.glDeleteProgram(program.name);
            if (self.vertex_array != 0) f.glDeleteVertexArrays(1, @ptrCast(&self.vertex_array));
        }

        /// Why the last call that failed did: start's reason, or a pipeline's
        /// compile or link log. Valid until the next call.
        pub fn failureMessage(self: *const Self) []const u8 {
            return self.message.text();
        }

        /// Where the context was made: on the display of the window
        /// `StartOptions.surface` named, or else on an EGL device, Mesa's
        /// surfaceless platform or the default display.
        pub fn platform(self: *const Self) egl.Platform {
            return self.context.?.platform;
        }

        pub fn zuiCapabilities(self: *const Self) zui_gpu.Capabilities {
            std.debug.assert(self.device != .stopped);
            return .{
                .api = zui_api,
                .adapter = self.adapter,
                .max_texture_side = self.max_texture_side,
                .sampled_formats = .initFull(),
                .render_target_formats = self.render_target_formats,
                .output_formats = if (self.render_target_formats.contains(.rgba16_float)) .initFull() else .initOne(.sdr),
                .read_back = true,
                .sharing = if (self.producer_context != null) .initOne(.within_device) else .initEmpty(),
            };
        }

        pub fn zuiCreateFence(self: *Self, fence: zui_gpu.Fence) zui_gpu.ResourceError!void {
            try self.expectRunning();
            if (self.producer_context == null) return error.Unsupported;
            const slot = self.fenceSlot(fence);
            if (slot.* != null) violation("fence {d} is made twice", .{@intFromEnum(fence)});
            slot.* = .{};
            @memset(self.signalledBy(fence), 0);
        }

        pub fn zuiDestroyFence(self: *Self, fence: zui_gpu.Fence) void {
            self.fenceSlot(fence).* = null;
        }

        pub fn zuiFenceCompleted(self: *Self, fence: zui_gpu.Fence) u64 {
            if (self.fenceSlot(fence).* == null) violation("fence {d} was not made", .{@intFromEnum(fence)});
            self.expectRunning() catch return self.fenceSlot(fence).*.?.completed;
            for (0..self.frames.len) |age| {
                const frame = (self.next_frame + age) % self.frames.len;
                const sync = self.frames[frame] orelse continue;
                if (!hasPassed(self.functions.glClientWaitSync(sync, 0, 0))) break;
                self.functions.glDeleteSync(sync);
                self.completeFrame(frame);
            }
            return self.fenceSlot(fence).*.?.completed;
        }

        /// The context is current on no thread until one producer's thread
        /// makes it so, with the EGL API of the backend bound.
        pub fn zuiNativeDevice(self: *Self) zui_gpu.NativeDevice {
            const context = &self.context.?;
            const shared = self.producer_context.?;
            return .{ .egl = .{
                .get_proc_address = @intFromPtr(context.egl.eglGetProcAddress),
                .display = @intFromPtr(context.display),
                .config = if (context.config) |config| @intFromPtr(config) else 0,
                .context = @intFromPtr(shared.context),
                .surface = if (shared.pbuffer) |pbuffer| @intFromPtr(pbuffer) else 0,
            } };
        }

        pub fn zuiNativeTexture(self: *Self, texture: Texture) zui_gpu.NativeTexture {
            return .{ .texture = self.textureAt(texture).name };
        }

        /// Always 0: a producer makes a sync object for each frame instead.
        pub fn zuiNativeFence(_: *Self, _: zui_gpu.Fence) u64 {
            return 0;
        }

        /// A producer that hands over no sync object waited for its drawing
        /// itself.
        pub fn zuiProducerFinished(self: *Self, _: zui_gpu.FenceValue, producer_fence: u64) bool {
            if (producer_fence == 0) return true;
            self.expectRunning() catch return false;
            const sync: gl.Sync = @ptrFromInt(@as(usize, @intCast(producer_fence)));
            const passed = hasPassed(self.functions.glClientWaitSync(sync, 0, 0));
            if (passed) self.functions.glDeleteSync(sync);
            _ = self.takeError();
            return passed;
        }

        fn hasPassed(wait_result: gl.Enum) bool {
            return wait_result == gl.ALREADY_SIGNALED or wait_result == gl.CONDITION_SATISFIED;
        }

        fn fenceSlot(self: *const Self, fence: zui_gpu.Fence) *?FenceState {
            const index = @intFromEnum(fence);
            if (index >= self.fences.len) violation("fence {d} is past its capacity of {d}", .{ index, self.fences.len });
            return &self.fences[index];
        }

        fn signalledBy(self: *const Self, fence: zui_gpu.Fence) []u64 {
            return self.signalled_by_frame[@intFromEnum(fence) * self.frames.len ..][0..self.frames.len];
        }

        fn completeFrame(self: *Self, frame: usize) void {
            self.frames[frame] = null;
            for (self.fences, 0..) |*slot, index| {
                const signalled = &self.signalledBy(@enumFromInt(index))[frame];
                if (slot.*) |*fence| fence.completed = @max(fence.completed, signalled.*);
                signalled.* = 0;
            }
        }

        pub fn zuiCreatePipeline(self: *Self, pipeline: Pipeline, description: *const zui_gpu.PipelineDescription) zui_gpu.PipelineError!void {
            try self.expectRunning();
            const slot = &self.programs[@intFromEnum(pipeline)];
            if (slot.* != null) violation("pipeline {d} is made twice", .{@intFromEnum(pipeline)});
            const code = description.codeFor(shader_language) orelse return error.ShaderMissing;
            const attributes: ?*const InstanceAttributes = switch (description.instance_stride) {
                0 => null,
                pipelines.instanceStride(.color) => &color_attributes,
                pipelines.instanceStride(.extended_color) => &extended_color_attributes,
                else => {
                    self.message.set("{s}: instances of {d} bytes are no primitive's", .{ description.name, description.instance_stride });
                    return error.PipelineRejected;
                },
            };
            const f = &self.functions;
            const vertex = try self.compile(description.name, gl.VERTEX_SHADER, code.vertex.code);
            defer f.glDeleteShader(vertex);
            const fragment = try self.compile(description.name, gl.FRAGMENT_SHADER, code.fragment.code);
            defer f.glDeleteShader(fragment);
            const program = f.glCreateProgram();
            errdefer f.glDeleteProgram(program);
            f.glAttachShader(program, vertex);
            f.glAttachShader(program, fragment);
            f.glLinkProgram(program);
            f.glDetachShader(program, vertex);
            f.glDetachShader(program, fragment);
            var linked: gl.Int = 0;
            f.glGetProgramiv(program, gl.LINK_STATUS, &linked);
            if (linked == 0) {
                self.message.set("{s}: its stages do not link:\n", .{description.name});
                var written: gl.Sizei = 0;
                f.glGetProgramInfoLog(program, @intCast(self.message.unused().len), &written, self.message.unused().ptr);
                self.message.commit(@intCast(written));
                return error.PipelineRejected;
            }
            f.glUseProgram(program);
            self.bound.program = program;
            inline for (pipelines.opengl_names.textures, 0..) |name, unit| {
                const location = f.glGetUniformLocation(program, comptime std.fmt.comptimePrint("{s}", .{name}));
                if (location >= 0) f.glUniform1i(location, unit);
            }
            inline for (pipelines.opengl_names.uniform_blocks, 0..) |name, binding| {
                const block = f.glGetUniformBlockIndex(program, comptime std.fmt.comptimePrint("{s}", .{name}));
                if (block != gl.INVALID_INDEX) f.glUniformBlockBinding(program, block, binding);
            }
            switch (self.takeError()) {
                gl.NO_ERROR => {},
                gl.OUT_OF_MEMORY => return error.OutOfMemory,
                else => |code_raised| {
                    self.message.set("{s}: binding its textures and uniforms raised {s}", .{ description.name, gl.errorName(code_raised) });
                    return error.PipelineRejected;
                },
            }
            slot.* = .{ .name = program, .blend = description.blend, .stride = description.instance_stride, .attributes = attributes };
        }

        fn compile(self: *Self, pipeline_name: []const u8, shader_kind: gl.Enum, source: []const u8) zui_gpu.PipelineError!gl.Uint {
            const f = &self.functions;
            const shader = f.glCreateShader(shader_kind);
            if (shader == 0) return self.lostOr(error.PipelineRejected);
            errdefer f.glDeleteShader(shader);
            const sources = [_][*]const u8{source.ptr};
            const lengths = [_]gl.Int{@intCast(source.len)};
            f.glShaderSource(shader, 1, &sources, &lengths);
            f.glCompileShader(shader);
            var compiled: gl.Int = 0;
            f.glGetShaderiv(shader, gl.COMPILE_STATUS, &compiled);
            if (compiled == 0) {
                self.message.set("{s}: its {s} stage does not compile:\n", .{ pipeline_name, if (shader_kind == gl.VERTEX_SHADER) "vertex" else "fragment" });
                var written: gl.Sizei = 0;
                f.glGetShaderInfoLog(shader, @intCast(self.message.unused().len), &written, self.message.unused().ptr);
                self.message.commit(@intCast(written));
                return error.PipelineRejected;
            }
            return shader;
        }

        pub fn zuiCreateTexture(self: *Self, texture: Texture, description: zui_gpu.TextureDescription) zui_gpu.ResourceError!void {
            try self.expectRunning();
            const slot = self.textureSlot(texture);
            if (slot.* != null) violation("texture {d} is made twice", .{@intFromEnum(texture)});
            if (!self.zuiCapabilities().allows(description)) return error.Unsupported;
            slot.* = try self.makeTexture(description);
        }

        fn makeTexture(self: *Self, description: zui_gpu.TextureDescription) zui_gpu.ResourceError!TextureObject {
            const f = &self.functions;
            var made: TextureObject = .{ .description = description, .name = 0, .framebuffer = 0 };
            f.glGenTextures(1, @ptrCast(&made.name));
            errdefer self.deleteTexture(made);
            self.bindForSetup(made.name);
            const filter: gl.Int = if (self.filtered_formats.contains(description.format)) gl.LINEAR else gl.NEAREST;
            f.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter);
            f.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter);
            f.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
            f.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
            f.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_BASE_LEVEL, 0);
            f.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAX_LEVEL, 0);
            try self.specifyTexels(&made);
            if (description.uses.contains(.render_target) or description.uses.contains(.read_back)) {
                f.glGenFramebuffers(1, @ptrCast(&made.framebuffer));
                f.glBindFramebuffer(gl.FRAMEBUFFER, made.framebuffer);
                f.glFramebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, made.name, 0);
                const status = f.glCheckFramebufferStatus(gl.FRAMEBUFFER);
                f.glBindFramebuffer(gl.FRAMEBUFFER, 0);
                if (status != gl.FRAMEBUFFER_COMPLETE) {
                    self.message.set("a {t} texture of {d} × {d} cannot be drawn into or read (framebuffer status 0x{x})", .{ description.format, description.size[0], description.size[1], status });
                    return error.Unsupported;
                }
            }
            try self.expectNoResourceError();
            return made;
        }

        /// Storage for `texture`'s size and format, its texels undefined.
        fn specifyTexels(self: *Self, texture: *const TextureObject) zui_gpu.ResourceError!void {
            const description = texture.description;
            const layout = TexelLayout.of(description.format);
            self.bindForSetup(texture.name);
            self.functions.glTexImage2D(gl.TEXTURE_2D, 0, layout.internal_format, @intCast(description.size[0]), @intCast(description.size[1]), 0, layout.format, layout.kind, null);
            try self.expectNoResourceError();
        }

        fn expectNoResourceError(self: *Self) zui_gpu.ResourceError!void {
            switch (self.takeError()) {
                gl.NO_ERROR => {},
                gl.OUT_OF_MEMORY => return error.OutOfMemory,
                else => |code| return self.lose(code),
            }
        }

        pub fn zuiWriteTexture(self: *Self, texture: Texture, region: PixelRegion, texels: []const u8) zui_gpu.WriteError!void {
            try self.expectRunning();
            const held = self.textureAt(texture);
            expectRegion(held.description, region, texels.len);
            try self.countStaged(texels.len);
            const layout = TexelLayout.of(held.description.format);
            self.bindForSetup(held.name);
            self.functions.glTexSubImage2D(gl.TEXTURE_2D, 0, @intCast(region.x), @intCast(region.y), @intCast(region.width), @intCast(region.height), layout.format, layout.kind, texels.ptr);
            try self.expectNoErrorOrLose();
        }

        pub fn zuiDestroyTexture(self: *Self, texture: Texture) void {
            if (self.device == .lost) return;
            self.deleteTexture(self.textureAt(texture).*);
            self.textures[@intFromEnum(texture)] = null;
        }

        /// Unbinds it from every unit first, so a texture made later with the
        /// same name is not taken as bound.
        fn deleteTexture(self: *Self, texture: TextureObject) void {
            const f = &self.functions;
            for (&self.bound.textures) |*bound| {
                if (bound.* == texture.name) bound.* = 0;
            }
            if (texture.framebuffer != 0) f.glDeleteFramebuffers(1, @ptrCast(&texture.framebuffer));
            if (texture.name != 0) f.glDeleteTextures(1, @ptrCast(&texture.name));
        }

        pub fn zuiCreateBuffer(self: *Self, buffer: Buffer, description: zui_gpu.BufferDescription) zui_gpu.ResourceError!void {
            try self.expectRunning();
            const slot = &self.buffers[@intFromEnum(buffer)];
            if (slot.* != null) violation("buffer {d} is made twice", .{@intFromEnum(buffer)});
            if (description.size == 0) return error.Unsupported;
            const f = &self.functions;
            var name: gl.Uint = 0;
            f.glGenBuffers(1, @ptrCast(&name));
            errdefer f.glDeleteBuffers(1, @ptrCast(&name));
            const target = bufferTarget(description.use);
            f.glBindBuffer(target, name);
            f.glBufferData(target, description.size, null, gl.DYNAMIC_DRAW);
            try self.expectNoResourceError();
            slot.* = .{ .description = description, .name = name };
        }

        pub fn zuiWriteBuffer(self: *Self, buffer: Buffer, offset: u32, bytes: []const u8) zui_gpu.WriteError!void {
            try self.expectRunning();
            const held = self.bufferAt(buffer);
            const size = held.description.size;
            if (offset > size or bytes.len > size - offset) violation("a write of {d} bytes at {d} into buffer {d} of {d}", .{ bytes.len, offset, @intFromEnum(buffer), size });
            try self.countStaged(bytes.len);
            const target = bufferTarget(held.description.use);
            self.functions.glBindBuffer(target, held.name);
            self.functions.glBufferSubData(target, offset, @intCast(bytes.len), bytes.ptr);
            try self.expectNoErrorOrLose();
        }

        pub fn zuiDestroyBuffer(self: *Self, buffer: Buffer) void {
            if (self.device == .lost) return;
            const held = self.bufferAt(buffer);
            if (self.bound.instances) |instances| if (instances.buffer == held.name) {
                self.bound.instances = null;
            };
            self.functions.glDeleteBuffers(1, @ptrCast(&held.name));
            self.buffers[@intFromEnum(buffer)] = null;
        }

        /// A window's swapchain is refused, `failureMessage()` saying why,
        /// unless the backend started on that window's display, and in any
        /// format but `sdr`.
        pub fn zuiCreateSwapchain(self: *Self, swapchain: Swapchain, surface: zui.Surface, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {
            try self.expectRunning();
            if (!zui_surfaces.contains(surface.kind())) {
                self.message.set("a {t} surface is not one " ++ api_name ++ " presents to", .{surface.kind()});
                return error.SurfaceUnsupported;
            }
            const slot = &self.swapchains[@intFromEnum(swapchain)];
            if (slot.* != null) violation("swapchain {d} is made twice", .{@intFromEnum(swapchain)});
            const native_window: egl.NativeWindow = if (eglWindowOf(surface)) |window| window else {
                const image = self.makeTexture(swapchainTexture(description)) catch |err| return switch (err) {
                    error.Unsupported => error.SurfaceUnsupported,
                    error.OutOfMemory => error.OutOfMemory,
                    error.DeviceLost => error.DeviceLost,
                };
                slot.* = .{ .description = description, .image = .{ .texture = image } };
                return;
            };
            if (description.format != .sdr) {
                self.message.set("a window's swapchain is sdr, not {t}", .{description.format});
                return error.SurfaceUnsupported;
            }
            const window = try self.context.?.createWindowSurface(&self.message, native_window, description.size, description.transparent);
            slot.* = .{ .description = description, .image = .{ .window = window } };
        }

        pub fn zuiResizeSwapchain(self: *Self, swapchain: Swapchain, size: [2]u32) zui_gpu.SwapchainError!void {
            try self.expectRunning();
            const held = self.swapchainAt(swapchain);
            held.description.size = size;
            switch (held.image) {
                .window => |*window| self.context.?.resizeWindowSurface(window, size),
                .texture => |*texture| {
                    texture.description = swapchainTexture(held.description);
                    self.specifyTexels(texture) catch |err| return switch (err) {
                        error.Unsupported => error.SurfaceUnsupported,
                        error.OutOfMemory => error.OutOfMemory,
                        error.DeviceLost => error.DeviceLost,
                    };
                },
            }
        }

        fn swapchainTexture(description: zui_gpu.SwapchainDescription) zui_gpu.TextureDescription {
            const format: zui_gpu.TextureFormat = switch (description.format) {
                .sdr => .rgba8_unorm,
                .scrgb_fp16 => .rgba16_float,
            };
            return .{ .size = description.size, .format = format, .uses = .initMany(&.{ .render_target, .read_back }) };
        }

        pub fn zuiDestroySwapchain(self: *Self, swapchain: Swapchain) void {
            const held = self.swapchainAt(swapchain);
            switch (held.image) {
                .texture => |texture| if (self.device != .lost) self.deleteTexture(texture),
                .window => |*window| self.context.?.destroyWindowSurface(window),
            }
            self.swapchains[@intFromEnum(swapchain)] = null;
        }

        /// A window's surface is left for `release`, which destroys it after
        /// the GL objects.
        fn deleteSwapchainImage(self: *Self, swapchain: *const SwapchainImage) void {
            switch (swapchain.image) {
                .texture => |texture| self.deleteTexture(texture),
                .window => {},
            }
        }

        /// A window's swapchain swaps its surface's buffers; an `offscreen`
        /// one's image is drawn as soon as its execute runs, so presenting it
        /// only counts it.
        pub fn zuiPresent(self: *Self, swapchain: Swapchain) zui_gpu.PresentError!void {
            try self.expectRunning();
            const held = self.swapchainAt(swapchain);
            switch (held.image) {
                .texture => {},
                .window => |*window| self.context.?.swap(&self.message, window) catch |err| {
                    if (err == error.DeviceLost) self.device = .lost;
                    return err;
                },
            }
            held.presented += 1;
        }

        pub fn presentedCount(self: *const Self, swapchain: Swapchain) u32 {
            return self.swapchainAt(swapchain).presented;
        }

        /// What was last drawn into `swapchain`'s image, as `zuiReadTexture`
        /// reads a texture, rows from the top: for a window, its back buffer,
        /// read before it is presented.
        pub fn readSwapchain(self: *Self, swapchain: Swapchain, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
            try self.expectRunning();
            const held = self.swapchainAt(swapchain);
            switch (held.image) {
                .texture => |*texture| try self.readTexels(texture, region, into),
                .window => |*window| try self.readWindow(window, held.description.size, region, into),
            }
        }

        fn readWindow(self: *Self, window: *const egl.WindowSurface, size: [2]u32, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
            const format: zui_gpu.TextureFormat = .rgba8_unorm;
            expectRegion(.{ .size = size, .format = format }, region, into.len);
            try self.makeCurrentOn(window);
            const f = &self.functions;
            const layout = TexelLayout.of(format);
            f.glBindFramebuffer(gl.READ_FRAMEBUFFER, 0);
            f.glReadBuffer(gl.BACK);
            const y_from_bottom = size[1] - region.y - region.height;
            f.glReadPixels(@intCast(region.x), @intCast(y_from_bottom), @intCast(region.width), @intCast(region.height), layout.format, layout.kind, into.ptr);
            try self.expectNoErrorOrLose();
            const row_bytes = region.width * format.bytesPerTexel();
            for (0..region.height / 2) |row| {
                const top = into[row * row_bytes ..][0..row_bytes];
                const bottom = into[(region.height - 1 - row) * row_bytes ..][0..row_bytes];
                for (top, bottom) |*upper, *lower| std.mem.swap(u8, upper, lower);
            }
        }

        fn makeCurrentOn(self: *Self, window: *const egl.WindowSurface) error{DeviceLost}!void {
            if (self.context.?.makeCurrentOn(window)) return;
            self.message.set("its context could not be made current on a window's surface", .{});
            self.device = .lost;
            return error.DeviceLost;
        }

        pub fn zuiReadTexture(self: *Self, texture: Texture, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
            try self.expectRunning();
            const held = self.textureAt(texture);
            if (!held.description.uses.contains(.read_back)) violation("texture {d} is read back without .read_back", .{@intFromEnum(texture)});
            try self.readTexels(held, region, into);
        }

        fn readTexels(self: *Self, texture: *const TextureObject, region: PixelRegion, into: []u8) zui_gpu.ReadError!void {
            expectRegion(texture.description, region, into.len);
            const f = &self.functions;
            const format = texture.description.format;
            const layout = TexelLayout.of(format);
            f.glBindFramebuffer(gl.READ_FRAMEBUFFER, texture.framebuffer);
            f.glReadBuffer(gl.COLOR_ATTACHMENT0);
            if (self.readsAsStored(layout)) {
                f.glReadPixels(@intCast(region.x), @intCast(region.y), @intCast(region.width), @intCast(region.height), layout.format, layout.kind, into.ptr);
            } else {
                self.readWidened(format, region, into);
            }
            f.glBindFramebuffer(gl.READ_FRAMEBUFFER, 0);
            try self.expectNoErrorOrLose();
        }

        /// OpenGL ES reads a framebuffer as RGBA in unsigned bytes, or in
        /// floats where it holds floats, and in one other pair its driver
        /// chooses.
        fn readsAsStored(self: *Self, layout: TexelLayout) bool {
            if (client_api == .opengl or layout.format == gl.RGBA and (layout.kind == gl.UNSIGNED_BYTE or layout.kind == gl.FLOAT)) return true;
            var chosen_format: gl.Int = 0;
            var chosen_kind: gl.Int = 0;
            self.functions.glGetIntegerv(gl.IMPLEMENTATION_COLOR_READ_FORMAT, &chosen_format);
            self.functions.glGetIntegerv(gl.IMPLEMENTATION_COLOR_READ_TYPE, &chosen_kind);
            return chosen_format == layout.format and chosen_kind == layout.kind;
        }

        /// `region` of the bound read framebuffer read as RGBA a piece of a row
        /// at a time, each texel narrowed into `format`'s bytes.
        fn readWidened(self: *Self, format: zui_gpu.TextureFormat, region: PixelRegion, into: []u8) void {
            const f = &self.functions;
            const wide: struct { kind: gl.Enum, bytes: u32 } = switch (format) {
                .rg8_unorm => .{ .kind = gl.UNSIGNED_BYTE, .bytes = 4 },
                .rgba16_float => .{ .kind = gl.FLOAT, .bytes = 16 },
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
                    f.glReadPixels(@intCast(region.x + column), @intCast(region.y + row), @intCast(width), 1, gl.RGBA, wide.kind, &widened);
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

        pub fn zuiExecute(self: *Self, passes: []const zui_gpu.Pass) zui_gpu.ExecuteError!void {
            try self.expectRunning();
            if (passes.len > self.capacities.passes) violation("an execute of {d} passes, past its capacity of {d}", .{ passes.len, self.capacities.passes });
            var draw_count: usize = 0;
            for (passes) |*pass| draw_count += pass.draws.len;
            if (draw_count > self.capacities.draws) violation("an execute of {d} draws, past its capacity of {d}", .{ draw_count, self.capacities.draws });
            try self.waitForOldestFrame();
            const f = &self.functions;
            for (passes) |*pass| {
                for (pass.waits) |wait| if (self.fenceSlot(wait.fence).* == null) violation("a pass waits for fence {d}, which was not made", .{@intFromEnum(wait.fence)});
                for (pass.signals) |signal| {
                    if (self.fenceSlot(signal.fence).* == null) violation("a pass signals fence {d}, which was not made", .{@intFromEnum(signal.fence)});
                    self.signalledBy(signal.fence)[self.next_frame] = signal.value;
                }
                const target = self.targetOf(pass.target);
                if (target.window) |window| try self.makeCurrentOn(window);
                f.glBindFramebuffer(gl.DRAW_FRAMEBUFFER, target.framebuffer);
                // A context first made current with no surface draws into no buffer of its default framebuffer until told to.
                if (target.window != null) f.glDrawBuffers(1, &window_draw_buffer);
                f.glViewport(0, 0, @intCast(target.size[0]), @intCast(target.size[1]));
                switch (pass.load) {
                    .keep => {},
                    .clear => |color| {
                        self.setScissorEnabled(false);
                        f.glClearColor(color[0], color[1], color[2], color[3]);
                        f.glClear(gl.COLOR_BUFFER_BIT);
                    },
                }
                for (pass.draws) |*draw| self.drawOne(draw, &target);
            }
            f.glBindFramebuffer(gl.DRAW_FRAMEBUFFER, 0);
            self.frames[self.next_frame] = f.glFenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
            self.next_frame = (self.next_frame + 1) % self.frames.len;
            f.glFlush();
            self.staged_bytes = 0;
            switch (self.takeError()) {
                gl.NO_ERROR => {},
                gl.OUT_OF_MEMORY => return error.OutOfMemory,
                else => |code| return self.lose(code),
            }
        }

        fn waitForOldestFrame(self: *Self) error{DeviceLost}!void {
            const oldest = self.frames[self.next_frame] orelse return;
            const result = self.functions.glClientWaitSync(oldest, gl.SYNC_FLUSH_COMMANDS_BIT, frame_wait_nanoseconds);
            self.functions.glDeleteSync(oldest);
            if (hasPassed(result)) return self.completeFrame(self.next_frame);
            self.frames[self.next_frame] = null;
            self.message.set("an execute did not finish within {d} s", .{frame_wait_nanoseconds / std.time.ns_per_s});
            self.device = .lost;
            return error.DeviceLost;
        }

        fn drawOne(self: *Self, draw: *const zui_gpu.Draw, target: *const RenderTarget) void {
            const f = &self.functions;
            const pipeline_index = @intFromEnum(draw.pipeline);
            if (pipeline_index >= self.programs.len) violation("pipeline {d} is past its capacity of {d}", .{ pipeline_index, self.programs.len });
            const program = self.programs[pipeline_index] orelse violation("pipeline {d} was not made", .{pipeline_index});
            if (self.bound.program != program.name) {
                f.glUseProgram(program.name);
                self.bound.program = program.name;
            }
            if (self.bound.blend != program.blend) {
                switch (program.blend) {
                    .premultiplied_over => f.glBlendFuncSeparate(gl.ONE, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE_MINUS_SRC_ALPHA),
                    .replace => f.glBlendFuncSeparate(gl.ZERO, gl.ONE_MINUS_SRC_ALPHA, gl.ZERO, gl.ONE_MINUS_SRC_ALPHA),
                }
                self.bound.blend = program.blend;
            }
            if (draw.scissor) |scissor| {
                if (!scissor.fitsIn(target.size)) violation("a scissor outside its target", .{});
                self.setScissorEnabled(true);
                const y = if (target.window != null) target.size[1] - scissor.y - scissor.height else scissor.y;
                f.glScissor(@intCast(scissor.x), @intCast(y), @intCast(scissor.width), @intCast(scissor.height));
            } else self.setScissorEnabled(false);
            for (draw.uniforms, 0..) |bound_range, binding| {
                const range = bound_range orelse continue;
                const held = self.expectRange(range, .uniforms);
                if (range.offset % zui_gpu.uniform_alignment != 0 or range.size > zui_gpu.max_uniform_range) violation("uniforms at {d}, {d} long", .{ range.offset, range.size });
                f.glBindBufferRange(gl.UNIFORM_BUFFER, @intCast(binding), held.name, range.offset, range.size);
            }
            for (draw.textures, 0..) |bound_texture, unit| {
                // What another context drew into a texture is seen only once it is bound again.
                var drawn_elsewhere = false;
                const name: gl.Uint = if (bound_texture) |texture| name: {
                    const held = self.textureAt(texture);
                    if (!held.description.uses.contains(.sampled)) violation("texture {d} is sampled without .sampled", .{@intFromEnum(texture)});
                    if (held.name == target.texture_name) violation("texture {d} is sampled by the pass that draws into it", .{@intFromEnum(texture)});
                    drawn_elsewhere = held.description.uses.contains(.drawn_into);
                    break :name held.name;
                } else 0;
                if (self.bound.textures[unit] == name and !drawn_elsewhere) continue;
                f.glActiveTexture(gl.TEXTURE0 + @as(gl.Enum, @intCast(unit)));
                f.glBindTexture(gl.TEXTURE_2D, name);
                self.bound.textures[unit] = name;
            }
            self.bindInstances(program, draw.instances);
            f.glDrawArraysInstanced(gl.TRIANGLE_STRIP, 0, @intCast(draw.vertex_count), @intCast(draw.instance_count));
        }

        fn bindInstances(self: *Self, program: Program, maybe_range: ?zui_gpu.BufferRange) void {
            const f = &self.functions;
            const attributes = program.attributes orelse {
                self.setAttributesEnabled(false);
                return;
            };
            const range = maybe_range orelse {
                self.setAttributesEnabled(false);
                return;
            };
            const held = self.expectRange(range, .instances);
            const binding: InstanceBinding = .{ .buffer = held.name, .offset = range.offset, .stride = program.stride, .attributes = attributes };
            self.setAttributesEnabled(true);
            if (self.bound.instances) |bound| if (bound.buffer == binding.buffer and bound.offset == binding.offset and bound.stride == binding.stride and bound.attributes == binding.attributes) return;
            f.glBindBuffer(gl.ARRAY_BUFFER, held.name);
            for (attributes) |attribute| {
                const offset: ?*const anyopaque = @ptrFromInt(range.offset + attribute.offset);
                const stride: gl.Sizei = @intCast(program.stride);
                switch (attribute.format) {
                    .uint8x4 => f.glVertexAttribIPointer(attribute.location, 4, gl.UNSIGNED_BYTE, stride, offset),
                    .uint16x2 => f.glVertexAttribIPointer(attribute.location, 2, gl.UNSIGNED_SHORT, stride, offset),
                    .uint16x4 => f.glVertexAttribIPointer(attribute.location, 4, gl.UNSIGNED_SHORT, stride, offset),
                    .unorm8x4 => f.glVertexAttribPointer(attribute.location, 4, gl.UNSIGNED_BYTE, 1, stride, offset),
                    .float16x4 => f.glVertexAttribPointer(attribute.location, 4, gl.HALF_FLOAT, 0, stride, offset),
                    .float32x4 => f.glVertexAttribPointer(attribute.location, 4, gl.FLOAT, 0, stride, offset),
                }
            }
            self.bound.instances = binding;
        }

        fn setAttributesEnabled(self: *Self, enabled: bool) void {
            if (self.bound.attributes_enabled == enabled) return;
            for (0..color_attributes.len) |location| {
                if (enabled) self.functions.glEnableVertexAttribArray(@intCast(location)) else self.functions.glDisableVertexAttribArray(@intCast(location));
            }
            self.bound.attributes_enabled = enabled;
        }

        fn setScissorEnabled(self: *Self, enabled: bool) void {
            if (self.bound.scissor_enabled == enabled) return;
            if (enabled) self.functions.glEnable(gl.SCISSOR_TEST) else self.functions.glDisable(gl.SCISSOR_TEST);
            self.bound.scissor_enabled = enabled;
        }

        /// Unit `setup_unit` made active and `name` bound to it.
        fn bindForSetup(self: *Self, name: gl.Uint) void {
            self.functions.glActiveTexture(gl.TEXTURE0 + setup_unit);
            self.functions.glBindTexture(gl.TEXTURE_2D, name);
        }

        fn expectRunning(self: *Self) error{DeviceLost}!void {
            switch (self.device) {
                .running => {},
                .lost => return error.DeviceLost,
                .stopped => violation("called before zuiStart", .{}),
            }
            if (!self.context.?.makeCurrent()) {
                self.message.set("its context could not be made current on this thread", .{});
                self.device = .lost;
                return error.DeviceLost;
            }
        }

        /// The first error GL raised since the last call, the rest cleared.
        fn takeError(self: *Self) gl.Enum {
            const first = self.functions.glGetError();
            if (first == gl.NO_ERROR) return first;
            var cleared: u8 = 0;
            while (self.functions.glGetError() != gl.NO_ERROR and cleared < 32) cleared += 1;
            return first;
        }

        fn expectNoErrorOrLose(self: *Self) error{DeviceLost}!void {
            const code = self.takeError();
            if (code != gl.NO_ERROR) return self.lose(code);
        }

        /// A lost context, or memory running out where the call has no other
        /// way to say so, after which GL's state is undefined, loses the
        /// device; any other error is a call this backend made wrongly.
        fn lose(self: *Self, code: gl.Enum) error{DeviceLost} {
            switch (code) {
                gl.CONTEXT_LOST, gl.OUT_OF_MEMORY => {
                    self.message.set("the driver raised {s}", .{gl.errorName(code)});
                    self.device = .lost;
                    return error.DeviceLost;
                },
                else => std.debug.panic(backend_name ++ ": the driver raised {s} (0x{x})", .{ gl.errorName(code), code }),
            }
        }

        fn lostOr(self: *Self, failure: zui_gpu.PipelineError) zui_gpu.PipelineError {
            const code = self.takeError();
            if (code == gl.NO_ERROR) return failure;
            return self.lose(code);
        }

        fn countStaged(self: *Self, byte_count: usize) error{StagingFull}!void {
            if (byte_count > self.capacities.staging_bytes - self.staged_bytes) return error.StagingFull;
            self.staged_bytes += @intCast(byte_count);
        }

        fn textureSlot(self: *const Self, texture: Texture) *?TextureObject {
            const index = @intFromEnum(texture);
            if (index >= self.textures.len) violation("texture {d} is past its capacity of {d}", .{ index, self.textures.len });
            return &self.textures[index];
        }

        fn textureAt(self: *const Self, texture: Texture) *TextureObject {
            if (self.textureSlot(texture).*) |*held| return held;
            violation("texture {d} was not made", .{@intFromEnum(texture)});
        }

        fn bufferAt(self: *const Self, buffer: Buffer) *BufferObject {
            const index = @intFromEnum(buffer);
            if (index >= self.buffers.len) violation("buffer {d} is past its capacity of {d}", .{ index, self.buffers.len });
            if (self.buffers[index]) |*held| return held;
            violation("buffer {d} was not made", .{index});
        }

        fn swapchainAt(self: *const Self, swapchain: Swapchain) *SwapchainImage {
            const index = @intFromEnum(swapchain);
            if (index >= self.swapchains.len) violation("swapchain {d} is past its capacity of {d}", .{ index, self.swapchains.len });
            if (self.swapchains[index]) |*held| return held;
            violation("swapchain {d} was not made", .{index});
        }

        fn targetOf(self: *const Self, target: zui_gpu.Target) RenderTarget {
            const texture = switch (target) {
                .swapchain => |swapchain| texture: {
                    const held = self.swapchainAt(swapchain);
                    switch (held.image) {
                        .texture => |*texture| break :texture texture,
                        .window => |*window| return .{ .framebuffer = 0, .size = held.description.size, .texture_name = 0, .window = window },
                    }
                },
                .texture => |texture| texture: {
                    const held = self.textureAt(texture);
                    if (!held.description.uses.contains(.render_target)) violation("texture {d} is drawn into without .render_target", .{@intFromEnum(texture)});
                    break :texture held;
                },
            };
            return .{ .framebuffer = texture.framebuffer, .size = texture.description.size, .texture_name = texture.name, .window = null };
        }

        fn expectRange(self: *const Self, range: zui_gpu.BufferRange, use: zui_gpu.BufferUse) *const BufferObject {
            const held = self.bufferAt(range.buffer);
            if (held.description.use != use) violation("buffer {d} holds {t}, not {t}", .{ @intFromEnum(range.buffer), held.description.use, use });
            const size = held.description.size;
            if (range.offset > size or range.size > size - range.offset) violation("a range past buffer {d}", .{@intFromEnum(range.buffer)});
            return held;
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
}

fn nativeDisplayOf(surface: ?zui.Surface) ?egl.NativeDisplay {
    const window = eglWindowOf(surface orelse return null) orelse return null;
    return window.display();
}

fn eglWindowOf(surface: zui.Surface) ?egl.NativeWindow {
    return switch (surface.nativeWindow() orelse return null) {
        .wayland => |wayland| .{ .wayland = .{ .display = wayland.display, .surface = wayland.surface } },
        .x11 => |x11| .{ .x11 = .{ .display = x11.display, .window = x11.window } },
        .win32, .cocoa, .web => null,
    };
}

/// How a format's texels are stored and passed to GL.
const TexelLayout = struct {
    internal_format: gl.Int,
    format: gl.Enum,
    kind: gl.Enum,

    fn of(format: zui_gpu.TextureFormat) TexelLayout {
        return switch (format) {
            .rgba8_unorm => .{ .internal_format = gl.RGBA8, .format = gl.RGBA, .kind = gl.UNSIGNED_BYTE },
            .rg8_unorm => .{ .internal_format = gl.RG8, .format = gl.RG, .kind = gl.UNSIGNED_BYTE },
            .rgba16_float => .{ .internal_format = gl.RGBA16F, .format = gl.RGBA, .kind = gl.HALF_FLOAT },
            .rgba32_float => .{ .internal_format = gl.RGBA32F, .format = gl.RGBA, .kind = gl.FLOAT },
        };
    }
};

fn bufferTarget(use: zui_gpu.BufferUse) gl.Enum {
    return switch (use) {
        .instances => gl.ARRAY_BUFFER,
        .uniforms => gl.UNIFORM_BUFFER,
    };
}
