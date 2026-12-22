//! Each COM vtable is in SDK header order; untyped slots are
//! placeholders.

const std = @import("std");
const builtin = @import("builtin");

pub const is_windows = builtin.os.tag == .windows;
/// Elsewhere the types compile and nothing calls them.
pub const winapi: std.builtin.CallingConvention = if (is_windows) .winapi else .c;

pub const HRESULT = i32;
pub const Bool = i32;
pub const Handle = *anyopaque;
const Placeholder = ?*const anyopaque;
const Out = *?*anyopaque;

pub fn succeeded(result: HRESULT) bool {
    return result >= 0;
}

pub fn bitsOf(result: HRESULT) u32 {
    return @bitCast(result);
}

fn hresult(comptime bits: u32) HRESULT {
    return @bitCast(bits);
}

pub const E_OUTOFMEMORY = hresult(0x8007000E);
pub const DXGI_ERROR_NOT_FOUND = hresult(0x887A0002);
pub const DXGI_ERROR_DEVICE_REMOVED = hresult(0x887A0005);
pub const DXGI_ERROR_DEVICE_HUNG = hresult(0x887A0006);
pub const DXGI_ERROR_DEVICE_RESET = hresult(0x887A0007);

pub fn isDeviceRemoval(result: HRESULT) bool {
    return result == DXGI_ERROR_DEVICE_REMOVED or result == DXGI_ERROR_DEVICE_HUNG or result == DXGI_ERROR_DEVICE_RESET;
}

pub const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,

    /// From `"189819f1-1db6-4b57-be54-1821339b85f7"`.
    pub fn parse(comptime text: []const u8) Guid {
        comptime {
            std.debug.assert(text.len == 36);
            var tail: [8]u8 = undefined;
            tail[0] = hex(u8, text[19..21]);
            tail[1] = hex(u8, text[21..23]);
            for (0..6) |index| tail[2 + index] = hex(u8, text[24 + 2 * index ..][0..2]);
            return .{ .data1 = hex(u32, text[0..8]), .data2 = hex(u16, text[9..13]), .data3 = hex(u16, text[14..18]), .data4 = tail };
        }
    }

    fn hex(comptime Int: type, comptime digits: []const u8) Int {
        return std.fmt.parseInt(Int, digits, 16) catch unreachable;
    }
};

pub const Luid = extern struct { low_part: u32, high_part: i32 };

/// Calls `Release`, the third slot of every COM interface.
pub fn release(object: anytype) void {
    _ = object.vtable.Release(object);
}

pub const Unknown = extern struct {
    vtable: *const extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*Unknown) callconv(winapi) u32,
    },

    pub fn of(object: anytype) *Unknown {
        return @ptrCast(object);
    }
};

pub const Format = enum(i32) {
    unknown = 0,
    r32g32b32a32_float = 2,
    r16g16b16a16_float = 10,
    r16g16b16a16_uint = 12,
    r8g8b8a8_unorm = 28,
    r8g8b8a8_uint = 30,
    r16g16_uint = 36,
    r8g8_unorm = 49,
    _,
};

pub const SampleDesc = extern struct { Count: u32 = 1, Quality: u32 = 0 };

pub const GpuPreference = enum(i32) { unspecified = 0, minimum_power = 1, high_performance = 2 };

pub const create_factory_debug: u32 = 0x1;
pub const adapter_flag_software: u32 = 0x2;

pub const AdapterDesc1 = extern struct {
    Description: [128]u16,
    VendorId: u32,
    DeviceId: u32,
    SubSysId: u32,
    Revision: u32,
    DedicatedVideoMemory: usize,
    DedicatedSystemMemory: usize,
    SharedSystemMemory: usize,
    AdapterLuid: Luid,
    Flags: u32,

    const vendor_microsoft = 0x1414;

    /// On a machine without a GPU, DXGI lists the software rasterizer as
    /// the display's adapter without the software flag. Microsoft makes no
    /// GPU, so its vendor id tells.
    pub fn isSoftware(description: *const AdapterDesc1) bool {
        return description.Flags & adapter_flag_software != 0 or description.VendorId == vendor_microsoft;
    }
};

pub const Factory6 = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("c1b6694f-ff09-44a9-b03c-77900a0a1d17");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*Factory6) callconv(winapi) u32,
        object_to_unregister_occlusion_status: [21]Placeholder,
        CreateSwapChainForComposition: *const fn (*Factory6, *CommandQueue, *const SwapChainDesc1, ?*anyopaque, *?*SwapChain1) callconv(winapi) HRESULT,
        GetCreationFlags: Placeholder,
        EnumAdapterByLuid: *const fn (*Factory6, Luid, *const Guid, Out) callconv(winapi) HRESULT,
        EnumWarpAdapter: *const fn (*Factory6, *const Guid, Out) callconv(winapi) HRESULT,
        CheckFeatureSupport: Placeholder,
        EnumAdapterByGpuPreference: *const fn (*Factory6, u32, GpuPreference, *const Guid, Out) callconv(winapi) HRESULT,
    };

    pub fn enumAdapterByGpuPreference(factory: *Factory6, index: u32, preference: GpuPreference, adapter: *?*Adapter1) HRESULT {
        return factory.vtable.EnumAdapterByGpuPreference(factory, index, preference, &Adapter1.iid, @ptrCast(adapter));
    }

    pub fn enumAdapterByLuid(factory: *Factory6, luid: Luid, adapter: *?*Adapter1) HRESULT {
        return factory.vtable.EnumAdapterByLuid(factory, luid, &Adapter1.iid, @ptrCast(adapter));
    }

    pub fn enumWarpAdapter(factory: *Factory6, adapter: *?*Adapter1) HRESULT {
        return factory.vtable.EnumWarpAdapter(factory, &Adapter1.iid, @ptrCast(adapter));
    }

    /// Shown by the DirectComposition visual it is set on.
    pub fn createSwapChainForComposition(factory: *Factory6, queue: *CommandQueue, desc: *const SwapChainDesc1, swapchain: *?*SwapChain1) HRESULT {
        return factory.vtable.CreateSwapChainForComposition(factory, queue, desc, null, swapchain);
    }
};

pub const usage_render_target_output: u32 = 0x20;

pub const AlphaMode = enum(i32) { unspecified = 0, premultiplied = 1, straight = 2, ignore = 3 };

pub const ColorSpace = enum(i32) { rgb_full_g22_none_p709 = 0, rgb_full_g10_none_p709 = 1 };

pub const SwapChainDesc1 = extern struct {
    Width: u32,
    Height: u32,
    Format: Format,
    Stereo: Bool = 0,
    SampleDesc: SampleDesc = .{},
    BufferUsage: u32 = usage_render_target_output,
    BufferCount: u32,
    Scaling: i32 = scaling_stretch,
    SwapEffect: i32 = swap_effect_flip_sequential,
    AlphaMode: AlphaMode,
    Flags: u32 = 0,

    const scaling_stretch = 0;
    const swap_effect_flip_sequential = 3;
};

