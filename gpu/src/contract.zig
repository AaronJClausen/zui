const std = @import("std");
const zui = @import("zui");

/// The graphics API a backend drives.
pub const Api = enum { direct3d12, vulkan, metal, webgpu, opengl, opengl_es, webgl2, recording };

/// A texture, by its index below `Capacities.textures`, chosen by the
/// caller, so it names the same texture whichever backend started.
pub const Texture = enum(u32) { _ };
pub const Buffer = enum(u32) { _ };
/// A pipeline, by its place in the fixed list made at start.
pub const Pipeline = enum(u16) { _ };
pub const Swapchain = enum(u16) { _ };
pub const Fence = enum(u16) { _ };

/// What a backend reserves at `zuiStart`, and so the most it holds.
pub const Capacities = struct {
    textures: u32 = 1024,
    buffers: u32 = 64,
    pipelines: u16 = 64,
    swapchains: u16 = 8,
    fences: u16 = 16,
    /// In one `zuiExecute`.
    passes: u16 = 64,
    /// In one `zuiExecute`, across its passes.
    draws: u32 = 4096,
    /// Written by `zuiWriteTexture` and `zuiWriteBuffer` between two
    /// executes.
    staging_bytes: u32 = 16 << 20,
    /// Executes the GPU may still be running when another begins.
    frames_in_flight: u8 = 2,
};

pub const PowerPreference = enum { default, low_power, high_performance };

pub const StartOptions = struct {
    capacities: Capacities = .{},
    power: PowerPreference = .default,
    /// The API's validation layers, where it has them.
    validation: bool = false,
    /// The window presented to first, so an adapter that can present to
    /// it is chosen.
    surface: ?zui.Surface = null,
    /// Sharing to make; `Capabilities.sharing` says what the device gave.
    sharing: SharingKinds = .initEmpty(),
    /// A device the program made, to start on instead of making one. Its
    /// adapter is the program's choice, so `power` is ignored.
    adopt: ?zui.AdoptedDevice = null,
    /// For the queue the backend makes; `Capabilities.queue_priority` says
    /// what the system gave.
    queue_priority: QueuePriority = .high,
    /// The most device memory the backend may hold, on a backend that
    /// declares `zuiDeviceReport`.
    memory_budget_bytes: ?u64 = null,
};

pub const QueuePriority = zui.QueuePriority;

/// What a backend does as one tenant of a device among several.
pub const Tenancy = enum {
    /// Starts on a device the program made.
    adopt,
    timing,
    record_into,
    compute_streams,
};
pub const TenancyKinds = std.EnumSet(Tenancy);

/// What a backend reserves or bounds, by its field of `Capacities`.
pub const Capacity = enum { textures, buffers, pipelines, swapchains, fences, passes, draws, staging_bytes };

/// The images of a window's swapchain are the system's and not counted.
pub const MemoryReport = struct {
    /// Everything the backend allocated through the API, staging included.
    held_bytes: u64 = 0,
    /// What the system lets the process use of the adapter's own memory, at
    /// most a second old; null where the API does not say.
    system_budget_bytes: ?u64 = null,

    pub fn exceedsSystemBudget(memory: MemoryReport) bool {
        return if (memory.system_budget_bytes) |budget| memory.held_bytes > budget else false;
    }
};

/// What a backend says beside its errors; after a start that failed, why.
pub const DeviceReport = struct {
    /// What the adopted device lacks, by the API's name for it.
    missing: ?[]const u8 = null,
    /// What last did not fit `StartOptions.memory_budget_bytes`.
    over_budget: ?Capacity = null,
    memory: MemoryReport = .{},
};

pub const StartError = error{
    /// The system's library is not there or does not load.
    DriverMissing,
    NoSuitableAdapter,
    /// The device lacks something the contract needs.
    FeatureMissing,
    /// Past `StartOptions.memory_budget_bytes`, or the device's own memory.
    OutOfMemory,
    DeviceLost,
    /// The backend adopts no device of `StartOptions.adopt`'s API.
    CannotAdopt,
    /// The adopted device's queue cannot present to `StartOptions.surface`.
    CannotPresent,
};

