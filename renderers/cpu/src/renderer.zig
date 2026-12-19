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

/// What a window was last given, as `RendererWith(…).presented` returns it.
pub const PresentedPixels = pixel_layout.PresentedPixels;

/// What `RendererWith` reserves at `init`.
pub const Options = struct {
    /// A larger window is drawn from its top-left as far as this reaches.
    target_size_limit: [2]u32 = .{ 3840, 2160 },
    capacities: zui_draw.Capacities = .{},
    images: image_table.ImageCapacities = .{},
    /// The default `texels` hold one 1920 by 1080 stream with its ring of 4,
    /// which is 32 MiB of memory.
    streams: zui_draw.StreamCapacities = .{ .texels = 1 << 23 },
};

/// A limit a refused stream passed.
pub const StreamLimit = enum {
    /// `Options.streams.texels`, passed by the stream's width times its height
    /// times its ring.
    texels,
    /// The longest side the drawing makes a frame of, which no option changes.
    side_length,
};

/// Why `zuiMakeStream` returned `error.TooLarge`.
pub const StreamRefusal = struct {
    limit: StreamLimit,
    /// What the limit was.
    held: u64,
    /// The least the limit may be for the stream to fit.
    needed: u64,

    pub fn format(refusal: StreamRefusal, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("a stream passed `{t}`, which is {d}; {d} would fit it", .{ refusal.limit, refusal.held, refusal.needed });
    }
};

/// What presenting into windows left out; `diagnostics` holds what
/// building the frames left out.
pub const Presentation = struct {
    presented_frames: u64 = 0,
    /// Frames of a window larger than `Options.target_size_limit`.
    cropped_frames: u64 = 0,
    scrgb_frames_drawn_in_sdr: u64 = 0,
    /// Frames drawn but not presented, as the compositor held every buffer
    /// or the X server had not read the last frame in time.
    skipped_frames: u64 = 0,
};

/// `RendererWith` its defaults: windows up to 3840 by 2160 pixels, 64
/// images of 4 MiB together, and 8 content streams of 32 MiB together.
///
/// ```zig
/// const App = struct {
///     pub const Host = zui_host.Host;
///     pub const Renderer = zui_cpu_renderer.Renderer;
///     pub const Text = zui_truetype.Text;
/// };
/// ```
pub const Renderer = RendererWith(.{});

