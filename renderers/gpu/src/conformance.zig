const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const zui_testing = @import("zui_testing");
const zui_truetype = @import("zui_truetype");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const solid_material = @import("solid_material.zig");

const testing = std.testing;
const OnDirect3D12 = zui_gpu_renderer.Renderer(.{
    .backends = &.{zui_gpu_direct3d.Direct3D12},
    .materials = &.{solid_material.description(.extended_color)},
    .material_target = .{ .colors = .extended_color },
});
const largest = zui_testing.largest_reference_target;
const image_side = 16;

/// The renderer and the text its frames are measured in, which both
/// harnesses draw through.
const Drawing = struct {
    text: zui_truetype.Text = .{},
    renderer: OnDirect3D12 = .{},
    read_failure: ?anyerror = null,

    /// Started with the debug layer where it is installed, or the test
    /// skipped, saying why, where no adapter, WARP among them, starts.
    fn init(drawing: *Drawing) !void {
        drawing.* = .{};
        drawing.renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null, .preferences = .{ .validation = true } }, &drawing.text) catch |err| {
            const outcome = drawing.renderer.startReport().attempts[0].outcome;
            if (outcome == .failed and (outcome.failed == error.DriverMissing or outcome.failed == error.NoSuitableAdapter)) {
                std.debug.print("skipped, as Direct3D 12 did not start ({t})\n", .{outcome.failed});
                return error.SkipZigTest;
            }
            return err;
        };
    }

    fn deinit(drawing: *Drawing) void {
        drawing.renderer.deinit();
    }

    fn read(drawing: *Drawing, into: []u8) void {
        drawing.renderer.readOffscreen(.main, into) catch |err| {
            drawing.read_failure = err;
        };
    }

    fn solidImage(drawing: *Drawing, color: zui.Color) zui_gpu.Image {
        const texels: [image_side * image_side]zui.Color = @splat(color);
        return drawing.renderer.makeImage(.{ .size = .{ image_side, image_side }, .rgba = std.mem.sliceAsBytes(&texels) }) catch |err| {
            std.debug.panic("the renderer made no image: error.{t}", .{err});
        };
    }

    fn expectNoValidationErrors(drawing: *Drawing) !void {
        if (drawing.read_failure) |failure| return failure;
        const backend = drawing.renderer.gpu.backendAt(0).?;
        const errors = backend.validationErrorCount();
        if (errors == 0) return;
        std.debug.print("the debug layer reported {d} errors: {s}\n", .{ errors, backend.failureMessage() });
        return error.TestUnexpectedResult;
    }
};

/// The suite on its own, at a scale of 1 into `.sdr` offscreen surfaces,
/// where it checks that a backdrop blur averages what lies beneath it
/// and a material is drawn in place of its fallback.
const DrawnHarness = struct {
    pub const config = zui_app.contextConfig(OnDirect3D12, .{ .Text = zui_truetype.Text });

    drawing: *Drawing,
    read_back: zui_testing.ReadBack(.sdr) = .{ .rows = .top_down },

    pub fn renderer(self: *DrawnHarness) *OnDirect3D12 {
        return &self.drawing.renderer;
    }

    pub fn text(self: *DrawnHarness) *zui_truetype.Text {
        return &self.drawing.text;
    }

    pub fn beginDraw(_: *DrawnHarness, size: [2]u32) zui.Surface {
        return .offscreen(.{ .pixel_size = size });
    }

    pub fn endDraw(self: *DrawnHarness) void {
        self.drawing.read(self.read_back.bytes());
    }

    pub fn pixel(self: *DrawnHarness, x: u32, y: u32) zui.Color {
        return self.read_back.pixel(x, y);
    }

    pub fn image(self: *DrawnHarness, color: zui.Color) zui_gpu.Image {
        return self.drawing.solidImage(color);
    }

    pub fn material(_: *DrawnHarness, color: zui.Color) zui_gpu.Material {
        return solid_material.of(color);
    }
};