pub const TextureFormat = enum {
    /// sRGB-encoded values, with no conversion by the GPU.
    rgba8_unorm,
    /// The glyph atlas.
    rg8_unorm,
    /// An HDR target.
    rgba16_float,
    /// Tables: clips and transforms.
    rgba32_float,

    pub fn bytesPerTexel(format: TextureFormat) u32 {
        return switch (format) {
            .rgba8_unorm => 4,
            .rg8_unorm => 2,
            .rgba16_float => 8,
            .rgba32_float => 16,
        };
    }
};
pub const TextureFormats = std.EnumSet(TextureFormat);

pub const TextureUse = enum {
    sampled,
    render_target,
    read_back,
    /// Drawn into by a content stream's producer with the API itself, on
    /// the `NativeDevice`, and by no pass; needs `.within_device`.
    drawn_into,
};
pub const TextureUses = std.EnumSet(TextureUse);

pub const TextureDescription = struct {
    size: [2]u32,
    format: TextureFormat,
    uses: TextureUses = .initOne(.sampled),

    pub fn byteCount(description: TextureDescription) usize {
        return @as(usize, description.size[0]) * description.size[1] * description.format.bytesPerTexel();
    }

    pub fn withSize(description: TextureDescription, size: [2]u32) TextureDescription {
        var resized = description;
        resized.size = size;
        return resized;
    }
};

/// Texels for a region are rows from the top, packed.
pub const PixelRegion = struct {
    x: u32 = 0,
    y: u32 = 0,
    width: u32,
    height: u32,

    pub fn whole(size: [2]u32) PixelRegion {
        return .{ .width = size[0], .height = size[1] };
    }

    pub fn fitsIn(region: PixelRegion, size: [2]u32) bool {
        return region.x <= size[0] and region.width <= size[0] - region.x and region.y <= size[1] and region.height <= size[1] - region.y;
    }

    pub fn byteCount(region: PixelRegion, format: TextureFormat) usize {
        return @as(usize, region.width) * region.height * format.bytesPerTexel();
    }
};

pub const BufferUse = enum { instances, uniforms };

pub const BufferDescription = struct {
    size: u32,
    use: BufferUse,
};

/// A range of uniforms starts at a multiple of `uniform_alignment` and is
/// at most `max_uniform_range` long.
pub const BufferRange = struct {
    buffer: Buffer,
    offset: u32 = 0,
    size: u32,
};

pub const uniform_alignment = 256;
pub const max_uniform_range = 16384;
/// Textures one draw binds, beside one sampler, bilinear and clamped to the
/// edge.
pub const max_texture_bindings = 16;
pub const max_uniform_bindings = 4;

pub const ShaderLanguage = enum { hlsl, spirv, msl, wgsl, glsl, glsl_es };

/// Source text, or bytecode where the language has it.
pub const ShaderStage = struct {
    code: []const u8,
    entry: []const u8 = "main",
};

pub const ShaderCode = struct {
    vertex: ShaderStage,
    fragment: ShaderStage,
};

/// A pipeline's code in each language; a backend reads its own.
pub const Shaders = struct {
    hlsl: ?ShaderCode = null,
    spirv: ?ShaderCode = null,
    msl: ?ShaderCode = null,
    wgsl: ?ShaderCode = null,
    glsl: ?ShaderCode = null,
    glsl_es: ?ShaderCode = null,
};

pub const Blend = enum {
    /// Source plus target times one minus the source's alpha, alpha
    /// included.
    premultiplied_over,
    /// Clears the target by the fragment's coverage, making a content
    /// stream's hole.
    replace,
};

/// Every pipeline binds the same: `max_texture_bindings` textures,
/// `max_uniform_bindings` ranges of uniforms and its instances, and no
/// vertex buffer. A pipeline draws only into a target of its
/// `target_format`. The description need live only through the call
/// that makes it.
pub const PipelineDescription = struct {
    name: []const u8,
    shaders: Shaders,
    target_format: TextureFormat,
    /// The bytes of one instance: a primitive's 64, or 72 with
    /// `zui.ExtendedColor`; 0 for a draw without instances.
    instance_stride: u32 = 0,
    blend: Blend = .premultiplied_over,

    pub fn codeFor(description: *const PipelineDescription, language: ShaderLanguage) ?ShaderCode {
        return switch (language) {
            inline else => |tag| @field(description.shaders, @tagName(tag)),
        };
    }

    pub fn hasAnyCode(description: *const PipelineDescription) bool {
        for (std.enums.values(ShaderLanguage)) |language| {
            if (description.codeFor(language) != null) return true;
        }
        return false;
    }
};