/// Frames drawn by the CPU reference into memory reserved at `init`, then
/// presented with the platform's 2D call: GDI on Windows, `wl_shm` on
/// Wayland, MIT-SHM or `PutImage` on X11. Every window is drawn in SDR.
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
        pub const max_surfaces = 8;

        /// What every frame is cleared to.
        clear_color: zui.Color = .black,
        gpa: std.mem.Allocator,
        drawing: Drawing,
        images: ImageTable,
        window_library: WindowLibrary,
        windows: Windows,
        /// Whether X11 windows attached after it is set use MIT-SHM where
        /// the X server offers it.
        x11_shared_memory: bool = true,
        /// What building the last frame left out, culled and lowered.
        diagnostics: zui_draw.Diagnostics = .{},
        presentation: Presentation = .{},
        /// The newest stream `zuiMakeStream` refused as `error.TooLarge`.
        last_stream_refusal: ?StreamRefusal = null,
        /// What did not load, when `init` returned `error.LibraryMissing`.
        missing_library: library.Missing = .{ .library = "" },

        /// Reserves all its memory from `setup.gpa`, opens GDI on Windows and
        /// attaches a Wayland or X11 `setup.surface`. `text` is anything
        /// `zui_glyphs.Fonts.of` erases, and outlives the renderer.
        pub fn init(self: *Self, setup: zui.RendererSetup, text: anytype) !void {
            if (setup.surface) |surface| if (!zui_surfaces.contains(surface.kind())) return error.UnsupportedSurface;
            self.gpa = setup.gpa;
            self.diagnostics = .{};
            self.presentation = .{};
            self.last_stream_refusal = null;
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

        /// Presents a window before it returns; an `offscreen` surface is read
        /// back with `pixel`.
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

        /// Maps memory of `target_size_limit` for a Wayland or X11 window, up
        /// to `max_surfaces` windows, past which it returns
        /// `error.TooManySurfaces`.
        pub fn zuiAttachSurface(self: *Self, surface: zui.Surface) !void {
            if (!presentsTo(surface)) return error.UnsupportedSurface;
            if (is_linux) _ = try self.windows.attach(surface, target_size_limit, &self.missing_library, self.x11_shared_memory);
        }

        pub fn zuiDetachSurface(self: *Self, surface: zui.Surface) void {
            if (is_linux) self.windows.detach(surface.window);
        }

        /// A stream whose producer writes SDR pixels on the processor into
        /// memory reserved at `init`. `error.TooLarge` is explained by
        /// `lastStreamRefusal`.
        pub fn zuiMakeStream(self: *Self, stream_options: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
            return self.drawing.zuiMakeStream(stream_options) catch |err| {
                if (err == error.TooLarge) self.last_stream_refusal = refusalOf(stream_options);
                return err;
            };
        }

        /// The limit the newest stream refused as `error.TooLarge` passed, and
        /// the value that would have fitted it; null before one was refused.
        pub fn lastStreamRefusal(self: *const Self) ?StreamRefusal {
            return self.last_stream_refusal;
        }

        fn refusalOf(stream_options: zui.StreamOptions) StreamRefusal {
            const longest_side = @max(stream_options.max_pixel_size[0], stream_options.max_pixel_size[1]);
            if (longest_side > zui_draw.target_side_limit) return .{ .limit = .side_length, .held = zui_draw.target_side_limit, .needed = longest_side };
            const texels = @as(u64, stream_options.max_pixel_size[0]) * stream_options.max_pixel_size[1] * stream_options.ring;
            return .{ .limit = .texels, .held = options.streams.texels, .needed = texels };
        }

        pub fn zuiDestroyStream(self: *Self, stream: zui.StreamId) void {
            self.drawing.zuiDestroyStream(stream);
        }

        pub fn zuiStreamProducer(self: *Self, stream: zui.StreamId) zui.StreamProducer {
            return self.drawing.zuiStreamProducer(stream);
        }

        /// Always `error.Unsupported`.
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
        /// it; null for a window not attached and on Windows.
        pub fn presented(self: *Self, window: zui.WindowId) ?PresentedPixels {
            return if (is_linux) self.windows.presented(window) else null;
        }

        fn presentIntoWindow(self: *Self, surface: zui.Surface, frame: anytype) !void {
            const drawn_size: [2]u32 = .{ @min(surface.pixel_size[0], target_size_limit[0]), @min(surface.pixel_size[1], target_size_limit[1]) };
            if (drawn_size[0] == 0 or drawn_size[1] == 0) return;
            if (!std.mem.eql(u32, &drawn_size, &surface.pixel_size)) self.presentation.cropped_frames += 1;
            if (surface.format == .scrgb_fp16) self.presentation.scrgb_frames_drawn_in_sdr += 1;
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

        /// Whether `surface`'s window is presented with its alpha: every
        /// window on Windows, and an attached transparent one on Wayland
        /// and X11.
        pub fn presentsAlpha(self: *Self, surface: zui.Surface) bool {
            const window = surface.nativeWindow() orelse return false;
            return switch (window) {
                .win32 => is_windows,
                .wayland, .x11 => is_linux and self.windows.holds(surface.window) and window.transparent(),
                .cocoa, .web => false,
            };
        }

        /// Times the glyph atlas overflowed, plus glyphs it could not
        /// rasterize or hold.
        pub fn glyphOverflows(self: *const Self) u32 {
            const atlas = self.drawing.storage.glyph_atlas;
            return atlas.overflows + atlas.raster_refusals + atlas.oversize_glyphs;
        }

        /// The last frame's size, window or offscreen.
        pub fn drawnSize(self: *const Self) [2]u32 {
            return self.drawing.drawn_size;
        }

        /// The last frame's color at `x`, `y`, premultiplied by its alpha.
        pub fn pixel(self: *Self, x: u32, y: u32) zui.Color {
            return self.drawing.pixel(x, y);
        }

        /// The last frame's pixels, `drawnSize()` of them in rows from the top.
        pub fn drawnTexels(self: *Self) []const [4]u8 {
            return self.drawing.sdrTarget().texels;
        }

        /// An image of `pixels`, sRGB-encoded with straight alpha, in the
        /// table reserved at `init`.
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
