const std = @import("std");
const builtin = @import("builtin");

/// The convention of every Vulkan entry point and callback: stdcall on
/// 32-bit Windows, C everywhere else.
pub const call_convention: std.builtin.CallingConvention = if (builtin.os.tag == .windows and builtin.cpu.arch == .x86) .{ .x86_stdcall = .{} } else .c;

pub fn makeApiVersion(major: u32, minor: u32, patch: u32) u32 {
    return (major << 22) | (minor << 12) | patch;
}

pub fn apiVersionMajor(version: u32) u32 {
    return (version >> 22) & 0x7f;
}

pub fn apiVersionMinor(version: u32) u32 {
    return (version >> 12) & 0x3ff;
}

pub const Bool32 = u32;
pub const DeviceSize = u64;
pub const Flags = u32;
pub const Flags64 = u64;

pub const Instance = *opaque {};
pub const PhysicalDevice = *opaque {};
pub const Device = *opaque {};
pub const Queue = *opaque {};
pub const CommandBuffer = *opaque {};

/// The unused name makes each handle its own type.
fn NonDispatchable(comptime _: []const u8) type {
    return enum(u64) { null_handle = 0, _ };
}

pub const Semaphore = NonDispatchable("Semaphore");
pub const Fence = NonDispatchable("Fence");
pub const DeviceMemory = NonDispatchable("DeviceMemory");
pub const Buffer = NonDispatchable("Buffer");
pub const Image = NonDispatchable("Image");
pub const ImageView = NonDispatchable("ImageView");
pub const Sampler = NonDispatchable("Sampler");
pub const ShaderModule = NonDispatchable("ShaderModule");
pub const PipelineCache = NonDispatchable("PipelineCache");
pub const PipelineLayout = NonDispatchable("PipelineLayout");
pub const Pipeline = NonDispatchable("Pipeline");
pub const RenderPass = NonDispatchable("RenderPass");
pub const DescriptorSetLayout = NonDispatchable("DescriptorSetLayout");
pub const DescriptorPool = NonDispatchable("DescriptorPool");
pub const DescriptorSet = NonDispatchable("DescriptorSet");
pub const CommandPool = NonDispatchable("CommandPool");
pub const BufferView = NonDispatchable("BufferView");
pub const DebugUtilsMessenger = NonDispatchable("DebugUtilsMessengerEXT");
pub const SurfaceKHR = NonDispatchable("SurfaceKHR");
pub const SwapchainKHR = NonDispatchable("SwapchainKHR");

pub const Result = enum(i32) {
    success = 0,
    not_ready = 1,
    timeout = 2,
    incomplete = 5,
    suboptimal_khr = 1000001003,
    error_out_of_host_memory = -1,
    error_out_of_device_memory = -2,
    error_initialization_failed = -3,
    error_device_lost = -4,
    error_layer_not_present = -6,
    error_extension_not_present = -7,
    error_feature_not_present = -8,
    error_incompatible_driver = -9,
    error_surface_lost_khr = -1000000000,
    error_native_window_in_use_khr = -1000000001,
    error_out_of_date_khr = -1000001004,
    error_invalid_shader_nv = -1000012000,
    _,

    pub fn succeeded(result: Result) bool {
        return @intFromEnum(result) >= 0;
    }

    pub fn isOutOfMemory(result: Result) bool {
        return result == .error_out_of_host_memory or result == .error_out_of_device_memory;
    }

    pub fn format(result: Result, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        if (std.enums.tagName(Result, result)) |name| return writer.writeAll(name);
        try writer.print("VkResult {d}", .{@intFromEnum(result)});
    }
};

pub const StructureType = enum(i32) {
    application_info = 0,
    instance_create_info = 1,
    device_queue_create_info = 2,
    device_create_info = 3,
    memory_allocate_info = 5,
    semaphore_create_info = 9,
    buffer_create_info = 12,
    image_create_info = 14,
    image_view_create_info = 15,
    shader_module_create_info = 16,
    pipeline_shader_stage_create_info = 18,
    pipeline_vertex_input_state_create_info = 19,
    pipeline_input_assembly_state_create_info = 20,
    pipeline_viewport_state_create_info = 22,
    pipeline_rasterization_state_create_info = 23,
    pipeline_multisample_state_create_info = 24,
    pipeline_color_blend_state_create_info = 26,
    pipeline_dynamic_state_create_info = 27,
    graphics_pipeline_create_info = 28,
    pipeline_layout_create_info = 30,
    sampler_create_info = 31,
    descriptor_set_layout_create_info = 32,
    descriptor_pool_create_info = 33,
    descriptor_set_allocate_info = 34,
    write_descriptor_set = 35,
    command_pool_create_info = 39,
    command_buffer_allocate_info = 40,
    command_buffer_begin_info = 42,
    swapchain_create_info_khr = 1000001000,
    present_info_khr = 1000001001,
    xlib_surface_create_info_khr = 1000004000,
    wayland_surface_create_info_khr = 1000006000,
    win32_surface_create_info_khr = 1000009000,
    physical_device_vulkan_1_2_features = 51,
    physical_device_vulkan_1_3_features = 53,
    rendering_info = 1000044000,
    rendering_attachment_info = 1000044001,
    pipeline_rendering_create_info = 1000044002,
    physical_device_features_2 = 1000059000,
    physical_device_properties_2 = 1000059001,
    physical_device_memory_properties_2 = 1000059006,
    physical_device_dynamic_rendering_features = 1000044003,
    device_queue_global_priority_create_info = 1000174000,
    physical_device_driver_properties = 1000196000,
    physical_device_timeline_semaphore_features = 1000207000,
    physical_device_memory_budget_properties_ext = 1000237000,
    physical_device_synchronization_2_features = 1000314007,
    debug_utils_messenger_create_info_ext = 1000128004,
    semaphore_type_create_info = 1000207002,
    semaphore_wait_info = 1000207004,
    memory_barrier_2 = 1000314000,
    image_memory_barrier_2 = 1000314002,
    dependency_info = 1000314003,
    submit_info_2 = 1000314004,
    semaphore_submit_info = 1000314005,
    command_buffer_submit_info = 1000314006,
    _,
};

pub const Format = enum(i32) {
    undefined = 0,
    r8g8_unorm = 16,
    r8g8b8a8_unorm = 37,
    r8g8b8a8_uint = 41,
    b8g8r8a8_unorm = 44,
    r16g16_uint = 81,
    r16g16b16a16_uint = 95,
    r16g16b16a16_sfloat = 97,
    r32g32b32a32_sfloat = 109,
    _,
};

pub const ImageLayout = enum(i32) {
    undefined = 0,
    general = 1,
    color_attachment_optimal = 2,
    shader_read_only_optimal = 5,
    transfer_src_optimal = 6,
    transfer_dst_optimal = 7,
    present_src_khr = 1000001002,
    _,
};

pub const PhysicalDeviceType = enum(i32) { other = 0, integrated_gpu = 1, discrete_gpu = 2, virtual_gpu = 3, cpu = 4, _ };
pub const DescriptorType = enum(i32) { sampler = 0, sampled_image = 2, uniform_buffer = 6, _ };
pub const ImageType = enum(i32) { @"2d" = 1, _ };
pub const ImageViewType = enum(i32) { @"2d" = 1, _ };
pub const ImageTiling = enum(i32) { optimal = 0, _ };
pub const SharingMode = enum(i32) { exclusive = 0, _ };
pub const ComponentSwizzle = enum(i32) { identity = 0, _ };
pub const Filter = enum(i32) { nearest = 0, linear = 1, _ };
pub const SamplerMipmapMode = enum(i32) { nearest = 0, _ };
pub const SamplerAddressMode = enum(i32) { clamp_to_edge = 2, _ };
pub const CompareOp = enum(i32) { never = 0, _ };
pub const BorderColor = enum(i32) { float_transparent_black = 0, _ };
pub const CommandBufferLevel = enum(i32) { primary = 0, _ };
pub const PipelineBindPoint = enum(i32) { graphics = 0, _ };
pub const VertexInputRate = enum(i32) { vertex = 0, instance = 1, _ };
pub const PrimitiveTopology = enum(i32) { triangle_strip = 4, _ };
pub const PolygonMode = enum(i32) { fill = 0, _ };
pub const FrontFace = enum(i32) { counter_clockwise = 0, _ };
pub const BlendFactor = enum(i32) { zero = 0, one = 1, one_minus_src_alpha = 7, _ };
pub const BlendOp = enum(i32) { add = 0, _ };
pub const LogicOp = enum(i32) { clear = 0, _ };
pub const DynamicState = enum(i32) { viewport = 0, scissor = 1, _ };
pub const AttachmentLoadOp = enum(i32) { load = 0, clear = 1, _ };
pub const AttachmentStoreOp = enum(i32) { store = 0, _ };
pub const SemaphoreType = enum(i32) { binary = 0, timeline = 1, _ };
pub const ColorSpaceKHR = enum(i32) { srgb_nonlinear = 0, extended_srgb_linear_ext = 1000104002, _ };
pub const QueueGlobalPriority = enum(i32) { low = 128, medium = 256, high = 512, realtime = 1024, _ };
pub const PresentModeKHR = enum(i32) { immediate = 0, mailbox = 1, fifo = 2, fifo_relaxed = 3, _ };

