const zui = @import("zui");
const zui_webgl = @import("zui_webgl");

/// A context of images alone, with the corner shapes and image handles
/// `zui_webgl.Renderer` draws.
pub const ImageUi = zui.Context(.{
    .ImageHandle = zui_webgl.Renderer.ImageHandle,
    .corner_shapes = zui_webgl.Renderer.zui_corner_shapes,
    .limits = .{ .max_elements = 16 },
});

pub const viewport: [2]f32 = .{ 112, 48 };
pub const image_size: [2]u32 = .{ 4, 4 };

/// The image's texels, the top row first, sRGB-encoded with straight
/// alpha: opaque primaries and greys, and a translucent row.
pub const texels: [image_size[0] * image_size[1]][4]u8 = .{
    .{ 255, 0, 0, 255 },    .{ 0, 255, 0, 255 },     .{ 0, 0, 255, 255 },    .{ 255, 255, 255, 255 },
    .{ 0, 0, 0, 255 },      .{ 128, 128, 128, 255 }, .{ 255, 255, 0, 255 },  .{ 0, 255, 255, 255 },
    .{ 255, 0, 255, 128 },  .{ 32, 96, 160, 128 },   .{ 255, 255, 255, 64 }, .{ 0, 0, 0, 0 },
    .{ 200, 120, 40, 255 }, .{ 40, 200, 120, 255 },  .{ 120, 40, 200, 255 }, .{ 250, 250, 250, 255 },
};

/// The image drawn at its own size, scaled up eightfold, and stretched,
/// tinted and rounded, over a slate that shows through its translucent row.
///
/// ```zig
/// var ui: image_frame.ImageUi = try .init(gpa, io);
/// const image = try renderer.makeImage(.{ .size = image_frame.image_size, .rgba = std.mem.sliceAsBytes(&image_frame.texels) });
/// try renderer.zuiSubmit(surface, image_frame.declare(&ui, image));
/// ```
pub fn declare(ui: *ImageUi, image: zui_webgl.Renderer.ImageHandle) *const ImageUi.Frame {
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = viewport } });
    ui.open(.{
        .decoration = .{ .background = .rgb(0x405060) },
        .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .grow, .height = .grow }, .padding = .all(8), .child_gap = 8 },
    });
    ui.image(.{ .handle = image }, .{ .layout = .{ .sizing = .{ .width = .fixed(4), .height = .fixed(4) } } });
    ui.image(.{ .handle = image }, .{ .layout = .{ .sizing = .{ .width = .fixed(32), .height = .fixed(32) } } });
    ui.image(.{ .handle = image, .tint = .rgb(0xffc080), .corner_radius = .all(8) }, .{ .layout = .{ .sizing = .{ .width = .fixed(44), .height = .fixed(28) } } });
    ui.close();
    return ui.endFrame();
}