pub const SwapChain1 = extern struct {
    vtable: *const extern struct {
        QueryInterface: *const fn (*SwapChain1, *const Guid, Out) callconv(winapi) HRESULT,
        AddRef: Placeholder,
        Release: *const fn (*SwapChain1) callconv(winapi) u32,
    },

    /// `swapchain1` keeps its reference.
    pub fn querySwapChain3(swapchain1: *SwapChain1, swapchain3: *?*SwapChain3) HRESULT {
        return swapchain1.vtable.QueryInterface(swapchain1, &SwapChain3.iid, @ptrCast(swapchain3));
    }
};

pub const SwapChain3 = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("94d99bdb-f1f8-4ab0-b236-7da0170edab1");

    const VTable = extern struct {
        QueryInterface: *const fn (*SwapChain3, *const Guid, Out) callconv(winapi) HRESULT,
        AddRef: Placeholder,
        Release: *const fn (*SwapChain3) callconv(winapi) u32,
        object_to_get_device: [5]Placeholder,
        Present: *const fn (*SwapChain3, u32, u32) callconv(winapi) HRESULT,
        GetBuffer: *const fn (*SwapChain3, u32, *const Guid, Out) callconv(winapi) HRESULT,
        fullscreen_state_to_get_desc: [3]Placeholder,
        ResizeBuffers: *const fn (*SwapChain3, u32, u32, u32, Format, u32) callconv(winapi) HRESULT,
        resize_target_to_get_matrix_transform: [22]Placeholder,
        GetCurrentBackBufferIndex: *const fn (*SwapChain3) callconv(winapi) u32,
        CheckColorSpaceSupport: Placeholder,
        SetColorSpace1: *const fn (*SwapChain3, ColorSpace) callconv(winapi) HRESULT,
    };

    pub fn present(swapchain: *SwapChain3, sync_interval: u32) HRESULT {
        return swapchain.vtable.Present(swapchain, sync_interval, 0);
    }

    pub fn buffer(swapchain: *SwapChain3, index: u32, resource: *?*Resource) HRESULT {
        return swapchain.vtable.GetBuffer(swapchain, index, &Resource.iid, @ptrCast(resource));
    }

    /// No reference to any buffer may be held.
    pub fn resizeBuffers(swapchain: *SwapChain3, size: [2]u32, format: Format) HRESULT {
        return swapchain.vtable.ResizeBuffers(swapchain, 0, size[0], size[1], format, 0);
    }

    pub fn currentBackBufferIndex(swapchain: *SwapChain3) u32 {
        return swapchain.vtable.GetCurrentBackBufferIndex(swapchain);
    }

    pub fn setColorSpace(swapchain: *SwapChain3, color_space: ColorSpace) HRESULT {
        return swapchain.vtable.SetColorSpace1(swapchain, color_space);
    }
};

pub const CompositionDevice = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("c37ea93a-e7aa-450d-b16f-9746cb0407f3");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*CompositionDevice) callconv(winapi) u32,
        Commit: *const fn (*CompositionDevice) callconv(winapi) HRESULT,
        WaitForCommitCompletion: Placeholder,
        GetFrameStatistics: Placeholder,
        CreateTargetForHwnd: *const fn (*CompositionDevice, Handle, Bool, *?*CompositionTarget) callconv(winapi) HRESULT,
        CreateVisual: *const fn (*CompositionDevice, *?*CompositionVisual) callconv(winapi) HRESULT,
    };

    pub fn commit(device: *CompositionDevice) HRESULT {
        return device.vtable.Commit(device);
    }

    /// Content above the window's own drawing.
    pub fn createTargetForWindow(device: *CompositionDevice, window: Handle, target: *?*CompositionTarget) HRESULT {
        return device.vtable.CreateTargetForHwnd(device, window, 1, target);
    }

    pub fn createVisual(device: *CompositionDevice, visual: *?*CompositionVisual) HRESULT {
        return device.vtable.CreateVisual(device, visual);
    }
};

pub const CompositionTarget = extern struct {
    vtable: *const VTable,

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*CompositionTarget) callconv(winapi) u32,
        SetRoot: *const fn (*CompositionTarget, ?*CompositionVisual) callconv(winapi) HRESULT,
    };

    pub fn setRoot(target: *CompositionTarget, visual: ?*CompositionVisual) HRESULT {
        return target.vtable.SetRoot(target, visual);
    }
};

pub const CompositionVisual = extern struct {
    vtable: *const VTable,

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*CompositionVisual) callconv(winapi) u32,
        offset_x_to_clip: [12]Placeholder,
        SetContent: *const fn (*CompositionVisual, ?*anyopaque) callconv(winapi) HRESULT,
    };

    pub fn setContent(visual: *CompositionVisual, swapchain: *SwapChain3) HRESULT {
        return visual.vtable.SetContent(visual, swapchain);
    }
};

pub const Adapter1 = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("29038f61-3839-4626-91fd-086879011a05");

    const VTable = extern struct {
        QueryInterface: *const fn (*Adapter1, *const Guid, Out) callconv(winapi) HRESULT,
        AddRef: Placeholder,
        Release: *const fn (*Adapter1) callconv(winapi) u32,
        object_to_check_interface_support: [7]Placeholder,
        GetDesc1: *const fn (*Adapter1, *AdapterDesc1) callconv(winapi) HRESULT,
    };

    pub fn description(adapter: *Adapter1) ?AdapterDesc1 {
        var desc: AdapterDesc1 = undefined;
        return if (succeeded(adapter.vtable.GetDesc1(adapter, &desc))) desc else null;
    }

    /// `adapter` keeps its reference.
    pub fn queryAdapter3(adapter: *Adapter1) ?*Adapter3 {
        var adapter3: ?*Adapter3 = null;
        return if (succeeded(adapter.vtable.QueryInterface(adapter, &Adapter3.iid, @ptrCast(&adapter3)))) adapter3 else null;
    }
};

pub const Adapter3 = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("645967a4-1392-4310-a798-8053ce3e93fd");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*Adapter3) callconv(winapi) u32,
        object_to_unregister_content_protection_teardown: [11]Placeholder,
        QueryVideoMemoryInfo: *const fn (*Adapter3, u32, i32, *VideoMemoryInfo) callconv(winapi) HRESULT,
    };

    const VideoMemoryInfo = extern struct { Budget: u64, CurrentUsage: u64, AvailableForReservation: u64, CurrentReservation: u64 };

    pub fn localMemoryBudget(adapter: *Adapter3) ?u64 {
        const memory_segment_group_local = 0;
        var info: VideoMemoryInfo = undefined;
        return if (succeeded(adapter.vtable.QueryVideoMemoryInfo(adapter, 0, memory_segment_group_local, &info))) info.Budget else null;
    }
};

pub const feature_level_11_0: i32 = 0xb000;

pub const CommandListType = enum(i32) { direct = 0, bundle = 1, compute = 2, copy = 3 };

pub const command_queue_priority_high: i32 = 100;

pub const CommandQueueDesc = extern struct {
    Type: CommandListType = .direct,
    Priority: i32 = 0,
    Flags: i32 = 0,
    NodeMask: u32 = 0,
};

pub const DescriptorHeapType = enum(i32) { cbv_srv_uav = 0, sampler = 1, rtv = 2, dsv = 3 };

pub const DescriptorHeapDesc = extern struct {
    Type: DescriptorHeapType,
    NumDescriptors: u32,
    Flags: u32 = 0,
    NodeMask: u32 = 0,
};

