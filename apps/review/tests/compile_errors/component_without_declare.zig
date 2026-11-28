const zui_review = @import("zui_review");

const Swatch = struct {
    pub const Content = struct { label: []const u8 };
    pub const zuiPreviews = .{ .short = Content{ .label = "Go" } };
};

comptime {
    _ = zui_review.Catalog(&.{Swatch}, .glance);
}
