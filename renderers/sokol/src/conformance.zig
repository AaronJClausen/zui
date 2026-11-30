//! Runs zui's renderer suite in a sokol_app window, once into the window's
//! swapchain as an `.embedded` surface, once into each format of an
//! `.offscreen` surface and once into a multisampled one, then into `.sdr`
//! offscreen images with one and four samples compared with the CPU
//! reference at every scale of the suite, and exits with an error when the
//! renderer does not conform. It always renders with OpenGL, so each frame
//! can be read back before the window presents it.

const std = @import("std");
const zui_sokol = @import("zui_sokol");
const zui = @import("zui");
const sokol = zui_sokol.sokol;
const sapp = sokol.app;
const sg = sokol.gfx;
const zui_testing = @import("zui_testing");
const zui_app = @import("zui_app");
const zui_truetype = @import("zui_truetype");
const zui_draw = @import("zui_draw");

extern fn glReadPixels(x: c_int, y: c_int, width: c_int, height: c_int, format: c_uint, pixel_type: c_uint, pixels: ?*anyopaque) callconv(.c) void;
extern fn glBindTexture(target: c_uint, texture: c_uint) callconv(.c) void;
extern fn glGetTexImage(target: c_uint, level: c_int, format: c_uint, pixel_type: c_uint, pixels: ?*anyopaque) callconv(.c) void;
const gl_rgba = 0x1908;
const gl_unsigned_byte = 0x1401;
const gl_float = 0x1406;

const width = zui_testing.renderer_viewport[0];
const height = zui_testing.renderer_viewport[1];

const Target = union(enum) {
    swapchain,
    offscreen: struct { format: zui.OutputFormat, sample_count: i32 = 1 },
    compared: struct { sample_count: i32 },

    fn description(target: Target) []const u8 {
        return switch (target) {
            .swapchain => "into sokol_app's swapchain",
            .compared => |compared| if (compared.sample_count > 1) "into .sdr offscreen images with 4 samples per pixel, compared with the CPU reference" else "into .sdr offscreen images, compared with the CPU reference",
            .offscreen => |offscreen| if (offscreen.sample_count > 1) "into an .sdr offscreen image with 4 samples per pixel" else switch (offscreen.format) {
                .sdr => "into an .sdr offscreen image",
                .scrgb_fp16 => "into an .scrgb_fp16 offscreen image",
            },
        };
    }
};

const targets = [_]Target{
    .swapchain,
    .{ .offscreen = .{ .format = .sdr } },
    .{ .offscreen = .{ .format = .scrgb_fp16 } },
    .{ .offscreen = .{ .format = .sdr, .sample_count = 4 } },
};

const WindowHarness = struct {
    pub const config = zui_app.contextConfig(zui_sokol.Renderer, .{ .Text = zui_truetype.Text });

    gpa: std.mem.Allocator,
    io: std.Io,
    text_contract: zui_truetype.Text = .{},
    drawn: zui_sokol.Renderer = undefined,
    drawn_initialized: bool = false,
    target: Target = .swapchain,
    read_back: zui_testing.ReadBack(.sdr) = .{ .rows = .bottom_up },
    extended_read_back: zui_testing.ReadBack(.scrgb_fp16) = .{ .rows = .bottom_up },
    outcome: anyerror!?zui_testing.RendererViolation = null,

    pub fn renderer(self: *WindowHarness) *zui_sokol.Renderer {
        return &self.drawn;
    }

    pub fn text(self: *WindowHarness) *zui_truetype.Text {
        return &self.text_contract;
    }

    pub fn beginDraw(self: *WindowHarness, size: [2]u32) zui.Surface {
        switch (self.target) {
            .swapchain => {
                std.debug.assert(size[0] == sapp.width() and size[1] == sapp.height());
                return .{ .embedded = .{ .size = size } };
            },
            .offscreen => |offscreen| {
                self.drawn.offscreen_sample_count = offscreen.sample_count;
                return .{ .offscreen = .{ .size = size, .format = offscreen.format } };
            },
            .compared => unreachable,
        }
    }

    /// The renderer has committed the frame, and the window shows it only
    /// when the frame callback returns, so it is still in the back buffer.
    pub fn endDraw(self: *WindowHarness) void {
        switch (self.target) {
            .swapchain => glReadPixels(0, 0, width, height, gl_rgba, gl_unsigned_byte, self.read_back.bytes().ptr),
            .offscreen => |offscreen| {
                const texture = sg.glQueryImageInfo(self.drawn.offscreenImage());
                glBindTexture(texture.tex_target, texture.tex[@intCast(texture.active_slot)]);
                switch (offscreen.format) {
                    .sdr => glGetTexImage(texture.tex_target, 0, gl_rgba, gl_unsigned_byte, self.read_back.bytes().ptr),
                    .scrgb_fp16 => glGetTexImage(texture.tex_target, 0, gl_rgba, gl_float, self.extended_read_back.bytes().ptr),
                }
                glBindTexture(texture.tex_target, 0);
                // The texture binding was changed behind sokol_gfx's back.
                sg.resetStateCache();
            },
            .compared => unreachable,
        }
    }

    pub fn pixel(self: *WindowHarness, x: u32, y: u32) zui.Color {
        return self.read_back.pixel(x, y);
    }

    pub fn extendedPixel(self: *WindowHarness, x: u32, y: u32) zui.ExtendedColor {
        return self.extended_read_back.pixel(x, y);
    }

    pub fn image(_: *WindowHarness, color: zui.Color) zui_sokol.Image {
        const texels: [16 * 16]zui.Color = @splat(color);
        const solid = sg.makeImage(.{ .width = 16, .height = 16, .pixel_format = .RGBA8, .data = sg.asRange(&texels) });
        return zui_sokol.imageOf(sg.makeView(.{ .texture = .{ .image = solid } }), sg.makeSampler(.{}));
    }

    pub fn material(_: *WindowHarness, color: zui.Color) zui_sokol.Material {
        return .solid(color);
    }

    fn from(userdata: ?*anyopaque) *WindowHarness {
        return @ptrCast(@alignCast(userdata.?));
    }
};

