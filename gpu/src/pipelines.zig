//! The drawing stage's pipelines, made once after a backend starts, and
//! the one binding layout every pipeline is drawn with.
//!
//! ```zig
//! const drawing_pipelines = [_]zui_gpu.PipelineDescription{
//!     zui_gpu.pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float }),
//!     zui_gpu.pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float, .blend = .replace }),
//! };
//! try gpu.start(gpa, .{ .pipelines = &drawing_pipelines });
//! ```

const std = @import("std");
const zui = @import("zui");
const contract = @import("contract.zig");
const shader_sources = @import("shader_sources.zig");

/// The color type of the primitives a pipeline draws: `zui.Color` or
/// `zui.ExtendedColor`, as the context declares (`Ui.Color`).
pub const Colors = shader_sources.Colors;

pub const PrimitiveOptions = struct {
    colors: Colors = .color,
    target_format: contract.TextureFormat = .rgba8_unorm,
    /// `replace` draws a content stream's hole: a transparent, square
    /// rectangle that clears the target by its coverage.
    blend: contract.Blend = .premultiplied_over,
};

/// The pipeline that draws a batch of `zui_draw`'s primitives, every
/// kind and corner shape, as the CPU reference computes them: one
/// instance per primitive, `vertex_count` vertices each, bound as
/// `texture_slots`, `uniform_ranges` and `instanceAttributes` say.
pub fn primitives(comptime options: PrimitiveOptions) contract.PipelineDescription {
    const blending: shader_sources.Blending = switch (options.blend) {
        .premultiplied_over => .premultiplied_over,
        .replace => .replace,
    };
    const vertex: shader_sources.Variant = comptime .of(.vertex, options.colors, blending);
    const fragment: shader_sources.Variant = comptime .of(.fragment, options.colors, blending);
    return .{
        .name = "primitives, " ++ @tagName(options.colors) ++ ", " ++ @tagName(options.target_format) ++ ", " ++ @tagName(options.blend),
        .shaders = .{
            .glsl = comptime glslCode(vertex, fragment, .glsl),
            .glsl_es = comptime glslCode(vertex, fragment, .glsl_es),
            .spirv = .{ .vertex = .{ .code = comptime vertex.spirv() }, .fragment = .{ .code = comptime fragment.spirv() } },
        },
        .target_format = options.target_format,
        .instance_stride = instanceStride(options.colors),
        .blend = options.blend,
    };
}

fn glslCode(comptime vertex: shader_sources.Variant, comptime fragment: shader_sources.Variant, comptime dialect: shader_sources.Dialect) contract.ShaderCode {
    return .{ .vertex = .{ .code = vertex.source(dialect) }, .fragment = .{ .code = fragment.source(dialect) } };
}

/// Each instance is a triangle strip of four vertices over the pixels its
/// primitive may touch.
pub const vertex_count = 4;

/// A primitive record's bytes: 64 with `zui.Color`, 72 with
/// `zui.ExtendedColor`.
pub fn instanceStride(colors: Colors) u32 {
    return color_offset + 2 * colorSize(colors);
}

fn colorSize(colors: Colors) u32 {
    return switch (colors) {
        .color => @sizeOf(zui.Color),
        .extended_color => @sizeOf(zui.ExtendedColor),
    };
}

const color_offset = 56;

/// How an instance attribute's bytes are read. `uint` formats reach the
/// shader as unsigned integers, `unorm8x4` as each byte over 255.
pub const AttributeFormat = enum { uint8x4, uint16x2, uint16x4, unorm8x4, float16x4, float32x4 };

pub const InstanceAttribute = struct {
    location: u32,
    offset: u32,
    format: AttributeFormat,
};

/// A primitive record read as the vertex stage's inputs, at the offsets
/// of `zui_draw.Primitives(Color)`. Two attributes read the same bytes:
/// a rectangle's radii are a glyph's atlas texels, and the second color
/// is a glyph's or an image's texture index.
pub fn instanceAttributes(colors: Colors) [9]InstanceAttribute {
    const color_format: AttributeFormat = switch (colors) {
        .color => .unorm8x4,
        .extended_color => .float16x4,
    };
    const second_offset = color_offset + colorSize(colors);
    return .{
        .{ .location = 0, .offset = 0, .format = .uint8x4 },
        .{ .location = 1, .offset = 4, .format = .uint16x2 },
        .{ .location = 2, .offset = 8, .format = .float32x4 },
        .{ .location = 3, .offset = 24, .format = .float32x4 },
        .{ .location = 4, .offset = 24, .format = .uint16x4 },
        .{ .location = 5, .offset = 40, .format = .float32x4 },
        .{ .location = 6, .offset = color_offset, .format = color_format },
        .{ .location = 7, .offset = second_offset, .format = color_format },
        .{ .location = 8, .offset = second_offset, .format = .uint16x2 },
    };
}