pub const queue_graphics_bit: Flags = 0x1;
pub const queue_compute_bit: Flags = 0x2;
pub const sample_count_1_bit: Flags = 0x1;
pub const image_aspect_color_bit: Flags = 0x1;
pub const cull_mode_none: Flags = 0;
pub const color_component_rgba: Flags = 0xf;
pub const command_pool_create_transient_bit: Flags = 0x1;
pub const command_buffer_usage_one_time_submit_bit: Flags = 0x1;
pub const command_buffer_usage_simultaneous_use_bit: Flags = 0x4;
pub const resolve_mode_none: Flags = 0;
pub const queue_family_ignored: u32 = ~@as(u32, 0);

pub const format_feature = struct {
    pub const sampled_image: Flags = 0x1;
    pub const color_attachment: Flags = 0x80;
    pub const color_attachment_blend: Flags = 0x100;
    pub const blit_src: Flags = 0x400;
    pub const blit_dst: Flags = 0x800;
    pub const transfer_src: Flags = 0x4000;
    pub const transfer_dst: Flags = 0x8000;
};

pub const composite_alpha = struct {
    pub const @"opaque": Flags = 0x1;
    pub const pre_multiplied: Flags = 0x2;
    pub const post_multiplied: Flags = 0x4;
    pub const inherit: Flags = 0x8;
};

pub const memory_heap_device_local_bit: Flags = 0x1;

pub const memory_property = struct {
    pub const device_local: Flags = 0x1;
    pub const host_visible: Flags = 0x2;
    pub const host_coherent: Flags = 0x4;
    pub const host_cached: Flags = 0x8;
};

pub const buffer_usage = struct {
    pub const transfer_src: Flags = 0x1;
    pub const transfer_dst: Flags = 0x2;
    pub const uniform_buffer: Flags = 0x10;
    pub const vertex_buffer: Flags = 0x80;
};

pub const image_usage = struct {
    pub const transfer_src: Flags = 0x1;
    pub const transfer_dst: Flags = 0x2;
    pub const sampled: Flags = 0x4;
    pub const color_attachment: Flags = 0x10;
};

pub const shader_stage = struct {
    pub const vertex: Flags = 0x1;
    pub const fragment: Flags = 0x10;
    pub const all_graphics: Flags = 0x1f;
};

pub const pipeline_stage_2 = struct {
    pub const host: Flags64 = 0x4000;
    pub const all_commands: Flags64 = 0x10000;
};

pub const access_2 = struct {
    pub const host_read: Flags64 = 0x2000;
    pub const memory_read: Flags64 = 0x8000;
    pub const memory_write: Flags64 = 0x10000;
};

pub const debug_utils_message_severity = struct {
    pub const warning: Flags = 0x100;
    pub const @"error": Flags = 0x1000;
};

pub const debug_utils_message_type = struct {
    pub const general: Flags = 0x1;
    pub const validation: Flags = 0x2;
    pub const performance: Flags = 0x4;
};

pub const max_extension_name_size = 256;
pub const max_description_size = 256;
pub const max_physical_device_name_size = 256;
pub const uuid_size = 16;
pub const max_memory_types = 32;
pub const max_memory_heaps = 16;

pub const AllocationCallbacks = opaque {};

pub const ApplicationInfo = extern struct {
    sType: StructureType = .application_info,
    pNext: ?*const anyopaque = null,
    pApplicationName: ?[*:0]const u8 = null,
    applicationVersion: u32 = 0,
    pEngineName: ?[*:0]const u8 = null,
    engineVersion: u32 = 0,
    apiVersion: u32,
};

pub const InstanceCreateInfo = extern struct {
    sType: StructureType = .instance_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    pApplicationInfo: ?*const ApplicationInfo = null,
    enabledLayerCount: u32 = 0,
    ppEnabledLayerNames: ?[*]const [*:0]const u8 = null,
    enabledExtensionCount: u32 = 0,
    ppEnabledExtensionNames: ?[*]const [*:0]const u8 = null,
};

pub const LayerProperties = extern struct {
    layerName: [max_extension_name_size]u8,
    specVersion: u32,
    implementationVersion: u32,
    description: [max_description_size]u8,
};

pub const ExtensionProperties = extern struct {
    extensionName: [max_extension_name_size]u8,
    specVersion: u32,
};

pub const Extent2D = extern struct { width: u32, height: u32 };
pub const Extent3D = extern struct { width: u32, height: u32, depth: u32 = 1 };
pub const Offset2D = extern struct { x: i32 = 0, y: i32 = 0 };
pub const Offset3D = extern struct { x: i32 = 0, y: i32 = 0, z: i32 = 0 };
pub const Rect2D = extern struct { offset: Offset2D = .{}, extent: Extent2D };

