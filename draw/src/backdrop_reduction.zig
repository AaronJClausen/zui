const std = @import("std");

/// How far a backdrop is reduced before it is blurred, so a wide blur
/// takes no more taps than a narrow one: each reduced pixel is the mean of a
/// square of `factor` pixels on a side, and what is drawn is interpolated
/// linearly between reduced pixels.
///
/// ```zig
/// const reduction: zui_draw.BackdropReduction = .of(radius * pixels_per_unit);
/// const taps: zui_draw.BlurTaps = .gaussian(reduction.sigma);
/// const reduced_width = reduction.reducedLength(region_width);
/// ```
pub const BackdropReduction = struct {
    /// Blurs under this standard deviation, in pixels, are not reduced.
    pub const least_reduced_sigma: f32 = 8;
    pub const max_factor = 64;
    /// Wider blurs are drawn at this standard deviation, in pixels.
    pub const max_sigma: f32 = least_reduced_sigma * max_factor;

    /// 1 for a blur drawn at full size, otherwise a power of 2.
    factor: u32,
    /// The standard deviation to blur by, in reduced pixels. The square's
    /// mean and the interpolation blur too, and are taken off it.
    sigma: f32,

    pub fn of(sigma_pixels: f32) BackdropReduction {
        const sigma = @min(sigma_pixels, max_sigma);
        var factor: u32 = 1;
        while (factor < max_factor and sigma / @as(f32, @floatFromInt(factor)) >= least_reduced_sigma) factor *= 2;
        if (factor == 1) return .{ .factor = 1, .sigma = sigma };
        const pixels: f32 = @floatFromInt(factor);
        const reduced_sigma = sigma / pixels;
        const mean_variance = (1 - 1 / (pixels * pixels)) / 12;
        const interpolation_variance = 1.0 / 6.0;
        return .{ .factor = factor, .sigma = @sqrt(reduced_sigma * reduced_sigma - mean_variance - interpolation_variance) };
    }

    /// The reduced pixels along `pixels` of a region, one past each end
    /// among them, where the region's edge is repeated.
    pub fn reducedLength(reduction: BackdropReduction, pixels: u32) u32 {
        return (std.math.divCeil(u32, pixels, reduction.factor) catch unreachable) + 2;
    }

    /// The most `reducedLength` gives for any blur that is reduced.
    pub fn largestReducedLength(pixels: u32) u32 {
        return (BackdropReduction{ .factor = 2, .sigma = 0 }).reducedLength(pixels);
    }
};

test "a narrow blur is not reduced, and a wide one leaves 4 to 8 reduced pixels of standard deviation" {
    for ([_]f32{ 0, 0.5, 4, 7.99 }) |sigma| try std.testing.expectEqual(BackdropReduction{ .factor = 1, .sigma = sigma }, BackdropReduction.of(sigma));
    for ([_]struct { f32, u32 }{ .{ 8, 2 }, .{ 15.9, 2 }, .{ 16, 4 }, .{ 42, 8 }, .{ 80, 16 }, .{ 511, 64 }, .{ 512, 64 }, .{ 9000, 64 } }) |case| {
        const sigma, const factor = case;
        const reduction: BackdropReduction = .of(sigma);
        try std.testing.expectEqual(factor, reduction.factor);
        try std.testing.expect(reduction.sigma > 3.9 and reduction.sigma < 8);
        try std.testing.expect(reduction.reducedLength(37) <= BackdropReduction.largestReducedLength(37));
    }
}
