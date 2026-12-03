const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");

const pipelines = zui_gpu.pipelines;

/// A material of one color, its parameters 0 to 3, which the renderer
/// suite asks for: it shows a material's pipeline drew in place of its
/// fallback. Its DXBC is `solid_material.frag.hlsl` compiled by the
/// Windows SDK's fxc, and its SPIR-V `solid_material.frag.vulkan.glsl`
/// compiled by glslangValidator:
///
/// ```sh
/// fxc /nologo /WX /T ps_5_1 /E main /Qstrip_debug /Qstrip_priv /Fo solid_material.frag.dxbc solid_material.frag.hlsl
/// glslangValidator -V -g0 -S frag -o solid_material.frag.spv solid_material.frag.vulkan.glsl
/// ```
pub fn description(comptime colors: pipelines.Colors) zui_gpu.MaterialDescription {
    return pipelines.material(.{
        .name = "solid",
        .colors = colors,
        .color_function = glsl_color_function,
        .hlsl_fragment = @embedFile("solid_material.frag.dxbc"),
        .spirv_fragment = &solid_spirv,
    });
}

const solid_spirv align(4) = @embedFile("solid_material.frag.spv").*;
const glsl_color_function = "vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback) {\n    return material_parameters[0];\n}\n";
const hlsl_color_function = "float4 zuiMaterialColor(float2 position, float2 size, float4 fallback) {\n    return material_parameters[0];\n}\n";

/// `color`, opaque, as the first of the renderer's materials draws it.
pub fn of(color: zui.Color) zui_gpu.Material {
    return .{ .description = 0, .parameters = .{
        @as(f32, @floatFromInt(color.r)) / 255,
        @as(f32, @floatFromInt(color.g)) / 255,
        @as(f32, @floatFromInt(color.b)) / 255,
        @as(f32, @floatFromInt(color.a)) / 255,
        0,
        0,
        0,
        0,
    } };
}

test "the solid material's committed HLSL is what its color function makes" {
    try std.testing.expectEqualStrings(pipelines.materialHlslSource("solid", hlsl_color_function), @embedFile("solid_material.frag.hlsl"));
}

test "the solid material's committed Vulkan GLSL is what its color function makes" {
    try std.testing.expectEqualStrings(pipelines.materialVulkanSource("solid", glsl_color_function), @embedFile("solid_material.frag.vulkan.glsl"));
}