pub const PhysicalDeviceLimits = extern struct {
    maxImageDimension1D: u32,
    maxImageDimension2D: u32,
    maxImageDimension3D: u32,
    maxImageDimensionCube: u32,
    maxImageArrayLayers: u32,
    maxTexelBufferElements: u32,
    maxUniformBufferRange: u32,
    maxStorageBufferRange: u32,
    maxPushConstantsSize: u32,
    maxMemoryAllocationCount: u32,
    maxSamplerAllocationCount: u32,
    bufferImageGranularity: DeviceSize,
    sparseAddressSpaceSize: DeviceSize,
    maxBoundDescriptorSets: u32,
    maxPerStageDescriptorSamplers: u32,
    maxPerStageDescriptorUniformBuffers: u32,
    maxPerStageDescriptorStorageBuffers: u32,
    maxPerStageDescriptorSampledImages: u32,
    maxPerStageDescriptorStorageImages: u32,
    maxPerStageDescriptorInputAttachments: u32,
    maxPerStageResources: u32,
    maxDescriptorSetSamplers: u32,
    maxDescriptorSetUniformBuffers: u32,
    maxDescriptorSetUniformBuffersDynamic: u32,
    maxDescriptorSetStorageBuffers: u32,
    maxDescriptorSetStorageBuffersDynamic: u32,
    maxDescriptorSetSampledImages: u32,
    maxDescriptorSetStorageImages: u32,
    maxDescriptorSetInputAttachments: u32,
    maxVertexInputAttributes: u32,
    maxVertexInputBindings: u32,
    maxVertexInputAttributeOffset: u32,
    maxVertexInputBindingStride: u32,
    maxVertexOutputComponents: u32,
    maxTessellationGenerationLevel: u32,
    maxTessellationPatchSize: u32,
    maxTessellationControlPerVertexInputComponents: u32,
    maxTessellationControlPerVertexOutputComponents: u32,
    maxTessellationControlPerPatchOutputComponents: u32,
    maxTessellationControlTotalOutputComponents: u32,
    maxTessellationEvaluationInputComponents: u32,
    maxTessellationEvaluationOutputComponents: u32,
    maxGeometryShaderInvocations: u32,
    maxGeometryInputComponents: u32,
    maxGeometryOutputComponents: u32,
    maxGeometryOutputVertices: u32,
    maxGeometryTotalOutputComponents: u32,
    maxFragmentInputComponents: u32,
    maxFragmentOutputAttachments: u32,
    maxFragmentDualSrcAttachments: u32,
    maxFragmentCombinedOutputResources: u32,
    maxComputeSharedMemorySize: u32,
    maxComputeWorkGroupCount: [3]u32,
    maxComputeWorkGroupInvocations: u32,
    maxComputeWorkGroupSize: [3]u32,
    subPixelPrecisionBits: u32,
    subTexelPrecisionBits: u32,
    mipmapPrecisionBits: u32,
    maxDrawIndexedIndexValue: u32,
    maxDrawIndirectCount: u32,
    maxSamplerLodBias: f32,
    maxSamplerAnisotropy: f32,
    maxViewports: u32,
    maxViewportDimensions: [2]u32,
    viewportBoundsRange: [2]f32,
    viewportSubPixelBits: u32,
    minMemoryMapAlignment: usize,
    minTexelBufferOffsetAlignment: DeviceSize,
    minUniformBufferOffsetAlignment: DeviceSize,
    minStorageBufferOffsetAlignment: DeviceSize,
    minTexelOffset: i32,
    maxTexelOffset: u32,
    minTexelGatherOffset: i32,
    maxTexelGatherOffset: u32,
    minInterpolationOffset: f32,
    maxInterpolationOffset: f32,
    subPixelInterpolationOffsetBits: u32,
    maxFramebufferWidth: u32,
    maxFramebufferHeight: u32,
    maxFramebufferLayers: u32,
    framebufferColorSampleCounts: Flags,
    framebufferDepthSampleCounts: Flags,
    framebufferStencilSampleCounts: Flags,
    framebufferNoAttachmentsSampleCounts: Flags,
    maxColorAttachments: u32,
    sampledImageColorSampleCounts: Flags,
    sampledImageIntegerSampleCounts: Flags,
    sampledImageDepthSampleCounts: Flags,
    sampledImageStencilSampleCounts: Flags,
    storageImageSampleCounts: Flags,
    maxSampleMaskWords: u32,
    timestampComputeAndGraphics: Bool32,
    timestampPeriod: f32,
    maxClipDistances: u32,
    maxCullDistances: u32,
    maxCombinedClipAndCullDistances: u32,
    discreteQueuePriorities: u32,
    pointSizeRange: [2]f32,
    lineWidthRange: [2]f32,
    pointSizeGranularity: f32,
    lineWidthGranularity: f32,
    strictLines: Bool32,
    standardSampleLocations: Bool32,
    optimalBufferCopyOffsetAlignment: DeviceSize,
    optimalBufferCopyRowPitchAlignment: DeviceSize,
    nonCoherentAtomSize: DeviceSize,
};

pub const PhysicalDeviceSparseProperties = extern struct {
    residencyStandard2DBlockShape: Bool32,
    residencyStandard2DMultisampleBlockShape: Bool32,
    residencyStandard3DBlockShape: Bool32,
    residencyAlignedMipSize: Bool32,
    residencyNonResidentStrict: Bool32,
};

pub const PhysicalDeviceProperties = extern struct {
    apiVersion: u32,
    driverVersion: u32,
    vendorID: u32,
    deviceID: u32,
    deviceType: PhysicalDeviceType,
    deviceName: [max_physical_device_name_size]u8,
    pipelineCacheUUID: [uuid_size]u8,
    limits: PhysicalDeviceLimits,
    sparseProperties: PhysicalDeviceSparseProperties,
};

pub const DriverId = enum(u32) {
    nvidia_proprietary = 4,
    _,
};

pub const PhysicalDeviceDriverProperties = extern struct {
    sType: StructureType = .physical_device_driver_properties,
    pNext: ?*anyopaque = null,
    driverID: DriverId = @enumFromInt(0),
    driverName: [256]u8 = undefined,
    driverInfo: [256]u8 = undefined,
    conformanceVersion: [4]u8 = undefined,
};

pub const PhysicalDeviceProperties2 = extern struct {
    sType: StructureType = .physical_device_properties_2,
    pNext: ?*anyopaque = null,
    properties: PhysicalDeviceProperties = undefined,
};

pub const GetPhysicalDeviceProperties2 = *const fn (device: PhysicalDevice, properties: *PhysicalDeviceProperties2) callconv(call_convention) void;

pub const QueueFamilyProperties = extern struct {
    queueFlags: Flags,
    queueCount: u32,
    timestampValidBits: u32,
    minImageTransferGranularity: Extent3D,
};

/// Vulkan 1.0's 55 feature flags, opaque: none is read or enabled.
pub const PhysicalDeviceFeatures = extern struct {
    flags: [55]Bool32 = @splat(0),
};

pub const PhysicalDeviceFeatures2 = extern struct {
    sType: StructureType = .physical_device_features_2,
    pNext: ?*anyopaque = null,
    features: PhysicalDeviceFeatures = .{},
};

pub const PhysicalDeviceVulkan12Features = extern struct {
    sType: StructureType = .physical_device_vulkan_1_2_features,
    pNext: ?*anyopaque = null,
    samplerMirrorClampToEdge: Bool32 = 0,
    drawIndirectCount: Bool32 = 0,
    storageBuffer8BitAccess: Bool32 = 0,
    uniformAndStorageBuffer8BitAccess: Bool32 = 0,
    storagePushConstant8: Bool32 = 0,
    shaderBufferInt64Atomics: Bool32 = 0,
    shaderSharedInt64Atomics: Bool32 = 0,
    shaderFloat16: Bool32 = 0,
    shaderInt8: Bool32 = 0,
    descriptorIndexing: Bool32 = 0,
    shaderInputAttachmentArrayDynamicIndexing: Bool32 = 0,
    shaderUniformTexelBufferArrayDynamicIndexing: Bool32 = 0,
    shaderStorageTexelBufferArrayDynamicIndexing: Bool32 = 0,
    shaderUniformBufferArrayNonUniformIndexing: Bool32 = 0,
    shaderSampledImageArrayNonUniformIndexing: Bool32 = 0,
    shaderStorageBufferArrayNonUniformIndexing: Bool32 = 0,
    shaderStorageImageArrayNonUniformIndexing: Bool32 = 0,
    shaderInputAttachmentArrayNonUniformIndexing: Bool32 = 0,
    shaderUniformTexelBufferArrayNonUniformIndexing: Bool32 = 0,
    shaderStorageTexelBufferArrayNonUniformIndexing: Bool32 = 0,
    descriptorBindingUniformBufferUpdateAfterBind: Bool32 = 0,
    descriptorBindingSampledImageUpdateAfterBind: Bool32 = 0,
    descriptorBindingStorageImageUpdateAfterBind: Bool32 = 0,
    descriptorBindingStorageBufferUpdateAfterBind: Bool32 = 0,
    descriptorBindingUniformTexelBufferUpdateAfterBind: Bool32 = 0,
    descriptorBindingStorageTexelBufferUpdateAfterBind: Bool32 = 0,
    descriptorBindingUpdateUnusedWhilePending: Bool32 = 0,
    descriptorBindingPartiallyBound: Bool32 = 0,
    descriptorBindingVariableDescriptorCount: Bool32 = 0,
    runtimeDescriptorArray: Bool32 = 0,
    samplerFilterMinmax: Bool32 = 0,
    scalarBlockLayout: Bool32 = 0,
    imagelessFramebuffer: Bool32 = 0,
    uniformBufferStandardLayout: Bool32 = 0,
    shaderSubgroupExtendedTypes: Bool32 = 0,
    separateDepthStencilLayouts: Bool32 = 0,
    hostQueryReset: Bool32 = 0,
    timelineSemaphore: Bool32 = 0,
    bufferDeviceAddress: Bool32 = 0,
    bufferDeviceAddressCaptureReplay: Bool32 = 0,
    bufferDeviceAddressMultiDevice: Bool32 = 0,
    vulkanMemoryModel: Bool32 = 0,
    vulkanMemoryModelDeviceScope: Bool32 = 0,
    vulkanMemoryModelAvailabilityVisibilityChains: Bool32 = 0,
    shaderOutputViewportIndex: Bool32 = 0,
    shaderOutputLayer: Bool32 = 0,
    subgroupBroadcastDynamicId: Bool32 = 0,
};

