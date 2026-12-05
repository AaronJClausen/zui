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

/// The most chroma sRGB can show at `lightness` and `hue`, to within
/// 1/4096 of 0.4: none at black and at white.
pub fn mostChromaInSrgb(lightness: f32, hue: f32) f32 {
    if (lightness <= 0 or lightness >= 1) return 0;
    var shown: f32 = 0;
    var hidden: f32 = 0.4;
    for (0..chroma_search_steps) |_| {
        const tried = (shown + hidden) / 2;
        const color: zui_color.Oklch = .{ .lightness = lightness, .chroma = tried, .hue_degrees = hue };
        if (zui_color.isInGamut(color.toOklab().toLinear())) shown = tried else hidden = tried;
    }
    return shown;
}

const chroma_search_steps = 12;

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
