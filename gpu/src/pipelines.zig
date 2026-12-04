//! The drawing stage's pipelines, made once after a backend starts, and
//! the one binding layout every pipeline is drawn with.
//!
//! ```zig
//! const drawing_pipelines = [_]zui_gpu.PipelineDescription{
//!     zui_gpu.pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float }),
//!     zui_gpu.pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float, .blend = .replace }),
//!     zui_gpu.pipelines.blurHorizontally(.{}),
//!     zui_gpu.pipelines.blurredBackdrop(.{ .colors = .extended_color, .target_format = .rgba16_float }),
//!     zui_gpu.pipelines.present(.{ .output = .scrgb_fp16 }),
//! };
//! try gpu.start(gpa, .{
//!     .pipelines = &drawing_pipelines,
//!     .materials = &.{zui_gpu.pipelines.sheenMaterial(.extended_color)},
//!     .material_target = .{ .format = .rgba16_float, .instance_stride = 72 },
//! });
//! ```

const std = @import("std");
const zui = @import("zui");
const contract = @import("contract.zig");
const gpu = @import("gpu.zig");
const shader_sources = @import("shader_sources.zig");
const Variant = shader_sources.Variant;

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
/// `primitiveVariant`'s pipelines draw the same pixels, each for fewer
/// primitives and at less cost where a GPU runs every branch.
pub fn primitives(comptime options: PrimitiveOptions) contract.PipelineDescription {
    const blending: shader_sources.Blending = switch (options.blend) {
        .premultiplied_over => .premultiplied_over,
        .replace => .replace,
    };
    return .{
        .name = "primitives, " ++ @tagName(options.colors) ++ ", " ++ @tagName(options.target_format) ++ ", " ++ @tagName(options.blend),
        .shaders = comptime shadersOf(.primitiveVertex(options.colors), .primitiveFragment(options.colors, blending)),
        .target_format = options.target_format,
        .instance_stride = instanceStride(options.colors),
        .blend = options.blend,
    };
}

/// What a variant of the primitive program draws: one kind, untransformed,
/// with or without rounded corners and a border.
pub const PrimitiveVariant = shader_sources.PrimitiveVariant;

pub const PrimitiveVariantOptions = struct {
    colors: Colors = .color,
    target_format: contract.TextureFormat = .rgba8_unorm,
    variant: PrimitiveVariant,
};

/// A pipeline that draws the primitives `options.variant` describes as
/// `primitives` draws them, blending over the target, bound as it is, its
/// fragment stage holding only their work. In GLSL, GLSL ES, SPIR-V and
/// WGSL; its HLSL and MSL are `primitives`' own.
///
/// ```zig
/// const rounded_cards = zui_gpu.pipelines.primitiveVariant(.{ .variant = .{ .drawn = .solid_rectangles, .rounded = true } });
/// ```
pub fn primitiveVariant(comptime options: PrimitiveVariantOptions) contract.PipelineDescription {
    return .{
        .name = "primitives, " ++ comptime options.variant.name() ++ ", " ++ @tagName(options.colors) ++ ", " ++ @tagName(options.target_format) ++ ", premultiplied_over",
        .shaders = comptime shadersOf(.primitiveVertex(options.colors), .primitiveVariantFragment(options.colors, options.variant)),
        .target_format = options.target_format,
        .instance_stride = instanceStride(options.colors),
        .blend = .premultiplied_over,
    };
}

pub const BlurHorizontallyOptions = struct {
    /// The intermediate texture's. Half floats carry the first pass's sums
    /// to the second unrounded; `rgba8_unorm` rounds them to 8 bits.
    target_format: contract.TextureFormat = .rgba16_float,
};

/// The first of a backdrop blur's two passes, which `blurredBackdrop`
/// finishes. The scene's pass ends before the blur's batch; then a pass
/// into an intermediate texture of the scene's size, cleared to
/// transparent, makes one draw of this pipeline: `vertex_count`
/// vertices, one instance and no instance buffer; the scene at
/// `texture_slots.source`; `DrawUniforms` for the intermediate at
/// `uniform_ranges.draw` and `BlurUniforms` at `uniform_ranges.pass`; and
/// the blur's region as its `scissor`. Each pixel of the region becomes
/// the sum, over the taps, of the scene along its row at the tap's
/// offset, clamped to the region's first and last pixel centres and
/// interpolated linearly between the pixels either side, times the tap's
/// weight.
pub fn blurHorizontally(comptime options: BlurHorizontallyOptions) contract.PipelineDescription {
    return .{
        .name = "blur horizontally, " ++ @tagName(options.target_format),
        .shaders = comptime shadersOf(.cover_vertex, .blur_horizontally_fragment),
        .target_format = options.target_format,
    };
}