pub const PhysicalDeviceVulkan13Features = extern struct {
    sType: StructureType = .physical_device_vulkan_1_3_features,
    pNext: ?*anyopaque = null,
    robustImageAccess: Bool32 = 0,
    inlineUniformBlock: Bool32 = 0,
    descriptorBindingInlineUniformBlockUpdateAfterBind: Bool32 = 0,
    pipelineCreationCacheControl: Bool32 = 0,
    privateData: Bool32 = 0,
    shaderDemoteToHelperInvocation: Bool32 = 0,
    shaderTerminateInvocation: Bool32 = 0,
    subgroupSizeControl: Bool32 = 0,
    computeFullSubgroups: Bool32 = 0,
    synchronization2: Bool32 = 0,
    textureCompressionASTC_HDR: Bool32 = 0,
    shaderZeroInitializeWorkgroupMemory: Bool32 = 0,
    dynamicRendering: Bool32 = 0,
    shaderIntegerDotProduct: Bool32 = 0,
    maintenance4: Bool32 = 0,
};

/// The head of every structure a `pNext` chain holds.
pub const BaseInStructure = extern struct {
    sType: StructureType,
    pNext: ?*const BaseInStructure = null,
};

/// The layout of each structure that enables one feature alone.
pub const SingleFeature = extern struct {
    sType: StructureType,
    pNext: ?*anyopaque = null,
    enabled: Bool32 = 0,
};

pub const DeviceQueueGlobalPriorityCreateInfo = extern struct {
    sType: StructureType = .device_queue_global_priority_create_info,
    pNext: ?*const anyopaque = null,
    globalPriority: QueueGlobalPriority,
};

pub const DeviceQueueCreateInfo = extern struct {
    sType: StructureType = .device_queue_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    queueFamilyIndex: u32,
    queueCount: u32,
    pQueuePriorities: [*]const f32,
};

pub const DeviceCreateInfo = extern struct {
    sType: StructureType = .device_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    queueCreateInfoCount: u32,
    pQueueCreateInfos: [*]const DeviceQueueCreateInfo,
    enabledLayerCount: u32 = 0,
    ppEnabledLayerNames: ?[*]const [*:0]const u8 = null,
    enabledExtensionCount: u32 = 0,
    ppEnabledExtensionNames: ?[*]const [*:0]const u8 = null,
    pEnabledFeatures: ?*const PhysicalDeviceFeatures = null,
};

pub const FormatProperties = extern struct {
    linearTilingFeatures: Flags,
    optimalTilingFeatures: Flags,
    bufferFeatures: Flags,
};

pub const MemoryType = extern struct { propertyFlags: Flags, heapIndex: u32 };
pub const MemoryHeap = extern struct { size: DeviceSize, flags: Flags };

pub const PhysicalDeviceMemoryProperties = extern struct {
    memoryTypeCount: u32,
    memoryTypes: [max_memory_types]MemoryType,
    memoryHeapCount: u32,
    memoryHeaps: [max_memory_heaps]MemoryHeap,
};

pub const PhysicalDeviceMemoryProperties2 = extern struct {
    sType: StructureType = .physical_device_memory_properties_2,
    pNext: ?*anyopaque = null,
    memoryProperties: PhysicalDeviceMemoryProperties = undefined,
};

pub const PhysicalDeviceMemoryBudgetPropertiesEXT = extern struct {
    sType: StructureType = .physical_device_memory_budget_properties_ext,
    pNext: ?*anyopaque = null,
    heapBudget: [max_memory_heaps]DeviceSize = @splat(0),
    heapUsage: [max_memory_heaps]DeviceSize = @splat(0),
};

pub const MemoryRequirements = extern struct {
    size: DeviceSize,
    alignment: DeviceSize,
    memoryTypeBits: u32,
};

pub const MemoryAllocateInfo = extern struct {
    sType: StructureType = .memory_allocate_info,
    pNext: ?*const anyopaque = null,
    allocationSize: DeviceSize,
    memoryTypeIndex: u32,
};

pub const BufferCreateInfo = extern struct {
    sType: StructureType = .buffer_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    size: DeviceSize,
    usage: Flags,
    sharingMode: SharingMode = .exclusive,
    queueFamilyIndexCount: u32 = 0,
    pQueueFamilyIndices: ?[*]const u32 = null,
};

pub const ImageCreateInfo = extern struct {
    sType: StructureType = .image_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    imageType: ImageType = .@"2d",
    format: Format,
    extent: Extent3D,
    mipLevels: u32 = 1,
    arrayLayers: u32 = 1,
    samples: Flags = sample_count_1_bit,
    tiling: ImageTiling = .optimal,
    usage: Flags,
    sharingMode: SharingMode = .exclusive,
    queueFamilyIndexCount: u32 = 0,
    pQueueFamilyIndices: ?[*]const u32 = null,
    initialLayout: ImageLayout = .undefined,
};

pub const ComponentMapping = extern struct {
    r: ComponentSwizzle = .identity,
    g: ComponentSwizzle = .identity,
    b: ComponentSwizzle = .identity,
    a: ComponentSwizzle = .identity,
};

pub const ImageSubresourceRange = extern struct {
    aspectMask: Flags = image_aspect_color_bit,
    baseMipLevel: u32 = 0,
    levelCount: u32 = 1,
    baseArrayLayer: u32 = 0,
    layerCount: u32 = 1,
};

pub const ImageSubresourceLayers = extern struct {
    aspectMask: Flags = image_aspect_color_bit,
    mipLevel: u32 = 0,
    baseArrayLayer: u32 = 0,
    layerCount: u32 = 1,
};

pub const ImageViewCreateInfo = extern struct {
    sType: StructureType = .image_view_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    image: Image,
    viewType: ImageViewType = .@"2d",
    format: Format,
    components: ComponentMapping = .{},
    subresourceRange: ImageSubresourceRange = .{},
};

pub const SamplerCreateInfo = extern struct {
    sType: StructureType = .sampler_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    magFilter: Filter,
    minFilter: Filter,
    mipmapMode: SamplerMipmapMode = .nearest,
    addressModeU: SamplerAddressMode,
    addressModeV: SamplerAddressMode,
    addressModeW: SamplerAddressMode,
    mipLodBias: f32 = 0,
    anisotropyEnable: Bool32 = 0,
    maxAnisotropy: f32 = 1,
    compareEnable: Bool32 = 0,
    compareOp: CompareOp = .never,
    minLod: f32 = 0,
    maxLod: f32 = 0,
    borderColor: BorderColor = .float_transparent_black,
    unnormalizedCoordinates: Bool32 = 0,
};

pub const DescriptorSetLayoutBinding = extern struct {
    binding: u32,
    descriptorType: DescriptorType,
    descriptorCount: u32 = 1,
    stageFlags: Flags,
    pImmutableSamplers: ?[*]const Sampler = null,
};

pub const DescriptorSetLayoutCreateInfo = extern struct {
    sType: StructureType = .descriptor_set_layout_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    bindingCount: u32,
    pBindings: [*]const DescriptorSetLayoutBinding,
};

pub const PushConstantRange = extern struct { stageFlags: Flags, offset: u32, size: u32 };

pub const PipelineLayoutCreateInfo = extern struct {
    sType: StructureType = .pipeline_layout_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    setLayoutCount: u32,
    pSetLayouts: [*]const DescriptorSetLayout,
    pushConstantRangeCount: u32 = 0,
    pPushConstantRanges: ?[*]const PushConstantRange = null,
};

pub const DescriptorPoolSize = extern struct { type: DescriptorType, descriptorCount: u32 };

pub const DescriptorPoolCreateInfo = extern struct {
    sType: StructureType = .descriptor_pool_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    maxSets: u32,
    poolSizeCount: u32,
    pPoolSizes: [*]const DescriptorPoolSize,
};

