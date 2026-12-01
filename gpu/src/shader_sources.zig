//! Imports nothing, so the build can assemble the same sources to validate
//! and compile them.

/// The GLSL each shader is written in, and what its text starts with.
pub const Dialect = enum {
    /// OpenGL 3.3 core.
    glsl,
    /// OpenGL ES 3 and WebGL 2.
    glsl_es,
    /// Vulkan's, compiled offline to SPIR-V.
    vulkan,

    pub fn preamble(dialect: Dialect) []const u8 {
        return switch (dialect) {
            .glsl => "#version 330 core\n" ++ opengl_macros,
            .glsl_es => "#version 300 es\nprecision highp float;\nprecision highp int;\nprecision highp sampler2D;\n" ++ opengl_macros,
            .vulkan => "#version 450\n" ++ vulkan_macros,
        };
    }

    const opengl_macros =
        \\#define ZUI_VERTEX_INDEX gl_VertexID
        \\#define ZUI_VARYING_LOCATION(index)
        \\#define ZUI_UNIFORM_BLOCK(range) layout(std140)
        \\#define ZUI_TEXTURE(slot, name) uniform sampler2D name;
        \\#define ZUI_FETCH(name, at) texelFetch(name, at, 0)
        \\#define ZUI_SIZE(name) textureSize(name, 0)
        \\
    ;

    const vulkan_macros =
        \\#define ZUI_VERTEX_INDEX gl_VertexIndex
        \\#define ZUI_VARYING_LOCATION(index) layout(location = index)
        \\#define ZUI_UNIFORM_BLOCK(range) layout(std140, set = 1, binding = range)
        \\#define ZUI_TEXTURE(slot, name) layout(set = 0, binding = slot) uniform texture2D name;
        \\#define ZUI_FETCH(name, at) texelFetch(sampler2D(name, zui_sampler), at, 0)
        \\#define ZUI_SIZE(name) textureSize(sampler2D(name, zui_sampler), 0)
        \\layout(set = 0, binding = 16) uniform sampler zui_sampler;
        \\
    ;
};

pub const Stage = enum {
    vertex,
    fragment,

    /// glslangValidator's name for the stage.
    pub fn glslangName(stage: Stage) []const u8 {
        return switch (stage) {
            .vertex => "vert",
            .fragment => "frag",
        };
    }
};

/// The color type a primitive record carries: `zui.Color`, 8 bits a
/// channel, or `zui.ExtendedColor`, linear half floats.
pub const Colors = enum { color, extended_color };

/// How a pipeline's fragments meet the target, as `zui_gpu.Blend` names
/// them.
pub const Blending = enum { premultiplied_over, replace };

/// What a present pass writes: the scene's working colors as they are,
/// or decoded into linear scRGB.
pub const Presenting = enum { sdr, scrgb_fp16 };

const parts = struct {
    const draw_uniforms = @embedFile("shaders/draw_uniforms.glsl");
    const primitive_interface = @embedFile("shaders/primitive_interface.glsl");
    const fragment = @embedFile("shaders/fragment.glsl");
    const primitive_coverage = @embedFile("shaders/primitive_coverage.glsl");
    const blur = @embedFile("shaders/blur.glsl");
};

