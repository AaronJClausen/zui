//! Imports nothing, so the build can assemble the same sources to validate
//! and compile them.

/// The language, or GLSL's dialect, each shader is written in, and what
/// its text starts with.
pub const Dialect = enum {
    /// OpenGL 3.3 core.
    glsl,
    /// OpenGL ES 3 and WebGL 2.
    glsl_es,
    /// Vulkan's, compiled offline to SPIR-V.
    vulkan,
    /// Shader Model 5.1 for Direct3D 12, compiled offline to DXBC.
    hlsl,
    /// WebGPU's, handed to its implementation as text.
    wgsl,
    /// Metal's, Metal Shading Language 3.0, handed to Metal as text.
    msl,

    pub fn preamble(dialect: Dialect) []const u8 {
        return switch (dialect) {
            .glsl => "#version 330 core\n" ++ opengl_macros,
            .glsl_es => "#version 300 es\nprecision highp float;\nprecision highp int;\nprecision highp sampler2D;\n" ++ opengl_macros,
            .vulkan => "#version 450\n" ++ vulkan_macros,
            .hlsl => "SamplerState zui_sampler : register(s0);\n",
            .wgsl => "@group(0) @binding(16) var zui_sampler: sampler;\n",
            .msl => "#include <metal_stdlib>\nusing namespace metal;\n",
        };
    }

    /// The extension of its files in `src/shaders/`.
    pub fn extension(dialect: Dialect) []const u8 {
        return switch (dialect) {
            .glsl, .glsl_es, .vulkan => ".glsl",
            .hlsl => ".hlsl",
            .wgsl => ".wgsl",
            .msl => ".metal",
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

    /// fxc's target profile for the stage.
    pub fn fxcProfile(stage: Stage) []const u8 {
        return switch (stage) {
            .vertex => "vs_5_1",
            .fragment => "ps_5_1",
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

/// A material's `zuiMaterialColor`, in each language it is given in.
pub const ColorFunction = struct {
    glsl: []const u8 = "",
    hlsl: []const u8 = "",
    wgsl: []const u8 = "",
    msl: []const u8 = "",

    fn of(color_function: ColorFunction, dialect: Dialect) []const u8 {
        return switch (dialect) {
            .glsl, .glsl_es, .vulkan => color_function.glsl,
            .hlsl => color_function.hlsl,
            .wgsl => color_function.wgsl,
            .msl => color_function.msl,
        };
    }
};

/// What a variant of the primitive program draws, the work of every other
/// case left out of its text: one kind of primitive, untransformed, with
/// or without rounded corners and, for a solid rectangle, a border.
/// HLSL and MSL have no variants; their one program draws every primitive.
pub const PrimitiveVariant = struct {
    drawn: Drawn,
    /// Some corner has a radius.
    rounded: bool = false,
    /// A solid rectangle's border has a width.
    bordered: bool = false,

    pub const Drawn = enum { solid_rectangles, gradients, glyphs, images, shadows };

    /// Every variant, each at its `index`.
    pub const all: [11]PrimitiveVariant = made: {
        var variants: [11]PrimitiveVariant = undefined;
        for (enumValues(Drawn)) |drawn| for ([_]bool{ false, true }) |rounded| for ([_]bool{ false, true }) |bordered| {
            const variant: PrimitiveVariant = .{ .drawn = drawn, .rounded = rounded, .bordered = bordered };
            if (variant.isDrawn()) variants[variant.index()] = variant;
        };
        break :made variants;
    };

    /// Glyphs have no corners, and only a solid rectangle has a border.
    fn isDrawn(variant: PrimitiveVariant) bool {
        return switch (variant.drawn) {
            .solid_rectangles => true,
            .gradients, .images, .shadows => !variant.bordered,
            .glyphs => !variant.rounded and !variant.bordered,
        };
    }

    /// Where `all` holds it.
    pub fn index(variant: PrimitiveVariant) usize {
        const rounded: usize = @intFromBool(variant.rounded);
        return switch (variant.drawn) {
            .solid_rectangles => rounded + 2 * @as(usize, @intFromBool(variant.bordered)),
            .gradients => 4 + rounded,
            .glyphs => 6,
            .images => 7 + rounded,
            .shadows => 9 + rounded,
        };
    }

    /// `solid_rectangles_rounded_bordered`: what it draws, and how.
    pub fn name(comptime variant: PrimitiveVariant) []const u8 {
        return @tagName(variant.drawn) ++ (if (variant.rounded) "_rounded" else "") ++ (if (variant.bordered) "_bordered" else "");
    }

    fn defines(comptime variant: ?PrimitiveVariant) []const struct { []const u8, bool } {
        comptime {
            var all_defines: []const struct { []const u8, bool } = &.{};
            for (enumValues(Drawn)) |drawn| {
                all_defines = all_defines ++ .{.{ "ONLY_" ++ upperCase(@tagName(drawn)), variant != null and variant.?.drawn == drawn }};
            }
            return all_defines ++ .{
                .{ "SQUARE_CORNERS", variant != null and !variant.?.rounded },
                .{ "BORDERLESS", variant != null and !variant.?.bordered },
                .{ "UNTRANSFORMED", variant != null },
            };
        }
    }
};

/// What sets a variant's text apart, each field `ZUI_<FIELD>` in the
/// shared parts: defined or not in GLSL, HLSL and MSL, and in WGSL, which has
/// no preprocessor, a `bool` constant every variant declares. `primitive`
/// defines `ZUI_ONLY_<DRAWN>`, `ZUI_SQUARE_CORNERS`, `ZUI_BORDERLESS` and
/// `ZUI_UNTRANSFORMED` in GLSL and WGSL alone, so a variant's HLSL and MSL
/// are its one program's.
pub const Defines = struct {
    extended_color: bool = false,
    replace: bool = false,
    present_scrgb: bool = false,
    /// Null for the program that draws every primitive.
    primitive: ?PrimitiveVariant = null,

    fn text(comptime defines: Defines, comptime dialect: Dialect) []const u8 {
        comptime {
            @setEvalBranchQuota(10_000);
            var all: []const u8 = "";
            for (@typeInfo(Defines).@"struct".fields) |field| {
                if (field.type == bool) all = all ++ define(dialect, "ZUI_" ++ upperCase(field.name), @field(defines, field.name));
            }
            switch (dialect) {
                .hlsl, .msl => {},
                .glsl, .glsl_es, .vulkan, .wgsl => for (PrimitiveVariant.defines(defines.primitive)) |name_and_defined| {
                    all = all ++ define(dialect, "ZUI_" ++ name_and_defined[0], name_and_defined[1]);
                },
            }
            return all;
        }
    }

    fn define(comptime dialect: Dialect, comptime name: []const u8, comptime defined: bool) []const u8 {
        return switch (dialect) {
            .glsl, .glsl_es, .vulkan, .hlsl, .msl => if (defined) "#define " ++ name ++ "\n" else "",
            .wgsl => "const " ++ name ++ " = " ++ (if (defined) "true" else "false") ++ ";\n",
        };
    }
};

fn upperCase(comptime snake_case: []const u8) []const u8 {
    comptime {
        var upper: [snake_case.len]u8 = undefined;
        for (snake_case, &upper) |letter, *upper_letter| {
            upper_letter.* = if (letter >= 'a' and letter <= 'z') letter - ('a' - 'A') else letter;
        }
        const result = upper;
        return &result;
    }
}

fn enumValues(comptime Enum: type) [@typeInfo(Enum).@"enum".fields.len]Enum {
    var values: [@typeInfo(Enum).@"enum".fields.len]Enum = undefined;
    for (&values, @typeInfo(Enum).@"enum".fields) |*value, field| value.* = @enumFromInt(field.value);
    return values;
}

/// One stage's code: the text each dialect reads, and the SPIR-V and DXBC
/// files compiled from the Vulkan dialect's and the HLSL.
pub const Variant = struct {
    stage: Stage,
    /// `primitive_color.vert`: the compiled files' name, before `.spv` or
    /// `.dxbc`.
    name: []const u8,
    /// After the preamble.
    defines: Defines = .{},
    /// The files of `src/shaders/` after the defines, in order, each
    /// named without its dialect's extension.
    parts: []const []const u8,
    /// A material's, after the parts.
    color_function: ?ColorFunction = null,
    /// The stage whose HLSL and MSL it shares, and so its DXBC, which are
    /// compiled once, as that stage's.
    shares_hlsl_and_msl_of: ?[]const u8 = null,

    /// Stages whose SPIR-V is committed and whose DXBC is not yet, as `fxc`
    /// runs only on Windows; each joins `all` once `zig build shaders-dxbc`
    /// has written its DXBC.
    pub const awaiting_dxbc = [_]Variant{.pattern_material_fragment};

    /// Every stage whose SPIR-V and DXBC are committed.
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
    } ++ primitiveVariantFragments(.color) ++ primitiveVariantFragments(.extended_color);

    fn primitiveVariantFragments(comptime colors: Colors) [PrimitiveVariant.all.len]Variant {
        var fragments: [PrimitiveVariant.all.len]Variant = undefined;
        for (&fragments, PrimitiveVariant.all) |*fragment, primitive| fragment.* = .primitiveVariantFragment(colors, primitive);
        return fragments;
    }

    pub fn primitiveVertex(comptime colors: Colors) Variant {
        return .{
            .stage = .vertex,
            .name = "primitive_" ++ @tagName(colors) ++ ".vert",
            .defines = .{ .extended_color = colors == .extended_color },
            .parts = &.{ "draw_uniforms", "primitive_interface", "primitive.vert" },
        };
    }

    /// Replacing writes only coverage, so one fragment stage serves both
    /// color types.
    pub fn primitiveFragment(comptime colors: Colors, comptime blending: Blending) Variant {
        const parts: []const []const u8 = &.{ "draw_uniforms", "primitive_interface", "fragment", "primitive_coverage", "primitive.frag" };
        return switch (blending) {
            .premultiplied_over => .{
                .stage = .fragment,
                .name = "primitive_" ++ @tagName(colors) ++ ".frag",
                .defines = .{ .extended_color = colors == .extended_color },
                .parts = parts,
            },
            .replace => .{ .stage = .fragment, .name = "primitive_replace.frag", .defines = .{ .replace = true }, .parts = parts },
        };
    }

    /// The fragment stage of `primitive` alone, blending over the target.
    pub fn primitiveVariantFragment(comptime colors: Colors, comptime primitive: PrimitiveVariant) Variant {
        const every_primitive = primitiveFragment(colors, .premultiplied_over);
        var fragment = every_primitive;
        fragment.name = "primitive_" ++ @tagName(colors) ++ "_" ++ primitive.name() ++ ".frag";
        fragment.defines.primitive = primitive;
        fragment.shares_hlsl_and_msl_of = every_primitive.name;
        return fragment;
    }

    /// A strip of four vertices over the whole target, for a pass with no
    /// instances.
    pub const cover_vertex: Variant = .{ .stage = .vertex, .name = "cover.vert", .parts = &.{"cover.vert"} };

    pub const blur_horizontally_fragment: Variant = .{
        .stage = .fragment,
        .name = "blur_horizontally.frag",
        .parts = &.{ "draw_uniforms", "fragment", "blur", "blur_horizontally.frag" },
    };

    pub const blurred_backdrop_fragment: Variant = .{
        .stage = .fragment,
        .name = "blurred_backdrop.frag",
        .parts = &.{ "draw_uniforms", "primitive_interface", "fragment", "primitive_coverage", "blur", "blurred_backdrop.frag" },
    };

    /// `color_function` defines `zuiMaterialColor`, and is the stage's
    /// last text.
    pub fn materialFragment(comptime material_name: []const u8, comptime color_function: ColorFunction) Variant {
        return .{
            .stage = .fragment,
            .name = "material_" ++ material_name ++ ".frag",
            .parts = &.{ "draw_uniforms", "primitive_interface", "fragment", "primitive_coverage", "material.frag" },
            .color_function = color_function,
        };
    }

    /// A band of a second color sweeping across the fallback.
    pub const sheen_material_fragment: Variant = .materialFragment("sheen", .{
        .glsl = @embedFile("shaders/sheen.material.glsl"),
        .hlsl = @embedFile("shaders/sheen.material.hlsl"),
        .wgsl = @embedFile("shaders/sheen.material.wgsl"),
        .msl = @embedFile("shaders/sheen.material.metal"),
    });

    /// A pattern between two colors packed into the parameters: solid,
    /// a sweeping sheen, or aurora's waves.
    pub const pattern_material_fragment: Variant = .materialFragment("pattern", .{
        .glsl = @embedFile("shaders/pattern.material.glsl"),
        .hlsl = @embedFile("shaders/pattern.material.hlsl"),
        .wgsl = @embedFile("shaders/pattern.material.wgsl"),
        .msl = @embedFile("shaders/pattern.material.metal"),
    });

    pub fn presentFragment(comptime presenting: Presenting) Variant {
        return .{
            .stage = .fragment,
            .name = "present_" ++ @tagName(presenting) ++ ".frag",
            .defines = .{ .present_scrgb = presenting == .scrgb_fp16 },
            .parts = &.{ "draw_uniforms", "fragment", "present.frag" },
        };
    }

    pub fn source(comptime variant: Variant, comptime dialect: Dialect) []const u8 {
        comptime {
            @setEvalBranchQuota(100_000);
            var text: []const u8 = dialect.preamble() ++ variant.defines.text(dialect);
            switch (dialect) {
                .glsl, .glsl_es, .vulkan => text = text ++ switch (variant.stage) {
                    .vertex => "#define ZUI_VARYING out\n",
                    .fragment => "#define ZUI_VARYING in\n",
                },
                .hlsl, .wgsl, .msl => {},
            }
            for (variant.parts, 0..) |part, index| {
                text = text ++ (if (index == 0) "" else "\n") ++ @embedFile("shaders/" ++ part ++ dialect.extension());
            }
            if (variant.color_function) |color_function| text = text ++ "\n" ++ color_function.of(dialect);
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

    /// Its DXBC container, compiled by `zig build shaders`.
    pub fn dxbc(comptime variant: Variant) []const u8 {
        return &struct {
            const bytes align(4) = @embedFile("shaders/dxbc/" ++ (variant.shares_hlsl_and_msl_of orelse variant.name) ++ ".dxbc").*;
        }.bytes;
    }

    /// Where `zig build shaders` writes its DXBC, from the package.
    pub fn dxbcPath(comptime variant: Variant) []const u8 {
        return "src/shaders/dxbc/" ++ (variant.shares_hlsl_and_msl_of orelse variant.name) ++ ".dxbc";
    }
};