pub const DescriptorSetAllocateInfo = extern struct {
    sType: StructureType = .descriptor_set_allocate_info,
    pNext: ?*const anyopaque = null,
    descriptorPool: DescriptorPool,
    descriptorSetCount: u32,
    pSetLayouts: [*]const DescriptorSetLayout,
};

pub const DescriptorImageInfo = extern struct {
    sampler: Sampler = .null_handle,
    imageView: ImageView,
    imageLayout: ImageLayout,
};

pub const DescriptorBufferInfo = extern struct {
    buffer: Buffer,
    offset: DeviceSize,
    range: DeviceSize,
};

pub const WriteDescriptorSet = extern struct {
    sType: StructureType = .write_descriptor_set,
    pNext: ?*const anyopaque = null,
    dstSet: DescriptorSet,
    dstBinding: u32,
    dstArrayElement: u32 = 0,
    descriptorCount: u32,
    descriptorType: DescriptorType,
    pImageInfo: ?[*]const DescriptorImageInfo = null,
    pBufferInfo: ?[*]const DescriptorBufferInfo = null,
    pTexelBufferView: ?[*]const BufferView = null,
};

pub const CopyDescriptorSet = opaque {};

pub const ShaderModuleCreateInfo = extern struct {
    sType: StructureType = .shader_module_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    codeSize: usize,
    pCode: [*]const u32,
};

pub const SpecializationInfo = opaque {};

pub const PipelineShaderStageCreateInfo = extern struct {
    sType: StructureType = .pipeline_shader_stage_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    stage: Flags,
    module: ShaderModule,
    pName: [*:0]const u8,
    pSpecializationInfo: ?*const SpecializationInfo = null,
};

pub const VertexInputBindingDescription = extern struct {
    binding: u32,
    stride: u32,
    inputRate: VertexInputRate,
};

pub const VertexInputAttributeDescription = extern struct {
    location: u32,
    binding: u32,
    format: Format,
    offset: u32,
};

pub const PipelineVertexInputStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_vertex_input_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    vertexBindingDescriptionCount: u32 = 0,
    pVertexBindingDescriptions: ?[*]const VertexInputBindingDescription = null,
    vertexAttributeDescriptionCount: u32 = 0,
    pVertexAttributeDescriptions: ?[*]const VertexInputAttributeDescription = null,
};

pub const PipelineInputAssemblyStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_input_assembly_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    topology: PrimitiveTopology,
    primitiveRestartEnable: Bool32 = 0,
};

pub const Viewport = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    width: f32,
    height: f32,
    minDepth: f32 = 0,
    maxDepth: f32 = 1,
};

pub const PipelineViewportStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_viewport_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    viewportCount: u32,
    pViewports: ?[*]const Viewport = null,
    scissorCount: u32,
    pScissors: ?[*]const Rect2D = null,
};

pub const PipelineRasterizationStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_rasterization_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    depthClampEnable: Bool32 = 0,
    rasterizerDiscardEnable: Bool32 = 0,
    polygonMode: PolygonMode = .fill,
    cullMode: Flags = cull_mode_none,
    frontFace: FrontFace = .counter_clockwise,
    depthBiasEnable: Bool32 = 0,
    depthBiasConstantFactor: f32 = 0,
    depthBiasClamp: f32 = 0,
    depthBiasSlopeFactor: f32 = 0,
    lineWidth: f32 = 1,
};

pub const PipelineMultisampleStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_multisample_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    rasterizationSamples: Flags = sample_count_1_bit,
    sampleShadingEnable: Bool32 = 0,
    minSampleShading: f32 = 0,
    pSampleMask: ?[*]const u32 = null,
    alphaToCoverageEnable: Bool32 = 0,
    alphaToOneEnable: Bool32 = 0,
};

pub const PipelineColorBlendAttachmentState = extern struct {
    blendEnable: Bool32,
    srcColorBlendFactor: BlendFactor,
    dstColorBlendFactor: BlendFactor,
    colorBlendOp: BlendOp = .add,
    srcAlphaBlendFactor: BlendFactor,
    dstAlphaBlendFactor: BlendFactor,
    alphaBlendOp: BlendOp = .add,
    colorWriteMask: Flags = color_component_rgba,
};

pub const PipelineColorBlendStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_color_blend_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    logicOpEnable: Bool32 = 0,
    logicOp: LogicOp = .clear,
    attachmentCount: u32,
    pAttachments: [*]const PipelineColorBlendAttachmentState,
    blendConstants: [4]f32 = @splat(0),
};

pub const PipelineDynamicStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_dynamic_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    dynamicStateCount: u32,
    pDynamicStates: [*]const DynamicState,
};

pub const PipelineRenderingCreateInfo = extern struct {
    sType: StructureType = .pipeline_rendering_create_info,
    pNext: ?*const anyopaque = null,
    viewMask: u32 = 0,
    colorAttachmentCount: u32,
    pColorAttachmentFormats: [*]const Format,
    depthAttachmentFormat: Format = .undefined,
    stencilAttachmentFormat: Format = .undefined,
};

pub const GraphicsPipelineCreateInfo = extern struct {
    sType: StructureType = .graphics_pipeline_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    stageCount: u32,
    pStages: [*]const PipelineShaderStageCreateInfo,
    pVertexInputState: *const PipelineVertexInputStateCreateInfo,
    pInputAssemblyState: *const PipelineInputAssemblyStateCreateInfo,
    pTessellationState: ?*const anyopaque = null,
    pViewportState: *const PipelineViewportStateCreateInfo,
    pRasterizationState: *const PipelineRasterizationStateCreateInfo,
    pMultisampleState: *const PipelineMultisampleStateCreateInfo,
    pDepthStencilState: ?*const anyopaque = null,
    pColorBlendState: *const PipelineColorBlendStateCreateInfo,
    pDynamicState: *const PipelineDynamicStateCreateInfo,
    layout: PipelineLayout,
    renderPass: RenderPass = .null_handle,
    subpass: u32 = 0,
    basePipelineHandle: Pipeline = .null_handle,
    basePipelineIndex: i32 = -1,
};

pub const CommandPoolCreateInfo = extern struct {
    sType: StructureType = .command_pool_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    queueFamilyIndex: u32,
};

pub const CommandBufferAllocateInfo = extern struct {
    sType: StructureType = .command_buffer_allocate_info,
    pNext: ?*const anyopaque = null,
    commandPool: CommandPool,
    level: CommandBufferLevel = .primary,
    commandBufferCount: u32,
};

pub const CommandBufferBeginInfo = extern struct {
    sType: StructureType = .command_buffer_begin_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    pInheritanceInfo: ?*const anyopaque = null,
};

pub const SemaphoreTypeCreateInfo = extern struct {
    sType: StructureType = .semaphore_type_create_info,
    pNext: ?*const anyopaque = null,
    semaphoreType: SemaphoreType,
    initialValue: u64 = 0,
};

pub const SemaphoreCreateInfo = extern struct {
    sType: StructureType = .semaphore_create_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
};

pub const SemaphoreWaitInfo = extern struct {
    sType: StructureType = .semaphore_wait_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    semaphoreCount: u32,
    pSemaphores: [*]const Semaphore,
    pValues: [*]const u64,
};

pub const SemaphoreSubmitInfo = extern struct {
    sType: StructureType = .semaphore_submit_info,
    pNext: ?*const anyopaque = null,
    semaphore: Semaphore,
    value: u64,
    stageMask: Flags64,
    deviceIndex: u32 = 0,
};

pub const CommandBufferSubmitInfo = extern struct {
    sType: StructureType = .command_buffer_submit_info,
    pNext: ?*const anyopaque = null,
    commandBuffer: CommandBuffer,
    deviceMask: u32 = 0,
};

pub const SubmitInfo2 = extern struct {
    sType: StructureType = .submit_info_2,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    waitSemaphoreInfoCount: u32 = 0,
    pWaitSemaphoreInfos: ?[*]const SemaphoreSubmitInfo = null,
    commandBufferInfoCount: u32,
    pCommandBufferInfos: [*]const CommandBufferSubmitInfo,
    signalSemaphoreInfoCount: u32,
    pSignalSemaphoreInfos: [*]const SemaphoreSubmitInfo,
};

