const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_draw = @import("zui_draw");
const zui_gpu = @import("zui_gpu");
const zui_gpu_webgl = @import("zui_gpu_webgl");
const zui_testing = @import("zui_testing");
const zui_truetype = @import("zui_truetype");
const zui_webgl = @import("zui_webgl");

const testing = std.testing;
/// The suite declares its colors past SDR, which the page's own pattern
/// material does not take.
const Renderer = zui_webgl.RendererWith(.{
    .backends = &.{zui_gpu_webgl.WebGl2},
    .materials = &.{zui_gpu.pipelines.patternMaterial(.extended_color)},
    .material_target = .{ .colors = .extended_color },
});
const largest = zui_testing.largest_reference_target;
const image_side = 16;

const page = struct {
    extern "zui_test" fn zuiTestRegisterCanvas() u32;
    extern "zui_test" fn zuiTestUnregisterCanvas(canvas: u32) void;
};

test "the renderer passes zui's renderer suite on a page's canvas, drawing backdrop blurs and materials" {
    const canvas = try Canvas.create();
    defer canvas.destroy();
    var harness: DrawnHarness = .{ .canvas = canvas };
    try canvas.expectConforms(&harness);
}

test "the pixels on a page's canvas are the CPU reference's within its tolerances, at every scale" {
    const canvas = try Canvas.create();
    defer canvas.destroy();
    var harness: ComparedHarness = .{ .canvas = canvas, .cpu_reference = undefined };
    try harness.cpu_reference.init(testing.allocator, &canvas.text, largest, .{ .canvas = canvas });
    defer harness.cpu_reference.deinit(testing.allocator);
    try canvas.expectConforms(&harness);
}

const Canvas = struct {
    id: u32,
    text: zui_truetype.Text = .{},
    renderer: Renderer = .{},
    size: [2]u32 = largest,
    texels: [largest[0] * largest[1]][4]u8 = undefined,
    read_failure: ?anyerror = null,
    solid_images: [4]SolidImage = undefined,
    solid_image_count: usize = 0,

    const SolidImage = struct { texture: zui_gpu.Texture, texels: [image_side * image_side][4]u8 };

    fn create() !*Canvas {
        const canvas = try testing.allocator.create(Canvas);
        errdefer testing.allocator.destroy(canvas);
        canvas.* = .{ .id = page.zuiTestRegisterCanvas() };
        errdefer page.zuiTestUnregisterCanvas(canvas.id);
        try canvas.renderer.init(.{ .gpa = testing.allocator, .io = .failing, .surface = canvas.surface() }, &canvas.text);
        return canvas;
    }

    fn destroy(canvas: *Canvas) void {
        canvas.renderer.deinit();
        page.zuiTestUnregisterCanvas(canvas.id);
        testing.allocator.destroy(canvas);
    }

    fn expectConforms(canvas: *Canvas, harness: anytype) !void {
        try testing.expectEqual(.gpu_backend, canvas.renderer.drawing.drawing_through);
        try zui_testing.expectRendererConforms(Renderer, harness, .{ .gpa = testing.allocator, .io = .failing });
        if (canvas.read_failure) |failure| return failure;
        try testing.expectEqual(0, canvas.renderer.frames_dropped_while_lost);
        try testing.expectEqual(0, canvas.renderer.sceneOverflows());
        try testing.expectEqual(0, canvas.renderer.drawing.gpuDiagnostics().lowered_materials);
    }

    fn surface(canvas: *const Canvas) zui.Surface {
        return .{ .window = .main, .pixel_size = canvas.size, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = canvas.id } } } };
    }

    fn surfaceOf(canvas: *Canvas, size: [2]u32) zui.Surface {
        canvas.size = size;
        return canvas.surface();
    }

    fn readBack(canvas: *Canvas) void {
        const drawing = &canvas.renderer.drawing;
        const texels = canvas.texels[0 .. @as(usize, canvas.size[0]) * canvas.size[1]];
        drawing.gpu.backendAt(0).?.readSwapchain(drawing.swapchainOf(.main).?, .whole(canvas.size), std.mem.sliceAsBytes(texels)) catch |err| {
            canvas.read_failure = err;
        };
    }

    fn pixel(canvas: *const Canvas, x: u32, y: u32) zui.Color {
        const texel = canvas.texels[@as(usize, y) * canvas.size[0] + x];
        return .{ .r = texel[0], .g = texel[1], .b = texel[2], .a = texel[3] };
    }

    fn solidImage(canvas: *Canvas, color: zui.Color) zui_gpu.Image {
        const solid = &canvas.solid_images[canvas.solid_image_count];
        canvas.solid_image_count += 1;
        solid.texels = @splat(.{ color.r, color.g, color.b, color.a });
        const image = canvas.renderer.makeImage(.{ .size = .{ image_side, image_side }, .rgba = std.mem.sliceAsBytes(&solid.texels) }) catch |err| std.debug.panic("the renderer made no image: error.{t}", .{err});
        solid.texture = image.texture;
        return image;
    }
};

