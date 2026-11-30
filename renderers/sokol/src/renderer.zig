const std = @import("std");
const zui = @import("zui");
const zui_draw = @import("zui_draw");
const zui_glyphs = @import("zui_glyphs");
const sokol = @import("sokol");
const sg = sokol.gfx;
const builtin = @import("builtin");
const options = @import("zui_sokol_options");
const Image = @import("root.zig").Image;
const Material = @import("material.zig").Material;
const destination = @import("destination.zig");
const Destination = destination.Destination;
const OffscreenTarget = destination.OffscreenTarget;
const ScrgbPresent = @import("scrgb_present.zig").ScrgbPresent;
const BackdropBlurs = @import("backdrop_blur.zig").BackdropBlurs;
const primitive_drawing = @import("primitive_drawing.zig");
const PrimitiveDrawing = primitive_drawing.PrimitiveDrawing;
pub const FrameCounts = primitive_drawing.FrameCounts;

/// On Windows the renderer draws into a native host's window with a
/// context of its own: a Direct3D 11 swapchain composed into the window,
/// which keeps alpha so a system backdrop shows through, or with
/// `-Dgl=true` an OpenGL context, whose alpha Windows ignores.
pub const draws_into_win32 = builtin.os.tag == .windows;
/// On Linux it draws into a native host's Wayland surfaces or X11 windows
/// with an OpenGL context made through EGL.
pub const draws_through_egl = builtin.os.tag == .linux;
/// A composed window can hold half-float scRGB; an OpenGL one cannot.
const presents_scrgb = draws_into_win32 and !options.opengl;
/// Composed windows share one Direct3D 11 device, and EGL's windows one
/// EGL context, so the renderer draws into many; with WGL, into one.
const draws_into_many_windows = (draws_into_win32 and !options.opengl) or draws_through_egl;
/// What every window after the first draws with: the composition's
/// Direct3D 11 device, or EGL's display and context.
const SharedDevice = if (draws_into_many_windows) @typeInfo(@TypeOf(native.Context.retainDevice)).@"fn".return_type.? else void;
const native_surfaces: zui.SurfaceKinds = if (draws_into_win32) .initOne(.win32) else if (draws_through_egl) .initMany(&.{ .wayland, .x11 }) else .initEmpty();
const native = if (draws_into_win32)
    (if (options.opengl) @import("wgl.zig") else @import("composition.zig"))
else if (draws_through_egl)
    @import("egl.zig")
else
    struct {
        pub const Context = void;
    };

