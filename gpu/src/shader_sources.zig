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

/// One stage's code: the text each GLSL dialect reads, and the SPIR-V
/// file compiled from the Vulkan dialect's.
pub const Variant = struct {
    stage: Stage,
    colors: Colors,
    blending: Blending = .premultiplied_over,

    /// Every stage of the primitive pipeline. Replacing writes only
    /// coverage, so one fragment stage serves both color types.
    pub const all = [_]Variant{
        .of(.vertex, .color, .premultiplied_over),
        .of(.vertex, .extended_color, .premultiplied_over),
        .of(.fragment, .color, .premultiplied_over),
        .of(.fragment, .extended_color, .premultiplied_over),
        .of(.fragment, .color, .replace),
    };

    /// The stage a pipeline with these colors and this blending runs.
    pub fn of(stage: Stage, colors: Colors, blending: Blending) Variant {
        return switch (stage) {
            .vertex => .{ .stage = .vertex, .colors = colors },
            .fragment => switch (blending) {
                .premultiplied_over => .{ .stage = .fragment, .colors = colors },
                .replace => .{ .stage = .fragment, .colors = .color, .blending = .replace },
            },
        };
    }

    /// `primitive_color.vert`: the SPIR-V file's name, before `.spv`.
    pub fn name(comptime variant: Variant) []const u8 {
        const kind = if (variant.blending == .replace) "replace" else @tagName(variant.colors);
        return "primitive_" ++ kind ++ "." ++ comptime variant.stage.glslangName();
    }

    pub fn source(comptime variant: Variant, comptime dialect: Dialect) []const u8 {
        const color_define = if (variant.colors == .extended_color) "#define ZUI_EXTENDED_COLOR\n" else "";
        const blending_define = if (variant.blending == .replace) "#define ZUI_REPLACE\n" else "";
        const varying_direction = switch (variant.stage) {
            .vertex => "#define ZUI_VARYING out\n",
            .fragment => "#define ZUI_VARYING in\n",
        };
        const body = switch (variant.stage) {
            .vertex => @embedFile("shaders/primitive.vert.glsl"),
            .fragment => @embedFile("shaders/primitive.frag.glsl"),
        };
        return comptime dialect.preamble() ++ color_define ++ blending_define ++ varying_direction ++ @embedFile("shaders/primitive_interface.glsl") ++ body;
    }

    /// Its SPIR-V's words, compiled by `zig build shaders`.
    pub fn spirv(comptime variant: Variant) []const u8 {
        return &struct {
            const words align(4) = @embedFile("shaders/spirv/" ++ variant.name() ++ ".spv").*;
        }.words;
    }

    /// Where `zig build shaders` writes its SPIR-V, from the package.
    pub fn spirvPath(comptime variant: Variant) []const u8 {
        return "src/shaders/spirv/" ++ comptime variant.name() ++ ".spv";
    }
};