fn HarnessOn(comptime Harness: type) type {
    return struct {
        pub fn renderer(harness: *Harness) *Renderer {
            return &harness.canvas.renderer;
        }

        pub fn text(harness: *Harness) *zui_truetype.Text {
            return &harness.canvas.text;
        }

        pub fn beginDraw(harness: *Harness, size: [2]u32) zui.Surface {
            return harness.canvas.surfaceOf(size);
        }

        pub fn endDraw(harness: *Harness) void {
            harness.canvas.readBack();
        }

        pub fn pixel(harness: *Harness, x: u32, y: u32) zui.Color {
            return harness.canvas.pixel(x, y);
        }

        pub fn image(harness: *Harness, color: zui.Color) zui_gpu.Image {
            return harness.canvas.solidImage(color);
        }
    };
}

const DrawnHarness = struct {
    pub const config = zui_app.contextConfig(Renderer, .{ .Text = zui_truetype.Text });
    const on_canvas = HarnessOn(DrawnHarness);
    pub const renderer = on_canvas.renderer;
    pub const text = on_canvas.text;
    pub const beginDraw = on_canvas.beginDraw;
    pub const endDraw = on_canvas.endDraw;
    pub const pixel = on_canvas.pixel;
    pub const image = on_canvas.image;

    canvas: *Canvas,

    pub fn material(_: *DrawnHarness, color: zui.Color) zui_gpu.Material {
        const solid: zui_gpu.Material.PatternMaterial = .{ .first = color };
        return solid.material();
    }
};

/// The reference draws a backdrop blur as its tint and a material as its
/// fallback, so the frames it is compared on have neither.
const ComparedHarness = struct {
    pub const config = config: {
        var compared = DrawnHarness.config;
        compared.commands.remove(.backdrop_blur);
        compared.commands.remove(.material);
        compared.MaterialHandle = void;
        break :config compared;
    };
    const on_canvas = HarnessOn(ComparedHarness);
    pub const renderer = on_canvas.renderer;
    pub const text = on_canvas.text;
    pub const beginDraw = on_canvas.beginDraw;
    pub const endDraw = on_canvas.endDraw;
    pub const pixel = on_canvas.pixel;
    pub const image = on_canvas.image;

    canvas: *Canvas,
    cpu_reference: zui_draw.ConformanceReferenceOf(SolidImages),

    pub fn reference(harness: *ComparedHarness) *zui_draw.ConformanceReferenceOf(SolidImages) {
        return &harness.cpu_reference;
    }
};

const SolidImages = struct {
    pub const Handle = zui_gpu.Image;

    canvas: *const Canvas,

    pub fn imageOf(images: SolidImages, handle: Handle) zui_draw.reference.Image {
        for (images.canvas.solid_images[0..images.canvas.solid_image_count]) |*solid| {
            if (solid.texture == handle.texture) return .{ .width = image_side, .height = image_side, .texels = &solid.texels };
        }
        return .{ .width = 0, .height = 0, .texels = &.{} };
    }
};
