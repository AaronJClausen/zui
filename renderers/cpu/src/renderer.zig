const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_draw = @import("zui_draw");
const zui_gpu = @import("zui_gpu");
const zui_glyphs = @import("zui_glyphs");
const gdi = @import("gdi.zig");
const image_table = @import("image_table.zig");
const library = @import("library.zig");
const window_table = @import("window_table.zig");
const pixel_layout = @import("pixel_layout.zig");

const ImageTable = image_table.ImageTable;
const is_windows = builtin.os.tag == .windows;
const is_linux = builtin.os.tag == .linux;

/// What a window was last given, as `RendererWith(…).presented` reads it.
pub const PresentedPixels = pixel_layout.PresentedPixels;

pub const Options = struct {
    /// The largest surface it draws, on each side, in pixels. A window
    /// larger is drawn from its top-left as far as this reaches, and
    /// counted in `Presentation.cropped_frames`.
    target_size_limit: [2]u32 = .{ 3840, 2160 },
    capacities: zui_draw.Capacities = .{},
    images: image_table.ImageCapacities = .{},
    streams: zui_draw.StreamCapacities = .{ .texels = 1 << 22 },
};

/// What presenting into windows left out, beside what building the
/// frames did, which is `diagnostics`.
pub const Presentation = struct {
    /// Frames presented into a window.
    presented_frames: u64 = 0,
    /// Frames of a window larger than `Options.target_size_limit`, drawn
    /// only as far as it reaches.
    cropped_frames: u64 = 0,
    /// Frames of a `.scrgb_fp16` window, drawn in SDR, which is all the
    /// platforms' 2D calls show.
    sdr_in_place_of_scrgb: u64 = 0,
    /// Frames drawn but not presented, as the compositor still held every
    /// buffer of the window, or the X server had not read the last frame,
    /// within the bound the renderer waits.
    skipped_frames: u64 = 0,
};

/// `RendererWith` its defaults: windows up to 3840 by 2160 pixels, 64
/// images of 4 MiB of pixels together, and 8 content streams of 16 MiB.
pub const Renderer = RendererWith(.{});

