const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");

const pipelines = zui_gpu.pipelines;
const Colors = pipelines.Colors;

const outputs = [_]zui.OutputFormat{ .sdr, .scrgb_fp16 };
const color_types = [_]Colors{ .color, .extended_color };
const variant_count = outputs.len * color_types.len;

/// Where a scene in `output` is drawn: `rgba8_unorm` holding sRGB's
/// encoding, or `rgba16_float` holding it extended past SDR white.
pub fn textureFormatOf(output: zui.OutputFormat) zui_gpu.TextureFormat {
    return switch (output) {
        .sdr => .rgba8_unorm,
        .scrgb_fp16 => .rgba16_float,
    };
}

/// The drawing stage's pipelines every backend is started with, each by
/// its place here: the primitives and the blurred backdrop in either color
/// for either target, the blur along rows, and the present into either
/// output.
pub const all: [2 * variant_count + 1 + outputs.len]zui_gpu.PipelineDescription = made: {
    @setEvalBranchQuota(100_000);
    var descriptions: [2 * variant_count + 1 + outputs.len]zui_gpu.PipelineDescription = undefined;
    for (outputs) |output| for (color_types) |colors| {
        const variant = variantOf(colors, output);
        descriptions[variant] = pipelines.primitives(.{ .colors = colors, .target_format = textureFormatOf(output) });
        descriptions[variant_count + variant] = pipelines.blurredBackdrop(.{ .colors = colors, .target_format = textureFormatOf(output) });
    };
    descriptions[2 * variant_count] = pipelines.blurHorizontally(.{});
    for (outputs, 0..) |output, index| descriptions[2 * variant_count + 1 + index] = pipelines.present(.{ .output = output });
    break :made descriptions;
};

fn variantOf(colors: Colors, output: zui.OutputFormat) usize {
    return @as(usize, @intFromEnum(output)) * color_types.len + @intFromEnum(colors);
}

pub fn primitives(colors: Colors, output: zui.OutputFormat) zui_gpu.Pipeline {
    return @enumFromInt(variantOf(colors, output));
}

pub fn blurredBackdrop(colors: Colors, output: zui.OutputFormat) zui_gpu.Pipeline {
    return @enumFromInt(variant_count + variantOf(colors, output));
}

pub const blur_horizontally: zui_gpu.Pipeline = @enumFromInt(2 * variant_count);

pub fn present(output: zui.OutputFormat) zui_gpu.Pipeline {
    return @enumFromInt(2 * variant_count + 1 + @as(usize, @intFromEnum(output)));
}

test "each pipeline is found where the list holds it" {
    for (outputs) |output| for (color_types) |colors| {
        const drawn = all[@intFromEnum(primitives(colors, output))];
        try std.testing.expectEqual(textureFormatOf(output), drawn.target_format);
        try std.testing.expectEqual(pipelines.instanceStride(colors), drawn.instance_stride);
        try std.testing.expect(std.mem.startsWith(u8, all[@intFromEnum(blurredBackdrop(colors, output))].name, "blurred backdrop"));
    };
    try std.testing.expect(std.mem.startsWith(u8, all[@intFromEnum(blur_horizontally)].name, "blur horizontally"));
    try std.testing.expectEqual(zui_gpu.TextureFormat.rgba16_float, all[@intFromEnum(present(.scrgb_fp16))].target_format);
}