pub const PipelineError = error{
    /// No code in this backend's language.
    ShaderMissing,
    /// The driver refused it.
    PipelineRejected,
    OutOfMemory,
    DeviceLost,
};

/// A triangle strip of `vertex_count` vertices for each of
/// `instance_count` instances, made in the vertex shader from the vertex
/// and instance indices.
pub const Draw = struct {
    pipeline: Pipeline,
    vertex_count: u32 = 4,
    instance_count: u32 = 1,
    instances: ?BufferRange = null,
    uniforms: [max_uniform_bindings]?BufferRange = @splat(null),
    textures: [max_texture_bindings]?Texture = @splat(null),
    /// In the target's pixels; none draws to every pixel.
    scissor: ?PixelRegion = null,
};

/// A texture made with `.render_target`, or a swapchain's next image,
/// acquired by the first pass of an execute that targets it.
pub const Target = union(enum) {
    texture: Texture,
    swapchain: Swapchain,
};

pub const Load = union(enum) {
    keep,
    /// A premultiplied working color.
    clear: [4]f32,
};

pub const FenceValue = struct {
    fence: Fence,
    value: u64,
};

/// A texture drawn into by one pass and sampled by a later one is read as
/// it was left; a pass never samples its own target. A value waited for is
/// signalled by no pass of the same execute, and each value of a fence is
/// more than the last.
pub const Pass = struct {
    target: Target,
    load: Load = .keep,
    draws: []const Draw = &.{},
    /// Waited for before the pass runs, with `zui_sharing`.
    waits: []const FenceValue = &.{},
    /// Reached once the pass has run, at the latest when its execute has,
    /// with `zui_sharing`.
    signals: []const FenceValue = &.{},
};

pub const ExecuteError = error{ OutOfMemory, DeviceLost };

pub const SwapchainDescription = struct {
    size: [2]u32,
    /// `scrgb_fp16` holds linear scRGB.
    format: zui.OutputFormat = .sdr,
    /// Its alpha is kept, as the surface's compositor blends by it.
    transparent: bool = false,

    /// The size, format and transparency `surface` carries.
    pub fn of(surface: zui.Surface) SwapchainDescription {
        const transparent = if (surface.nativeWindow()) |window| window.transparent() else false;
        return .{ .size = surface.pixel_size, .format = surface.format, .transparent = transparent };
    }
};

pub const SwapchainError = error{ SurfaceUnsupported, OutOfMemory, SurfaceLost, DeviceLost };

pub const PresentError = error{
    /// The swapchain no longer matches its window, and is resized.
    OutOfDate,
    /// Its window is gone.
    SurfaceLost,
    DeviceLost,
};

pub const ResourceError = error{
    /// Past `Capabilities.max_texture_side`, or a format or use the device
    /// lacks.
    Unsupported,
    OutOfMemory,
    DeviceLost,
};

pub const WriteError = error{
    /// Past `Capacities.staging_bytes` since the last execute.
    StagingFull,
    DeviceLost,
};

pub const ReadError = error{
    /// The device cannot wait for the GPU, as WebGPU in a page cannot.
    Unsupported,
    DeviceLost,
};

pub const SharingKind = enum {
    /// Fences, and a producer on another thread drawing into a ring of
    /// textures on this device.
    within_device,
    /// Textures and fences exported to, and imported from, another
    /// process.
    across_processes,
};
pub const SharingKinds = std.EnumSet(SharingKind);

pub const Shareable = union(enum) {
    texture: SharedTexture,
    fence: Fence,
};