/// The window's renderer drawing into `.sdr` offscreen images of any size
/// the suite asks for, compared with the CPU reference. The reference
/// draws a backdrop blur as its tint and a material as its fallback, so
/// the frames it compares have neither.
const ReferenceHarness = struct {
    pub const config = config: {
        var compared = WindowHarness.config;
        compared.commands.remove(.backdrop_blur);
        compared.commands.remove(.material);
        compared.MaterialHandle = void;
        break :config compared;
    };
    const largest = zui_testing.largest_reference_target;

    window: *WindowHarness,
    sample_count: i32 = 1,
    cpu_reference: zui_draw.ConformanceReferenceOf(SolidImages) = undefined,
    size: [2]u32 = .{ 0, 0 },
    texels: [largest[0] * largest[1]][4]u8 = undefined,
    solid_images: [SolidImages.capacity]SolidImages.Solid = undefined,
    solid_image_count: usize = 0,

    /// Each image the suite asks for is one color, so the reference draws
    /// it from 16 × 16 texels of that color.
    const SolidImages = struct {
        pub const Handle = zui_sokol.Image;
        const capacity = 4;
        const side = 16;

        harness: *const ReferenceHarness,

        const Solid = struct { view_id: u32, texels: [side * side][4]u8 };

        pub fn imageOf(images: SolidImages, handle: Handle) zui_draw.reference.Image {
            for (images.harness.solid_images[0..images.harness.solid_image_count]) |*solid| {
                if (solid.view_id == handle.view.id) return .{ .width = side, .height = side, .texels = &solid.texels };
            }
            return .{ .width = 0, .height = 0, .texels = &.{} };
        }
    };

    fn init(self: *ReferenceHarness) !void {
        try self.cpu_reference.init(self.window.gpa, &self.window.text_contract, largest, .{ .harness = self });
    }

    fn deinit(self: *ReferenceHarness) void {
        self.cpu_reference.deinit(self.window.gpa);
    }

    pub fn renderer(self: *ReferenceHarness) *zui_sokol.Renderer {
        return &self.window.drawn;
    }

    pub fn text(self: *ReferenceHarness) *zui_truetype.Text {
        return &self.window.text_contract;
    }

    pub fn reference(self: *ReferenceHarness) *zui_draw.ConformanceReferenceOf(SolidImages) {
        return &self.cpu_reference;
    }

    pub fn beginDraw(self: *ReferenceHarness, size: [2]u32) zui.Surface {
        self.window.drawn.offscreen_sample_count = self.sample_count;
        self.size = size;
        return .{ .offscreen = .{ .size = size, .format = .sdr } };
    }

    pub fn endDraw(self: *ReferenceHarness) void {
        const texture = sg.glQueryImageInfo(self.window.drawn.offscreenImage());
        glBindTexture(texture.tex_target, texture.tex[@intCast(texture.active_slot)]);
        glGetTexImage(texture.tex_target, 0, gl_rgba, gl_unsigned_byte, &self.texels);
        glBindTexture(texture.tex_target, 0);
        // The texture binding was changed behind sokol_gfx's back.
        sg.resetStateCache();
    }

    /// OpenGL stores the image bottom row first.
    pub fn pixel(self: *ReferenceHarness, x: u32, y: u32) zui.Color {
        const rgba = self.texels[(self.size[1] - 1 - y) * self.size[0] + x];
        return .{ .r = rgba[0], .g = rgba[1], .b = rgba[2], .a = rgba[3] };
    }

    pub fn image(self: *ReferenceHarness, color: zui.Color) zui_sokol.Image {
        const made = self.window.image(color);
        const solid = &self.solid_images[self.solid_image_count];
        solid.* = .{ .view_id = made.view.id, .texels = @splat(.{ color.r, color.g, color.b, color.a }) };
        self.solid_image_count += 1;
        return made;
    }
};