pub const BlurredBackdropOptions = struct {
    colors: Colors = .color,
    /// The scene's.
    target_format: contract.TextureFormat = .rgba8_unorm,
};

/// The second of a backdrop blur's passes, drawn when the scene's pass
/// resumes, keeping what it held, before the blur's batch: its one
/// rectangle, the tint, as the instance; the clips, the transforms and
/// the intermediate `blurHorizontally` drew at `texture_slots.clips`,
/// `texture_slots.transforms` and `texture_slots.source`; `DrawUniforms`
/// at `uniform_ranges.draw` and the same `BlurUniforms` at
/// `uniform_ranges.pass`. It blurs the intermediate along each column as
/// `blurHorizontally` blurs along rows, and draws the result times the
/// rectangle's coverage over the scene, premultiplied; then the batch is
/// drawn by `primitives`, its tint over the blur.
pub fn blurredBackdrop(comptime options: BlurredBackdropOptions) contract.PipelineDescription {
    return .{
        .name = "blurred backdrop, " ++ @tagName(options.colors) ++ ", " ++ @tagName(options.target_format),
        .shaders = comptime shadersOf(.primitiveVertex(options.colors), .blurred_backdrop_fragment),
        .target_format = options.target_format,
        .instance_stride = instanceStride(options.colors),
    };
}

/// The most taps `BlurUniforms` holds: `zui_draw.BlurTaps.max_count`,
/// the pixel itself and 64 pairs on either side.
pub const max_blur_taps = 129;

/// A backdrop blur's uniforms, std140, at `uniform_ranges.pass` of both
/// its passes.
///
/// ```zig
/// const taps: zui_draw.BlurTaps = .gaussian(radius * pixels_per_unit);
/// const uniforms: zui_gpu.pipelines.BlurUniforms = .init(region, taps.offsets[0..taps.count], taps.weights[0..taps.count]);
/// ```
pub const BlurUniforms = extern struct {
    /// Left, top, right and bottom of the pixels blurred: the blur's
    /// rectangle's touched pixels within the scene. No sample is taken
    /// outside them.
    region: [4]f32,
    tap_count: u32,
    reserved: [3]u32 = @splat(0),
    /// Two taps to an element, each its offset in pixels and its weight.
    taps: [max_blur_taps / 2 + 1][4]f32,

    /// `offsets` and `weights` are of the same length, at most
    /// `max_blur_taps`.
    pub fn init(region: contract.PixelRegion, offsets: []const f32, weights: []const f32) BlurUniforms {
        std.debug.assert(offsets.len == weights.len and offsets.len <= max_blur_taps);
        var uniforms: BlurUniforms = .{
            .region = .{ @floatFromInt(region.x), @floatFromInt(region.y), @floatFromInt(region.x + region.width), @floatFromInt(region.y + region.height) },
            .tap_count = @intCast(offsets.len),
            .taps = @splat(@splat(0)),
        };
        for (offsets, weights, 0..) |offset, weight, tap| {
            const pair = &uniforms.taps[tap / 2];
            pair[2 * (tap % 2)] = offset;
            pair[2 * (tap % 2) + 1] = weight;
        }
        return uniforms;
    }
};

pub const MaterialOptions = struct {
    name: []const u8,
    /// The primitives' color type, whose stride
    /// `zui_gpu.Options.material_target` gives.
    colors: Colors = .color,
    /// GLSL defining `vec4 zuiMaterialColor(vec2 point, vec2 size, vec4
    /// fallback)`: the color at `point`, in pixels from the top left of a
    /// rectangle `size` pixels across, as a working color with straight
    /// alpha. `fallback` is the material's fallback as a working color,
    /// and `material_parameters[0]` and `[1]` are the `zui_gpu.Material`'s
    /// 8 parameters.
    color_function: []const u8,
    /// The fragment stage compiled from `materialVulkanSource`, aligned to
    /// 4 bytes. Without it the material has no SPIR-V, and a Vulkan
    /// backend draws its fallback.
    spirv_fragment: ?[]const u8 = null,
    /// The DXBC compiled from `materialHlslSource`. Without it the
    /// material has no HLSL, and a Direct3D backend draws its fallback.
    hlsl_fragment: ?[]const u8 = null,
    /// WGSL defining `fn zuiMaterialColor(point: vec2<f32>, size:
    /// vec2<f32>, fallback: vec4<f32>) -> vec4<f32>`, as `color_function`
    /// in GLSL, the parameters being
    /// `material_uniforms.material_parameters[0]` and `[1]`. Without it
    /// the material has no WGSL, and a WebGPU backend draws its fallback.
    wgsl_color_function: ?[]const u8 = null,
    /// MSL defining `float4 zuiMaterialColor(float2 position, float2 size,
    /// float4 fallback, constant MaterialUniforms& material_uniforms)`, as
    /// `color_function` in GLSL, the parameters being
    /// `material_uniforms.material_parameters[0]` and `[1]`. Without it
    /// the material has no MSL, and a Metal backend draws its fallback.
    msl_color_function: ?[]const u8 = null,
};