/// The CPU reference presenting each frame into a window, for a machine
/// where no GPU backend starts: every frame built into a scene and
/// executed into pixels reserved at `init`, the same pixels the approved
/// images hold, then written into the window with the platform's own 2D
/// call, which commits them. On Windows that is GDI's
/// `SetDIBitsToDevice`, reading the pixels where the reference drew them,
/// their alpha with them; `gdi32.dll` and `user32.dll` are opened at
/// `init`. On Wayland the pixels are copied into a `wl_shm` buffer that is
/// attached and committed, and on X11 put with MIT-SHM where the server
/// offers it and `PutImage` otherwise, through the client libraries the
/// host has loaded, opened at the first window of their kind. Every window
/// is drawn in SDR. Its images are
/// `zui_gpu.Image`s, their pixels kept in a table reserved at `init`, so
/// an application that names the GPU renderer names no other handle.
/// Nothing is allocated after `init`.
///
/// ```zig
/// const Ui = zui.Context(zui_app.contextConfig(zui_cpu_renderer.Renderer, .{ .Text = MyText }));
/// var renderer: zui_cpu_renderer.Renderer = undefined;
/// try renderer.init(.{ .gpa = gpa, .io = io, .surface = host.zuiSurface(.main) }, &text);
/// defer renderer.deinit();
/// const logo = try renderer.makeImage(.{ .size = .{ 64, 64 }, .rgba = &logo_rgba });
/// try renderer.zuiSubmit(host.zuiSurface(.main), frame);
/// ```
pub fn RendererWith(comptime options: Options) type {
    return struct {
        const Self = @This();
        const Drawing = zui_draw.CpuRendererOf(ImageTable, .{});
        const WindowLibrary = if (is_windows) gdi.WindowLibrary else void;
        const Windows = if (is_linux) window_table.WindowTable(max_surfaces) else void;

        pub const zui_surfaces: zui.SurfaceKinds = switch (builtin.os.tag) {
            .windows => .initMany(&.{ .win32, .offscreen }),
            .linux => .initMany(&.{ .wayland, .x11, .offscreen }),
            else => .initOne(.offscreen),
        };
        pub const zui_commands: zui.CommandSet = Drawing.zui_commands;
        pub const zui_corner_shapes: zui.CornerShapeSet = Drawing.zui_corner_shapes;
        pub const zui_extended_color = true;
        pub const zui_render_thread = true;
        pub const zui_stream_paths: zui.StreamPaths = Drawing.zui_stream_paths;
        pub const ImageHandle = zui_gpu.Image;
        pub const glyph_placement: zui_glyphs.Placement = Drawing.glyph_placement;
        pub const target_size_limit = options.target_size_limit;
        /// Wayland and X11 windows presented into at once, each with memory
        /// of `target_size_limit` mapped when it is attached.
        pub const max_surfaces = 8;

        /// What every frame is cleared to before it is drawn.
        clear_color: zui.Color = .black,
        gpa: std.mem.Allocator,
        drawing: Drawing,
        images: ImageTable,
        window_library: WindowLibrary,
        windows: Windows,
        /// Whether an X11 window attached after it is set is presented
        /// through MIT-SHM where the X server offers it.
        x11_shared_memory: bool = true,
        /// What building the last frame left out, culled and lowered.
        diagnostics: zui_draw.Diagnostics = .{},
        presentation: Presentation = .{},
        /// What did not load, when `init` returned `error.LibraryMissing`.
        missing_library: library.Missing = .{ .library = "" },

        /// Reserves the pixels it draws into, the scene builder's memory and
        /// the images' and streams' memory from `setup.gpa`; on Windows opens GDI, and for a
        /// Wayland or X11 `setup.surface` opens its client libraries and
        /// attaches it.
        /// `text` is what the frames are measured with, or anything
        /// `zui_glyphs.Fonts.of` erases, and outlives the renderer.
        pub fn init(self: *Self, setup: zui.RendererSetup, text: anytype) !void {
            if (setup.surface) |surface| if (!zui_surfaces.contains(surface.kind())) return error.UnsupportedSurface;
            self.gpa = setup.gpa;
            self.diagnostics = .{};
            self.presentation = .{};
            self.x11_shared_memory = true;
            if (is_linux) self.windows = .{};
            errdefer if (is_linux) self.windows.deinit();
            self.images = try .init(setup.gpa, options.images);
            errdefer self.images.deinit(setup.gpa);
            self.drawing = try .init(setup.gpa, text, .{ .target_size_limit = options.target_size_limit, .capacities = options.capacities, .streams = options.streams });
            errdefer self.drawing.deinit(setup.gpa);
            self.drawing.images = self.images;
            if (is_windows) self.window_library = WindowLibrary.load(&self.missing_library) orelse return error.LibraryMissing;
            if (setup.surface) |surface| if (is_linux and presentsTo(surface)) try self.zuiAttachSurface(surface);
        }

        pub fn deinit(self: *Self) void {
            if (is_windows) self.window_library.unload();
            if (is_linux) self.windows.deinit();
            self.drawing.deinit(self.gpa);
            self.images.deinit(self.gpa);
        }

        /// Draws `frame`, a `*const Ui.Frame`, cleared to `clear_color`
        /// first: into the window `surface` names, presented before it
        /// returns, or into its own pixels for an `offscreen` surface, read
        /// with `pixel`. A window that is gone is `error.SurfaceLost`.
        pub fn zuiSubmit(self: *Self, surface: zui.Surface, frame: anytype) !void {
            self.drawing.clear_color = self.clear_color;
            switch (surface.path) {
                .target => |target| if (target == .offscreen) {
                    defer self.diagnostics = self.drawing.diagnostics;
                    return self.drawing.zuiSubmit(surface, frame);
                },
                .native_window => if (presentsTo(surface)) return self.presentIntoWindow(surface, frame),
                else => {},
            }
            return error.UnsupportedSurface;
        }

        /// Prepares a Wayland or X11 window to be presented into: a pool of
        /// buffers shared with the compositor, or memory the X server maps and
        /// a GC, of `target_size_limit`, mapped now rather than taken from the
        /// allocator. One already attached is left as it is. Up to
        /// `max_surfaces` are kept at once, past which it returns
        /// `error.TooManySurfaces`. A Win32 window needs nothing.
        pub fn zuiAttachSurface(self: *Self, surface: zui.Surface) !void {
            if (!presentsTo(surface)) return error.UnsupportedSurface;
            if (is_linux) _ = try self.windows.attach(surface, target_size_limit, &self.missing_library, self.x11_shared_memory);
        }

        /// Frees what the renderer keeps for `surface`'s window, before the
        /// window closes.
        pub fn zuiDetachSurface(self: *Self, surface: zui.Surface) void {
            if (is_linux) self.windows.detach(surface.window);
        }

        /// A content stream whose producer, on the processor, writes SDR
        /// pixels into memory reserved at `init`.
        pub fn zuiMakeStream(self: *Self, stream_options: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
            return self.drawing.zuiMakeStream(stream_options);
        }

        /// Frees the stream's memory, once its producer has made its last
        /// call.
        pub fn zuiDestroyStream(self: *Self, stream: zui.StreamId) void {
            self.drawing.zuiDestroyStream(stream);
        }

        pub fn zuiStreamProducer(self: *Self, stream: zui.StreamId) zui.StreamProducer {
            return self.drawing.zuiStreamProducer(stream);
        }

        /// Always `error.Unsupported`: its streams' memory is this
        /// process's.
        pub fn zuiExportStream(self: *Self, stream: zui.StreamId) zui.StreamError!zui.StreamExport {
            return self.drawing.zuiExportStream(stream);
        }

        pub fn zuiStreamReport(self: *const Self, stream: zui.StreamId) zui.StreamReport {
            return self.drawing.zuiStreamReport(stream);
        }

        fn presentsTo(surface: zui.Surface) bool {
            const kind = surface.kind();
            return kind != .offscreen and zui_surfaces.contains(kind);
        }

        /// What `window` was last given, as its compositor or X server reads
        /// it; null for a window not attached, and on Windows, where GDI
        /// keeps nothing.
        pub fn presented(self: *Self, window: zui.WindowId) ?PresentedPixels {
            return if (is_linux) self.windows.presented(window) else null;
        }

        fn presentIntoWindow(self: *Self, surface: zui.Surface, frame: anytype) !void {
            const drawn_size: [2]u32 = .{ @min(surface.pixel_size[0], target_size_limit[0]), @min(surface.pixel_size[1], target_size_limit[1]) };
            if (drawn_size[0] == 0 or drawn_size[1] == 0) return;
            if (!std.mem.eql(u32, &drawn_size, &surface.pixel_size)) self.presentation.cropped_frames += 1;
            if (surface.format == .scrgb_fp16) self.presentation.sdr_in_place_of_scrgb += 1;
            try self.drawing.zuiSubmit(.offscreen(.{ .window = surface.window, .pixel_size = drawn_size, .scale = surface.scale }), frame);
            self.diagnostics = self.drawing.diagnostics;
            const texels = self.drawing.sdrTarget().texels;
            switch (surface.nativeWindow().?) {
                .win32 => |win32| if (is_windows) try self.window_library.writeWindowPixels(win32.hwnd, texels, drawn_size) else unreachable,
                .wayland, .x11 => if (is_linux) {
                    const slot = try self.windows.attach(surface, target_size_limit, &self.missing_library, self.x11_shared_memory);
                    slot.present(texels, drawn_size) catch |err| switch (err) {
                        error.EveryBufferHeld, error.PreviousFrameUnread => {
                            self.presentation.skipped_frames += 1;
                            return;
                        },
                        else => |other| return other,
                    };
                } else unreachable,
                else => unreachable,
            }
            self.presentation.presented_frames += 1;
        }

        /// Whether `surface`'s window is presented with the alpha drawn, for
        /// its compositor to blend the window by: on Windows every window, as
        /// GDI writes the alpha with the pixels; on Wayland and X11 a window
        /// attached whose surface asked to be transparent.
        pub fn presentsAlpha(self: *Self, surface: zui.Surface) bool {
            const window = surface.nativeWindow() orelse return false;
            return switch (window) {
                .win32 => is_windows,
                .wayland, .x11 => is_linux and self.windows.holds(surface.window) and window.transparent(),
                .cocoa, .web => false,
            };
        }

        /// Times a frame needed more glyphs than the atlas holds, and glyphs
        /// that could not be rasterized or were too large for it; those were
        /// not drawn.
        pub fn glyphOverflows(self: *const Self) u32 {
            const atlas = self.drawing.storage.glyph_atlas;
            return atlas.overflows + atlas.raster_refusals + atlas.oversize_glyphs;
        }

        /// The size of the last frame drawn, window or offscreen.
        pub fn drawnSize(self: *const Self) [2]u32 {
            return self.drawing.drawn_size;
        }

        /// The color drawn at `x`, `y` of the last frame, as it was
        /// presented: its color premultiplied by its alpha.
        pub fn pixel(self: *Self, x: u32, y: u32) zui.Color {
            return self.drawing.pixel(x, y);
        }

        /// The last frame's pixels, `drawnSize()` of them in rows from the
        /// top, as they were presented.
        pub fn drawnTexels(self: *Self) []const [4]u8 {
            return self.drawing.sdrTarget().texels;
        }

        /// An image holding `pixels`, sRGB-encoded with straight alpha, in
        /// the table reserved at `init`.
        pub fn makeImage(self: *Self, pixels: zui_gpu.ImagePixels) error{CapacityExceeded}!zui_gpu.Image {
            return self.images.make(pixels);
        }

        /// Replaces a region of `image` with `rgba`, as `makeImage` takes it.
        pub fn updateImage(self: *Self, image: zui_gpu.Image, region: zui_gpu.PixelRegion, rgba: []const u8) error{UnknownImage}!void {
            return self.images.update(image, region, rgba);
        }

        /// Frees `image`'s slot and texels; a frame that still names it draws
        /// nothing there.
        pub fn destroyImage(self: *Self, image: zui_gpu.Image) void {
            self.images.destroy(image);
        }
    };
}