/// The suite compared with the CPU reference at every scale, into
/// offscreen surfaces of `format`. The reference draws a backdrop blur as
/// its tint and a material as its fallback, so the frames it compares have
/// neither.
const ComparedHarness = struct {
    pub const config = config: {
        var compared = DrawnHarness.config;
        compared.commands.remove(.backdrop_blur);
        compared.commands.remove(.material);
        compared.MaterialHandle = void;
        break :config compared;
    };

    drawing: *Drawing,
    format: zui.OutputFormat,
    size: [2]u32 = .{ 0, 0 },
    cpu_reference: MeasuringReference = undefined,
    sdr_texels: [largest[0] * largest[1]][4]u8 = undefined,
    half_float_texels: [largest[0] * largest[1]][4]f16 = undefined,
    solid_images: [SolidImages.capacity]SolidImages.Solid = undefined,
    solid_image_count: usize = 0,

    /// Each image the suite asks for is one color, so the reference draws
    /// it from texels of that color.
    const SolidImages = struct {
        pub const Handle = zui_gpu.Image;
        const capacity = 4;

        harness: *const ComparedHarness,

        const Solid = struct { texture: zui_gpu.Texture, texels: [image_side * image_side][4]u8 };

        pub fn imageOf(images: SolidImages, handle: Handle) zui_draw.reference.Image {
            for (images.harness.solid_images[0..images.harness.solid_image_count]) |*solid| {
                if (solid.texture == handle.texture) return .{ .width = image_side, .height = image_side, .texels = &solid.texels };
            }
            return .{ .width = 0, .height = 0, .texels = &.{} };
        }
    };

    fn init(self: *ComparedHarness) !void {
        try self.cpu_reference.compared.init(testing.allocator, &self.drawing.text, largest, .{ .harness = self });
        self.cpu_reference.harness = self;
        self.cpu_reference.largest_differences = @splat(0);
    }

    fn deinit(self: *ComparedHarness) void {
        self.cpu_reference.compared.deinit(testing.allocator);
    }

    pub fn renderer(self: *ComparedHarness) *OnDirect3D12 {
        return &self.drawing.renderer;
    }

    pub fn text(self: *ComparedHarness) *zui_truetype.Text {
        return &self.drawing.text;
    }

    pub fn reference(self: *ComparedHarness) *MeasuringReference {
        return &self.cpu_reference;
    }

    pub fn beginDraw(self: *ComparedHarness, size: [2]u32) zui.Surface {
        self.size = size;
        return .offscreen(.{ .pixel_size = size, .format = self.format });
    }

    pub fn endDraw(self: *ComparedHarness) void {
        const texel_count = @as(usize, self.size[0]) * self.size[1];
        switch (self.format) {
            .sdr => self.drawing.read(std.mem.sliceAsBytes(self.sdr_texels[0..texel_count])),
            .scrgb_fp16 => self.drawing.read(std.mem.sliceAsBytes(self.half_float_texels[0..texel_count])),
        }
    }

    pub fn pixel(self: *ComparedHarness, x: u32, y: u32) zui.Color {
        const texel = self.sdr_texels[@as(usize, y) * self.size[0] + x];
        return .{ .r = texel[0], .g = texel[1], .b = texel[2], .a = texel[3] };
    }

    /// Decoded to linear scRGB with straight alpha, as the CPU reference
    /// reads its own half floats.
    pub fn extendedPixel(self: *ComparedHarness, x: u32, y: u32) zui.ExtendedColor {
        const texel = self.half_float_texels[@as(usize, y) * self.size[0] + x];
        const alpha: f32 = texel[3];
        if (alpha == 0) return .transparent;
        const decode = zui_draw.reference.decode;
        return .linear(decode(texel[0] / alpha), decode(texel[1] / alpha), decode(texel[2] / alpha), alpha);
    }

    pub fn image(self: *ComparedHarness, color: zui.Color) zui_gpu.Image {
        const made = self.drawing.solidImage(color);
        const solid = &self.solid_images[self.solid_image_count];
        solid.* = .{ .texture = made.texture, .texels = @splat(.{ color.r, color.g, color.b, color.a }) };
        self.solid_image_count += 1;
        return made;
    }
};