pub const MemoryBarrier2 = extern struct {
    sType: StructureType = .memory_barrier_2,
    pNext: ?*const anyopaque = null,
    srcStageMask: Flags64,
    srcAccessMask: Flags64,
    dstStageMask: Flags64,
    dstAccessMask: Flags64,
};

pub const ImageMemoryBarrier2 = extern struct {
    sType: StructureType = .image_memory_barrier_2,
    pNext: ?*const anyopaque = null,
    srcStageMask: Flags64,
    srcAccessMask: Flags64,
    dstStageMask: Flags64,
    dstAccessMask: Flags64,
    oldLayout: ImageLayout,
    newLayout: ImageLayout,
    srcQueueFamilyIndex: u32 = queue_family_ignored,
    dstQueueFamilyIndex: u32 = queue_family_ignored,
    image: Image,
    subresourceRange: ImageSubresourceRange = .{},
};

pub const BufferMemoryBarrier2 = opaque {};

pub const DependencyInfo = extern struct {
    sType: StructureType = .dependency_info,
    pNext: ?*const anyopaque = null,
    dependencyFlags: Flags = 0,
    memoryBarrierCount: u32 = 0,
    pMemoryBarriers: ?[*]const MemoryBarrier2 = null,
    bufferMemoryBarrierCount: u32 = 0,
    pBufferMemoryBarriers: ?*const BufferMemoryBarrier2 = null,
    imageMemoryBarrierCount: u32 = 0,
    pImageMemoryBarriers: ?[*]const ImageMemoryBarrier2 = null,
};

pub const BufferCopy = extern struct {
    srcOffset: DeviceSize,
    dstOffset: DeviceSize,
    size: DeviceSize,
};

pub const BufferImageCopy = extern struct {
    bufferOffset: DeviceSize,
    bufferRowLength: u32 = 0,
    bufferImageHeight: u32 = 0,
    imageSubresource: ImageSubresourceLayers = .{},
    imageOffset: Offset3D,
    imageExtent: Extent3D,
};

pub const ImageCopy = extern struct {
    srcSubresource: ImageSubresourceLayers = .{},
    srcOffset: Offset3D = .{},
    dstSubresource: ImageSubresourceLayers = .{},
    dstOffset: Offset3D = .{},
    extent: Extent3D,
};

pub const ImageBlit = extern struct {
    srcSubresource: ImageSubresourceLayers = .{},
    srcOffsets: [2]Offset3D,
    dstSubresource: ImageSubresourceLayers = .{},
    dstOffsets: [2]Offset3D,
};

pub const SurfaceCapabilitiesKHR = extern struct {
    minImageCount: u32,
    /// 0 where there is no limit.
    maxImageCount: u32,
    currentExtent: Extent2D,
    minImageExtent: Extent2D,
    maxImageExtent: Extent2D,
    maxImageArrayLayers: u32,
    supportedTransforms: Flags,
    currentTransform: Flags,
    supportedCompositeAlpha: Flags,
    supportedUsageFlags: Flags,

    pub const extent_chosen_by_swapchain = ~@as(u32, 0);
};

pub const SurfaceFormatKHR = extern struct {
    format: Format,
    colorSpace: ColorSpaceKHR,
};

pub const SwapchainCreateInfoKHR = extern struct {
    sType: StructureType = .swapchain_create_info_khr,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    surface: SurfaceKHR,
    minImageCount: u32,
    imageFormat: Format,
    imageColorSpace: ColorSpaceKHR,
    imageExtent: Extent2D,
    imageArrayLayers: u32 = 1,
    imageUsage: Flags,
    imageSharingMode: SharingMode = .exclusive,
    queueFamilyIndexCount: u32 = 0,
    pQueueFamilyIndices: ?[*]const u32 = null,
    preTransform: Flags,
    compositeAlpha: Flags,
    presentMode: PresentModeKHR,
    clipped: Bool32 = 1,
    oldSwapchain: SwapchainKHR = .null_handle,
};

pub const PresentInfoKHR = extern struct {
    sType: StructureType = .present_info_khr,
    pNext: ?*const anyopaque = null,
    waitSemaphoreCount: u32,
    pWaitSemaphores: [*]const Semaphore,
    swapchainCount: u32,
    pSwapchains: [*]const SwapchainKHR,
    pImageIndices: [*]const u32,
    pResults: ?[*]Result = null,
};

pub const WaylandSurfaceCreateInfoKHR = extern struct {
    sType: StructureType = .wayland_surface_create_info_khr,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    display: *anyopaque,
    surface: *anyopaque,
};

pub const XlibSurfaceCreateInfoKHR = extern struct {
    sType: StructureType = .xlib_surface_create_info_khr,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    dpy: *anyopaque,
    window: c_ulong,
};

pub const Win32SurfaceCreateInfoKHR = extern struct {
    sType: StructureType = .win32_surface_create_info_khr,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    hinstance: *anyopaque,
    hwnd: *anyopaque,
};

pub const ClearColorValue = extern union {
    float32: [4]f32,
    int32: [4]i32,
    uint32: [4]u32,
};

pub const ClearDepthStencilValue = extern struct { depth: f32, stencil: u32 };

pub const ClearValue = extern union {
    color: ClearColorValue,
    depthStencil: ClearDepthStencilValue,
};

pub const RenderingAttachmentInfo = extern struct {
    sType: StructureType = .rendering_attachment_info,
    pNext: ?*const anyopaque = null,
    imageView: ImageView,
    imageLayout: ImageLayout,
    resolveMode: Flags = resolve_mode_none,
    resolveImageView: ImageView = .null_handle,
    resolveImageLayout: ImageLayout = .undefined,
    loadOp: AttachmentLoadOp,
    storeOp: AttachmentStoreOp,
    clearValue: ClearValue,
};

pub const RenderingInfo = extern struct {
    sType: StructureType = .rendering_info,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    renderArea: Rect2D,
    layerCount: u32 = 1,
    viewMask: u32 = 0,
    colorAttachmentCount: u32,
    pColorAttachments: [*]const RenderingAttachmentInfo,
    pDepthAttachment: ?*const RenderingAttachmentInfo = null,
    pStencilAttachment: ?*const RenderingAttachmentInfo = null,
};

pub const DebugUtilsMessengerCallbackData = extern struct {
    sType: StructureType,
    pNext: ?*const anyopaque,
    flags: Flags,
    pMessageIdName: ?[*:0]const u8,
    messageIdNumber: i32,
    pMessage: ?[*:0]const u8,
    queueLabelCount: u32,
    pQueueLabels: ?*const anyopaque,
    cmdBufLabelCount: u32,
    pCmdBufLabels: ?*const anyopaque,
    objectCount: u32,
    pObjects: ?*const anyopaque,
};

pub const DebugUtilsMessengerCallback = *const fn (severity: Flags, types: Flags, data: *const DebugUtilsMessengerCallbackData, user_data: ?*anyopaque) callconv(call_convention) Bool32;

pub const DebugUtilsMessengerCreateInfo = extern struct {
    sType: StructureType = .debug_utils_messenger_create_info_ext,
    pNext: ?*const anyopaque = null,
    flags: Flags = 0,
    messageSeverity: Flags,
    messageType: Flags,
    pfnUserCallback: DebugUtilsMessengerCallback,
    pUserData: ?*anyopaque = null,
};

const Callbacks = ?*const AllocationCallbacks;

pub const GetInstanceProcAddr = *const fn (instance: ?Instance, name: [*:0]const u8) callconv(call_convention) ?*const anyopaque;

pub const GlobalFunctions = struct {
    vkCreateInstance: *const fn (info: *const InstanceCreateInfo, allocator: Callbacks, instance: *?Instance) callconv(call_convention) Result,
    vkEnumerateInstanceVersion: *const fn (version: *u32) callconv(call_convention) Result,
    vkEnumerateInstanceLayerProperties: *const fn (count: *u32, properties: ?[*]LayerProperties) callconv(call_convention) Result,
    vkEnumerateInstanceExtensionProperties: *const fn (layer: ?[*:0]const u8, count: *u32, properties: ?[*]ExtensionProperties) callconv(call_convention) Result,
};