pub const descriptor_heap_flag_shader_visible: u32 = 0x1;

pub const CpuDescriptorHandle = extern struct {
    ptr: usize,

    pub fn offset(handle: CpuDescriptorHandle, index: usize, increment: u32) CpuDescriptorHandle {
        return .{ .ptr = handle.ptr + index * increment };
    }
};

pub const GpuDescriptorHandle = extern struct {
    ptr: u64,

    pub fn offset(handle: GpuDescriptorHandle, index: usize, increment: u32) GpuDescriptorHandle {
        return .{ .ptr = handle.ptr + index * increment };
    }
};

pub const HeapType = enum(i32) { default = 1, upload = 2, readback = 3 };

pub const HeapProperties = extern struct {
    Type: HeapType,
    CPUPageProperty: i32 = 0,
    MemoryPoolPreference: i32 = 0,
    CreationNodeMask: u32 = 0,
    VisibleNodeMask: u32 = 0,
};

pub const ResourceDimension = enum(i32) { buffer = 1, texture2d = 3 };

pub const resource_flag_allow_render_target: u32 = 0x1;

pub const TextureLayout = enum(i32) { unknown = 0, row_major = 1 };

pub const ResourceDesc = extern struct {
    Dimension: ResourceDimension,
    Alignment: u64 = 0,
    Width: u64,
    Height: u32 = 1,
    DepthOrArraySize: u16 = 1,
    MipLevels: u16 = 1,
    Format: Format = .unknown,
    SampleDesc: SampleDesc = .{},
    Layout: TextureLayout,
    Flags: u32 = 0,

    pub fn buffer(size: u64) ResourceDesc {
        return .{ .Dimension = .buffer, .Width = size, .Layout = .row_major };
    }

    pub fn texture(size: [2]u32, format: Format, flags: u32) ResourceDesc {
        return .{ .Dimension = .texture2d, .Width = size[0], .Height = size[1], .Format = format, .Layout = .unknown, .Flags = flags };
    }
};

pub const ResourceStates = u32;
pub const resource_state = struct {
    pub const common: ResourceStates = 0;
    pub const vertex_and_constant_buffer: ResourceStates = 0x1;
    pub const render_target: ResourceStates = 0x4;
    pub const shader_resource: ResourceStates = 0x40 | 0x80;
    pub const copy_dest: ResourceStates = 0x400;
    pub const copy_source: ResourceStates = 0x800;
    pub const generic_read: ResourceStates = 0x1 | 0x2 | 0x40 | 0x80 | 0x200 | 0x800;
};

pub const ResourceBarrier = extern struct {
    Type: i32 = 0,
    Flags: i32 = 0,
    Transition: extern struct {
        pResource: *Resource,
        Subresource: u32 = 0xffffffff,
        StateBefore: ResourceStates,
        StateAfter: ResourceStates,
    },

    pub fn transition(resource: *Resource, before: ResourceStates, after: ResourceStates) ResourceBarrier {
        return .{ .Transition = .{ .pResource = resource, .StateBefore = before, .StateAfter = after } };
    }
};

pub const Range = extern struct { Begin: usize, End: usize };

pub const SubresourceFootprint = extern struct {
    Format: Format,
    Width: u32,
    Height: u32,
    Depth: u32 = 1,
    RowPitch: u32,
};

pub const PlacedSubresourceFootprint = extern struct {
    Offset: u64,
    Footprint: SubresourceFootprint,
};

pub const TextureCopyLocation = extern struct {
    pResource: *Resource,
    Type: i32,
    location: extern union {
        PlacedFootprint: PlacedSubresourceFootprint,
        SubresourceIndex: u32,
    },

    pub fn subresource(resource: *Resource) TextureCopyLocation {
        return .{ .pResource = resource, .Type = 0, .location = .{ .SubresourceIndex = 0 } };
    }

    pub fn placed(resource: *Resource, footprint: PlacedSubresourceFootprint) TextureCopyLocation {
        return .{ .pResource = resource, .Type = 1, .location = .{ .PlacedFootprint = footprint } };
    }
};

pub const Box = extern struct { left: u32, top: u32, front: u32 = 0, right: u32, bottom: u32, back: u32 = 1 };

pub const ShaderResourceViewDesc = extern struct {
    Format: Format,
    ViewDimension: i32 = 4,
    Shader4ComponentMapping: u32 = 0x1688,
    view: extern union {
        Buffer: extern struct { FirstElement: u64, NumElements: u32, StructureByteStride: u32, Flags: u32 },
        Texture2D: extern struct { MostDetailedMip: u32 = 0, MipLevels: u32 = 1, PlaneSlice: u32 = 0, ResourceMinLODClamp: f32 = 0 },
    } = .{ .Texture2D = .{} },
};

pub const ShaderBytecode = extern struct {
    pShaderBytecode: ?*const anyopaque = null,
    BytecodeLength: usize = 0,

    pub fn of(code: []const u8) ShaderBytecode {
        return .{ .pShaderBytecode = code.ptr, .BytecodeLength = code.len };
    }
};

pub const Blend = enum(i32) { zero = 1, one = 2, inv_src_alpha = 6 };

pub const RenderTargetBlendDesc = extern struct {
    BlendEnable: Bool = 0,
    LogicOpEnable: Bool = 0,
    SrcBlend: Blend = .one,
    DestBlend: Blend = .zero,
    BlendOp: i32 = 1,
    SrcBlendAlpha: Blend = .one,
    DestBlendAlpha: Blend = .zero,
    BlendOpAlpha: i32 = 1,
    LogicOp: i32 = 4,
    RenderTargetWriteMask: u8 = 0xf,
};

pub const BlendDesc = extern struct {
    AlphaToCoverageEnable: Bool = 0,
    IndependentBlendEnable: Bool = 0,
    RenderTarget: [8]RenderTargetBlendDesc = @splat(.{}),
};

pub const RasterizerDesc = extern struct {
    FillMode: i32 = 3,
    CullMode: i32 = 1,
    FrontCounterClockwise: Bool = 0,
    DepthBias: i32 = 0,
    DepthBiasClamp: f32 = 0,
    SlopeScaledDepthBias: f32 = 0,
    DepthClipEnable: Bool = 1,
    MultisampleEnable: Bool = 0,
    AntialiasedLineEnable: Bool = 0,
    ForcedSampleCount: u32 = 0,
    ConservativeRaster: i32 = 0,
};

const DepthStencilOpDesc = extern struct { StencilFailOp: i32 = 1, StencilDepthFailOp: i32 = 1, StencilPassOp: i32 = 1, StencilFunc: i32 = 8 };

pub const DepthStencilDesc = extern struct {
    DepthEnable: Bool = 0,
    DepthWriteMask: i32 = 0,
    DepthFunc: i32 = 8,
    StencilEnable: Bool = 0,
    StencilReadMask: u8 = 0xff,
    StencilWriteMask: u8 = 0xff,
    FrontFace: DepthStencilOpDesc = .{},
    BackFace: DepthStencilOpDesc = .{},
};

pub const InputElementDesc = extern struct {
    SemanticName: [*:0]const u8,
    SemanticIndex: u32,
    Format: Format,
    InputSlot: u32 = 0,
    AlignedByteOffset: u32,
    InputSlotClass: i32 = 1,
    InstanceDataStepRate: u32 = 1,
};