/// The device a content stream's producer draws on with the API itself, on
/// its own thread, its objects as integers: pointers or handles.
pub const NativeDevice = union(enum) {
    direct3d12: struct {
        /// An `ID3D12Device`.
        device: u64,
        /// An `ID3D12CommandQueue` of the direct kind, the producers' own.
        queue: u64,
    },
    vulkan: struct {
        /// The `PFN_vkGetInstanceProcAddr` zui calls through.
        get_instance_proc_addr: u64,
        instance: u64,
        physical_device: u64,
        device: u64,
        queue_family: u32,
        /// A `VkQueue`, which the producers take turns to submit to.
        queue: u64,
        /// Held around each submission where the family has one queue,
        /// which is then zui's too.
        queue_lock: ?QueueLock = null,
    },
    /// OpenGL and OpenGL ES.
    egl: struct {
        /// `eglGetProcAddress`.
        get_proc_address: u64,
        display: u64,
        /// An `EGLConfig`, or 0 for a context made with none.
        config: u64,
        /// An `EGLContext` in zui's share group, current on no thread. One
        /// thread uses it; a second producer's makes another that shares
        /// with it.
        context: u64,
        /// The `EGLSurface` to make it current on, or 0 for none.
        surface: u64,
    },
    recording,
};

pub const QueueLock = zui.QueueLock;

/// A texture as the API's object: an `ID3D12Resource`, a `VkImage` or an
/// OpenGL name.
pub const NativeTexture = struct { texture: u64 };

pub const SharedTexture = struct {
    texture: Texture,
    description: TextureDescription,
};

/// What one process hands another for a texture or a fence.
pub const SharedHandle = union(enum) {
    /// DXGI's shared handles and shared fences.
    windows_handle: usize,
    /// External memory: a dma-buf on Linux.
    dma_buf: DmaBuf,
    /// An external semaphore.
    sync_file: i32,
    io_surface: u32,
    mach_port: u32,
};

pub const DmaBuf = struct {
    file_descriptor: i32,
    modifier: u64 = 0,
    stride: u32 = 0,
    offset: u32 = 0,
};

pub const ShareError = error{ Unsupported, OutOfMemory, DeviceLost };

/// What a started device can do, the same until it stops.
pub const Capabilities = struct {
    api: Api,
    /// Valid while the backend is started.
    adapter: []const u8 = "",
    /// At least 2,048.
    max_texture_side: u32,
    sampled_formats: TextureFormats,
    render_target_formats: TextureFormats,
    output_formats: zui.OutputFormats = .initOne(.sdr),
    /// The corner shapes its drawing pipelines draw.
    corner_shapes: zui.CornerShapeSet = .initFull(),
    read_back: bool,
    /// What `StartOptions.sharing` asked for and the device gave.
    sharing: SharingKinds = .initEmpty(),
    /// The device runs every branch at every pixel, so narrow per-kind
    /// programs beat one program for every kind; WebGL 2 sets it.
    prefers_narrow_programs: bool = false,
    /// What the system gave the queue the backend made; `normal` on a queue
    /// the program made, whose priority zui cannot ask.
    queue_priority: QueuePriority = .normal,
    /// What `zuiStart` reserved, before any texture, buffer or swapchain; 0
    /// where the backend does not count it.
    device_memory_bytes: u64 = 0,

    /// Colors past SDR white and outside sRGB's gamut, drawn into a
    /// half-float target.
    pub fn extendedRange(capabilities: Capabilities) bool {
        return capabilities.render_target_formats.contains(.rgba16_float);
    }

    pub fn allows(capabilities: Capabilities, description: TextureDescription) bool {
        const side = capabilities.max_texture_side;
        if (description.size[0] == 0 or description.size[1] == 0 or description.size[0] > side or description.size[1] > side) return false;
        if (description.uses.contains(.sampled) and !capabilities.sampled_formats.contains(description.format)) return false;
        if (description.uses.contains(.render_target) and !capabilities.render_target_formats.contains(description.format)) return false;
        if (description.uses.contains(.drawn_into)) {
            if (!capabilities.sharing.contains(.within_device) or !capabilities.render_target_formats.contains(description.format)) return false;
        }
        return !description.uses.contains(.read_back) or capabilities.read_back;
    }
};
