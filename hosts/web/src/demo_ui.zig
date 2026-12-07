const zui = @import("zui");
const Renderer = @import("zui_webgl").Renderer;

/// A context whose frames and records have the shape of the tour's, so the
/// browser decodes the tour's stream and the tour reads the browser's records.
pub const DemoUi = zui.Context(.{
    .Sources = DemoSources,
    .limits = .{ .max_render_commands = 32768, .max_text_bytes = 256 * 1024 },
    .commands = Renderer.zui_commands,
    .extended_color = Renderer.zui_extended_color,
    .ImageHandle = Renderer.ImageHandle,
    .MaterialHandle = Renderer.MaterialHandle,
    .corner_shapes = Renderer.zui_corner_shapes,
});

/// The tour reads only the records of a context with sources. A live record
/// writes no deliveries, so an empty source stands in for the tour's.
pub const DemoSources = struct {
    tour: NothingDelivered = .{},

    pub const NothingDelivered = struct {
        pub const Delivery = void;
        pub const View = void;

        pub fn zuiSwap(_: *NothingDelivered) void {}
        pub fn zuiView(_: *NothingDelivered) void {}
        pub fn zuiDelivery(_: *const NothingDelivered, _: *void) void {}
        pub fn zuiInject(_: *NothingDelivered, _: *const void) void {}
    };
};