pub const InputLayoutDesc = extern struct {
    pInputElementDescs: ?[*]const InputElementDesc = null,
    NumElements: u32 = 0,
};

const StreamOutputDesc = extern struct {
    pSODeclaration: ?*const anyopaque = null,
    NumEntries: u32 = 0,
    pBufferStrides: ?*const u32 = null,
    NumStrides: u32 = 0,
    RasterizedStream: u32 = 0,
};

const CachedPipelineState = extern struct { pCachedBlob: ?*const anyopaque = null, CachedBlobSizeInBytes: usize = 0 };

pub const primitive_topology_type_triangle: i32 = 3;
pub const primitive_topology_triangle_strip: i32 = 5;

pub const GraphicsPipelineStateDesc = extern struct {
    pRootSignature: *RootSignature,
    VS: ShaderBytecode,
    PS: ShaderBytecode,
    DS: ShaderBytecode = .{},
    HS: ShaderBytecode = .{},
    GS: ShaderBytecode = .{},
    StreamOutput: StreamOutputDesc = .{},
    BlendState: BlendDesc,
    SampleMask: u32 = 0xffffffff,
    RasterizerState: RasterizerDesc = .{},
    DepthStencilState: DepthStencilDesc = .{},
    InputLayout: InputLayoutDesc,
    IBStripCutValue: i32 = 0,
    PrimitiveTopologyType: i32 = primitive_topology_type_triangle,
    NumRenderTargets: u32 = 1,
    RTVFormats: [8]Format,
    DSVFormat: Format = .unknown,
    SampleDesc: SampleDesc = .{},
    NodeMask: u32 = 0,
    CachedPSO: CachedPipelineState = .{},
    Flags: i32 = 0,
};

pub const DescriptorRange = extern struct {
    RangeType: i32,
    NumDescriptors: u32,
    BaseShaderRegister: u32,
    RegisterSpace: u32,
    OffsetInDescriptorsFromTableStart: u32 = 0,
};

pub const descriptor_range_type_srv: i32 = 0;
pub const root_parameter_type_descriptor_table: i32 = 0;
pub const root_parameter_type_cbv: i32 = 2;

pub const RootParameter = extern struct {
    ParameterType: i32,
    parameter: extern union {
        DescriptorTable: extern struct { NumDescriptorRanges: u32, pDescriptorRanges: [*]const DescriptorRange },
        Descriptor: extern struct { ShaderRegister: u32, RegisterSpace: u32 },
    },
    ShaderVisibility: i32 = 0,
};

pub const StaticSamplerDesc = extern struct {
    Filter: i32,
    AddressU: i32,
    AddressV: i32,
    AddressW: i32,
    MipLODBias: f32 = 0,
    MaxAnisotropy: u32 = 1,
    ComparisonFunc: i32 = 1,
    BorderColor: i32 = 0,
    MinLOD: f32 = 0,
    MaxLOD: f32 = std.math.floatMax(f32),
    ShaderRegister: u32,
    RegisterSpace: u32,
    ShaderVisibility: i32 = 0,
};

pub const filter_min_mag_mip_linear: i32 = 0x15;
pub const texture_address_mode_clamp: i32 = 3;

pub const RootSignatureDesc = extern struct {
    NumParameters: u32,
    pParameters: [*]const RootParameter,
    NumStaticSamplers: u32,
    pStaticSamplers: [*]const StaticSamplerDesc,
    Flags: u32,
};

pub const root_signature_flag_allow_input_assembler_input_layout: u32 = 0x1;
pub const root_signature_version_1: i32 = 0x1;

pub const Viewport = extern struct { TopLeftX: f32 = 0, TopLeftY: f32 = 0, Width: f32, Height: f32, MinDepth: f32 = 0, MaxDepth: f32 = 1 };
pub const Rect = extern struct { left: i32, top: i32, right: i32, bottom: i32 };
pub const VertexBufferView = extern struct { BufferLocation: u64, SizeInBytes: u32, StrideInBytes: u32 };

pub const message_severity_error: i32 = 1;

pub const Message = extern struct {
    Category: i32,
    Severity: i32,
    ID: i32,
    pDescription: [*]const u8,
    DescriptionByteLength: usize,
};

const FeatureLevels = extern struct {
    NumFeatureLevels: u32,
    pFeatureLevelsRequested: [*]const i32,
    MaxSupportedFeatureLevel: i32 = 0,

    const feature = 2;
};

