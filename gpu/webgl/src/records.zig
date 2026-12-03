const std = @import("std");
const zui_gpu = @import("zui_gpu");

/// An absent instance buffer, uniform range, texture or scissor in a
/// record.
pub const none: u32 = std.math.maxInt(u32);

/// What each call into the executor answers.
pub const Status = enum(u32) {
    ok,
    /// The page has no `OffscreenCanvas`, or the canvas gives no WebGL 2
    /// context.
    missing,
    out_of_memory,
    context_lost,
    /// A texture's framebuffer is incomplete, or a canvas's drawing buffer
    /// is smaller than its size.
    unsupported,
    /// A shader did not compile, or a program did not link.
    rejected,
    /// WebGL raised an error this backend's calls should never cause.
    raised_error,
};

/// The executor's table an image lives in: a texture's, or a swapchain's,
/// an `offscreen` one's texture or the canvas's drawing buffer.
pub const ImageTable = enum(u32) { texture, swapchain };

pub const Load = enum(u32) { keep, clear };

pub const FailedStage = enum(u32) { vertex, fragment, link };

/// How a texture's texels are read back: as WebGL reads any color
/// buffer, RGBA in unsigned bytes, or in floats where it holds floats.
pub const ReadType = enum(u32) { unsigned_byte, float };

/// The instance attributes a program reads.
pub const AttributeSet = enum(u32) { none, color, extended_color };

/// Each is asked for at start; WebGL enables an extension only once it is
/// asked for.
pub const Extension = enum(u5) { EXT_color_buffer_float, EXT_float_blend, OES_texture_float_linear };

pub const StartReport = extern struct {
    context: u32,
    /// The registered canvas the context was made on, or `none` for an
    /// `OffscreenCanvas` of its own.
    canvas: u32,
    max_texture_side: u32,
    uniform_buffer_offset_alignment: u32,
    max_uniform_block_size: u32,
    /// Bit `n` set where extension `n` of `Extension` is enabled.
    extensions: u32,
    adapter_length: u32,
    adapter: [128]u8,

    pub fn has(report: *const StartReport, extension: Extension) bool {
        return report.extensions & (@as(u32, 1) << @intFromEnum(extension)) != 0;
    }

    pub fn adapterName(report: *const StartReport) []const u8 {
        return report.adapter[0..@min(report.adapter_length, report.adapter.len)];
    }
};

/// A pass of an execute, its draws `draw_count` records from
/// `first_draw`.
pub const PassRecord = extern struct {
    target_table: ImageTable,
    target_index: u32,
    load: Load,
    clear_color: [4]f32,
    first_draw: u32,
    draw_count: u32,
};

pub const BufferRangeRecord = extern struct {
    buffer: u32 = none,
    offset: u32 = 0,
    size: u32 = 0,
};

/// In the target's pixels as WebGL counts them, rows from the first
/// stored: a texture's from the top, a canvas's from the bottom. `x` is
/// `none` for a draw to every pixel.
pub const ScissorRecord = extern struct {
    x: u32 = none,
    y: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
};

pub const DrawRecord = extern struct {
    pipeline: u32,
    vertex_count: u32,
    instance_count: u32,
    instances: BufferRangeRecord,
    uniforms: [zui_gpu.max_uniform_bindings]BufferRangeRecord,
    /// Each a texture's index, or `none`.
    textures: [zui_gpu.max_texture_bindings]u32,
    scissor: ScissorRecord,
};

/// The unit textures are bound to while they are made and written, past
/// every slot a draw binds.
pub const setup_texture_unit = zui_gpu.max_texture_bindings;

/// WebGL's names for how a format's texels are stored and passed, and the
/// typed array that holds them.
pub const TexelNames = struct {
    internal_format: []const u8,
    format: []const u8,
    type: []const u8,
    array: []const u8,
};

pub fn texelNames(format: zui_gpu.TextureFormat) TexelNames {
    return switch (format) {
        .rgba8_unorm => .{ .internal_format = "RGBA8", .format = "RGBA", .type = "UNSIGNED_BYTE", .array = "Uint8Array" },
        .rg8_unorm => .{ .internal_format = "RG8", .format = "RG", .type = "UNSIGNED_BYTE", .array = "Uint8Array" },
        .rgba16_float => .{ .internal_format = "RGBA16F", .format = "RGBA", .type = "HALF_FLOAT", .array = "Uint16Array" },
        .rgba32_float => .{ .internal_format = "RGBA32F", .format = "RGBA", .type = "FLOAT", .array = "Float32Array" },
    };
}

pub const read_format = "RGBA";

pub const ReadNames = struct { type: []const u8, array: []const u8 };

pub fn readNames(read_type: ReadType) ReadNames {
    return switch (read_type) {
        .unsigned_byte => .{ .type = "UNSIGNED_BYTE", .array = "Uint8Array" },
        .float => .{ .type = "FLOAT", .array = "Float32Array" },
    };
}

pub fn bufferTarget(use: zui_gpu.BufferUse) []const u8 {
    return switch (use) {
        .instances => "ARRAY_BUFFER",
        .uniforms => "UNIFORM_BUFFER",
    };
}

/// The factors of `blendFuncSeparate`, the same for color and alpha.
pub const BlendFactors = struct { source: []const u8, destination: []const u8 };

pub fn blendFactors(blend: zui_gpu.Blend) BlendFactors {
    return switch (blend) {
        .premultiplied_over => .{ .source = "ONE", .destination = "ONE_MINUS_SRC_ALPHA" },
        .replace => .{ .source = "ZERO", .destination = "ONE_MINUS_SRC_ALPHA" },
    };
}

/// The context attribute `powerPreference`.
pub fn powerPreference(power: zui_gpu.PowerPreference) []const u8 {
    return switch (power) {
        .default => "default",
        .low_power => "low-power",
        .high_performance => "high-performance",
    };
}

/// How `vertexAttribPointer` or, for an integer, `vertexAttribIPointer`
/// reads an attribute.
pub const AttributeNames = struct {
    size: u32,
    type: []const u8,
    integer: bool,
    normalized: bool,
};

pub fn attributeNames(format: zui_gpu.pipelines.AttributeFormat) AttributeNames {
    return switch (format) {
        .uint8x4 => .{ .size = 4, .type = "UNSIGNED_BYTE", .integer = true, .normalized = false },
        .uint16x2 => .{ .size = 2, .type = "UNSIGNED_SHORT", .integer = true, .normalized = false },
        .uint16x4 => .{ .size = 4, .type = "UNSIGNED_SHORT", .integer = true, .normalized = false },
        .unorm8x4 => .{ .size = 4, .type = "UNSIGNED_BYTE", .integer = false, .normalized = true },
        .float16x4 => .{ .size = 4, .type = "HALF_FLOAT", .integer = false, .normalized = false },
        .float32x4 => .{ .size = 4, .type = "FLOAT", .integer = false, .normalized = false },
    };
}

pub fn attributesOf(set: AttributeSet) []const zui_gpu.pipelines.InstanceAttribute {
    return switch (set) {
        .none => &.{},
        .color => &color_attributes,
        .extended_color => &extended_color_attributes,
    };
}

const color_attributes = zui_gpu.pipelines.instanceAttributes(.color);
const extended_color_attributes = zui_gpu.pipelines.instanceAttributes(.extended_color);
