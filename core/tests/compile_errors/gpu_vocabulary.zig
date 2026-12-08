//! A stand-in for `zui_gpu`'s vocabulary, as `zui.checkGpu` reads it,
//! since the core's compile errors cannot import `gpu/`.

const std = @import("std");

pub const Api = enum { vulkan };
pub const StartOptions = struct {};
pub const StartError = error{DriverMissing};
pub const Capabilities = struct {};
pub const Pipeline = enum(u16) { _ };
pub const PipelineDescription = struct {};
pub const PipelineError = error{PipelineRejected};
pub const Texture = enum(u32) { _ };
pub const TextureDescription = struct {};
pub const PixelRegion = struct {};
pub const ResourceError = error{Unsupported};
pub const WriteError = error{StagingFull};
pub const Buffer = enum(u32) { _ };
pub const BufferDescription = struct {};
pub const Swapchain = enum(u16) { _ };
pub const SwapchainDescription = struct {};
pub const SwapchainError = error{SurfaceLost};
pub const Pass = struct {};
pub const ExecuteError = error{DeviceLost};
pub const PresentError = error{OutOfDate};
pub const ReadError = error{Unsupported};
pub const SharingKind = enum { within_device, across_processes };
pub const SharingKinds = std.EnumSet(SharingKind);
pub const Fence = enum(u16) { _ };
pub const FenceValue = struct { fence: Fence, value: u64 };
pub const NativeDevice = union(enum) { recording };
pub const NativeTexture = struct { texture: u64 };
pub const Shareable = union(enum) { fence: Fence };
pub const SharedHandle = union(enum) { file_descriptor: i32 };
pub const ShareError = error{Unsupported};