/// Methods returning a struct return it through a pointer passed after
/// `this`, as Microsoft's C++ ABI does.
pub const Device = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("189819f1-1db6-4b57-be54-1821339b85f7");

    const VTable = extern struct {
        QueryInterface: *const fn (*Device, *const Guid, Out) callconv(winapi) HRESULT,
        AddRef: *const fn (*Device) callconv(winapi) u32,
        Release: *const fn (*Device) callconv(winapi) u32,
        object_to_get_node_count: [5]Placeholder,
        CreateCommandQueue: *const fn (*Device, *const CommandQueueDesc, *const Guid, Out) callconv(winapi) HRESULT,
        CreateCommandAllocator: *const fn (*Device, CommandListType, *const Guid, Out) callconv(winapi) HRESULT,
        CreateGraphicsPipelineState: *const fn (*Device, *const GraphicsPipelineStateDesc, *const Guid, Out) callconv(winapi) HRESULT,
        CreateComputePipelineState: Placeholder,
        CreateCommandList: *const fn (*Device, u32, CommandListType, *CommandAllocator, ?*PipelineState, *const Guid, Out) callconv(winapi) HRESULT,
        CheckFeatureSupport: *const fn (*Device, i32, *anyopaque, u32) callconv(winapi) HRESULT,
        CreateDescriptorHeap: *const fn (*Device, *const DescriptorHeapDesc, *const Guid, Out) callconv(winapi) HRESULT,
        GetDescriptorHandleIncrementSize: *const fn (*Device, DescriptorHeapType) callconv(winapi) u32,
        CreateRootSignature: *const fn (*Device, u32, *const anyopaque, usize, *const Guid, Out) callconv(winapi) HRESULT,
        CreateConstantBufferView: Placeholder,
        CreateShaderResourceView: *const fn (*Device, ?*Resource, ?*const ShaderResourceViewDesc, CpuDescriptorHandle) callconv(winapi) void,
        CreateUnorderedAccessView: Placeholder,
        CreateRenderTargetView: *const fn (*Device, ?*Resource, ?*const anyopaque, CpuDescriptorHandle) callconv(winapi) void,
        depth_stencil_view_to_copy_descriptors: [3]Placeholder,
        CopyDescriptorsSimple: *const fn (*Device, u32, CpuDescriptorHandle, CpuDescriptorHandle, DescriptorHeapType) callconv(winapi) void,
        GetResourceAllocationInfo: *const fn (*Device, *ResourceAllocationInfo, u32, u32, [*]const ResourceDesc) callconv(winapi) *ResourceAllocationInfo,
        GetCustomHeapProperties: Placeholder,
        CreateCommittedResource: *const fn (*Device, *const HeapProperties, u32, *const ResourceDesc, ResourceStates, ?*const anyopaque, *const Guid, Out) callconv(winapi) HRESULT,
        heap_to_evict: [8]Placeholder,
        CreateFence: *const fn (*Device, u64, u32, *const Guid, Out) callconv(winapi) HRESULT,
        GetDeviceRemovedReason: *const fn (*Device) callconv(winapi) HRESULT,
        copyable_footprints_to_get_resource_tiling: [5]Placeholder,
        GetAdapterLuid: *const fn (*Device, *Luid) callconv(winapi) *Luid,
    };

    const ResourceAllocationInfo = extern struct { SizeInBytes: u64, Alignment: u64 };

    pub fn addReference(device: *Device) void {
        _ = device.vtable.AddRef(device);
    }

    pub fn supportsFeatureLevel(device: *Device, level: i32) bool {
        const requested = [1]i32{level};
        var levels: FeatureLevels = .{ .NumFeatureLevels = requested.len, .pFeatureLevelsRequested = &requested };
        return succeeded(device.vtable.CheckFeatureSupport(device, FeatureLevels.feature, &levels, @sizeOf(FeatureLevels))) and levels.MaxSupportedFeatureLevel >= level;
    }

    /// Null of a resource the device would refuse.
    pub fn allocationSize(device: *Device, desc: ResourceDesc) ?u64 {
        const descs = [1]ResourceDesc{desc};
        var info: ResourceAllocationInfo = undefined;
        const size = device.vtable.GetResourceAllocationInfo(device, &info, 0, descs.len, &descs).SizeInBytes;
        return if (size == std.math.maxInt(u64)) null else size;
    }

    pub fn adapterLuid(device: *Device) Luid {
        var luid: Luid = undefined;
        return device.vtable.GetAdapterLuid(device, &luid).*;
    }

    pub fn queryInfoQueue(device: *Device, info_queue: *?*InfoQueue) HRESULT {
        return device.vtable.QueryInterface(device, &InfoQueue.iid, @ptrCast(info_queue));
    }

    pub fn createCommandQueue(device: *Device, desc: CommandQueueDesc, queue: *?*CommandQueue) HRESULT {
        return device.vtable.CreateCommandQueue(device, &desc, &CommandQueue.iid, @ptrCast(queue));
    }

    pub fn createCommandAllocator(device: *Device, list_type: CommandListType, allocator: *?*CommandAllocator) HRESULT {
        return device.vtable.CreateCommandAllocator(device, list_type, &CommandAllocator.iid, @ptrCast(allocator));
    }

    pub fn createGraphicsPipelineState(device: *Device, desc: *const GraphicsPipelineStateDesc, state: *?*PipelineState) HRESULT {
        return device.vtable.CreateGraphicsPipelineState(device, desc, &PipelineState.iid, @ptrCast(state));
    }

    pub fn createCommandList(device: *Device, list_type: CommandListType, allocator: *CommandAllocator, list: *?*GraphicsCommandList) HRESULT {
        return device.vtable.CreateCommandList(device, 0, list_type, allocator, null, &GraphicsCommandList.iid, @ptrCast(list));
    }

    pub fn createDescriptorHeap(device: *Device, desc: DescriptorHeapDesc, heap: *?*DescriptorHeap) HRESULT {
        return device.vtable.CreateDescriptorHeap(device, &desc, &DescriptorHeap.iid, @ptrCast(heap));
    }

    pub fn descriptorIncrement(device: *Device, heap_type: DescriptorHeapType) u32 {
        return device.vtable.GetDescriptorHandleIncrementSize(device, heap_type);
    }

    pub fn createRootSignature(device: *Device, serialized: []const u8, signature: *?*RootSignature) HRESULT {
        return device.vtable.CreateRootSignature(device, 0, serialized.ptr, serialized.len, &RootSignature.iid, @ptrCast(signature));
    }

    pub fn createShaderResourceView(device: *Device, resource: ?*Resource, desc: ?*const ShaderResourceViewDesc, destination: CpuDescriptorHandle) void {
        device.vtable.CreateShaderResourceView(device, resource, desc, destination);
    }

    pub fn createRenderTargetView(device: *Device, resource: *Resource, destination: CpuDescriptorHandle) void {
        device.vtable.CreateRenderTargetView(device, resource, null, destination);
    }

    pub fn copyDescriptor(device: *Device, destination: CpuDescriptorHandle, source: CpuDescriptorHandle) void {
        device.vtable.CopyDescriptorsSimple(device, 1, destination, source, .cbv_srv_uav);
    }

    pub fn createCommittedResource(device: *Device, heap: HeapType, desc: ResourceDesc, initial_state: ResourceStates, resource: *?*Resource) HRESULT {
        const properties: HeapProperties = .{ .Type = heap };
        return device.vtable.CreateCommittedResource(device, &properties, 0, &desc, initial_state, null, &Resource.iid, @ptrCast(resource));
    }

    pub fn createFence(device: *Device, fence: *?*Fence) HRESULT {
        return device.vtable.CreateFence(device, 0, 0, &Fence.iid, @ptrCast(fence));
    }

    pub fn removedReason(device: *Device) HRESULT {
        return device.vtable.GetDeviceRemovedReason(device);
    }
};

pub const CommandQueue = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("0ec870a6-5d7e-4c22-8cfc-5baae07616ed");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*CommandQueue) callconv(winapi) u32,
        object_to_copy_tile_mappings: [7]Placeholder,
        ExecuteCommandLists: *const fn (*CommandQueue, u32, [*]const *GraphicsCommandList) callconv(winapi) void,
        markers: [3]Placeholder,
        Signal: *const fn (*CommandQueue, *Fence, u64) callconv(winapi) HRESULT,
        Wait: *const fn (*CommandQueue, *Fence, u64) callconv(winapi) HRESULT,
    };

    pub fn execute(queue: *CommandQueue, list: *GraphicsCommandList) void {
        const lists = [1]*GraphicsCommandList{list};
        queue.vtable.ExecuteCommandLists(queue, 1, &lists);
    }

    pub fn signal(queue: *CommandQueue, fence: *Fence, value: u64) HRESULT {
        return queue.vtable.Signal(queue, fence, value);
    }

    pub fn wait(queue: *CommandQueue, fence: *Fence, value: u64) HRESULT {
        return queue.vtable.Wait(queue, fence, value);
    }
};

pub const CommandAllocator = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("6102dee4-af59-4b09-b999-b44d73f09b24");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*CommandAllocator) callconv(winapi) u32,
        object_to_get_device: [5]Placeholder,
        Reset: *const fn (*CommandAllocator) callconv(winapi) HRESULT,
    };

    pub fn reset(allocator: *CommandAllocator) HRESULT {
        return allocator.vtable.Reset(allocator);
    }
};

pub const Fence = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("0a753dcf-c4d8-4b91-adf6-be5a60d95a76");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*Fence) callconv(winapi) u32,
        object_to_get_device: [5]Placeholder,
        GetCompletedValue: *const fn (*Fence) callconv(winapi) u64,
        SetEventOnCompletion: *const fn (*Fence, u64, Handle) callconv(winapi) HRESULT,
    };

    pub fn completedValue(fence: *Fence) u64 {
        return fence.vtable.GetCompletedValue(fence);
    }

    pub fn setEventOnCompletion(fence: *Fence, value: u64, event: Handle) HRESULT {
        return fence.vtable.SetEventOnCompletion(fence, value, event);
    }
};