/// The material hook: the pipeline a material's batch is drawn with in
/// place of its rectangle, the fallback, with the rectangle's coverage,
/// clip and premultiplied blending, its color from the application's
/// `color_function`. The batch's rectangle is the instance, with the
/// clips and transforms at their slots, `DrawUniforms` at
/// `uniform_ranges.draw` and the material's parameters at
/// `uniform_ranges.pass`.
///
/// ```zig
/// const aurora = zui_gpu.pipelines.material(.{
///     .name = "aurora",
///     .color_function = @embedFile("aurora.glsl"),
///     .spirv_fragment = &aurora_spirv,
///     .hlsl_fragment = @embedFile("aurora.dxbc"),
///     .wgsl_color_function = @embedFile("aurora.wgsl"),
///     .msl_color_function = @embedFile("aurora.metal"),
/// });
/// try gpu.start(gpa, .{ .pipelines = &drawing_pipelines, .materials = &.{aurora} });
/// ```
pub fn material(comptime options: MaterialOptions) gpu.MaterialDescription {
    const vertex: Variant = comptime .primitiveVertex(options.colors);
    const fragment: Variant = comptime .materialFragment(options.name, .{ .glsl = options.color_function });
    return .{
        .name = options.name,
        .shaders = .{
            .glsl = comptime assembledCode(vertex, fragment, .glsl),
            .glsl_es = comptime assembledCode(vertex, fragment, .glsl_es),
            .spirv = if (options.spirv_fragment) |spirv_fragment| .{ .vertex = .{ .code = comptime vertex.spirv() }, .fragment = .{ .code = spirv_fragment } } else null,
            .hlsl = if (options.hlsl_fragment) |hlsl_fragment| .{ .vertex = .{ .code = comptime vertex.dxbc() }, .fragment = .{ .code = hlsl_fragment } } else null,
            .wgsl = if (options.wgsl_color_function) |wgsl_color_function| .{
                .vertex = .{ .code = comptime vertex.source(.wgsl) },
                .fragment = .{ .code = comptime materialWgslSource(options.name, wgsl_color_function) },
            } else null,
            .msl = if (options.msl_color_function) |msl_color_function| .{
                .vertex = .{ .code = comptime vertex.source(.msl), .entry = metal_bindings.entry_point },
                .fragment = .{ .code = comptime materialMslSource(options.name, msl_color_function), .entry = metal_bindings.entry_point },
            } else null,
        },
    };
}

/// The Vulkan GLSL of a material's fragment stage, which
/// `glslangValidator -V -S frag` compiles into its `spirv_fragment`.
pub fn materialVulkanSource(comptime material_name: []const u8, comptime color_function: []const u8) []const u8 {
    return comptime Variant.materialFragment(material_name, .{ .glsl = color_function }).source(.vulkan);
}

/// The HLSL of a material's fragment stage, Shader Model 5.1, which the
/// Windows SDK's fxc compiles into its `hlsl_fragment`.
/// `color_function` is HLSL defining `float4 zuiMaterialColor(float2
/// position, float2 size, float4 fallback)`, as `MaterialOptions`
/// describes it in GLSL; `point` is a keyword in HLSL.
///
/// ```zig
/// const aurora_hlsl = zui_gpu.pipelines.materialHlslSource("aurora", @embedFile("aurora.hlsl"));
/// // Written to aurora.frag.hlsl, then compiled once and committed:
/// // fxc /nologo /WX /T ps_5_1 /E main /Qstrip_debug /Qstrip_priv /Fo aurora.dxbc aurora.frag.hlsl
/// ```
pub fn materialHlslSource(comptime material_name: []const u8, comptime color_function: []const u8) []const u8 {
    return comptime Variant.materialFragment(material_name, .{ .hlsl = color_function }).source(.hlsl);
}

