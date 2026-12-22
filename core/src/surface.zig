const std = @import("std");
const WindowId = @import("host.zig").WindowId;
const adopted_device = @import("adopted_device.zig");
const AdoptedDevice = adopted_device.AdoptedDevice;
const QueuePriority = adopted_device.QueuePriority;

pub const SurfaceKind = enum {
    win32,
    cocoa,
    wayland,
    x11,
    web,
    offscreen,
    /// A character grid, drawn as cells.
    terminal,
    /// The framebuffer an embedding application has bound and presents; a stepped host's surface.
    embedded,
    /// A connection to another process, written only by a `zui_wire` renderer.
    wire,

    pub fn presentPath(kind: SurfaceKind) PresentPath {
        return switch (kind) {
            .win32, .cocoa, .wayland, .x11, .web => .native_window,
            .offscreen, .embedded => .target,
            .terminal => .cells,
            .wire => .wire,
        };
    }
};

/// `.initMany(&.{ .win32, .x11 })`
pub const SurfaceKinds = std.EnumSet(SurfaceKind);

/// How a frame reaches the screen, and who commits it.
pub const PresentPath = enum {
    /// A native window handle; the renderer's present commits the frame,
    /// with what the host prepared in `zuiPresenting`.
    native_window,
    /// Pixel buffers the host lends: the renderer draws into one, and the
    /// host commits it.
    host_buffers,
    /// A character grid: the renderer writes its cells through the host's
    /// writer, and the host commits them by flushing.
    cells,
    /// A connection to another process, which shows the frame and reports
    /// it back.
    wire,
    /// A target the embedder shows and commits, such as its own texture.
    target,
};

/// The present paths a host offers or a renderer accepts:
///
/// ```zig
/// pub const zui_present_paths: zui.PresentPaths = .initMany(&.{ .native_window, .host_buffers });
/// ```
pub const PresentPaths = std.EnumSet(PresentPath);

/// The paths `kinds`' frames take.
pub fn presentPathsOf(kinds: SurfaceKinds) PresentPaths {
    var paths: PresentPaths = .initEmpty();
    var each = kinds.iterator();
    while (each.next()) |kind| paths.insert(kind.presentPath());
    return paths;
}

/// A host's or renderer's `zui_present_paths`, or else the paths of its `zui_surfaces`.
pub fn declaredPresentPaths(comptime Party: type) PresentPaths {
    return if (@hasDecl(Party, "zui_present_paths")) Party.zui_present_paths else presentPathsOf(Party.zui_surfaces);
}

/// The present paths both `Host` offers and `Renderer` accepts.
pub fn sharedPresentPaths(comptime Host: type, comptime Renderer: type) PresentPaths {
    return declaredPresentPaths(Host).intersectWith(declaredPresentPaths(Renderer));
}

/// Where a child surface sits in its parent window's surface; the parent commits it with its own frame:
///
/// ```zig
/// const video: zui.ChildPlacement = .{ .parent = .main, .origin = .{ 64, 128 }, .size = .{ 1280, 720 } };
/// ```
pub const ChildPlacement = struct {
    parent: WindowId,
    /// In pixels from the parent surface's top-left.
    origin: [2]i32,
    /// In pixels.
    size: [2]u32,
    stacking: Stacking = .above,

    /// Whether the child shows over the parent's own pixels or through a
    /// hole the parent leaves transparent.
    pub const Stacking = enum { above, below };
};

/// The pixel format of a surface's target.
pub const OutputFormat = enum {
    /// 8-bit sRGB channels; every host and renderer supports it.
    sdr,
    /// Half floats a channel in linear scRGB, as `zui.ExtendedColor`
    /// holds them: 1.0 is SDR white, and above it is HDR.
    scrgb_fp16,
};

/// The output formats a host or renderer supports; always includes `.sdr`:
///
/// ```zig
/// pub const zui_output_formats: zui.OutputFormats = .initMany(&.{ .sdr, .scrgb_fp16 });
/// ```
pub const OutputFormats = std.EnumSet(OutputFormat);