pub const GraphicsCommandList = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("5b160d0f-ac1b-4185-8ba8-b3ae42a5a455");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*GraphicsCommandList) callconv(winapi) u32,
        object_to_get_type: [6]Placeholder,
        Close: *const fn (*GraphicsCommandList) callconv(winapi) HRESULT,
        Reset: *const fn (*GraphicsCommandList, *CommandAllocator, ?*PipelineState) callconv(winapi) HRESULT,
        ClearState: Placeholder,
        DrawInstanced: *const fn (*GraphicsCommandList, u32, u32, u32, u32) callconv(winapi) void,
        DrawIndexedInstanced: Placeholder,
        Dispatch: Placeholder,
        CopyBufferRegion: *const fn (*GraphicsCommandList, *Resource, u64, *Resource, u64, u64) callconv(winapi) void,
        CopyTextureRegion: *const fn (*GraphicsCommandList, *const TextureCopyLocation, u32, u32, u32, *const TextureCopyLocation, ?*const Box) callconv(winapi) void,
        copy_resource_to_resolve_subresource: [3]Placeholder,
        IASetPrimitiveTopology: *const fn (*GraphicsCommandList, i32) callconv(winapi) void,
        RSSetViewports: *const fn (*GraphicsCommandList, u32, [*]const Viewport) callconv(winapi) void,
        RSSetScissorRects: *const fn (*GraphicsCommandList, u32, [*]const Rect) callconv(winapi) void,
        blend_factor_and_stencil_reference: [2]Placeholder,
        SetPipelineState: *const fn (*GraphicsCommandList, *PipelineState) callconv(winapi) void,
        ResourceBarrier: *const fn (*GraphicsCommandList, u32, [*]const ResourceBarrier) callconv(winapi) void,
        ExecuteBundle: Placeholder,
        SetDescriptorHeaps: *const fn (*GraphicsCommandList, u32, [*]const *DescriptorHeap) callconv(winapi) void,
        SetComputeRootSignature: Placeholder,
        SetGraphicsRootSignature: *const fn (*GraphicsCommandList, *RootSignature) callconv(winapi) void,
        SetComputeRootDescriptorTable: Placeholder,
        SetGraphicsRootDescriptorTable: *const fn (*GraphicsCommandList, u32, GpuDescriptorHandle) callconv(winapi) void,
        root_constants_to_compute_root_constant_buffer_view: [5]Placeholder,
        SetGraphicsRootConstantBufferView: *const fn (*GraphicsCommandList, u32, u64) callconv(winapi) void,
        root_views_to_index_buffer: [5]Placeholder,
        IASetVertexBuffers: *const fn (*GraphicsCommandList, u32, u32, ?[*]const VertexBufferView) callconv(winapi) void,
        SOSetTargets: Placeholder,
        OMSetRenderTargets: *const fn (*GraphicsCommandList, u32, [*]const CpuDescriptorHandle, Bool, ?*const CpuDescriptorHandle) callconv(winapi) void,
        ClearDepthStencilView: Placeholder,
        ClearRenderTargetView: *const fn (*GraphicsCommandList, CpuDescriptorHandle, *const [4]f32, u32, ?[*]const Rect) callconv(winapi) void,
    };

    pub fn close(list: *GraphicsCommandList) HRESULT {
        return list.vtable.Close(list);
    }

    pub fn reset(list: *GraphicsCommandList, allocator: *CommandAllocator) HRESULT {
        return list.vtable.Reset(list, allocator, null);
    }

    pub fn drawInstanced(list: *GraphicsCommandList, vertex_count: u32, instance_count: u32) void {
        list.vtable.DrawInstanced(list, vertex_count, instance_count, 0, 0);
    }

    pub fn copyBufferRegion(list: *GraphicsCommandList, destination: *Resource, destination_offset: u64, source: *Resource, source_offset: u64, byte_count: u64) void {
        list.vtable.CopyBufferRegion(list, destination, destination_offset, source, source_offset, byte_count);
    }

    pub fn copyTextureRegion(list: *GraphicsCommandList, destination: TextureCopyLocation, x: u32, y: u32, source: TextureCopyLocation, source_box: ?Box) void {
        list.vtable.CopyTextureRegion(list, &destination, x, y, 0, &source, if (source_box) |*box| box else null);
    }

    pub fn setPrimitiveTopology(list: *GraphicsCommandList, topology: i32) void {
        list.vtable.IASetPrimitiveTopology(list, topology);
    }

    pub fn setViewport(list: *GraphicsCommandList, viewport: Viewport) void {
        const viewports = [1]Viewport{viewport};
        list.vtable.RSSetViewports(list, 1, &viewports);
    }

    pub fn setScissorRect(list: *GraphicsCommandList, rect: Rect) void {
        const rects = [1]Rect{rect};
        list.vtable.RSSetScissorRects(list, 1, &rects);
    }

    pub fn setPipelineState(list: *GraphicsCommandList, state: *PipelineState) void {
        list.vtable.SetPipelineState(list, state);
    }

    pub fn resourceBarrier(list: *GraphicsCommandList, barriers: []const ResourceBarrier) void {
        if (barriers.len != 0) list.vtable.ResourceBarrier(list, @intCast(barriers.len), barriers.ptr);
    }

    pub fn setDescriptorHeap(list: *GraphicsCommandList, heap: *DescriptorHeap) void {
        const heaps = [1]*DescriptorHeap{heap};
        list.vtable.SetDescriptorHeaps(list, 1, &heaps);
    }

    pub fn setGraphicsRootSignature(list: *GraphicsCommandList, signature: *RootSignature) void {
        list.vtable.SetGraphicsRootSignature(list, signature);
    }

    pub fn setGraphicsRootDescriptorTable(list: *GraphicsCommandList, parameter: u32, table: GpuDescriptorHandle) void {
        list.vtable.SetGraphicsRootDescriptorTable(list, parameter, table);
    }

    pub fn setGraphicsRootConstantBufferView(list: *GraphicsCommandList, parameter: u32, address: u64) void {
        list.vtable.SetGraphicsRootConstantBufferView(list, parameter, address);
    }

    pub fn setVertexBuffer(list: *GraphicsCommandList, view: VertexBufferView) void {
        const views = [1]VertexBufferView{view};
        list.vtable.IASetVertexBuffers(list, 0, 1, &views);
    }

    pub fn setRenderTarget(list: *GraphicsCommandList, target: CpuDescriptorHandle) void {
        const targets = [1]CpuDescriptorHandle{target};
        list.vtable.OMSetRenderTargets(list, 1, &targets, 0, null);
    }

    pub fn clearRenderTargetView(list: *GraphicsCommandList, target: CpuDescriptorHandle, color: [4]f32) void {
        list.vtable.ClearRenderTargetView(list, target, &color, 0, null);
    }
};

