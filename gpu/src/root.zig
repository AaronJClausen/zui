//! The GPU contract: the vocabulary a backend implements, a set of
//! backends of which the first to start at run time is kept, and images
//! and materials as zui's handles.
//!
//! ```zig
//! const zui_gpu = @import("zui_gpu");
//! var gpu: zui_gpu.Gpu(.{ zui_gpu.Recording(.{}) }) = .{};
//! try gpu.start(gpa, .{ .pipelines = &drawing_pipelines });
//! defer gpu.stop();
//! const image = try gpu.makeImage(.{ .size = .{ 64, 64 }, .rgba = &pixels });
//! ```

const zui = @import("zui");
const contract = @import("contract.zig");
const gpu = @import("gpu.zig");
const recording = @import("recording.zig");
const embedding = @import("embedding.zig");
const conformance = @import("conformance.zig");
const device_memory = @import("device_memory.zig");
const producer_conformance = @import("producer_conformance.zig");

/// The drawing stage's pipelines in every shader language, and the
/// binding layout they share.
pub const pipelines = @import("pipelines.zig");

/// The contract's checks, each giving why a call breaks the contract, and the tables a backend addresses its resources in.
pub const validation = @import("validation.zig");

pub const Message = @import("message.zig").Message;

pub const DeviceMemory = device_memory.DeviceMemory;
pub const monotonicMilliseconds = device_memory.monotonicMilliseconds;

pub const Api = contract.Api;
pub const Texture = contract.Texture;
pub const Buffer = contract.Buffer;
pub const Pipeline = contract.Pipeline;
pub const Swapchain = contract.Swapchain;
pub const Fence = contract.Fence;
pub const Capacities = contract.Capacities;
pub const PowerPreference = contract.PowerPreference;
pub const StartOptions = contract.StartOptions;
pub const StartError = contract.StartError;
pub const Tenancy = contract.Tenancy;
pub const TenancyKinds = contract.TenancyKinds;
pub const QueuePriority = contract.QueuePriority;
pub const DeviceReport = contract.DeviceReport;
pub const MemoryReport = contract.MemoryReport;
pub const TextureFormat = contract.TextureFormat;
pub const TextureFormats = contract.TextureFormats;
pub const TextureUse = contract.TextureUse;
pub const TextureUses = contract.TextureUses;
pub const TextureDescription = contract.TextureDescription;
pub const PixelRegion = contract.PixelRegion;
pub const BufferUse = contract.BufferUse;
pub const BufferDescription = contract.BufferDescription;
pub const BufferRange = contract.BufferRange;
pub const uniform_alignment = contract.uniform_alignment;
pub const max_uniform_range = contract.max_uniform_range;
pub const max_texture_bindings = contract.max_texture_bindings;
pub const max_uniform_bindings = contract.max_uniform_bindings;
pub const ShaderLanguage = contract.ShaderLanguage;
pub const ShaderStage = contract.ShaderStage;
pub const ShaderCode = contract.ShaderCode;
pub const Shaders = contract.Shaders;
pub const Blend = contract.Blend;
pub const PipelineDescription = contract.PipelineDescription;
pub const PipelineError = contract.PipelineError;
pub const Draw = contract.Draw;
pub const Target = contract.Target;
pub const Load = contract.Load;
pub const FenceValue = contract.FenceValue;
pub const Pass = contract.Pass;
pub const ExecuteError = contract.ExecuteError;
pub const SwapchainDescription = contract.SwapchainDescription;
pub const SwapchainError = contract.SwapchainError;
pub const PresentError = contract.PresentError;
pub const ResourceError = contract.ResourceError;
pub const WriteError = contract.WriteError;
pub const ReadError = contract.ReadError;
pub const SharingKind = contract.SharingKind;
pub const SharingKinds = contract.SharingKinds;
pub const Shareable = contract.Shareable;
pub const SharedTexture = contract.SharedTexture;
pub const SharedHandle = contract.SharedHandle;
pub const DmaBuf = contract.DmaBuf;
pub const ShareError = contract.ShareError;
pub const NativeDevice = contract.NativeDevice;
pub const NativeTexture = contract.NativeTexture;
pub const QueueLock = contract.QueueLock;
pub const Capabilities = contract.Capabilities;

pub const Gpu = gpu.Gpu;
pub const Options = gpu.Options;
pub const Attempt = gpu.Attempt;
pub const Outcome = gpu.Outcome;
pub const AttemptError = gpu.AttemptError;
pub const StartReport = gpu.StartReport;
pub const StartFailure = gpu.StartFailure;
pub const Capacity = gpu.Capacity;
pub const Diagnostics = gpu.Diagnostics;
pub const Image = gpu.Image;
pub const ImagePixels = gpu.ImagePixels;
pub const Material = gpu.Material;
pub const MaterialParameters = gpu.MaterialParameters;
pub const MaterialDescription = gpu.MaterialDescription;
pub const MaterialTarget = gpu.MaterialTarget;

pub const TextureRing = embedding.TextureRing;

pub const Recording = recording.Recording;
pub const RecordingBehaviour = recording.RecordingBehaviour;
pub const Call = recording.Call;

pub const expectGpuConforms = conformance.expectGpuConforms;
pub const ConformanceOptions = conformance.ConformanceOptions;
pub const OtherWork = conformance.OtherWork;
pub const expectProducerConforms = producer_conformance.expectProducerConforms;
pub const producer_start_options = producer_conformance.producer_start_options;
pub const RecordingPictureProducer = @import("recording_picture_producer.zig").RecordingPictureProducer;

/// `zui.checkGpu` with this vocabulary: fails to compile, naming the
/// declaration, unless `Backend` implements the GPU contract.
pub fn check(comptime Backend: type) void {
    zui.checkGpu(Backend, contract);
}

test {
    _ = contract;
    _ = gpu;
    _ = recording;
    _ = embedding;
    _ = conformance;
    _ = pipelines;
    _ = validation;
    _ = @import("tests.zig");
}