/// Where each texture a drawing pipeline reads is bound. Every texture is
/// read by `texelFetch`; the sampler is declared, never filtered through.
pub const texture_slots = struct {
    /// `rgba32_float`, one texel per clip: left, top, right, bottom in
    /// device pixels, entry 0 the whole target.
    pub const clips = 0;
    /// `rgba32_float`, three texels per transform: the bytes of
    /// `zui_draw.Transform`, `to_device` then `to_local`, entry 0 unread.
    pub const transforms = 1;
    /// The batch's scene textures, glyph atlas pages (`rg8_unorm`, coverage
    /// in green) and images (`rgba8_unorm`), from this slot on.
    pub const first_scene_texture = 2;
    pub const scene_textures = 8;
};

/// A table's entries run along rows this many texels wide, entry `n` at
/// column `n % table_row_texels` of row `n / table_row_texels`, so 65,535
/// clips or transforms fit a texture of at most 192 rows.
pub const table_row_texels = 1024;

/// The uniform range each part of a draw's uniforms is bound at.
pub const uniform_ranges = struct {
    pub const draw = 0;
};

/// The uniforms of one draw of the primitives, std140, at range
/// `uniform_ranges.draw`.
pub const DrawUniforms = extern struct {
    target_size: [2]f32,
    /// 1 where the target's rows count up from the bottom, as OpenGL's
    /// window does; 0 for a texture drawn into, and on Vulkan.
    rows_count_up: f32 = 0,
    reserved: f32 = 0,
    /// The scene texture held in each slot from
    /// `texture_slots.first_scene_texture`, as a primitive names it.
    scene_texture_in_slot: [texture_slots.scene_textures]u32 = @splat(0),
};

/// What OpenGL, OpenGL ES and WebGL bind by name: GLSL 3.30 and ES 3.00
/// give a sampler no binding, so a backend sets each texture's unit and
/// each block's binding once, after linking. A name a program does not
/// use is not found, and is skipped.
pub const opengl_names = struct {
    /// Texture slot `n` is the sampler `zui_texture_<n>`, on unit `n`.
    pub const textures: [contract.max_texture_bindings][]const u8 = names("zui_texture_", contract.max_texture_bindings);
    /// Uniform range `n` is the block `zui_uniforms_<n>`, at binding `n`.
    pub const uniform_blocks: [contract.max_uniform_bindings][]const u8 = names("zui_uniforms_", contract.max_uniform_bindings);

    fn names(comptime prefix: []const u8, comptime count: usize) [count][]const u8 {
        var all: [count][]const u8 = undefined;
        for (&all, 0..) |*name, index| name.* = std.fmt.comptimePrint("{s}{d}", .{ prefix, index });
        return all;
    }
};

/// The descriptor sets of every pipeline's one layout on Vulkan.
pub const vulkan_bindings = struct {
    /// Texture slot `n` is a sampled image at binding `n` of this set.
    pub const texture_set = 0;
    /// The one sampler, bilinear and clamped to the edge, in `texture_set`.
    pub const sampler_binding = contract.max_texture_bindings;
    /// Uniform range `n` is a uniform buffer at binding `n` of this set.
    pub const uniform_set = 1;
};

comptime {
    std.debug.assert(@sizeOf(DrawUniforms) == 48);
    std.debug.assert(@offsetOf(DrawUniforms, "scene_texture_in_slot") == 16);
    std.debug.assert(texture_slots.first_scene_texture + texture_slots.scene_textures <= contract.max_texture_bindings);
    @setEvalBranchQuota(10_000);
    const vulkan_preamble = shader_sources.Dialect.vulkan.preamble();
    for ([_][]const u8{
        std.fmt.comptimePrint("layout(set = {d}, binding = {d}) uniform sampler zui_sampler;", .{ vulkan_bindings.texture_set, vulkan_bindings.sampler_binding }),
        std.fmt.comptimePrint("layout(set = {d}, binding = slot) uniform texture2D", .{vulkan_bindings.texture_set}),
        std.fmt.comptimePrint("layout(std140, set = {d}, binding = range)", .{vulkan_bindings.uniform_set}),
    }) |declaration| std.debug.assert(std.mem.indexOf(u8, vulkan_preamble, declaration) != null);
}
