//! `zui.design.Oklch` through `zui_color`'s conversions.

const zui = @import("zui");
const zui_color = @import("zui_color");

const Oklch = zui.design.Oklch;

pub fn oklchOfColor(color: zui.Color) Oklch {
    return designOklch(zui_color.Oklch.fromColor(color));
}

/// `color` in linear sRGB, its chroma reduced until sRGB can show it,
/// keeping its lightness and hue.
pub fn gamutMappedLinear(color: Oklch) [3]f32 {
    return colorOklch(color).toLinearInGamut();
}

/// `amount` 0 is `from`, 1 is `to`, mixed in OKLab.
pub fn mix(from: Oklch, to: Oklch, amount: f32) Oklch {
    return designOklch(colorOklch(from).toOklab().mix(colorOklch(to).toOklab(), amount).toOklch());
}

fn colorOklch(color: Oklch) zui_color.Oklch {
    return .{ .lightness = color.lightness, .chroma = color.chroma, .hue_degrees = color.hue };
}

fn designOklch(color: zui_color.Oklch) Oklch {
    return .{ .lightness = color.lightness, .chroma = color.chroma, .hue = color.hue_degrees };
}