/// What a host hands a renderer to draw one window into.
///
/// ```zig
/// const image: zui.Surface = .offscreen(.{ .pixel_size = .{ 640, 384 } });
/// const window: zui.Surface = .{
///     .window = .main,
///     .pixel_size = .{ 2561, 1441 },
///     .scale = 1.25,
///     .path = .{ .native_window = .{ .wayland = .{ .display = display, .surface = wl_surface } } },
/// };
/// ```
pub const Surface = struct {
    window: WindowId,
    /// The size the host's platform gave the surface, which at a fractional
    /// scale may differ by a pixel from the viewport times the scale. A
    /// `.cells` surface's is the grid's size in cells.
    pixel_size: [2]u32,
    /// Physical pixels per layout unit.
    scale: f32,
    format: OutputFormat = .sdr,
    path: Path,
    /// Set for a surface placed inside a window's surface.
    child: ?ChildPlacement = null,

    pub const Path = union(PresentPath) {
        native_window: NativeWindow,
        host_buffers: HostBuffers,
        cells: Cells,
        wire: Wire,
        target: Target,
    };

    pub const NativeWindow = union(enum) {
        win32: struct { hwnd: *anyopaque },
        cocoa: struct { view: *anyopaque },
        /// `transparent`: the compositor blends by alpha, so the renderer
        /// keeps alpha; otherwise every pixel is opaque.
        wayland: struct { display: *anyopaque, surface: *anyopaque, transparent: bool = false },
        /// `transparent`: made with a 32-bit visual, blended by alpha.
        x11: struct { display: *anyopaque, window: u64, transparent: bool = false },
        /// The web host's canvas id.
        web: struct { canvas: u32 },

        /// Whether the renderer keeps the alpha it draws.
        pub fn transparent(self: NativeWindow) bool {
            return switch (self) {
                .wayland => |wayland| wayland.transparent,
                .x11 => |x11| x11.transparent,
                .win32, .cocoa, .web => false,
            };
        }
    };

    /// Pixel buffers the host lends for a window. No host lends them yet.
    pub const HostBuffers = struct { window: NativeWindow };

    /// The writer the renderer writes the grid's cells to.
    pub const Cells = struct { output: *std.Io.Writer };

    pub const Wire = struct { connection: *anyopaque };

    pub const Target = enum {
        /// An image of the renderer's own.
        offscreen,
        /// The embedder's bound framebuffer, which it presents.
        embedded,
    };

    pub const TargetOptions = struct {
        window: WindowId = .main,
        pixel_size: [2]u32,
        scale: f32 = 1,
        format: OutputFormat = .sdr,
    };

    /// An offscreen image of `options.pixel_size` pixels.
    pub fn offscreen(options: TargetOptions) Surface {
        return .{ .window = options.window, .pixel_size = options.pixel_size, .scale = options.scale, .format = options.format, .path = .{ .target = .offscreen } };
    }

    /// The embedder's bound framebuffer, of `options.pixel_size` pixels.
    pub fn embedded(options: TargetOptions) Surface {
        return .{ .window = options.window, .pixel_size = options.pixel_size, .scale = options.scale, .format = options.format, .path = .{ .target = .embedded } };
    }

    /// A terminal's grid of `columns` by `rows` cells, drawn through
    /// `output`.
    pub fn cells(window: WindowId, columns: u16, rows: u16, output: *std.Io.Writer) Surface {
        return .{ .window = window, .pixel_size = .{ columns, rows }, .scale = 1, .path = .{ .cells = .{ .output = output } } };
    }

    /// The kind `zui_surfaces` names; a `.host_buffers` surface is of its window's kind.
    pub fn kind(self: Surface) SurfaceKind {
        return switch (self.path) {
            .native_window => |native| kindOf(native),
            .host_buffers => |buffers| kindOf(buffers.window),
            .cells => .terminal,
            .wire => .wire,
            .target => |target| switch (target) {
                .offscreen => .offscreen,
                .embedded => .embedded,
            },
        };
    }

    fn kindOf(native: NativeWindow) SurfaceKind {
        return switch (native) {
            inline else => |_, tag| @field(SurfaceKind, @tagName(tag)),
        };
    }

    /// The native window it presents to, or null.
    pub fn nativeWindow(self: Surface) ?NativeWindow {
        return switch (self.path) {
            .native_window => |native| native,
            else => null,
        };
    }
};

/// What a renderer's `init` gets. A renderer that needs a surface returns
/// `error.SurfaceRequired` when `surface` is null.
///
/// ```zig
/// pub fn init(self: *Renderer, setup: zui.RendererSetup) !void {
///     const surface = setup.surface orelse return error.SurfaceRequired;
///     self.vertices = try setup.gpa.alloc(Vertex, max_vertices);
///     try self.device.start(surface, setup.preferences.power);
/// }
/// ```
pub const RendererSetup = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    /// The first window, or null; the renderer then gets it through `zuiAttachSurface`.
    surface: ?Surface,
    preferences: RendererPreferences = .{},
    /// A device the program made, to draw on instead of one zui makes.
    device: ?AdoptedDevice = null,
};

/// How the application would have its renderer start; a renderer may ignore it.
pub const RendererPreferences = struct {
    power: PowerPreference = .default,
    /// The graphics API's validation layers, where it has them.
    validation: bool = false,
    queue_priority: QueuePriority = .high,
    /// The most device memory the renderer may hold.
    memory_budget_bytes: ?u64 = null,
};

/// Which GPU a renderer prefers.
pub const PowerPreference = enum { default, low_power, high_performance };

/// A host's or renderer's `zui_output_formats`, or SDR alone.
pub fn declaredOutputFormats(comptime Party: type) OutputFormats {
    return if (@hasDecl(Party, "zui_output_formats")) Party.zui_output_formats else .initOne(.sdr);
}

/// The output formats a window opens with: those both `Host` and `Renderer` support.
pub fn sharedOutputFormats(comptime Host: type, comptime Renderer: type) OutputFormats {
    return declaredOutputFormats(Host).intersectWith(declaredOutputFormats(Renderer));
}