/// One stage's code: the text each GLSL dialect reads, and the SPIR-V
/// file compiled from the Vulkan dialect's.
pub const Variant = struct {
    stage: Stage,
    /// `primitive_color.vert`: the SPIR-V file's name, before `.spv`.
    name: []const u8,
    /// Each defined, empty, after the preamble.
    defines: []const []const u8 = &.{},
    /// The GLSL after the defines, in order.
    body: []const []const u8,

    /// Every stage whose SPIR-V is committed.
    pub const all = [_]Variant{
        .primitiveVertex(.color),
        .primitiveVertex(.extended_color),
        .primitiveFragment(.color, .premultiplied_over),
        .primitiveFragment(.extended_color, .premultiplied_over),
        .primitiveFragment(.color, .replace),
        .cover_vertex,
        .blur_horizontally_fragment,
        .blurred_backdrop_fragment,
        .sheen_material_fragment,
        .presentFragment(.sdr),
        .presentFragment(.scrgb_fp16),
    };

    pub fn primitiveVertex(comptime colors: Colors) Variant {
        return .{
            .stage = .vertex,
            .name = "primitive_" ++ @tagName(colors) ++ ".vert",
            .defines = if (colors == .extended_color) &.{"ZUI_EXTENDED_COLOR"} else &.{},
            .body = &.{ parts.draw_uniforms, parts.primitive_interface, @embedFile("shaders/primitive.vert.glsl") },
        };
    }

    /// Replacing writes only coverage, so one fragment stage serves both
    /// color types.
    pub fn primitiveFragment(comptime colors: Colors, comptime blending: Blending) Variant {
        const body: []const []const u8 = &.{ parts.draw_uniforms, parts.primitive_interface, parts.fragment, parts.primitive_coverage, @embedFile("shaders/primitive.frag.glsl") };
        return switch (blending) {
            .premultiplied_over => .{
                .stage = .fragment,
                .name = "primitive_" ++ @tagName(colors) ++ ".frag",
                .defines = if (colors == .extended_color) &.{"ZUI_EXTENDED_COLOR"} else &.{},
                .body = body,
            },
            .replace => .{ .stage = .fragment, .name = "primitive_replace.frag", .defines = &.{"ZUI_REPLACE"}, .body = body },
        };
    }

    /// A strip of four vertices over the whole target, for a pass with no
    /// instances.
    pub const cover_vertex: Variant = .{ .stage = .vertex, .name = "cover.vert", .body = &.{@embedFile("shaders/cover.vert.glsl")} };

    pub const blur_horizontally_fragment: Variant = .{
        .stage = .fragment,
        .name = "blur_horizontally.frag",
        .body = &.{ parts.draw_uniforms, parts.fragment, parts.blur, @embedFile("shaders/blur_horizontally.frag.glsl") },
    };

    pub const blurred_backdrop_fragment: Variant = .{
        .stage = .fragment,
        .name = "blurred_backdrop.frag",
        .body = &.{ parts.draw_uniforms, parts.primitive_interface, parts.fragment, parts.primitive_coverage, parts.blur, @embedFile("shaders/blurred_backdrop.frag.glsl") },
    };

    /// `color_function` defines `zuiMaterialColor`, and is the stage's
    /// last text.
    pub fn materialFragment(comptime material_name: []const u8, comptime color_function: []const u8) Variant {
        return .{
            .stage = .fragment,
            .name = "material_" ++ material_name ++ ".frag",
            .body = &.{ parts.draw_uniforms, parts.primitive_interface, parts.fragment, parts.primitive_coverage, @embedFile("shaders/material.frag.glsl"), color_function },
        };
    }

    /// A band of a second color sweeping across the fallback.
    pub const sheen_material_fragment: Variant = .materialFragment("sheen", @embedFile("shaders/sheen.material.glsl"));

    pub fn presentFragment(comptime presenting: Presenting) Variant {
        return .{
            .stage = .fragment,
            .name = "present_" ++ @tagName(presenting) ++ ".frag",
            .defines = if (presenting == .scrgb_fp16) &.{"ZUI_PRESENT_SCRGB"} else &.{},
            .body = &.{ parts.draw_uniforms, parts.fragment, @embedFile("shaders/present.frag.glsl") },
        };
    }

    pub fn source(comptime variant: Variant, comptime dialect: Dialect) []const u8 {
        comptime {
            var text: []const u8 = dialect.preamble();
            for (variant.defines) |define| text = text ++ "#define " ++ define ++ "\n";
            text = text ++ switch (variant.stage) {
                .vertex => "#define ZUI_VARYING out\n",
                .fragment => "#define ZUI_VARYING in\n",
            };
            for (variant.body, 0..) |part, index| text = text ++ (if (index == 0) "" else "\n") ++ part;
            return text;
        }
    }

    /// Its SPIR-V's words, compiled by `zig build shaders`.
    pub fn spirv(comptime variant: Variant) []const u8 {
        return &struct {
            const words align(4) = @embedFile("shaders/spirv/" ++ variant.name ++ ".spv").*;
        }.words;
    }

    /// Where `zig build shaders` writes its SPIR-V, from the package.
    pub fn spirvPath(comptime variant: Variant) []const u8 {
        return "src/shaders/spirv/" ++ variant.name ++ ".spv";
    }
};