/// The WGSL of a material's fragment stage, which `material` makes
/// itself from `MaterialOptions.wgsl_color_function`, since WebGPU takes
/// its shaders as text. Validating it while writing the material catches
/// what a WebGPU backend would otherwise reject when it starts:
///
/// ```zig
/// const aurora_wgsl = zui_gpu.pipelines.materialWgslSource("aurora", @embedFile("aurora.wgsl"));
/// // Written to aurora.frag.wgsl, then:
/// // naga aurora.frag.wgsl
/// ```
pub fn materialWgslSource(comptime material_name: []const u8, comptime color_function: []const u8) []const u8 {
    return comptime Variant.materialFragment(material_name, .{ .wgsl = color_function }).source(.wgsl);
}

/// The MSL of a material's fragment stage, which `material` makes itself
/// from `MaterialOptions.msl_color_function`, since Metal takes its
/// shaders as text. Compiling it while writing the material catches what
/// a Metal backend would otherwise reject when it starts:
///
/// ```zig
/// const aurora_msl = zui_gpu.pipelines.materialMslSource("aurora", @embedFile("aurora.metal"));
/// // Written to aurora.frag.metal, then, on a Mac:
/// // xcrun -sdk macosx metal -std=metal3.0 -Werror -c aurora.frag.metal -o aurora.air
/// ```
pub fn materialMslSource(comptime material_name: []const u8, comptime color_function: []const u8) []const u8 {
    return comptime Variant.materialFragment(material_name, .{ .msl = color_function }).source(.msl);
}

/// zui's own material: a soft band of a second color, the working color
/// in parameters 0 to 3 with straight alpha, sweeping across the
/// fallback from the top left to the bottom right once each turn of the
/// phase in parameter 4.
pub fn sheenMaterial(comptime colors: Colors) gpu.MaterialDescription {
    return .{ .name = "sheen", .shaders = comptime shadersOf(.primitiveVertex(colors), .sheen_material_fragment) };
}

/// zui's pattern material, which `zui_gpu.Material.PatternMaterial` names
/// with its parameters: its first and second colors, sRGB-encoded with
/// straight alpha, packed two channels to a parameter in parameters 0 to 3,
/// its pattern in 4, its phase in 5 and the width of one wave in pixels in
/// 6. Its fragment stage has no DXBC yet, so Direct3D 12 draws its
/// fallback, counted in `Diagnostics.lowered_materials`.
pub fn patternMaterial(comptime colors: Colors) gpu.MaterialDescription {
    return .{ .name = "pattern", .shaders = comptime shadersAwaitingDxbc(.primitiveVertex(colors), .pattern_material_fragment) };
}

pub const PresentOptions = struct {
    /// The swapchain's: `sdr` draws into `rgba8_unorm`, `scrgb_fp16` into
    /// `rgba16_float`.
    output: zui.OutputFormat = .sdr,
};

/// The pass that writes a scene drawn into a texture into a swapchain's
/// image of its size: one draw of `vertex_count` vertices, one instance
/// and no instance buffer, the scene at `texture_slots.source`,
/// `DrawUniforms` for the swapchain at `uniform_ranges.draw` and, for
/// `scrgb_fp16`, `PresentUniforms` at `uniform_ranges.pass`, in a pass
/// cleared to transparent. An `sdr` swapchain takes each pixel as it is;
/// an `scrgb_fp16` one takes each in linear scRGB, decode(color / alpha)
/// × alpha × the display's SDR white, its alpha kept, or 0 where alpha
/// is 0.
pub fn present(comptime options: PresentOptions) contract.PipelineDescription {
    const presenting: shader_sources.Presenting = switch (options.output) {
        .sdr => .sdr,
        .scrgb_fp16 => .scrgb_fp16,
    };
    return .{
        .name = "present, " ++ @tagName(options.output),
        .shaders = comptime shadersOf(.cover_vertex, .presentFragment(presenting)),
        .target_format = switch (options.output) {
            .sdr => .rgba8_unorm,
            .scrgb_fp16 => .rgba16_float,
        },
    };
}

/// An `scrgb_fp16` present's uniforms, std140, at `uniform_ranges.pass`.
pub const PresentUniforms = extern struct {
    /// The display's SDR white in scRGB, where 1 is 80 nits.
    sdr_white: f32,
    reserved: [3]f32 = @splat(0),
};

