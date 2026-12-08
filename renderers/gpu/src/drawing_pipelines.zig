const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");

const pipelines = zui_gpu.pipelines;
const Colors = pipelines.Colors;
const PrimitiveVariant = pipelines.PrimitiveVariant;

const outputs = [_]zui.OutputFormat{ .sdr, .scrgb_fp16 };
const color_types = [_]Colors{ .color, .extended_color };
const target_count = outputs.len * color_types.len;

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
pub const all: [2 * target_count + 1 + outputs.len]zui_gpu.PipelineDescription = made: {
    @setEvalBranchQuota(100_000);
    var descriptions: [2 * target_count + 1 + outputs.len]zui_gpu.PipelineDescription = undefined;
    for (outputs) |output| for (color_types) |colors| {
        const target = targetOf(colors, output);
        descriptions[target] = pipelines.primitives(.{ .colors = colors, .target_format = textureFormatOf(output) });
        descriptions[target_count + target] = pipelines.blurredBackdrop(.{ .colors = colors, .target_format = textureFormatOf(output) });
    };
    descriptions[2 * target_count] = pipelines.blurHorizontally(.{});
    for (outputs, 0..) |output, index| descriptions[2 * target_count + 1 + index] = pipelines.present(.{ .output = output });
    break :made descriptions;
};

/// What clears the window over a content stream's layer below it, in
/// either color for either target, made after `all`.
pub const holes: [target_count]zui_gpu.PipelineDescription = made: {
    @setEvalBranchQuota(100_000);
    var descriptions: [target_count]zui_gpu.PipelineDescription = undefined;
    for (outputs) |output| for (color_types) |colors| {
        descriptions[targetOf(colors, output)] = pipelines.primitives(.{ .colors = colors, .target_format = textureFormatOf(output), .blend = .replace });
    };
    break :made descriptions;
};

/// Each variant of the primitive program in either color for either
/// target, made after the rest by a backend that prefers narrow programs.
pub const narrow: [target_count * PrimitiveVariant.all.len]zui_gpu.PipelineDescription = made: {
    @setEvalBranchQuota(1_000_000);
    var descriptions: [target_count * PrimitiveVariant.all.len]zui_gpu.PipelineDescription = undefined;
    for (outputs) |output| for (color_types) |colors| for (PrimitiveVariant.all) |variant| {
        descriptions[narrowIndexOf(colors, output, variant)] = pipelines.primitiveVariant(.{ .colors = colors, .target_format = textureFormatOf(output), .variant = variant });
    };
    break :made descriptions;
};

fn targetOf(colors: Colors, output: zui.OutputFormat) usize {
    return @as(usize, @intFromEnum(output)) * color_types.len + @intFromEnum(colors);
}

fn narrowIndexOf(colors: Colors, output: zui.OutputFormat, variant: PrimitiveVariant) usize {
    return targetOf(colors, output) * PrimitiveVariant.all.len + variant.index();
}

/// The program that draws every primitive.
pub fn primitives(colors: Colors, output: zui.OutputFormat) zui_gpu.Pipeline {
    return @enumFromInt(targetOf(colors, output));
}

/// Only for a renderer that makes `holes`.
pub fn hole(colors: Colors, output: zui.OutputFormat) zui_gpu.Pipeline {
    return @enumFromInt(all.len + targetOf(colors, output));
}

/// The narrow program that draws `variant`'s primitives, or the one that
/// draws every primitive for null. Only for a backend that made `narrow`,
/// from the handle `first_narrow`.
pub fn primitivesBy(first_narrow: usize, colors: Colors, output: zui.OutputFormat, variant: ?PrimitiveVariant) zui_gpu.Pipeline {
    const drawn = variant orelse return primitives(colors, output);
    return @enumFromInt(first_narrow + narrowIndexOf(colors, output, drawn));
}

pub fn blurredBackdrop(colors: Colors, output: zui.OutputFormat) zui_gpu.Pipeline {
    return @enumFromInt(target_count + targetOf(colors, output));
}

pub const blur_horizontally: zui_gpu.Pipeline = @enumFromInt(2 * target_count);

pub fn present(output: zui.OutputFormat) zui_gpu.Pipeline {
    return @enumFromInt(2 * target_count + 1 + @as(usize, @intFromEnum(output)));
}

test "each pipeline is found where the lists hold it" {
    for (outputs) |output| for (color_types) |colors| {
        const drawn = all[@intFromEnum(primitives(colors, output))];
        try std.testing.expectEqual(textureFormatOf(output), drawn.target_format);
        try std.testing.expectEqual(pipelines.instanceStride(colors), drawn.instance_stride);
        try std.testing.expectEqual(primitives(colors, output), primitivesBy(all.len, colors, output, null));
        const cleared = holes[@intFromEnum(hole(colors, output)) - all.len];
        try std.testing.expectEqual(zui_gpu.Blend.replace, cleared.blend);
        try std.testing.expectEqual(textureFormatOf(output), cleared.target_format);
        try std.testing.expectEqual(pipelines.instanceStride(colors), cleared.instance_stride);
        inline for (PrimitiveVariant.all) |variant| {
            const variant_pipeline = narrow[@intFromEnum(primitivesBy(all.len, colors, output, variant)) - all.len];
            try std.testing.expectEqual(textureFormatOf(output), variant_pipeline.target_format);
            try std.testing.expectEqual(pipelines.instanceStride(colors), variant_pipeline.instance_stride);
            try std.testing.expect(std.mem.indexOf(u8, variant_pipeline.name, ", " ++ comptime variant.name() ++ ", ") != null);
        }
        try std.testing.expect(std.mem.startsWith(u8, all[@intFromEnum(blurredBackdrop(colors, output))].name, "blurred backdrop"));
    };
    try std.testing.expect(std.mem.startsWith(u8, all[@intFromEnum(blur_horizontally)].name, "blur horizontally"));
    try std.testing.expectEqual(zui_gpu.TextureFormat.rgba16_float, all[@intFromEnum(present(.scrgb_fp16))].target_format);
}
