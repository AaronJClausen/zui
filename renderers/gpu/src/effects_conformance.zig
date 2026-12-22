const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_draw = @import("zui_draw");
const zui_gpu = @import("zui_gpu");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const zui_testing = @import("zui_testing");
const zui_truetype = @import("zui_truetype");
const backend_under_test = @import("backend_under_test.zig");
const solid_material = @import("solid_material.zig");

const testing = std.testing;
const viewport: [2]u32 = .{ 320, 192 };
const scales = [_]f32{ 1, 1.25, 2 };
const largest: [2]u32 = .{ 2 * viewport[0], 2 * viewport[1] };

/// One layer's rounding in an SDR target, and one level more for the
/// layers beneath it.
const sdr_and_hdr_tolerance = 2;

test "effects match the reference: shadows and glows at every blur, corner shape and transform" {
    try onEachBackend("expectShadows");
}

test "effects match the reference: gradients at every angle in either color type" {
    try onEachBackend("expectGradients");
}

test "effects match the reference: backdrop blurs of small and large radii at a region's and a target's edges" {
    try onEachBackend("expectBackdropBlurs");
}

test "effects match the reference: a material in a rounded shape under a clip is a rectangle of its color" {
    try onEachBackend("expectMaterial");
}

test "effects are the same in SDR and HDR, but past SDR white" {
    try onEachBackend("expectSameInSdrAndHdr");
}

fn onEachBackend(comptime case: []const u8) !void {
    var ran = false;
    inline for (zui_gpu_renderer.default_backends) |Backend| {
        if (@field(Effects(Backend), case)()) {
            ran = true;
        } else |err| {
            if (err != error.SkipZigTest) return err;
        }
    }
    if (!ran) return error.SkipZigTest;
}

fn Effects(comptime Backend: type) type {
    return struct {
        fn expectShadows() !void {
            try expectSceneMatches(zui.Color, .shadows);
        }

        fn expectGradients() !void {
            try expectSceneMatches(zui.Color, .gradients);
            try expectSceneMatches(zui.ExtendedColor, .gradients);
        }

        fn expectBackdropBlurs() !void {
            try expectSceneMatches(zui.Color, .backdrop_blurs);
        }

        fn expectSceneMatches(comptime Color: type, comptime scene: Scene) !void {
            const fixture = try Fixture(Backend, Color, .sdr).create();
            defer fixture.destroy();
            for ([_]zui.OutputFormat{ .sdr, .scrgb_fp16 }) |format| for (scales) |scale| {
                const frame = fixture.declare(scene, scale);
                defer fixture.ui.release(frame);
                try fixture.draw(frame, scale, format);
                try fixture.expectReference(frame, scale, format, @tagName(scene));
            };
            try fixture.expectNothingLowered();
        }

        fn expectMaterial() !void {
            inline for (.{ zui.OutputFormat.sdr, .scrgb_fp16 }) |format| {
                const fixture = try Fixture(Backend, zui.ExtendedColor, format).create();
                defer fixture.destroy();
                for (scales) |scale| {
                    {
                        const drawn_by_material = fixture.declare(.material, scale);
                        defer fixture.ui.release(drawn_by_material);
                        try fixture.draw(drawn_by_material, scale, format);
                    }
                    const drawn_as_rectangle = fixture.declare(.rectangle_of_the_materials_color, scale);
                    defer fixture.ui.release(drawn_as_rectangle);
                    try fixture.expectReference(drawn_as_rectangle, scale, format, "material");
                }
                try fixture.expectNothingLowered();
            }
        }

        fn expectSameInSdrAndHdr() !void {
            const fixture = try Fixture(Backend, zui.ExtendedColor, .sdr).create();
            defer fixture.destroy();
            const frame = fixture.declare(.layered_effects, 1);
            defer fixture.ui.release(frame);
            try fixture.draw(frame, 1, .sdr);
            try fixture.draw(frame, 1, .scrgb_fp16);
            var largest_difference: f32 = 0;
            for (0..viewport[1]) |row| for (0..viewport[0]) |column| {
                const index = row * viewport[0] + column;
                const sdr = levelsOf(.sdr, fixture.sdr_texels[index]);
                const hdr = levelsOf(.scrgb_fp16, fixture.half_float_texels[index]);
                const hdr_as_shown_in_sdr = [3]f32{ @min(hdr[0], 255), @min(hdr[1], 255), @min(hdr[2], 255) };
                largest_difference = @max(largest_difference, zui_testing.levelDifference(sdr, hdr_as_shown_in_sdr));
            };
            std.debug.print("{t}: one frame in SDR and in HDR differs by at most {d:.2} levels up to SDR white\n", .{ Backend.zui_api, largest_difference });
            try testing.expect(largest_difference <= sdr_and_hdr_tolerance);

            const past_white = fixture.half_float_texels[(viewport[1] - 8) * viewport[0] + viewport[0] - 8];
            try testing.expectApproxEqRel(@as(f32, 4), zui_draw.reference.decode(past_white[0]), 0.01);
            try fixture.expectNothingLowered();
        }
    };
}