fn shadersOf(comptime vertex: Variant, comptime fragment: Variant) contract.Shaders {
    return .{
        .glsl = assembledCode(vertex, fragment, .glsl),
        .glsl_es = assembledCode(vertex, fragment, .glsl_es),
        .spirv = .{ .vertex = .{ .code = vertex.spirv() }, .fragment = .{ .code = fragment.spirv() } },
        .hlsl = .{ .vertex = .{ .code = vertex.dxbc() }, .fragment = .{ .code = fragment.dxbc() } },
        .wgsl = assembledCode(vertex, fragment, .wgsl),
        .msl = .{
            .vertex = .{ .code = vertex.source(.msl), .entry = metal_bindings.entry_point },
            .fragment = .{ .code = fragment.source(.msl), .entry = metal_bindings.entry_point },
        },
    };
}

/// `shadersOf` for a fragment stage whose DXBC is not compiled yet: no HLSL.
fn shadersAwaitingDxbc(comptime vertex: Variant, comptime fragment: Variant) contract.Shaders {
    return .{
        .glsl = assembledCode(vertex, fragment, .glsl),
        .glsl_es = assembledCode(vertex, fragment, .glsl_es),
        .spirv = .{ .vertex = .{ .code = vertex.spirv() }, .fragment = .{ .code = fragment.spirv() } },
        .hlsl = null,
        .wgsl = assembledCode(vertex, fragment, .wgsl),
        .msl = .{
            .vertex = .{ .code = vertex.source(.msl), .entry = metal_bindings.entry_point },
            .fragment = .{ .code = fragment.source(.msl), .entry = metal_bindings.entry_point },
        },
    };
}

fn assembledCode(comptime vertex: Variant, comptime fragment: Variant, comptime dialect: shader_sources.Dialect) contract.ShaderCode {
    return .{ .vertex = .{ .code = vertex.source(dialect) }, .fragment = .{ .code = fragment.source(dialect) } };
}

/// Each instance is a triangle strip of four vertices over the pixels its
/// primitive may touch; a pass with no instances draws one over its
/// target.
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
    /// The texture a pass reads at the pixel it draws, of its target's
    /// size: the scene that `blurHorizontally` and `present` read, or the
    /// intermediate that `blurredBackdrop` reads.
    pub const source = 10;
};

/// A table's entries run along rows this many texels wide, entry `n` at
/// column `n % table_row_texels` of row `n / table_row_texels`, so 65,535
/// clips or transforms fit a texture of at most 192 rows.
pub const table_row_texels = 1024;

/// The uniform range each part of a draw's uniforms is bound at.
pub const uniform_ranges = struct {
    /// `DrawUniforms`, which every pipeline reads.
    pub const draw = 0;
    /// What a pipeline reads besides: `BlurUniforms`, a material's
    /// `zui_gpu.MaterialParameters` as two `vec4`s, or `PresentUniforms`.
    pub const pass = 1;
};

/// The uniforms of every draw, std140, at `uniform_ranges.draw`.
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

/// The registers of every pipeline's one root signature on Direct3D 12,
/// Shader Model 5.1: texture slot `n` is the shader resource view `t<n>`
/// and uniform range `n` the constant buffer `b<n>`, each block laid out
/// as std140 lays it.
pub const direct3d_registers = struct {
    /// The register space of every texture, uniform range and the sampler.
    pub const space = 0;
    /// The one sampler, bilinear and clamped to the edge, is `s<sampler>`.
    pub const sampler = 0;
    /// The instance attribute at `location` n is the per-instance input of
    /// this semantic name, at semantic index n.
    pub const instance_semantic = "ZUI_ATTRIBUTE";
};

/// The bind groups of every pipeline's one layout on WebGPU, numbered as
/// Vulkan's sets are. Texture slot `n` is a `texture_2d<f32>` at
/// `@binding(n)` of `texture_group`, read only by `textureLoad`, so the
/// tables' `rgba32_float` bind as unfilterable floats. Uniform range `n`
/// is a uniform buffer at `@binding(n)` of `uniform_group`, each block's
/// WGSL layout the same bytes as its std140 one. The instance attribute
/// at `location` n is the vertex stage's `@location(n)`. Each stage's
/// entry point is `main`, in a module of its own.
pub const webgpu_bindings = struct {
    pub const texture_group = 0;
    /// The one sampler, bilinear and clamped to the edge, in
    /// `texture_group`.
    pub const sampler_binding = contract.max_texture_bindings;
    pub const uniform_group = 1;
};

