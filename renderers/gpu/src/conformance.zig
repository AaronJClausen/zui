const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const zui_testing = @import("zui_testing");
const zui_truetype = @import("zui_truetype");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const solid_material = @import("solid_material.zig");
const backend_under_test = @import("backend_under_test.zig");
const conformance_windows = @import("conformance_windows.zig");
const BackendsSwitchedForTest = @import("backends_switched_for_test.zig").BackendsSwitchedForTest;
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");
const approved = @import("test_card_approved_images");

const testing = std.testing;
const Display = conformance_windows.Display;
const Window = conformance_windows.Window;
const largest = zui_testing.largest_reference_target;
const image_side = 16;
const conformance: zui_testing.RendererConformance = .{ .gpa = testing.allocator, .io = testing.io };

test {
    _ = solid_material;
    _ = conformance_windows;
}

/// Runs `case`, a function of `Conformance(Backend)`, on each backend this
/// target tries, skipping the test only where none starts.
fn onEachBackend(comptime case: []const u8) !void {
    var ran = false;
    inline for (zui_gpu_renderer.default_backends) |Backend| {
        if (@field(Conformance(Backend), case)()) {
            ran = true;
        } else |err| {
            if (err != error.SkipZigTest) return err;
        }
    }
    if (!ran) return error.SkipZigTest;
}

test "the renderer passes zui's renderer suite into an offscreen surface, drawing backdrop blurs and materials" {
    try onEachBackend("expectSuiteOffscreen");
}

test "the renderer's pixels are the CPU reference's within its tolerances, at every scale, into .sdr and .scrgb_fp16 offscreen surfaces" {
    try onEachBackend("expectReferenceOffscreen");
}

test "the renderer's pixels presented to a window are the CPU reference's within its tolerances, at every scale, in each format the backend presents" {
    try onEachBackend("expectReferenceOnWindow");
}

test "zui's pattern material draws its first color alone, and aurora's waves between its colors, or its fallback where its pipeline was not made" {
    try onEachBackend("expectPatternMaterial");
}

test "a second window is attached, drawn and detached, and a window drawn at a new size has its swapchain resized first, all with an allocator that fails after init" {
    try onEachBackend("expectWindowsAttachedResizedDetached");
}

test "a window's swapchain holds the frame the present pass copied into it, upright, an scRGB one's at the monitor's SDR white" {
    try onEachBackend("expectPresentedFrame");
}

test "a present that finds its window resized is answered by resizing the swapchain and presenting again, and a window gone is error.SurfaceLost" {
    try onEachBackend("expectOutOfDateAndLost");
}

test "a window in a format its backend does not present in is refused, and the window drawn in one it does" {
    try onEachBackend("expectUnpresentedFormatRefused");
}