/// The renderer contract, through sokol_gfx: builds each frame into a
/// `zui_draw` scene and draws its primitives with one shader, an instanced
/// quad for each, its coverage computed at each pixel as the CPU
/// reference computes it: shapes with round, continuous or chamfered
/// corners and borders, gradients in OKLab, blurred shadows, images
/// sampled bilinearly, and text where `zui_glyphs` lays it out, in the
/// fonts of the text frames are measured with. Each batch is one draw; a
/// material's batch is drawn by the material shader. Clips and transforms
/// are tables the shader reads, so neither ends a batch. A frame with a
/// backdrop blur is drawn offscreen and copied to the surface: at each
/// blur the scene's pass stops, what lies beneath the blur is blurred in
/// two passes, and the pass resumes with the blurred pixels drawn inside
/// the blur's shape, beneath its tint. It draws into sokol_app's swapchain, an
/// `.embedded` surface, into an image of its own for an `.offscreen`
/// surface, which may be `.scrgb_fp16`, or into a native host's window:
/// `.win32` on Windows, `.wayland` or `.x11` on Linux. An SDR target
/// blends in sRGB's encoding, an `.scrgb_fp16` one in linear light. A
/// `.win32` surface in `.scrgb_fp16` is drawn so into an image, which is
/// then copied into the window's half-float swapchain at the monitor's SDR
/// white. Windows after the first are attached with `zuiAttachSurface`,
/// each a swapchain on the first one's device, or an EGL surface on its
/// context, with targets of its own.
pub const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = native_surfaces.unionWith(.initMany(&.{ .embedded, .offscreen }));
    pub const zui_commands: zui.CommandSet = .initMany(&.{ .gradient, .shadow, .backdrop_blur, .transform, .material });
    pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
    pub const zui_extended_color = true;
    pub const zui_output_formats: zui.OutputFormats = if (presents_scrgb) .initMany(&.{ .sdr, .scrgb_fp16 }) else .initOne(.sdr);
    pub const ImageHandle = Image;
    pub const MaterialHandle = Material;

    /// Windows drawn into besides the one `initForSurface` was given.
    pub const max_attached_surfaces = 7;
    /// The most of each a frame's scene holds.
    pub const capacities: zui_draw.Capacities = .{};

    /// A window attached after the first: its swapchain, and the targets
    /// sized to it, which would be made again every frame if windows of
    /// two sizes shared them.
    const AttachedSurface = struct {
        context: native.Context,
        offscreen: OffscreenTarget = .{},
        backdrop_blurs: BackdropBlurs = .{},
    };

    /// The fonts of the text its frames were measured with; text in a font
    /// id they do not have is not drawn.
    fonts: zui_glyphs.Fonts = .none,
    /// What each frame's pass clears to before drawing.
    clear_color: zui.Color = .black,
    scene_memory: zui_draw.SceneMemory(Image),
    drawing: PrimitiveDrawing,
    /// What building the last frame's scene left out and lowered.
    diagnostics: zui_draw.Diagnostics = .{},
    /// Frames whose scene left out a command because a capacity was full.
    frames_left_out: u32 = 0,
    /// The last frame's draws and the bytes it sent the GPU.
    last_frame: FrameCounts = .{},
    /// The context of the surface `initForSurface` was given, until it is
    /// detached.
    native: ?native.Context = null,
    attached: [max_attached_surfaces]?AttachedSurface = @splat(null),
    /// The device every native window draws with, held from
    /// `initForSurface` to `deinit`, so it outlives the first window.
    shared_device: ?SharedDevice = null,
    /// `initForSurface` set sokol_gfx up, so `deinit` shuts it down.
    owns_gfx: bool = false,
    offscreen: OffscreenTarget = .{},
    backdrop_blurs: BackdropBlurs = .{},
    /// Samples per pixel of an `.offscreen` surface. Edges are smooth with
    /// one; the image is resolved to one sample per pixel, and a count the
    /// GPU cannot draw makes `zuiSubmit` fail with
    /// `error.UnsupportedSurface`.
    offscreen_sample_count: i32 = 1,
    scrgb_present: ScrgbPresent = .{},

    /// Call after `sokol.gfx.setup`. `text` is the text contract frames
    /// are measured with, which must outlive the renderer: a
    /// `zui_truetype.Text`, or any text whose fonts `zui_glyphs.Fonts.of`
    /// erases. Reserves everything a frame needs; nothing is allocated
    /// after it.
    pub fn init(text: anytype) error{OutOfMemory}!Renderer {
        sg.enableStats();
        var scene_memory: zui_draw.SceneMemory(Image) = try .init(std.heap.page_allocator, capacities);
        errdefer scene_memory.deinit(std.heap.page_allocator);
        return .{
            .fonts = zui_glyphs.Fonts.of(text),
            .scene_memory = scene_memory,
            .drawing = try .init(std.heap.page_allocator, capacities),
        };
    }

    /// For a native host's window: makes its graphics context, sets
    /// sokol_gfx up on it, then does what `init` does. `deinit` then also
    /// shuts sokol_gfx down.
    pub fn initForSurface(text: anytype, surface: zui.Surface) !Renderer {
        var context = switch (surface) {
            .win32 => |window| if (comptime draws_into_win32) try native.Context.init(window.hwnd) else return error.UnsupportedSurface,
            .wayland => |window| if (comptime draws_through_egl) try native.Context.init(.{ .wayland = .{ .display = window.display, .surface = window.surface } }, window.transparent) else return error.UnsupportedSurface,
            .x11 => |window| if (comptime draws_through_egl) try native.Context.init(.{ .x11 = .{ .display = window.display, .window = window.window } }, window.transparent) else return error.UnsupportedSurface,
            else => return error.UnsupportedSurface,
        };
        errdefer context.deinit();
        sg.setup(.{ .environment = context.environment(), .logger = .{ .func = sokol.log.func } });
        if (!sg.isvalid()) return error.SokolGfxSetupFailed;
        errdefer sg.shutdown();
        var renderer: Renderer = try .init(text);
        renderer.native = context;
        renderer.owns_gfx = true;
        if (comptime draws_into_many_windows) renderer.shared_device = context.retainDevice();
        return renderer;
    }

    pub fn deinit(self: *Renderer) void {
        for (&self.attached) |*slot| if (slot.*) |*attached| {
            attached.backdrop_blurs.deinit();
            attached.offscreen.deinit();
        };
        self.backdrop_blurs.deinit();
        self.offscreen.deinit();
        self.scrgb_present.deinit();
        self.drawing.deinit(std.heap.page_allocator);
        self.scene_memory.deinit(std.heap.page_allocator);
        if (comptime native_surfaces.count() > 0) if (self.owns_gfx) {
            sg.shutdown();
            if (self.native) |*context| context.deinit();
            if (comptime draws_into_many_windows) {
                for (&self.attached) |*slot| if (slot.*) |*attached| attached.context.deinit();
                if (self.shared_device) |device| native.Context.releaseDevice(device);
            }
        };
    }

    /// Makes a swapchain for another `.win32` window on the first one's
    /// device, or an EGL surface for another `.wayland` surface or `.x11`
    /// window on the first one's context, so `zuiSubmit` can draw into it.
    /// One already drawn into is left as it is.
    pub fn zuiAttachSurface(self: *Renderer, surface: zui.Surface) error{ UnsupportedSurface, NoCompositionSwapchain, NoWindowSurface, NoOpenGlContext, TooManySurfaces }!void {
        if (comptime !draws_into_many_windows) return error.UnsupportedSurface;
        const window = nativeWindowOf(surface) orelse return error.UnsupportedSurface;
        if (self.contextOf(window) != null) return;
        const device = self.shared_device orelse return error.UnsupportedSurface;
        const slot = for (&self.attached) |*slot| {
            if (slot.* == null) break slot;
        } else return error.TooManySurfaces;
        const context = switch (surface) {
            .wayland => |wayland| if (comptime draws_through_egl) try native.Context.initSharing(.{ .wayland = .{ .display = wayland.display, .surface = wayland.surface } }, device, wayland.transparent) else unreachable,
            .x11 => |x11| if (comptime draws_through_egl) try native.Context.initSharing(.{ .x11 = .{ .display = x11.display, .window = x11.window } }, device, x11.transparent) else unreachable,
            else => if (comptime draws_into_win32) try native.Context.initSharing(@ptrFromInt(window), device) else unreachable,
        };
        slot.* = .{ .context = context };
    }

    /// Frees what the renderer keeps for `surface`'s window, the first one
    /// included, before the window closes.
    pub fn zuiDetachSurface(self: *Renderer, surface: zui.Surface) void {
        if (comptime !draws_into_many_windows) return;
        const window = nativeWindowOf(surface) orelse return;
        if (self.native) |*context| if (windowOfContext(context) == window) {
            context.deinit();
            self.native = null;
            return;
        };
        for (&self.attached) |*slot| if (slot.*) |*attached| if (windowOfContext(&attached.context) == window) {
            attached.backdrop_blurs.deinit();
            attached.offscreen.deinit();
            attached.context.deinit();
            slot.* = null;
            return;
        };
    }

    /// Whether the window `surface` names presents alpha, which a
    /// compositor blends over what is behind it: a `.wayland` or `.x11`
    /// surface the host made `transparent` where the display has an alpha
    /// configuration the context can draw into, on X11 one of the window's
    /// visual. False for a window the renderer does not draw into.
    pub fn presentsAlpha(self: *Renderer, surface: zui.Surface) bool {
        if (comptime !draws_through_egl) return false;
        const window = nativeWindowOf(surface) orelse return false;
        const context = self.contextOf(window) orelse return false;
        return context.holds_alpha;
    }

    /// What names the window a native surface draws into, which finds the
    /// context that draws into it: its address, or an X11 window's id.
    fn nativeWindowOf(surface: zui.Surface) ?usize {
        return switch (surface) {
            .win32 => |window| if (comptime draws_into_win32) @intFromPtr(window.hwnd) else null,
            .wayland => |window| if (comptime draws_through_egl) @intFromPtr(window.surface) else null,
            .x11 => |window| if (comptime draws_through_egl) @intCast(window.window) else null,
            else => null,
        };
    }

    fn windowOfContext(context: *const native.Context) usize {
        return if (comptime draws_into_win32) @intFromPtr(context.hwnd) else context.native_window.key();
    }

    fn contextOf(self: *Renderer, window: usize) ?*native.Context {
        if (self.native) |*context| if (windowOfContext(context) == window) return context;
        return if (self.attachedOf(window)) |attached| &attached.context else null;
    }

    fn attachedOf(self: *Renderer, window: usize) ?*AttachedSurface {
        for (&self.attached) |*slot| if (slot.*) |*attached| if (windowOfContext(&attached.context) == window) return attached;
        return null;
    }

    /// Draws `frame` into `surface`, cleared to `clear_color`, and commits
    /// it. An `.offscreen` surface is drawn into `offscreenImage()`.
    ///
    /// ```zig
    /// const frame = ui.endFrame();
    /// try renderer.zuiSubmit(.{ .embedded = .{ .size = .{ @intCast(sapp.width()), @intCast(sapp.height()) } } }, frame);
    /// ui.release(frame);
    /// ```
    pub fn zuiSubmit(self: *Renderer, surface: zui.Surface, frame: anytype) error{UnsupportedSurface}!void {
        if (comptime draws_into_many_windows) if (nativeWindowOf(surface)) |window| if (self.attachedOf(window)) |attached| {
            std.mem.swap(OffscreenTarget, &self.offscreen, &attached.offscreen);
            std.mem.swap(BackdropBlurs, &self.backdrop_blurs, &attached.backdrop_blurs);
            defer {
                std.mem.swap(OffscreenTarget, &self.offscreen, &attached.offscreen);
                std.mem.swap(BackdropBlurs, &self.backdrop_blurs, &attached.backdrop_blurs);
            }
            return self.submitInto(surface, &attached.context, frame);
        };
        return self.submitInto(surface, if (self.native) |*context| context else null, frame);
    }

    fn submitInto(self: *Renderer, surface: zui.Surface, native_context: ?*native.Context, frame: anytype) error{UnsupportedSurface}!void {
        const target: Target = switch (surface) {
            .embedded => .{ .swapchain = sokol.glue.swapchain() },
            .win32 => |window| if (comptime !draws_into_win32) return error.UnsupportedSurface else if (native_context) |context| try self.win32Target(context, window.format) else return error.UnsupportedSurface,
            .wayland, .x11 => if (comptime !draws_through_egl) return error.UnsupportedSurface else if (native_context) |context| blk: {
                context.makeCurrent();
                break :blk .{ .swapchain = context.swapchain(physicalSize(frame.params)) };
            } else return error.UnsupportedSurface,
            .offscreen => |offscreen| if (self.offscreen.prepare(offscreen.size, offscreen.format, self.offscreen_sample_count)) .offscreen else return error.UnsupportedSurface,
            else => return error.UnsupportedSurface,
        };
        const into: Destination, const size: [2]i32 = switch (target) {
            .swapchain => |swapchain| .{ .swapchain(), .{ swapchain.width, swapchain.height } },
            .offscreen, .scrgb_window => .{ self.offscreen.destination(), self.offscreen.size },
        };
        const clear_value = clearValue(self.clear_color, into.format);
        var action: sg.PassAction = .{};
        action.colors[0] = .{ .load_action = .CLEAR, .clear_value = clear_value };
        const pass: sg.Pass = switch (target) {
            .swapchain => |swapchain| .{ .action = action, .swapchain = swapchain },
            .offscreen, .scrgb_window => self.offscreen.pass(action),
        };

        const commands = frame.commands();
        const Builder = zui_draw.SceneBuilder(@typeInfo(@TypeOf(commands)).pointer.child);
        const builder = self.scene_memory.builder(Builder);
        builder.build(commands, frame.params, &self.fonts, .{
            .extended_range = into.format == .scrgb_fp16,
            .materials = self.drawing.drawsMaterials(),
            .backdrop_blurs = true,
        });
        const scene = builder.scene();
        self.diagnostics = scene.diagnostics;
        if (scene.diagnostics.exceeded.count() > 0) self.frames_left_out += 1;

        var counts: FrameCounts = .{};
        self.drawing.upload(scene, self.scene_memory.glyph_atlas, &counts);
        const has_blur = for (scene.batches) |batch| {
            if (batch.backdrop_blur_command != null) break true;
        } else false;
        const blurs = has_blur and self.backdrop_blurs.prepare(size, into);
        if (has_blur and !blurs) self.backdrop_blurs.lowered += 1;
        const target_size: [2]f32 = .{ @floatFromInt(size[0]), @floatFromInt(size[1]) };
        const scene_into = if (blurs) into.imageLike() else into;
        sg.beginPass(if (blurs) self.backdrop_blurs.scenePass(.CLEAR, clear_value) else pass);
        for (scene.batches) |batch| {
            if (blurs) if (batch.backdrop_blur_command) |index| {
                sg.endPass();
                const region = within(scene.touchedPixels(&scene.primitives[batch.first_primitive]), size);
                if (!region.isEmpty()) self.backdrop_blurs.blur(region, blurRadius(commands[index]) * scene.pixels_per_unit);
                sg.beginPass(self.backdrop_blurs.scenePass(.LOAD, clear_value));
                if (!region.isEmpty()) self.drawing.drawBlurredBeneath(scene, batch, scene_into, target_size, self.backdrop_blurs.blurredView());
            };
            self.drawing.drawBatch(scene, batch, commands, scene_into, target_size);
        }
        sg.endPass();
        if (blurs) {
            sg.beginPass(pass);
            self.backdrop_blurs.present();
            sg.endPass();
        }
        if (comptime presents_scrgb) if (target == .scrgb_window) self.scrgb_present.draw(target.scrgb_window, self.offscreen.image, native_context.?.sdrWhiteScale());
        const stats = sg.queryStats().cur_frame;
        counts.draws = stats.num_draw + stats.num_draw_ex;
        counts.bytes_uploaded += stats.size_apply_uniforms;
        self.last_frame = counts;
        sg.commit();
        if (comptime native_surfaces.count() > 0) if (native_surfaces.contains(std.meta.activeTag(surface))) native_context.?.present();
    }

    const Target = union(enum) {
        swapchain: sg.Swapchain,
        offscreen,
        /// Drawn into `offscreen` in `.scrgb_fp16`, then copied into this.
        scrgb_window: sg.Swapchain,
    };

    fn win32Target(self: *Renderer, context: *native.Context, format: zui.OutputFormat) error{UnsupportedSurface}!Target {
        if (comptime !presents_scrgb) return .{ .swapchain = context.swapchain() };
        if (format == .sdr) return .{ .swapchain = context.swapchain(.sdr) };
        const swapchain = context.swapchain(.scrgb_fp16);
        const size: [2]u32 = .{ @intCast(swapchain.width), @intCast(swapchain.height) };
        if (!self.offscreen.prepare(size, .scrgb_fp16, context.sampleCount()) or !self.scrgb_present.prepare()) return error.UnsupportedSurface;
        return .{ .scrgb_window = swapchain };
    }

    /// What the last `.offscreen` surface was drawn into, in its format:
    /// `.RGBA8` holding sRGB's encoding for `.sdr`, `.RGBA16F` holding
    /// linear scRGB for `.scrgb_fp16`. Stored bottom row first on OpenGL.
    pub fn offscreenImage(self: *const Renderer) sg.Image {
        return self.offscreen.image;
    }

    /// Times a frame needed more glyphs than the atlas holds, and glyphs
    /// that could not be rasterized or were too large for it; those were
    /// not drawn.
    pub fn glyphOverflows(self: *const Renderer) u32 {
        const atlas = self.scene_memory.glyph_atlas;
        return atlas.overflows + atlas.raster_refusals + atlas.oversize_glyphs;
    }
};