pub const InstanceFunctions = struct {
    vkDestroyInstance: *const fn (instance: Instance, allocator: Callbacks) callconv(call_convention) void,
    vkEnumeratePhysicalDevices: *const fn (instance: Instance, count: *u32, devices: ?[*]PhysicalDevice) callconv(call_convention) Result,
    vkGetPhysicalDeviceProperties: *const fn (device: PhysicalDevice, properties: *PhysicalDeviceProperties) callconv(call_convention) void,
    vkGetPhysicalDeviceQueueFamilyProperties: *const fn (device: PhysicalDevice, count: *u32, properties: ?[*]QueueFamilyProperties) callconv(call_convention) void,
    vkGetPhysicalDeviceFeatures2: *const fn (device: PhysicalDevice, features: *PhysicalDeviceFeatures2) callconv(call_convention) void,
    vkGetPhysicalDeviceFormatProperties: *const fn (device: PhysicalDevice, format: Format, properties: *FormatProperties) callconv(call_convention) void,
    vkGetPhysicalDeviceMemoryProperties: *const fn (device: PhysicalDevice, properties: *PhysicalDeviceMemoryProperties) callconv(call_convention) void,
    vkGetPhysicalDeviceMemoryProperties2: *const fn (device: PhysicalDevice, properties: *PhysicalDeviceMemoryProperties2) callconv(call_convention) void,
    vkCreateDevice: *const fn (physical_device: PhysicalDevice, info: *const DeviceCreateInfo, allocator: Callbacks, device: *?Device) callconv(call_convention) Result,
    vkGetDeviceProcAddr: *const fn (device: Device, name: [*:0]const u8) callconv(call_convention) ?*const anyopaque,
    vkEnumerateDeviceExtensionProperties: *const fn (device: PhysicalDevice, layer: ?[*:0]const u8, count: *u32, properties: ?[*]ExtensionProperties) callconv(call_convention) Result,
};

pub const SurfaceFunctions = struct {
    vkDestroySurfaceKHR: *const fn (instance: Instance, surface: SurfaceKHR, allocator: Callbacks) callconv(call_convention) void,
    vkGetPhysicalDeviceSurfaceSupportKHR: *const fn (device: PhysicalDevice, family: u32, surface: SurfaceKHR, supported: *Bool32) callconv(call_convention) Result,
    vkGetPhysicalDeviceSurfaceCapabilitiesKHR: *const fn (device: PhysicalDevice, surface: SurfaceKHR, capabilities: *SurfaceCapabilitiesKHR) callconv(call_convention) Result,
    vkGetPhysicalDeviceSurfaceFormatsKHR: *const fn (device: PhysicalDevice, surface: SurfaceKHR, count: *u32, formats: ?[*]SurfaceFormatKHR) callconv(call_convention) Result,
    vkGetPhysicalDeviceSurfacePresentModesKHR: *const fn (device: PhysicalDevice, surface: SurfaceKHR, count: *u32, modes: ?[*]PresentModeKHR) callconv(call_convention) Result,
};

pub const WaylandSurfaceFunctions = struct {
    vkCreateWaylandSurfaceKHR: *const fn (instance: Instance, info: *const WaylandSurfaceCreateInfoKHR, allocator: Callbacks, surface: *SurfaceKHR) callconv(call_convention) Result,
};

pub const Win32SurfaceFunctions = struct {
    vkCreateWin32SurfaceKHR: *const fn (instance: Instance, info: *const Win32SurfaceCreateInfoKHR, allocator: Callbacks, surface: *SurfaceKHR) callconv(call_convention) Result,
};

pub const XlibSurfaceFunctions = struct {
    vkCreateXlibSurfaceKHR: *const fn (instance: Instance, info: *const XlibSurfaceCreateInfoKHR, allocator: Callbacks, surface: *SurfaceKHR) callconv(call_convention) Result,
};

pub const SwapchainFunctions = struct {
    vkCreateSwapchainKHR: *const fn (device: Device, info: *const SwapchainCreateInfoKHR, allocator: Callbacks, swapchain: *SwapchainKHR) callconv(call_convention) Result,
    vkDestroySwapchainKHR: *const fn (device: Device, swapchain: SwapchainKHR, allocator: Callbacks) callconv(call_convention) void,
    vkGetSwapchainImagesKHR: *const fn (device: Device, swapchain: SwapchainKHR, count: *u32, images: ?[*]Image) callconv(call_convention) Result,
    vkAcquireNextImageKHR: *const fn (device: Device, swapchain: SwapchainKHR, timeout_nanoseconds: u64, semaphore: Semaphore, fence: Fence, image_index: *u32) callconv(call_convention) Result,
    vkQueuePresentKHR: *const fn (queue: Queue, info: *const PresentInfoKHR) callconv(call_convention) Result,
};

pub const DebugUtilsFunctions = struct {
    vkCreateDebugUtilsMessengerEXT: *const fn (instance: Instance, info: *const DebugUtilsMessengerCreateInfo, allocator: Callbacks, messenger: *DebugUtilsMessenger) callconv(call_convention) Result,
    vkDestroyDebugUtilsMessengerEXT: *const fn (instance: Instance, messenger: DebugUtilsMessenger, allocator: Callbacks) callconv(call_convention) void,
};