fn Conformance(comptime Backend: type) type {
    return struct {
        const OnBackend = zui_gpu_renderer.Renderer(.{
            .backends = &.{Backend},
            .materials = &.{solid_material.description(.extended_color)},
            .material_target = .{ .colors = .extended_color },
        });
        const is_direct3d12 = Backend.zui_api == .direct3d12;
        const sdr_and_scrgb: []const zui.OutputFormat = &.{ .sdr, .scrgb_fp16 };

        /// Swapchain formats the backend makes on `display`: both on Direct3D 12,
        /// `.sdr` alone on OpenGL, and on Vulkan `.scrgb_fp16` too where a probe
        /// window attaches with it.
        fn windowFormats(renderer: *OnBackend, display: *Display) ![]const zui.OutputFormat {
            if (is_direct3d12) return sdr_and_scrgb;
            if (Backend.zui_api != .vulkan) return sdr_and_scrgb[0..1];
            var probe = try display.openWindow(window_size);
            defer probe.close();
            const extended = probe.surface(@enumFromInt(7), window_size, .scrgb_fp16);
            renderer.zuiAttachSurface(extended) catch |err| switch (err) {
                error.SurfaceUnsupported => return sdr_and_scrgb[0..1],
                else => return err,
            };
            defer renderer.zuiDetachSurface(extended);
            // Once Direct3D 12's debug layer is on in the process, NVIDIA's
            // Vulkan driver ends it in vkDestroyDevice when an scRGB
            // swapchain was destroyed unpresented and none was presented
            // after it.
            const probed = renderer.swapchainOf(extended.window).?;
            try renderer.gpu.execute(&.{.{ .target = .{ .swapchain = probed }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
            try renderer.gpu.present(probed);
            return sdr_and_scrgb;
        }

        /// The renderer and the text both harnesses draw through.
        const Drawing = struct {
            text: zui_truetype.Text = .{},
            renderer: OnBackend = .{},
            read_failure: ?anyerror = null,

            fn init(drawing: *Drawing) !void {
                return drawing.initPresentingTo(testing.allocator, null);
            }

            fn initPresentingTo(drawing: *Drawing, gpa: std.mem.Allocator, window: ?zui.Surface) !void {
                drawing.* = .{};
                try backend_under_test.initOrSkip(&drawing.renderer, gpa, testing.io, window, &drawing.text);
            }

            fn deinit(drawing: *Drawing) void {
                drawing.renderer.deinit();
            }

            fn read(drawing: *Drawing, into: []u8) void {
                drawing.renderer.readFrame(.main, into) catch |err| {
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
                try backend_under_test.expectNoValidationErrors(&drawing.renderer);
            }
        };

        /// The suite alone, at scale 1 into `.sdr` offscreen surfaces. A backdrop
        /// blur must average what lies beneath it, and a material must draw in
        /// place of its fallback.
        const DrawnHarness = struct {
            pub const config = zui_app.contextConfig(OnBackend, .{ .Text = zui_truetype.Text });

            drawing: *Drawing,
            read_back: zui_testing.ReadBack(.sdr) = .{ .rows = .top_down },

            pub fn renderer(self: *DrawnHarness) *OnBackend {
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
        /// surfaces of `format`: offscreen, or `window` resized to each frame and
        /// presented to. The reference draws a backdrop blur as its tint and a
        /// material as its fallback, so the compared frames have neither.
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
            window: ?*Window = null,
            size: [2]u32 = .{ 0, 0 },
            cpu_reference: MeasuringReference = undefined,
            sdr_texels: [largest[0] * largest[1]][4]u8 = undefined,
            half_float_texels: [largest[0] * largest[1]][4]f16 = undefined,
            solid_images: [SolidImages.capacity]SolidImages.Solid = undefined,
            solid_image_count: usize = 0,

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

            pub fn renderer(self: *ComparedHarness) *OnBackend {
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
                const window = self.window orelse return .offscreen(.{ .pixel_size = size, .format = self.format });
                window.resize(size) catch |err| std.debug.panic("the window was not resized: error.{t}", .{err});
                return window.surface(.main, size, self.format);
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

        fn expectPatternMaterial() !void {
            const OnBackendWithPatterns = zui_gpu_renderer.Renderer(.{ .backends = &.{Backend}, .materials = &.{zui_gpu.pipelines.patternMaterial(.color)} });
            const PatternUi = zui.Context(zui_app.contextConfig(OnBackendWithPatterns, .{ .Text = zui_truetype.Text }));
            const Pattern = zui_gpu.Material.PatternMaterial;
            var text: zui_truetype.Text = .{};
            var renderer: OnBackendWithPatterns = .{};
            try backend_under_test.initOrSkip(&renderer, testing.allocator, testing.io, null, &text);
            defer renderer.deinit();
            var ui: PatternUi = try .init(testing.allocator, testing.io, &text);
            defer ui.deinit(testing.allocator);

            const fallback: zui.Color = .rgb(0x204060);
            ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 64, 32 } } });
            ui.open(.{ .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .grow, .height = .grow } } });
            const solid: Pattern = .{ .first = .rgb(0xff0000) };
            ui.box(.{ .decoration = .{ .background = fallback, .material = solid.material() }, .layout = .{ .sizing = .{ .width = .fixed(32), .height = .fixed(32) } } });
            const aurora: Pattern = .{ .pattern = .aurora, .first = .black, .second = .white, .scale = 8 };
            ui.box(.{ .decoration = .{ .background = fallback, .material = aurora.material() }, .layout = .{ .sizing = .{ .width = .fixed(32), .height = .fixed(32) } } });
            ui.close();
            const frame = ui.endFrame();
            defer ui.release(frame);
            for (sdr_and_scrgb) |format| {
                try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 64, 32 }, .format = format }), frame);
                try expectPatternDrawn(&renderer, format, fallback);
            }
            try backend_under_test.expectNoValidationErrors(&renderer);
        }

        fn sdrLevelsOf(texel: [4]f16) [4]u8 {
            var levels: [4]u8 = undefined;
            for (&levels, texel) |*level, value| level.* = @intFromFloat(@round(std.math.clamp(@as(f32, value), 0, 1) * 255));
            return levels;
        }

        fn expectPatternDrawn(renderer: anytype, format: zui.OutputFormat, fallback: zui.Color) !void {
            var drawn: [64 * 32]zui.Color = undefined;
            switch (format) {
                inline else => |each| {
                    var texels: [64 * 32][4]if (each == .sdr) u8 else f16 = undefined;
                    try renderer.readFrame(.main, std.mem.sliceAsBytes(&texels));
                    for (&drawn, texels) |*color, texel| {
                        const levels: [4]u8 = if (each == .sdr) texel else sdrLevelsOf(texel);
                        color.* = .{ .r = levels[0], .g = levels[1], .b = levels[2], .a = levels[3] };
                    }
                },
            }
            const middle_of_solid = drawn[16 * 64 + 16];
            if (renderer.gpu.report().materials_unavailable > 0) {
                std.debug.print("{t} made no pattern material, so it draws the fallback\n", .{renderer.gpu.capabilities().api});
                try testing.expectEqual(fallback, middle_of_solid);
                try testing.expect(renderer.gpuDiagnostics().lowered_materials > 0);
                return;
            }
            try testing.expectEqual(zui.Color.rgb(0xff0000), middle_of_solid);
            var darkest: u8 = 255;
            var lightest: u8 = 0;
            for (0..32) |y| for (32..64) |x| {
                const shade = drawn[y * 64 + x];
                try testing.expect(shade.r == shade.g and shade.g == shade.b);
                darkest = @min(darkest, shade.r);
                lightest = @max(lightest, shade.r);
            };
            try testing.expect(darkest < 96 and lightest > 160);
            try testing.expectEqual(0, renderer.gpuDiagnostics().lowered_materials);
            try testing.expectEqual(0, renderer.diagnostics.lowered.get(.material));
        }

        fn expectSuiteOffscreen() !void {
            var drawing: Drawing = undefined;
            try drawing.init();
            defer drawing.deinit();
            var harness: DrawnHarness = .{ .drawing = &drawing };
            try zui_testing.expectRendererConforms(OnBackend, &harness, conformance);
            try testing.expectEqual(0, drawing.renderer.backdrop_blurs_lowered);
            try testing.expectEqual(0, drawing.renderer.gpuDiagnostics().lowered_materials);
            try drawing.expectNoValidationErrors();
        }

        fn expectReferenceOffscreen() !void {
            var drawing: Drawing = undefined;
            try drawing.init();
            defer drawing.deinit();
            const harness = try testing.allocator.create(ComparedHarness);
            defer testing.allocator.destroy(harness);
            for ([_]zui.OutputFormat{ .sdr, .scrgb_fp16 }) |format| {
                harness.* = .{ .drawing = &drawing, .format = format };
                try harness.init();
                defer harness.deinit();
                try zui_testing.expectRendererConforms(OnBackend, harness, conformance);
                const capabilities = drawing.renderer.gpu.capabilities();
                std.debug.print("{t} on {s}, {t}: the largest difference from the reference, in levels, at each scale of {any}: {any}\n", .{
                    capabilities.api, capabilities.adapter, format, zui_testing.reference_scales, harness.cpu_reference.largest_differences,
                });
            }
            try drawing.expectNoValidationErrors();
        }

        fn expectReferenceOnWindow() !void {
            var display: Display = try .open();
            defer display.close();
            var window = try display.openWindow(largest);
            defer window.close();
            var drawing: Drawing = undefined;
            try drawing.initPresentingTo(testing.allocator, window.surface(.main, largest, .sdr));
            defer drawing.deinit();
            const harness = try testing.allocator.create(ComparedHarness);
            defer testing.allocator.destroy(harness);
            for (try windowFormats(&drawing.renderer, &display)) |format| {
                harness.* = .{ .drawing = &drawing, .format = format, .window = &window };
                try harness.init();
                defer harness.deinit();
                try zui_testing.expectRendererConforms(OnBackend, harness, conformance);
                const capabilities = drawing.renderer.gpu.capabilities();
                std.debug.print("{t} on {s}, a window of {t} in {t}: the largest difference from the reference, in levels, at each scale of {any}: {any}\n", .{
                    capabilities.api, capabilities.adapter, std.meta.activeTag(display), format, zui_testing.reference_scales, harness.cpu_reference.largest_differences,
                });
            }
            try testing.expectEqual(0, drawing.renderer.presents_out_of_date);
            try drawing.expectNoValidationErrors();
        }

        const Ui = zui.Context(DrawnHarness.config);
        const window_size: [2]u32 = .{ 96, 64 };

        fn whiteAndRed(ui: *Ui) *const Ui.Frame {
            const half_width: f32 = @floatFromInt(window_size[0] / 2);
            const height: f32 = @floatFromInt(window_size[1]);
            ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ @floatFromInt(window_size[0]), height } } });
            ui.open(.{ .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .grow, .height = .grow } } });
            ui.box(.{ .decoration = .{ .background = .white }, .layout = .{ .sizing = .{ .width = .fixed(half_width), .height = .fixed(height) } } });
            ui.box(.{ .decoration = .{ .background = .rgba(0xff000080) }, .layout = .{ .sizing = .{ .width = .fixed(half_width), .height = .fixed(height / 2) } } });
            ui.close();
            return ui.endFrame();
        }

        const WindowDrawing = struct {
            failing_after_init: std.testing.FailingAllocator,
            drawing: Drawing = undefined,
            ui: Ui = undefined,

            fn init(self: *WindowDrawing, first: zui.Surface) !void {
                self.* = .{ .failing_after_init = .init(testing.allocator, .{}) };
                try self.drawing.initPresentingTo(self.failing_after_init.allocator(), first);
                errdefer self.drawing.deinit();
                self.ui = try .init(testing.allocator, testing.io, &self.drawing.text);
                self.drawing.renderer.clear_color = .black;
                self.failing_after_init.fail_index = self.failing_after_init.alloc_index;
                self.failing_after_init.resize_fail_index = self.failing_after_init.resize_index;
            }

            fn deinit(self: *WindowDrawing) void {
                self.ui.deinit(testing.allocator);
                self.drawing.deinit();
            }

            fn submit(self: *WindowDrawing, surface: zui.Surface) !void {
                const frame = whiteAndRed(&self.ui);
                defer self.ui.release(frame);
                try frame.diagnostics.check();
                try self.drawing.renderer.zuiSubmit(surface, frame);
                try self.drawing.renderer.diagnostics.check();
            }

            fn presentedCount(self: *WindowDrawing, window: zui.WindowId) u32 {
                return self.drawing.renderer.gpu.backendAt(0).?.presentedCount(self.drawing.renderer.swapchainOf(window).?);
            }

            fn expectNoInducedFailure(self: *const WindowDrawing) !void {
                try testing.expect(!self.failing_after_init.has_induced_failure);
            }
        };

        /// The first texel of the window's last frame: levels of `.sdr`, or an
        /// `.scrgb_fp16` texel's half floats.
        fn firstTexelOfFrame(renderer: *OnBackend, window: zui.WindowId, format: zui.OutputFormat) ![4]f32 {
            const texel_count = window_size[0] * window_size[1];
            switch (format) {
                .sdr => {
                    var texels: [texel_count][4]u8 = undefined;
                    try renderer.readFrame(window, std.mem.sliceAsBytes(&texels));
                    return .{ @floatFromInt(texels[0][0]), @floatFromInt(texels[0][1]), @floatFromInt(texels[0][2]), @floatFromInt(texels[0][3]) };
                },
                .scrgb_fp16 => {
                    var texels: [texel_count][4]f16 = undefined;
                    try renderer.readFrame(window, std.mem.sliceAsBytes(&texels));
                    return .{ texels[0][0], texels[0][1], texels[0][2], texels[0][3] };
                },
            }
        }

        fn expectWindowsAttachedResizedDetached() !void {
            var display: Display = try .open();
            defer display.close();
            var first = try display.openWindow(window_size);
            defer first.close();
            var second = try display.openWindow(window_size);
            defer second.close();
            var drawn: WindowDrawing = undefined;
            try drawn.init(first.surface(.main, window_size, .sdr));
            defer drawn.deinit();
            const renderer = &drawn.drawing.renderer;
            const window_formats = try windowFormats(renderer, &display);
            const second_format = window_formats[window_formats.len - 1];
            const second_surface = second.surface(@enumFromInt(1), window_size, second_format);

            try testing.expect(!renderer.presentsAlpha(second_surface));
            try renderer.zuiAttachSurface(second_surface);
            try renderer.zuiAttachSurface(second_surface);
            try testing.expectEqual(2, renderer.gpu.swapchains.count);
            try testing.expectEqual(builtin.os.tag == .windows, renderer.presentsAlpha(second_surface));
            try drawn.submit(first.surface(.main, window_size, .sdr));
            try drawn.submit(second_surface);
            try testing.expectEqual(1, drawn.presentedCount(.main));
            try testing.expectEqual(1, drawn.presentedCount(second_surface.window));
            const white: [4]f32 = switch (second_format) {
                .sdr => @splat(255),
                .scrgb_fp16 => @splat(1),
            };
            try testing.expectEqual(white, try firstTexelOfFrame(renderer, second_surface.window, second_format));

            renderer.zuiDetachSurface(second_surface);
            try testing.expect(!renderer.presentsAlpha(second_surface));
            try testing.expectEqual(1, renderer.gpu.swapchains.count);
            try testing.expectError(error.NothingDrawn, firstTexelOfFrame(renderer, second_surface.window, second_format));

            const larger: [2]u32 = .{ 160, 120 };
            try first.resize(larger);
            try drawn.submit(first.surface(.main, larger, .sdr));
            var resized: [160 * 120][4]u8 = undefined;
            try renderer.readFrame(.main, std.mem.sliceAsBytes(&resized));
            try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, resized[0]);
            try testing.expectEqual(0, renderer.presents_out_of_date);
            try drawn.expectNoInducedFailure();
            try drawn.drawing.expectNoValidationErrors();
        }

        fn expectPresentedFrame() !void {
            var display: Display = try .open();
            defer display.close();
            var window = try display.openWindow(window_size);
            defer window.close();
            var drawn: WindowDrawing = undefined;
            try drawn.init(window.surface(.main, window_size, .sdr));
            defer drawn.deinit();
            const renderer = &drawn.drawing.renderer;
            const backend = renderer.gpu.backendAt(0).?;
            const top_right = window_size[0] - 1;
            const bottom_right = window_size[0] * window_size[1] - 1;
            for (try windowFormats(renderer, &display)) |format| {
                if (is_direct3d12) {
                    // Two buffers take turns, so after the second present the one
                    // read is the first's, which shows the same frame.
                    for (0..2) |_| try drawn.submit(window.surface(.main, window_size, format));
                } else {
                    // A window's back buffer is undefined once presented, so the
                    // frame's present pass is executed again and read before the
                    // next present.
                    try drawn.submit(window.surface(.main, window_size, format));
                    try renderer.gpu.execute(renderer.passes[renderer.last_frame.passes - 1 ..][0..1]);
                }
                const swapchain = renderer.swapchainOf(.main).?;
                switch (format) {
                    .sdr => {
                        var presented: [window_size[0] * window_size[1]][4]u8 = undefined;
                        try backend.readSwapchain(swapchain, .whole(window_size), std.mem.sliceAsBytes(&presented));
                        var drawn_frame: [window_size[0] * window_size[1]][4]u8 = undefined;
                        try renderer.readFrame(.main, std.mem.sliceAsBytes(&drawn_frame));
                        try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, presented[0]);
                        try testing.expectEqual([4]u8{ 128, 0, 0, 255 }, presented[top_right]);
                        try testing.expectEqual([4]u8{ 0, 0, 0, 255 }, presented[bottom_right]);
                        try testing.expectEqualSlices([4]u8, &drawn_frame, &presented);
                    },
                    .scrgb_fp16 => {
                        var presented: [window_size[0] * window_size[1]][4]f16 = undefined;
                        try backend.readSwapchain(swapchain, .whole(window_size), std.mem.sliceAsBytes(&presented));
                        const sdr_white: f32 = presented[0][0];
                        var read_white: zui_gpu_renderer.SdrWhite = .{};
                        defer read_white.deinit();
                        try testing.expectApproxEqRel(read_white.of(window.surface(.main, window_size, format).nativeWindow().?), sdr_white, 0.001);
                        try testing.expectEqual(presented[0][0], presented[0][2]);
                        try testing.expectEqual(@as(f16, 1), presented[0][3]);
                        const red: f32 = presented[top_right][0];
                        try testing.expectApproxEqRel(zui_draw.reference.decode(128.0 / 255.0) * sdr_white, red, 0.01);
                        try testing.expectEqual(@as(f16, 0), presented[bottom_right][0]);
                        std.debug.print("an scRGB window's white was presented at {d} times scRGB's 1.0\n", .{sdr_white});
                    },
                }
            }
            try drawn.expectNoInducedFailure();
            try drawn.drawing.expectNoValidationErrors();
        }

        /// Runs only on Direct3D 12 and Vulkan on Win32. OpenGL draws a resized
        /// window at its EGL surface's size, which no present reports, and the
        /// harness resizes no Wayland surface.
        fn expectOutOfDateAndLost() !void {
            if (!is_direct3d12 and !(Backend.zui_api == .vulkan and builtin.os.tag == .windows)) return error.SkipZigTest;
            var display: Display = try .open();
            defer display.close();
            var window = try display.openWindow(window_size);
            defer window.close();
            var drawn: WindowDrawing = undefined;
            try drawn.init(window.surface(.main, window_size, .sdr));
            defer drawn.deinit();
            const renderer = &drawn.drawing.renderer;
            try drawn.submit(window.surface(.main, window_size, .sdr));
            try testing.expectEqual(1, drawn.presentedCount(.main));

            try window.resize(.{ 200, 150 });
            try drawn.submit(window.surface(.main, window_size, .sdr));
            try testing.expectEqual(1, renderer.presents_out_of_date);
            // Direct3D 12 finds the window resized only after presenting to it,
            // and Vulkan presents nothing out of date.
            const presented_through_resize: u32 = if (is_direct3d12) 3 else 2;
            try testing.expectEqual(presented_through_resize, drawn.presentedCount(.main));
            try drawn.submit(window.surface(.main, window_size, .sdr));
            try testing.expectEqual(1, renderer.presents_out_of_date);

            const gone = window.surface(.main, window_size, .sdr);
            window.close();
            try testing.expectError(error.SurfaceLost, drawn.submit(gone));
            renderer.zuiDetachSurface(gone);
            try testing.expectEqual(0, renderer.gpu.swapchains.count);
            try drawn.expectNoInducedFailure();
            try drawn.drawing.expectNoValidationErrors();
        }

        fn expectUnpresentedFormatRefused() !void {
            if (is_direct3d12) return error.SkipZigTest;
            var display: Display = try .open();
            defer display.close();
            var first = try display.openWindow(window_size);
            defer first.close();
            var second = try display.openWindow(window_size);
            defer second.close();
            var drawn: WindowDrawing = undefined;
            try drawn.init(first.surface(.main, window_size, .sdr));
            defer drawn.deinit();
            const renderer = &drawn.drawing.renderer;
            if ((try windowFormats(renderer, &display)).len == sdr_and_scrgb.len) {
                std.debug.print("skipped, as {t} presents scRGB to this display's windows\n", .{Backend.zui_api});
                return error.SkipZigTest;
            }

            try testing.expectError(error.SurfaceUnsupported, renderer.zuiAttachSurface(second.surface(@enumFromInt(1), window_size, .scrgb_fp16)));
            try testing.expectEqual(1, renderer.gpu.swapchains.count);
            try testing.expectError(error.SurfaceUnsupported, drawn.submit(first.surface(.main, window_size, .scrgb_fp16)));
            std.debug.print("{t} refused an scRGB window: {s}\n", .{ Backend.zui_api, renderer.gpu.backendAt(0).?.failureMessage() });
            try drawn.submit(first.surface(.main, window_size, .sdr));
            try testing.expectEqual(1, drawn.presentedCount(.main));
            try drawn.expectNoInducedFailure();
        }
    };
}

