const std = @import("std");

/// A Gaussian blur along one axis, sampled at whole pixels out to three
/// standard deviations: the pixel itself, then each pair of neighbouring
/// pixels on either side taken by one linearly filtered sample between
/// them, placed so the filter splits it as the two pixels' weights do.
/// The weights sum to one.
///
/// ```zig
/// const taps: zui_draw.BlurTaps = .gaussian(radius * pixels_per_unit);
/// var sum: [4]f32 = @splat(0);
/// for (taps.offsets[0..taps.count], taps.weights[0..taps.count]) |offset, weight| {
///     const texel = sampleLinear(x + offset, y);
///     for (&sum, texel) |*channel, value| channel.* += value * weight;
/// }
/// ```
pub const BlurTaps = struct {
    pub const max_pairs_per_side = 64;
    pub const max_count = 2 * max_pairs_per_side + 1;
    /// Wider blurs are drawn at this standard deviation, in pixels.
    pub const max_sigma: f32 = 2.0 * max_pairs_per_side / 3.0;

    /// In pixels from the pixel blurred: 0, then each pair's at plus and
    /// minus its distance.
    offsets: [max_count]f32 = undefined,
    weights: [max_count]f32 = undefined,
    count: usize = 0,

    /// No blur, for a `sigma_pixels` of 0 or less, is one tap of the pixel
    /// itself.
    pub fn gaussian(sigma_pixels: f32) BlurTaps {
        var taps: BlurTaps = .{};
        const sigma = @min(sigma_pixels, max_sigma);
        if (!(sigma > 0)) {
            taps.add(0, 1);
            return taps;
        }
        const reach: usize = @min(@as(usize, @intFromFloat(@ceil(3 * sigma))), 2 * max_pairs_per_side);
        var total = weightAt(0, sigma);
        for (1..reach + 1) |distance| total += 2 * weightAt(distance, sigma);
        taps.add(0, weightAt(0, sigma) / total);
        var near: usize = 1;
        while (near <= reach) : (near += 2) {
            const near_weight = weightAt(near, sigma);
            const far_weight = if (near + 1 <= reach) weightAt(near + 1, sigma) else 0;
            const pair_weight = near_weight + far_weight;
            const near_distance: f32 = @floatFromInt(near);
            const offset = near_distance + far_weight / pair_weight;
            taps.add(offset, pair_weight / total);
            taps.add(-offset, pair_weight / total);
        }
        return taps;
    }

    fn weightAt(distance: usize, sigma: f32) f32 {
        const pixels: f32 = @floatFromInt(distance);
        return @exp(-pixels * pixels / (2 * sigma * sigma));
    }

    fn add(self: *BlurTaps, offset: f32, weight: f32) void {
        self.offsets[self.count] = offset;
        self.weights[self.count] = weight;
        self.count += 1;
    }
};

test "a blur's taps sum to one and are symmetric" {
    for ([_]f32{ 0.5, 3, 8, 21.3, 42, 200 }) |sigma| {
        const taps: BlurTaps = .gaussian(sigma);
        var total: f32 = 0;
        for (taps.weights[0..taps.count]) |weight| total += weight;
        try std.testing.expectApproxEqAbs(@as(f32, 1), total, 1e-5);
        try std.testing.expect(taps.count % 2 == 1 and taps.count <= BlurTaps.max_count);
        for (1..taps.count / 2 + 1) |pair| try std.testing.expectEqual(taps.offsets[2 * pair - 1], -taps.offsets[2 * pair]);
    }
}

test "a pair's sample sits between its two pixels, nearer the heavier" {
    const taps: BlurTaps = .gaussian(8);
    try std.testing.expectEqual(@as(f32, 0), taps.offsets[0]);
    try std.testing.expect(taps.offsets[1] > 1 and taps.offsets[1] < 1.5);
}

test "no blur is a single tap of the pixel itself" {
    const taps: BlurTaps = .gaussian(0);
    try std.testing.expectEqual(1, taps.count);
    try std.testing.expectEqual(@as(f32, 1), taps.weights[0]);
}