const Scene = enum { shadows, gradients, backdrop_blurs, material, rectangle_of_the_materials_color, layered_effects };

fn Fixture(comptime Backend: type, comptime Color: type, comptime material_output: zui.OutputFormat) type {
    return struct {
        const Self = @This();
        const colors: zui_gpu.pipelines.Colors = if (Color == zui.ExtendedColor) .extended_color else .color;
        const Renderer = zui_gpu_renderer.Renderer(.{
            .backends = &.{Backend},
            .materials = &.{solid_material.description(colors)},
            .material_target = .{ .colors = colors, .outputs = .initOne(material_output) },
        });
        const Ui = zui.Context(config: {
            var config = zui_app.contextConfig(Renderer, .{ .Text = zui_truetype.Text });
            config.Color = Color;
            config.extended_color = Color == zui.ExtendedColor;
            break :config config;
        });
        const Reference = zui_draw.ConformanceReferenceOf(NoImages);

        const NoImages = struct {
            pub const Handle = Renderer.ImageHandle;

            pub fn imageOf(_: NoImages, _: Handle) zui_draw.reference.Image {
                return .{ .width = 0, .height = 0, .texels = &.{} };
            }
        };

        text: zui_truetype.Text = .{},
        renderer: Renderer = .{},
        ui: Ui = undefined,
        cpu_reference: Reference = undefined,
        sdr_texels: [largest[0] * largest[1]][4]u8 = undefined,
        half_float_texels: [largest[0] * largest[1]][4]f16 = undefined,

        fn create() !*Self {
            const fixture = try testing.allocator.create(Self);
            errdefer testing.allocator.destroy(fixture);
            fixture.* = .{};
            try backend_under_test.initOrSkip(&fixture.renderer, testing.allocator, testing.io, null, &fixture.text);
            errdefer fixture.renderer.deinit();
            fixture.ui = try .init(testing.allocator, testing.io, &fixture.text);
            errdefer fixture.ui.deinit(testing.allocator);
            try fixture.cpu_reference.init(testing.allocator, &fixture.text, largest, .{});
            return fixture;
        }

        fn destroy(fixture: *Self) void {
            fixture.cpu_reference.deinit(testing.allocator);
            fixture.ui.deinit(testing.allocator);
            fixture.renderer.deinit();
            testing.allocator.destroy(fixture);
        }

        fn sizeAt(scale: f32) [2]u32 {
            return .{ @intFromFloat(viewport[0] * scale), @intFromFloat(viewport[1] * scale) };
        }

        fn draw(fixture: *Self, frame: *const Ui.Frame, scale: f32, format: zui.OutputFormat) !void {
            const size = sizeAt(scale);
            try fixture.renderer.zuiSubmit(.offscreen(.{ .pixel_size = size, .format = format }), frame);
            try fixture.renderer.diagnostics.check();
            const texel_count = @as(usize, size[0]) * size[1];
            try fixture.renderer.readFrame(.main, switch (format) {
                .sdr => std.mem.sliceAsBytes(fixture.sdr_texels[0..texel_count]),
                .scrgb_fp16 => std.mem.sliceAsBytes(fixture.half_float_texels[0..texel_count]),
            });
        }

        /// Compares what `draw` last read with the reference's drawing of
        /// `frame`.
        fn expectReference(fixture: *Self, frame: *const Ui.Frame, scale: f32, format: zui.OutputFormat, what: []const u8) !void {
            const size = sizeAt(scale);
            try fixture.cpu_reference.draw(frame, size, format);
            var differing: usize = 0;
            var largest_difference: f32 = 0;
            for (0..size[1]) |row| for (0..size[0]) |column| {
                const x: u32 = @intCast(column);
                const y: u32 = @intCast(row);
                const index = row * size[0] + column;
                const kinds, _ = zui_testing.kindsOf(fixture.cpu_reference.kindsAt(x, y));
                const found, const expected = switch (format) {
                    .sdr => .{ levelsOf(.sdr, fixture.sdr_texels[index]), levelsOf(.sdr, fixture.cpu_reference.renderer.sdrTarget().texel(x, y)) },
                    .scrgb_fp16 => .{ levelsOf(.scrgb_fp16, fixture.half_float_texels[index]), levelsOf(.scrgb_fp16, fixture.cpu_reference.renderer.halfFloatTarget().texel(x, y)) },
                };
                const difference = zui_testing.levelDifference(found, expected);
                largest_difference = @max(largest_difference, difference);
                if (difference <= @as(f32, @floatFromInt(zui_testing.toleranceOf(kinds)))) continue;
                if (differing == 0) std.debug.print("{t}, {s} in {t} at a scale of {d}: ({d}, {d}) is {any}, where the reference is {any}\n", .{ Backend.zui_api, what, format, scale, x, y, found, expected });
                differing += 1;
            };
            if (differing == 0) return;
            std.debug.print("{d} pixels differ, by {d:.2} levels at most\n", .{ differing, largest_difference });
            return error.TestUnexpectedResult;
        }

        fn expectNothingLowered(fixture: *Self) !void {
            try testing.expectEqual(0, fixture.renderer.backdrop_blurs_lowered);
            try testing.expectEqual(0, fixture.renderer.gpuDiagnostics().lowered_materials);
            try backend_under_test.expectNoValidationErrors(&fixture.renderer);
        }

        fn declare(fixture: *Self, scene: Scene, scale: f32) *const Ui.Frame {
            const ui = &fixture.ui;
            ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ viewport[0], viewport[1] }, .scale = @splat(scale) } });
            ui.open(.{ .layout = .{ .sizing = fixed(viewport[0], viewport[1]) }, .decoration = .{ .background = rgba(0x60708cff) } });
            switch (scene) {
                .shadows => declareShadows(ui),
                .gradients => declareGradients(ui),
                .backdrop_blurs => declareBackdropBlurs(ui),
                .material => declareMaterial(ui, .{ .background = rgba(0x00ff00ff), .material = solid_material.of(.rgba(material_color)), .corner_radius = .all(14) }),
                .rectangle_of_the_materials_color => declareMaterial(ui, .{ .background = rgba(material_color), .corner_radius = .all(14) }),
                .layered_effects => declareLayeredEffects(ui),
            }
            ui.close();
            return ui.endFrame();
        }

        fn rgba(hex: u32) Color {
            return .rgba(hex);
        }

        fn fixed(width: f32, height: f32) @FieldType(@FieldType(Ui.Element, "layout"), "sizing") {
            return .{ .width = .fixed(width), .height = .fixed(height) };
        }

        fn boxAt(ui: *Ui, x: f32, y: f32, width: f32, height: f32, decoration: Ui.Decoration, effects: *const Ui.Effects) void {
            ui.box(.{ .floating = .{ .offset = .{ x, y } }, .layout = .{ .sizing = fixed(width, height) }, .decoration = decoration, .effects = effects });
        }

        fn declareShadows(ui: *Ui) void {
            const shapes = [_]zui.CornerShape{ .round, .continuous, .chamfer };
            for ([_]f32{ 0, 0.5, 3, 9, 20 }, 0..) |blur, column| for (shapes, 0..) |shape, row| {
                const x = 14 + 62 * @as(f32, @floatFromInt(column));
                const y = 12 + 60 * @as(f32, @floatFromInt(row));
                const shadow: Ui.Shadow = if (row == 1) .glow(rgba(0xffd060d0), blur) else .{ .color = rgba(0x000000c0), .offset = .{ 3, 5 }, .blur = blur, .spread = 2 };
                boxAt(ui, x, y, 34, 28, .{ .corner_radius = .all(9), .corner_shape = shape }, &.{
                    .shadow = shadow,
                    .transform = if (row == 2) .{ .rotation = 0.4, .scale = .{ 1.2, 0.8 } } else null,
                });
            };
        }

        fn declareGradients(ui: *Ui) void {
            for ([_]f32{ 0, 0.4, std.math.pi / 2.0, 2.2, std.math.pi, 4, 5.3, -0.7 }, 0..) |angle, index| {
                const x = 10 + 78 * @as(f32, @floatFromInt(index % 4));
                const y = 10 + 90 * @as(f32, @floatFromInt(index / 4));
                boxAt(ui, x, y, 66, 74, .{ .corner_radius = .all(12) }, &.{
                    .gradient = .{ .from = rgba(0xff2040ff), .to = rgba(0x20c0ff40), .angle = angle },
                    .transform = if (index == 5) .{ .rotation = 0.3 } else null,
                });
            }
        }

        fn declareStripes(ui: *Ui) void {
            const stripe_colors = [_]u32{ 0xf0f0f0ff, 0x101820ff, 0xe04030ff, 0x2050d0ff, 0x30b060ff };
            for (0..20) |index| {
                boxAt(ui, 16 * @as(f32, @floatFromInt(index)), 0, 16, viewport[1], .{ .background = rgba(stripe_colors[index % stripe_colors.len]) }, &.{});
            }
            boxAt(ui, 0, 80, viewport[0], 30, .{}, &.{ .gradient = .{ .from = rgba(0xffff00ff), .to = rgba(0x8000ff80) } });
        }

        fn declareBackdropBlurs(ui: *Ui) void {
            declareStripes(ui);
            const tint = rgba(0xffffff30);
            boxAt(ui, -10, -10, 90, 70, .{ .corner_radius = .all(12) }, &.{ .backdrop_blur = .{ .radius = 3, .tint = tint } });
            boxAt(ui, 96, 8, 81, 60, .{ .corner_radius = .all(12), .corner_shape = .continuous }, &.{ .backdrop_blur = .{ .radius = 7.5, .tint = tint } });
            boxAt(ui, 190, -6, 140, 77, .{}, &.{ .backdrop_blur = .{ .radius = 8, .tint = .transparent } });
            boxAt(ui, 11, 84, 91, 51, .{ .corner_radius = .all(20) }, &.{ .backdrop_blur = .{ .radius = 14, .tint = tint }, .transform = .{ .rotation = 0.3 } });
            boxAt(ui, 120, 90, 97, 70, .{ .corner_radius = .all(9) }, &.{ .backdrop_blur = .{ .radius = 40, .tint = tint } });
            boxAt(ui, 180, 120, 160, 90, .{ .corner_radius = .all(9) }, &.{ .backdrop_blur = .{ .radius = 90, .tint = tint } });
            boxAt(ui, 40, 150, 3, 20, .{}, &.{ .backdrop_blur = .{ .radius = 30, .tint = .transparent } });
        }

        const material_color = 0xc04080b0;

        fn declareMaterial(ui: *Ui, decoration: Ui.Decoration) void {
            ui.open(.{ .clip = .both, .layout = .{ .sizing = fixed(150, 100), .padding = .all(20.5) } });
            ui.box(.{ .layout = .{ .sizing = fixed(110, 140) }, .decoration = decoration });
            ui.close();
            ui.box(.{ .floating = .{ .offset = .{ 190, 40 } }, .layout = .{ .sizing = fixed(90, 70) }, .decoration = decoration, .effects = &.{ .transform = .{ .rotation = 0.5 } } });
        }

        fn declareLayeredEffects(ui: *Ui) void {
            declareStripes(ui);
            boxAt(ui, 10, 10, 120, 60, .{ .background = rgba(0xff000080) }, &.{});
            boxAt(ui, 40, 30, 120, 60, .{ .background = rgba(0x00ff0060), .corner_radius = .all(10) }, &.{});
            boxAt(ui, 70, 20, 60, 100, .{ .background = rgba(0x0000ff90) }, &.{});
            boxAt(ui, 180, 14, 100, 50, .{ .corner_radius = .all(10) }, &.{
                .shadow = .{ .color = rgba(0x000000a0), .offset = .{ 4, 6 }, .blur = 14 },
                .gradient = .{ .from = rgba(0xffffffff), .to = rgba(0x20406080), .angle = 0.7 },
            });
            boxAt(ui, 20, 100, 110, 70, .{ .corner_radius = .all(10) }, &.{ .backdrop_blur = .{ .radius = 5, .tint = rgba(0xffffff40) } });
            boxAt(ui, 150, 90, 130, 80, .{ .corner_radius = .all(10) }, &.{ .backdrop_blur = .{ .radius = 24, .tint = rgba(0x20202060) } });
            if (Color == zui.ExtendedColor) boxAt(ui, viewport[0] - 16, viewport[1] - 16, 16, 16, .{ .background = .linear(4, 4, 4, 1) }, &.{});
        }
    };
}

fn levelsOf(comptime format: zui.OutputFormat, texel: anytype) [3]f32 {
    return switch (format) {
        .sdr => .{ @floatFromInt(texel[0]), @floatFromInt(texel[1]), @floatFromInt(texel[2]) },
        .scrgb_fp16 => .{ @as(f32, texel[0]) * 255, @as(f32, texel[1]) * 255, @as(f32, texel[2]) * 255 },
    };
}