pub const DeviceFunctions = struct {
    vkDestroyDevice: *const fn (device: Device, allocator: Callbacks) callconv(call_convention) void,
    vkGetDeviceQueue: *const fn (device: Device, family: u32, index: u32, queue: *?Queue) callconv(call_convention) void,
    vkQueueSubmit2: *const fn (queue: Queue, count: u32, submits: [*]const SubmitInfo2, fence: Fence) callconv(call_convention) Result,
    vkCreateCommandPool: *const fn (device: Device, info: *const CommandPoolCreateInfo, allocator: Callbacks, pool: *CommandPool) callconv(call_convention) Result,
    vkDestroyCommandPool: *const fn (device: Device, pool: CommandPool, allocator: Callbacks) callconv(call_convention) void,
    vkResetCommandPool: *const fn (device: Device, pool: CommandPool, flags: Flags) callconv(call_convention) Result,
    vkAllocateCommandBuffers: *const fn (device: Device, info: *const CommandBufferAllocateInfo, buffers: [*]?CommandBuffer) callconv(call_convention) Result,
    vkBeginCommandBuffer: *const fn (buffer: CommandBuffer, info: *const CommandBufferBeginInfo) callconv(call_convention) Result,
    vkEndCommandBuffer: *const fn (buffer: CommandBuffer) callconv(call_convention) Result,
    vkCreateSemaphore: *const fn (device: Device, info: *const SemaphoreCreateInfo, allocator: Callbacks, semaphore: *Semaphore) callconv(call_convention) Result,
    vkDestroySemaphore: *const fn (device: Device, semaphore: Semaphore, allocator: Callbacks) callconv(call_convention) void,
    vkGetSemaphoreCounterValue: *const fn (device: Device, semaphore: Semaphore, value: *u64) callconv(call_convention) Result,
    vkWaitSemaphores: *const fn (device: Device, info: *const SemaphoreWaitInfo, timeout_nanoseconds: u64) callconv(call_convention) Result,
    vkAllocateMemory: *const fn (device: Device, info: *const MemoryAllocateInfo, allocator: Callbacks, memory: *DeviceMemory) callconv(call_convention) Result,
    vkFreeMemory: *const fn (device: Device, memory: DeviceMemory, allocator: Callbacks) callconv(call_convention) void,
    vkMapMemory: *const fn (device: Device, memory: DeviceMemory, offset: DeviceSize, size: DeviceSize, flags: Flags, data: *?*anyopaque) callconv(call_convention) Result,
    vkCreateBuffer: *const fn (device: Device, info: *const BufferCreateInfo, allocator: Callbacks, buffer: *Buffer) callconv(call_convention) Result,
    vkDestroyBuffer: *const fn (device: Device, buffer: Buffer, allocator: Callbacks) callconv(call_convention) void,
    vkGetBufferMemoryRequirements: *const fn (device: Device, buffer: Buffer, requirements: *MemoryRequirements) callconv(call_convention) void,
    vkBindBufferMemory: *const fn (device: Device, buffer: Buffer, memory: DeviceMemory, offset: DeviceSize) callconv(call_convention) Result,
    vkCreateImage: *const fn (device: Device, info: *const ImageCreateInfo, allocator: Callbacks, image: *Image) callconv(call_convention) Result,
    vkDestroyImage: *const fn (device: Device, image: Image, allocator: Callbacks) callconv(call_convention) void,
    vkGetImageMemoryRequirements: *const fn (device: Device, image: Image, requirements: *MemoryRequirements) callconv(call_convention) void,
    vkBindImageMemory: *const fn (device: Device, image: Image, memory: DeviceMemory, offset: DeviceSize) callconv(call_convention) Result,
    vkCreateImageView: *const fn (device: Device, info: *const ImageViewCreateInfo, allocator: Callbacks, view: *ImageView) callconv(call_convention) Result,
    vkDestroyImageView: *const fn (device: Device, view: ImageView, allocator: Callbacks) callconv(call_convention) void,
    vkCreateSampler: *const fn (device: Device, info: *const SamplerCreateInfo, allocator: Callbacks, sampler: *Sampler) callconv(call_convention) Result,
    vkDestroySampler: *const fn (device: Device, sampler: Sampler, allocator: Callbacks) callconv(call_convention) void,
    vkCreateDescriptorSetLayout: *const fn (device: Device, info: *const DescriptorSetLayoutCreateInfo, allocator: Callbacks, layout: *DescriptorSetLayout) callconv(call_convention) Result,
    vkDestroyDescriptorSetLayout: *const fn (device: Device, layout: DescriptorSetLayout, allocator: Callbacks) callconv(call_convention) void,
    vkCreatePipelineLayout: *const fn (device: Device, info: *const PipelineLayoutCreateInfo, allocator: Callbacks, layout: *PipelineLayout) callconv(call_convention) Result,
    vkDestroyPipelineLayout: *const fn (device: Device, layout: PipelineLayout, allocator: Callbacks) callconv(call_convention) void,
    vkCreateDescriptorPool: *const fn (device: Device, info: *const DescriptorPoolCreateInfo, allocator: Callbacks, pool: *DescriptorPool) callconv(call_convention) Result,
    vkDestroyDescriptorPool: *const fn (device: Device, pool: DescriptorPool, allocator: Callbacks) callconv(call_convention) void,
    vkResetDescriptorPool: *const fn (device: Device, pool: DescriptorPool, flags: Flags) callconv(call_convention) Result,
    vkAllocateDescriptorSets: *const fn (device: Device, info: *const DescriptorSetAllocateInfo, sets: [*]DescriptorSet) callconv(call_convention) Result,
    vkUpdateDescriptorSets: *const fn (device: Device, write_count: u32, writes: [*]const WriteDescriptorSet, copy_count: u32, copies: ?*const CopyDescriptorSet) callconv(call_convention) void,
    vkCreateShaderModule: *const fn (device: Device, info: *const ShaderModuleCreateInfo, allocator: Callbacks, module: *ShaderModule) callconv(call_convention) Result,
    vkDestroyShaderModule: *const fn (device: Device, module: ShaderModule, allocator: Callbacks) callconv(call_convention) void,
    vkCreateGraphicsPipelines: *const fn (device: Device, cache: PipelineCache, count: u32, infos: [*]const GraphicsPipelineCreateInfo, allocator: Callbacks, pipelines: [*]Pipeline) callconv(call_convention) Result,
    vkDestroyPipeline: *const fn (device: Device, pipeline: Pipeline, allocator: Callbacks) callconv(call_convention) void,
    vkCmdPipelineBarrier2: *const fn (buffer: CommandBuffer, dependency: *const DependencyInfo) callconv(call_convention) void,
    vkCmdCopyBuffer: *const fn (buffer: CommandBuffer, source: Buffer, destination: Buffer, count: u32, regions: [*]const BufferCopy) callconv(call_convention) void,
    vkCmdCopyBufferToImage: *const fn (buffer: CommandBuffer, source: Buffer, destination: Image, layout: ImageLayout, count: u32, regions: [*]const BufferImageCopy) callconv(call_convention) void,
    vkCmdCopyImageToBuffer: *const fn (buffer: CommandBuffer, source: Image, layout: ImageLayout, destination: Buffer, count: u32, regions: [*]const BufferImageCopy) callconv(call_convention) void,
    vkCmdCopyImage: *const fn (buffer: CommandBuffer, source: Image, source_layout: ImageLayout, destination: Image, destination_layout: ImageLayout, count: u32, regions: [*]const ImageCopy) callconv(call_convention) void,
    vkCmdBlitImage: *const fn (buffer: CommandBuffer, source: Image, source_layout: ImageLayout, destination: Image, destination_layout: ImageLayout, count: u32, regions: [*]const ImageBlit, filter: Filter) callconv(call_convention) void,
    vkCmdFillBuffer: *const fn (buffer: CommandBuffer, destination: Buffer, offset: DeviceSize, size: DeviceSize, data: u32) callconv(call_convention) void,
    vkCmdClearColorImage: *const fn (buffer: CommandBuffer, image: Image, layout: ImageLayout, color: *const ClearColorValue, count: u32, ranges: [*]const ImageSubresourceRange) callconv(call_convention) void,
    vkCmdBeginRendering: *const fn (buffer: CommandBuffer, info: *const RenderingInfo) callconv(call_convention) void,
    vkCmdEndRendering: *const fn (buffer: CommandBuffer) callconv(call_convention) void,
    vkCmdBindPipeline: *const fn (buffer: CommandBuffer, bind_point: PipelineBindPoint, pipeline: Pipeline) callconv(call_convention) void,
    vkCmdSetViewport: *const fn (buffer: CommandBuffer, first: u32, count: u32, viewports: [*]const Viewport) callconv(call_convention) void,
    vkCmdSetScissor: *const fn (buffer: CommandBuffer, first: u32, count: u32, scissors: [*]const Rect2D) callconv(call_convention) void,
    vkCmdBindDescriptorSets: *const fn (buffer: CommandBuffer, bind_point: PipelineBindPoint, layout: PipelineLayout, first_set: u32, count: u32, sets: [*]const DescriptorSet, dynamic_offset_count: u32, dynamic_offsets: ?[*]const u32) callconv(call_convention) void,
    vkCmdBindVertexBuffers: *const fn (buffer: CommandBuffer, first_binding: u32, count: u32, buffers: [*]const Buffer, offsets: [*]const DeviceSize) callconv(call_convention) void,
    vkCmdDraw: *const fn (buffer: CommandBuffer, vertex_count: u32, instance_count: u32, first_vertex: u32, first_instance: u32) callconv(call_convention) void,
};

pub fn nameOf(bytes: []const u8) []const u8 {
    return std.mem.sliceTo(bytes, 0);
}

test "the structs the driver fills are the size the header gives them on 64-bit targets" {
    if (@sizeOf(usize) != 8) return error.SkipZigTest;
    try std.testing.expectEqual(504, @sizeOf(PhysicalDeviceLimits));
    try std.testing.expectEqual(824, @sizeOf(PhysicalDeviceProperties));
    try std.testing.expectEqual(840, @sizeOf(PhysicalDeviceProperties2));
    try std.testing.expectEqual(536, @sizeOf(PhysicalDeviceDriverProperties));
    try std.testing.expectEqual(520, @sizeOf(PhysicalDeviceMemoryProperties));
    try std.testing.expectEqual(240, @sizeOf(PhysicalDeviceFeatures2));
    try std.testing.expectEqual(208, @sizeOf(PhysicalDeviceVulkan12Features));
    try std.testing.expectEqual(80, @sizeOf(PhysicalDeviceVulkan13Features));
    try std.testing.expectEqual(52, @sizeOf(SurfaceCapabilitiesKHR));
    try std.testing.expectEqual(104, @sizeOf(SwapchainCreateInfoKHR));
    try std.testing.expectEqual(64, @sizeOf(PresentInfoKHR));
    try std.testing.expectEqual(68, @sizeOf(ImageCopy));
    try std.testing.expectEqual(80, @sizeOf(ImageBlit));
}