pub const DescriptorHeap = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("8efb471d-616c-4f49-90f7-127bb763fa51");

    /// Each handle is a struct, which Microsoft's C++ ABI returns through
    /// a pointer passed after `this`, not in a register.
    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*DescriptorHeap) callconv(winapi) u32,
        object_to_get_desc: [6]Placeholder,
        GetCPUDescriptorHandleForHeapStart: *const fn (*DescriptorHeap, *CpuDescriptorHandle) callconv(winapi) *CpuDescriptorHandle,
        GetGPUDescriptorHandleForHeapStart: *const fn (*DescriptorHeap, *GpuDescriptorHandle) callconv(winapi) *GpuDescriptorHandle,
    };

    pub fn cpuStart(heap: *DescriptorHeap) CpuDescriptorHandle {
        var handle: CpuDescriptorHandle = undefined;
        return heap.vtable.GetCPUDescriptorHandleForHeapStart(heap, &handle).*;
    }

    pub fn gpuStart(heap: *DescriptorHeap) GpuDescriptorHandle {
        var handle: GpuDescriptorHandle = undefined;
        return heap.vtable.GetGPUDescriptorHandleForHeapStart(heap, &handle).*;
    }
};

pub const Resource = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("696442be-a72e-4059-bc79-5b5c98040fad");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*Resource) callconv(winapi) u32,
        object_to_get_device: [5]Placeholder,
        Map: *const fn (*Resource, u32, ?*const Range, *?[*]u8) callconv(winapi) HRESULT,
        Unmap: *const fn (*Resource, u32, ?*const Range) callconv(winapi) void,
        GetDesc: Placeholder,
        GetGPUVirtualAddress: *const fn (*Resource) callconv(winapi) u64,
    };

    /// `read` is the range the CPU reads: none of an upload buffer.
    pub fn map(resource: *Resource, read: ?Range, mapped: *?[*]u8) HRESULT {
        return resource.vtable.Map(resource, 0, if (read) |*range| range else null, mapped);
    }

    pub fn gpuAddress(resource: *Resource) u64 {
        return resource.vtable.GetGPUVirtualAddress(resource);
    }
};

pub const RootSignature = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("c54a6b66-72df-4ee8-8be5-a946a1429214");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*RootSignature) callconv(winapi) u32,
    };
};

pub const PipelineState = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("765a30f3-f624-4c6f-a828-ace948622445");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*PipelineState) callconv(winapi) u32,
    };
};

pub const Blob = extern struct {
    vtable: *const VTable,

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*Blob) callconv(winapi) u32,
        GetBufferPointer: *const fn (*Blob) callconv(winapi) [*]const u8,
        GetBufferSize: *const fn (*Blob) callconv(winapi) usize,
    };

    pub fn bytes(blob: *Blob) []const u8 {
        return blob.vtable.GetBufferPointer(blob)[0..blob.vtable.GetBufferSize(blob)];
    }
};

pub const Debug = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("344488b7-6846-474b-b989-f027448245e0");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*Debug) callconv(winapi) u32,
        EnableDebugLayer: *const fn (*Debug) callconv(winapi) void,
    };

    pub fn enableDebugLayer(debug: *Debug) void {
        debug.vtable.EnableDebugLayer(debug);
    }
};

pub const InfoQueue = extern struct {
    vtable: *const VTable,

    pub const iid: Guid = .parse("0742a90b-c387-483f-b946-30a7e4e61458");

    const VTable = extern struct {
        QueryInterface: Placeholder,
        AddRef: Placeholder,
        Release: *const fn (*InfoQueue) callconv(winapi) u32,
        SetMessageCountLimit: Placeholder,
        ClearStoredMessages: *const fn (*InfoQueue) callconv(winapi) void,
        GetMessage: *const fn (*InfoQueue, u64, ?*Message, *usize) callconv(winapi) HRESULT,
        storage_filter_counts: [2]Placeholder,
        GetNumStoredMessages: *const fn (*InfoQueue) callconv(winapi) u64,
    };

    pub fn storedCount(info_queue: *InfoQueue) u64 {
        return info_queue.vtable.GetNumStoredMessages(info_queue);
    }

    pub fn message(info_queue: *InfoQueue, index: u64, storage: []align(@alignOf(Message)) u8) ?*const Message {
        var length: usize = 0;
        if (!succeeded(info_queue.vtable.GetMessage(info_queue, index, null, &length)) or length > storage.len) return null;
        const into: *Message = @ptrCast(storage.ptr);
        return if (succeeded(info_queue.vtable.GetMessage(info_queue, index, into, &length))) into else null;
    }

    pub fn clear(info_queue: *InfoQueue) void {
        info_queue.vtable.ClearStoredMessages(info_queue);
    }
};

/// Loaded at run time; nothing is linked.
pub const Library = struct {
    d3d12: Handle,
    dxgi: Handle,
    createDevice: *const fn (?*Adapter1, i32, *const Guid, Out) callconv(winapi) HRESULT,
    getDebugInterface: *const fn (*const Guid, Out) callconv(winapi) HRESULT,
    serializeRootSignature: *const fn (*const RootSignatureDesc, i32, *?*Blob, ?*?*Blob) callconv(winapi) HRESULT,
    createFactory2: *const fn (u32, *const Guid, Out) callconv(winapi) HRESULT,

    pub const Missing = union(enum) {
        library: []const u8,
        entry_point: []const u8,
    };

    const EntryPoint = struct { field: []const u8, in_dxgi: bool, symbol: [:0]const u8 };
    const entry_points = [_]EntryPoint{
        .{ .field = "createDevice", .in_dxgi = false, .symbol = "D3D12CreateDevice" },
        .{ .field = "getDebugInterface", .in_dxgi = false, .symbol = "D3D12GetDebugInterface" },
        .{ .field = "serializeRootSignature", .in_dxgi = false, .symbol = "D3D12SerializeRootSignature" },
        .{ .field = "createFactory2", .in_dxgi = true, .symbol = "CreateDXGIFactory2" },
    };

    pub fn load(missing: *Missing) ?Library {
        if (!is_windows) unreachable;
        const d3d12 = kernel32.LoadLibraryW(std.unicode.utf8ToUtf16LeStringLiteral("d3d12.dll")) orelse {
            missing.* = .{ .library = "d3d12.dll" };
            return null;
        };
        const dxgi = kernel32.LoadLibraryW(std.unicode.utf8ToUtf16LeStringLiteral("dxgi.dll")) orelse {
            _ = kernel32.FreeLibrary(d3d12);
            missing.* = .{ .library = "dxgi.dll" };
            return null;
        };
        var library: Library = .{ .d3d12 = d3d12, .dxgi = dxgi, .createDevice = undefined, .getDebugInterface = undefined, .serializeRootSignature = undefined, .createFactory2 = undefined };
        inline for (entry_points) |entry_point| {
            const address = kernel32.GetProcAddress(if (entry_point.in_dxgi) dxgi else d3d12, entry_point.symbol) orelse {
                library.unload();
                missing.* = .{ .entry_point = entry_point.symbol };
                return null;
            };
            @field(library, entry_point.field) = @ptrCast(@alignCast(address));
        }
        return library;
    }

    pub fn unload(library: *const Library) void {
        if (!is_windows) unreachable;
        _ = kernel32.FreeLibrary(library.dxgi);
        _ = kernel32.FreeLibrary(library.d3d12);
    }
};