fn within(box: zui_draw.PixelBox, size: [2]i32) zui_draw.PixelBox {
    return .{ .left = box.left, .top = box.top, .right = @min(box.right, size[0]), .bottom = @min(box.bottom, size[1]) };
}

fn blurRadius(command: anytype) f32 {
    if (!@hasField(@TypeOf(command.payload), "backdrop_blur")) return 0;
    return switch (command.payload) {
        .backdrop_blur => |blur| blur.radius,
        else => 0,
    };
}

/// The frame's viewport in physical pixels.
fn physicalSize(params: zui.FrameParams) [2]i32 {
    const pixels_per_unit = params.scale * params.zoom;
    return .{ @intFromFloat(@round(params.viewport[0] * pixels_per_unit)), @intFromFloat(@round(params.viewport[1] * pixels_per_unit)) };
}

/// An `.scrgb_fp16` target is cleared in linear light.
fn clearValue(color: zui.Color, format: zui.OutputFormat) sg.Color {
    return switch (format) {
        .sdr => .{
            .r = @as(f32, @floatFromInt(color.r)) / 255,
            .g = @as(f32, @floatFromInt(color.g)) / 255,
            .b = @as(f32, @floatFromInt(color.b)) / 255,
            .a = @as(f32, @floatFromInt(color.a)) / 255,
        },
        .scrgb_fp16 => linear: {
            const linear: zui.ExtendedColor = .fromColor(color);
            break :linear .{ .r = linear.r, .g = linear.g, .b = linear.b, .a = linear.a };
        },
    };
}

test "an scRGB target is cleared in linear light" {
    try std.testing.expectEqual(sg.Color{ .r = 1, .g = 1, .b = 1, .a = 1 }, clearValue(.white, .scrgb_fp16));
    const gray = clearValue(.rgb(0x808080), .scrgb_fp16);
    try std.testing.expectApproxEqAbs(@as(f32, 0.216), gray.r, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 128.0 / 255.0), clearValue(.rgb(0x808080), .sdr).r, 1e-6);
}