test "with every backend switched off, every scene of the test card is presented into a window through the CPU renderer, its approved image pixel for pixel, allocating nothing after init" {
    const card_size = test_card.window_size;
    const Fallback = zui_gpu_renderer.Default;
    const Card = struct {
        harness: headless.Harness(Fallback) = .{},
        failing_after_init: std.testing.FailingAllocator = undefined,
        renderer: Fallback = .{},
        drawn: [card_size[0] * card_size[1]][4]u8 = undefined,
    };
    var display: Display = try .open();
    defer display.close();
    var window = try display.openWindow(card_size);
    defer window.close();
    const surface = window.surface(.main, card_size, .sdr);

    const card = try testing.allocator.create(Card);
    defer testing.allocator.destroy(card);
    card.* = .{ .failing_after_init = .init(testing.allocator, .{}) };
    try card.harness.init(testing.allocator, testing.io);
    defer card.harness.deinit();
    {
        const switched: BackendsSwitchedForTest = .set("none");
        defer switched.restore();
        try card.renderer.init(.{ .gpa = card.failing_after_init.allocator(), .io = testing.io, .surface = surface }, &card.harness.text);
    }
    defer card.renderer.deinit();
    card.failing_after_init.fail_index = card.failing_after_init.alloc_index;
    card.failing_after_init.resize_fail_index = card.failing_after_init.resize_index;
    card.renderer.clear_color = card.harness.card.background();
    try testing.expectEqual(zui_gpu_renderer.DrawingThrough.cpu_renderer, card.renderer.drawing_through);
    for (card.renderer.startReport().attempts) |attempt| try testing.expectEqual(zui_gpu.Outcome.switched_off, attempt.outcome);

    var failed = false;
    inline for (comptime std.enums.values(test_card.Scene)) |scene| {
        const frame = card.harness.heldFrame(scene);
        defer card.harness.ui.release(frame);
        try frame.diagnostics.check();
        try card.renderer.zuiSubmit(surface, frame);
        try card.renderer.diagnostics.check();
        const decoded = try zui_draw.png.read(testing.allocator, approved.of(@tagName(scene)));
        defer decoded.deinit(testing.allocator);
        const differing = try differingFromPresented(&card.renderer, decoded.pixels(), &card.drawn);
        if (differing > 0) {
            failed = true;
            std.debug.print("the test card's {t} scene, presented through the CPU renderer into a {t} window, differs from its approved image in {d} pixels\n", .{ scene, surface.kind(), differing });
        }
    }
    const presentation = card.renderer.cpu_renderer.presentation;
    try testing.expectEqual(std.enums.values(test_card.Scene).len, presentation.presented_frames);
    try testing.expect(!card.failing_after_init.has_induced_failure);
    if (failed) return error.TestUnexpectedResult;
}

/// Counts pixels of the CPU renderer's last frame that differ from
/// `expected`. Linux reads the memory the compositor or X server reads;
/// Windows, where GDI keeps nothing, reads the frame handed to GDI.
fn differingFromPresented(renderer: anytype, expected: zui_draw.png.Pixels, drawn: [][4]u8) !usize {
    var differing: usize = 0;
    if (renderer.cpu_renderer.presented(.main)) |presented| {
        try testing.expectEqual([2]u32{ expected.width, expected.height }, presented.size);
        for (expected.texels, 0..) |wanted, index| {
            const found = presented.texel(@intCast(index % expected.width), @intCast(index / expected.width));
            differing += @intFromBool(!std.mem.eql(u8, &wanted, &found));
        }
        return differing;
    }
    try renderer.readFrame(.main, std.mem.sliceAsBytes(drawn));
    for (expected.texels, drawn) |wanted, found| differing += @intFromBool(!std.mem.eql(u8, &wanted, &found));
    return differing;
}