/// DirectComposition and user32, loaded with the first window.
pub const WindowLibrary = struct {
    dcomp: Handle,
    user32: Handle,
    createCompositionDevice: *const fn (?*anyopaque, *const Guid, Out) callconv(winapi) HRESULT,
    isWindow: *const fn (?Handle) callconv(winapi) Bool,
    getClientRect: *const fn (Handle, *Rect) callconv(winapi) Bool,

    const EntryPoint = struct { field: []const u8, in_user32: bool, symbol: [:0]const u8 };
    const entry_points = [_]EntryPoint{
        .{ .field = "createCompositionDevice", .in_user32 = false, .symbol = "DCompositionCreateDevice2" },
        .{ .field = "isWindow", .in_user32 = true, .symbol = "IsWindow" },
        .{ .field = "getClientRect", .in_user32 = true, .symbol = "GetClientRect" },
    };

    pub fn load(missing: *Library.Missing) ?WindowLibrary {
        if (!is_windows) unreachable;
        const dcomp = kernel32.LoadLibraryW(std.unicode.utf8ToUtf16LeStringLiteral("dcomp.dll")) orelse {
            missing.* = .{ .library = "dcomp.dll" };
            return null;
        };
        const user32 = kernel32.LoadLibraryW(std.unicode.utf8ToUtf16LeStringLiteral("user32.dll")) orelse {
            _ = kernel32.FreeLibrary(dcomp);
            missing.* = .{ .library = "user32.dll" };
            return null;
        };
        var library: WindowLibrary = .{ .dcomp = dcomp, .user32 = user32, .createCompositionDevice = undefined, .isWindow = undefined, .getClientRect = undefined };
        inline for (entry_points) |entry_point| {
            const address = kernel32.GetProcAddress(if (entry_point.in_user32) user32 else dcomp, entry_point.symbol) orelse {
                library.unload();
                missing.* = .{ .entry_point = entry_point.symbol };
                return null;
            };
            @field(library, entry_point.field) = @ptrCast(@alignCast(address));
        }
        return library;
    }

    pub fn unload(library: *const WindowLibrary) void {
        if (!is_windows) unreachable;
        _ = kernel32.FreeLibrary(library.user32);
        _ = kernel32.FreeLibrary(library.dcomp);
    }

    pub fn createDevice(library: *const WindowLibrary, device: *?*CompositionDevice) HRESULT {
        return library.createCompositionDevice(null, &CompositionDevice.iid, @ptrCast(device));
    }

    pub fn windowExists(library: *const WindowLibrary, window: Handle) bool {
        return library.isWindow(window) != 0;
    }

    pub fn clientSize(library: *const WindowLibrary, window: Handle) ?[2]u32 {
        var rect: Rect = undefined;
        if (library.getClientRect(window, &rect) == 0) return null;
        return .{ @intCast(@max(0, rect.right - rect.left)), @intCast(@max(0, rect.bottom - rect.top)) };
    }
};

pub const Event = struct {
    handle: Handle,

    pub fn create() ?Event {
        if (!is_windows) unreachable;
        return .{ .handle = kernel32.CreateEventW(null, 0, 0, null) orelse return null };
    }

    pub fn destroy(event: Event) void {
        if (!is_windows) unreachable;
        _ = kernel32.CloseHandle(event.handle);
    }

    /// False on timeout.
    pub fn wait(event: Event, milliseconds: u32) bool {
        if (!is_windows) unreachable;
        const wait_object_0 = 0;
        return kernel32.WaitForSingleObject(event.handle, milliseconds) == wait_object_0;
    }
};

/// ASCII case ignored.
pub fn environmentIs(comptime name: []const u8, comptime value: []const u8) bool {
    if (!is_windows) unreachable;
    var found: [value.len + 1]u16 = undefined;
    const length = kernel32.GetEnvironmentVariableW(std.unicode.utf8ToUtf16LeStringLiteral(name), &found, found.len);
    if (length != value.len) return false;
    for (found[0..value.len], value) |unit, letter| {
        if (unit > 0x7f or std.ascii.toLower(@intCast(unit)) != std.ascii.toLower(letter)) return false;
    }
    return true;
}

const kernel32 = if (is_windows) struct {
    extern "kernel32" fn LoadLibraryW(name: [*:0]const u16) callconv(winapi) ?Handle;
    extern "kernel32" fn FreeLibrary(module: Handle) callconv(winapi) Bool;
    extern "kernel32" fn GetProcAddress(module: Handle, name: [*:0]const u8) callconv(winapi) ?*const anyopaque;
    extern "kernel32" fn CreateEventW(attributes: ?*anyopaque, manual_reset: Bool, initial_state: Bool, name: ?[*:0]const u16) callconv(winapi) ?Handle;
    extern "kernel32" fn WaitForSingleObject(handle: Handle, milliseconds: u32) callconv(winapi) u32;
    extern "kernel32" fn CloseHandle(handle: Handle) callconv(winapi) Bool;
    extern "kernel32" fn GetEnvironmentVariableW(name: [*:0]const u16, buffer: [*]u16, size: u32) callconv(winapi) u32;
} else struct {};

comptime {
    if (@sizeOf(usize) == 8) {
        std.debug.assert(@sizeOf(GraphicsPipelineStateDesc) == 656);
        std.debug.assert(@sizeOf(ShaderResourceViewDesc) == 40);
        std.debug.assert(@sizeOf(TextureCopyLocation) == 48);
        std.debug.assert(@sizeOf(ResourceBarrier) == 32);
        std.debug.assert(@sizeOf(RootParameter) == 32);
        std.debug.assert(@sizeOf(ResourceDesc) == 56);
        std.debug.assert(@sizeOf(AdapterDesc1) == 312);
        std.debug.assert(@offsetOf(GraphicsCommandList.VTable, "ClearRenderTargetView") == 48 * 8);
        std.debug.assert(@offsetOf(Device.VTable, "GetDeviceRemovedReason") == 37 * 8);
        std.debug.assert(@offsetOf(Device.VTable, "GetAdapterLuid") == 43 * 8);
        std.debug.assert(@offsetOf(Adapter3.VTable, "QueryVideoMemoryInfo") == 14 * 8);
        std.debug.assert(@offsetOf(Factory6.VTable, "EnumAdapterByGpuPreference") == 29 * 8);
        std.debug.assert(@offsetOf(CommandQueue.VTable, "Signal") == 14 * 8);
        std.debug.assert(@offsetOf(Resource.VTable, "GetGPUVirtualAddress") == 11 * 8);
        std.debug.assert(@offsetOf(InfoQueue.VTable, "GetNumStoredMessages") == 8 * 8);
        std.debug.assert(@offsetOf(Factory6.VTable, "CreateSwapChainForComposition") == 24 * 8);
        std.debug.assert(@sizeOf(SwapChainDesc1) == 48);
        std.debug.assert(@offsetOf(SwapChain3.VTable, "ResizeBuffers") == 13 * 8);
        std.debug.assert(@offsetOf(SwapChain3.VTable, "GetCurrentBackBufferIndex") == 36 * 8);
        std.debug.assert(@offsetOf(SwapChain3.VTable, "SetColorSpace1") == 38 * 8);
        std.debug.assert(@offsetOf(CompositionDevice.VTable, "CreateVisual") == 7 * 8);
        std.debug.assert(@offsetOf(CompositionVisual.VTable, "SetContent") == 15 * 8);
    }
}