/// The argument tables of every pipeline's one layout on Metal. Texture
/// slot `n` is `[[texture(n)]]`, read only by `read`, and uniform range
/// `n` is `[[buffer(n)]]`, each block a `constant` struct whose MSL
/// layout is the same bytes as its std140 one. The instance attribute at
/// `location` n is the vertex stage's `[[attribute(n)]]`, its vertex
/// buffer at `instance_buffer`. Each stage's entry point is
/// `entry_point`, in a library of its own.
pub const metal_bindings = struct {
    /// MSL reserves `main`.
    pub const entry_point = "main0";
    /// The one sampler, bilinear and clamped to the edge, is
    /// `[[sampler(sampler)]]`.
    pub const sampler = 0;
    /// The buffer index the instances' vertex buffer is bound at, the
    /// last of the vertex stage's, clear of every uniform range.
    pub const instance_buffer = 30;
};

comptime {
    std.debug.assert(@sizeOf(DrawUniforms) == 48);
    std.debug.assert(@offsetOf(DrawUniforms, "scene_texture_in_slot") == 16);
    std.debug.assert(texture_slots.first_scene_texture + texture_slots.scene_textures <= texture_slots.source);
    std.debug.assert(texture_slots.source < contract.max_texture_bindings);
    std.debug.assert(@offsetOf(BlurUniforms, "taps") == 32);
    std.debug.assert(@sizeOf(BlurUniforms) == 32 + 16 * 65);
    std.debug.assert(@sizeOf(BlurUniforms) <= contract.max_uniform_range);
    std.debug.assert(@sizeOf(gpu.MaterialParameters) == 32);
    std.debug.assert(@sizeOf(PresentUniforms) == 16);
    @setEvalBranchQuota(10_000);
    const vulkan_preamble = shader_sources.Dialect.vulkan.preamble();
    for ([_][]const u8{
        std.fmt.comptimePrint("layout(set = {d}, binding = {d}) uniform sampler zui_sampler;", .{ vulkan_bindings.texture_set, vulkan_bindings.sampler_binding }),
        std.fmt.comptimePrint("layout(set = {d}, binding = slot) uniform texture2D", .{vulkan_bindings.texture_set}),
        std.fmt.comptimePrint("layout(std140, set = {d}, binding = range)", .{vulkan_bindings.uniform_set}),
    }) |declaration| std.debug.assert(std.mem.indexOf(u8, vulkan_preamble, declaration) != null);
    const hlsl_sampler = std.fmt.comptimePrint("register(s{d})", .{direct3d_registers.sampler});
    std.debug.assert(std.mem.indexOf(u8, shader_sources.Dialect.hlsl.preamble(), hlsl_sampler) != null);
    const wgsl_sampler = std.fmt.comptimePrint("@group({d}) @binding({d}) var zui_sampler: sampler;", .{ webgpu_bindings.texture_group, webgpu_bindings.sampler_binding });
    std.debug.assert(std.mem.eql(u8, shader_sources.Dialect.wgsl.preamble(), wgsl_sampler ++ "\n"));
    std.debug.assert(metal_bindings.instance_buffer >= contract.max_uniform_bindings);
    const metal_sampler = std.fmt.comptimePrint("sampler zui_sampler [[sampler({d})]]", .{metal_bindings.sampler});
    const metal_entry_point = std.fmt.comptimePrint(" {s}(", .{metal_bindings.entry_point});
    for (Variant.all) |variant| {
        if (variant.defines.primitive != null) continue;
        const msl = variant.source(.msl);
        std.debug.assert(std.mem.indexOf(u8, msl, metal_sampler) != null);
        std.debug.assert(std.mem.indexOf(u8, msl, metal_entry_point) != null);
    }
    const hlsl_vertex = Variant.primitiveVertex(.color).source(.hlsl);
    for (0..instanceAttributes(.color).len) |location| {
        const semantic = std.fmt.comptimePrint(": {s}{d},", .{ direct3d_registers.instance_semantic, location });
        const last_semantic = std.fmt.comptimePrint(": {s}{d})", .{ direct3d_registers.instance_semantic, location });
        std.debug.assert(std.mem.indexOf(u8, hlsl_vertex, semantic) != null or std.mem.indexOf(u8, hlsl_vertex, last_semantic) != null);
    }
}