fn onInit(userdata: ?*anyopaque) callconv(.c) void {
    const harness: *WindowHarness = .from(userdata);
    sg.setup(.{ .environment = sokol.glue.environment(), .logger = .{ .func = sokol.log.func } });
    harness.drawn = zui_sokol.Renderer.init(&harness.text_contract) catch |err| {
        harness.outcome = err;
        sapp.requestQuit();
        return;
    };
    harness.drawn_initialized = true;
}

/// Stops at the first target the renderer does not conform in, leaving it
/// in `harness.target`.
fn onFrame(userdata: ?*anyopaque) callconv(.c) void {
    const harness: *WindowHarness = .from(userdata);
    if (!harness.drawn_initialized) return;
    defer sapp.requestQuit();
    for (targets) |target| {
        harness.target = target;
        harness.outcome = zui_testing.findRendererViolation(zui_sokol.Renderer, harness, .{ .gpa = harness.gpa, .io = harness.io });
        const conforms = if (harness.outcome) |violation| violation == null else |_| false;
        if (!conforms) return;
    }
    const compared = harness.gpa.create(ReferenceHarness) catch |err| {
        harness.outcome = err;
        return;
    };
    defer harness.gpa.destroy(compared);
    compared.* = .{ .window = harness };
    compared.init() catch |err| {
        harness.outcome = err;
        return;
    };
    defer compared.deinit();
    for ([_]i32{ 1, 4 }) |sample_count| {
        compared.sample_count = sample_count;
        harness.target = .{ .compared = .{ .sample_count = sample_count } };
        harness.outcome = zui_testing.findRendererViolation(zui_sokol.Renderer, compared, .{ .gpa = harness.gpa, .io = harness.io });
        const conforms = if (harness.outcome) |violation| violation == null else |_| false;
        if (!conforms) return;
    }
}

fn onCleanup(userdata: ?*anyopaque) callconv(.c) void {
    const harness: *WindowHarness = .from(userdata);
    if (harness.drawn_initialized) harness.drawn.deinit();
    sg.shutdown();
}

pub fn main(init: std.process.Init) !void {
    const harness = try init.gpa.create(WindowHarness);
    defer init.gpa.destroy(harness);
    harness.* = .{ .gpa = init.gpa, .io = init.io, .outcome = error.FrameNeverDrawn };
    sapp.run(.{
        .init_userdata_cb = onInit,
        .frame_userdata_cb = onFrame,
        .cleanup_userdata_cb = onCleanup,
        .user_data = harness,
        .width = width,
        .height = height,
        .high_dpi = false,
        .window_title = "zui renderer suite",
        .logger = .{ .func = sokol.log.func },
    });
    const violation = harness.outcome catch |err| {
        std.debug.print("zui_testing.expectRendererConforms: zui_sokol.Renderer failed with error.{t} drawing {s}\n", .{ err, harness.target.description() });
        return err;
    } orelse {
        std.debug.print("zui_sokol.Renderer passes zui's renderer suite into its swapchain, into .sdr and .scrgb_fp16 offscreen images and a multisampled .sdr one, and compared with the CPU reference into .sdr images with one and four samples\n", .{});
        return;
    };
    std.debug.print("zui_testing.expectRendererConforms: zui_sokol.Renderer {s}, drawing {s}\n", .{ violation.description(), harness.target.description() });
    return violation.kind;
}