/// The CPU reference, which also keeps the largest difference between the
/// renderer's pixels and its own at each scale, over the pixels it drew.
const MeasuringReference = struct {
    compared: zui_draw.ConformanceReferenceOf(ComparedHarness.SolidImages),
    harness: *ComparedHarness,
    largest_differences: [zui_testing.reference_scales.len]f32,

    pub fn draw(self: *MeasuringReference, frame: anytype, size: [2]u32, format: zui.OutputFormat) !void {
        try self.compared.draw(frame, size, format);
        const scale_index = for (zui_testing.reference_scales, 0..) |scale, index| {
            if (std.mem.eql(u32, &zui_testing.targetSizeAt(scale), &size)) break index;
        } else unreachable;
        const largest_difference = &self.largest_differences[scale_index];
        for (0..size[1]) |row| for (0..size[0]) |column| {
            const x: u32 = @intCast(column);
            const y: u32 = @intCast(row);
            const kinds, _ = zui_testing.kindsOf(self.compared.kindsAt(x, y));
            if (kinds.count() == 0) continue;
            const found, const expected = switch (format) {
                .sdr => .{ zui_testing.encodedLevels(self.harness.pixel(x, y)), zui_testing.encodedLevels(self.compared.pixel(x, y)) },
                .scrgb_fp16 => .{ zui_testing.encodedLevels(self.harness.extendedPixel(x, y)), zui_testing.encodedLevels(self.compared.extendedPixel(x, y)) },
            };
            largest_difference.* = @max(largest_difference.*, zui_testing.levelDifference(found, expected));
        };
    }

    pub fn pixel(self: *MeasuringReference, x: u32, y: u32) zui.Color {
        return self.compared.pixel(x, y);
    }

    pub fn extendedPixel(self: *MeasuringReference, x: u32, y: u32) zui.ExtendedColor {
        return self.compared.extendedPixel(x, y);
    }

    pub fn kindsAt(self: *const MeasuringReference, x: u32, y: u32) zui_draw.reference.PixelKinds {
        return self.compared.kindsAt(x, y);
    }
};

test {
    _ = solid_material;
}

const conformance: zui_testing.RendererConformance = .{ .gpa = testing.allocator, .io = testing.io };

test "the renderer passes zui's renderer suite on Direct3D 12 into an offscreen surface, drawing backdrop blurs and materials" {
    var drawing: Drawing = undefined;
    try drawing.init();
    defer drawing.deinit();
    var harness: DrawnHarness = .{ .drawing = &drawing };
    try zui_testing.expectRendererConforms(OnDirect3D12, &harness, conformance);
    try testing.expectEqual(0, drawing.renderer.backdrop_blurs_lowered);
    try testing.expectEqual(0, drawing.renderer.gpuDiagnostics().lowered_materials);
    try drawing.expectNoValidationErrors();
}

test "the renderer's pixels on Direct3D 12 are the CPU reference's within its tolerances, at every scale, into .sdr and .scrgb_fp16 offscreen surfaces" {
    var drawing: Drawing = undefined;
    try drawing.init();
    defer drawing.deinit();
    const harness = try testing.allocator.create(ComparedHarness);
    defer testing.allocator.destroy(harness);
    for ([_]zui.OutputFormat{ .sdr, .scrgb_fp16 }) |format| {
        harness.* = .{ .drawing = &drawing, .format = format };
        try harness.init();
        defer harness.deinit();
        try zui_testing.expectRendererConforms(OnDirect3D12, harness, conformance);
        const capabilities = drawing.renderer.gpu.capabilities();
        std.debug.print("{t} on {s}, {t}: the largest difference from the reference, in levels, at each scale of {any}: {any}\n", .{
            capabilities.api, capabilities.adapter, format, zui_testing.reference_scales, harness.cpu_reference.largest_differences,
        });
    }
    try drawing.expectNoValidationErrors();
}
