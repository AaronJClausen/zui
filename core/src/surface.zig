const std = @import("std");
const WindowId = @import("host.zig").WindowId;

pub const SurfaceKind = enum {
    win32,
    cocoa,
    wayland,
    x11,
    web,
    offscreen,
    /// A character grid, drawn as cells.
    terminal,
    /// An embedder's target: the framebuffer the application that embeds
    /// zui has bound, which the renderer draws into and the embedder
    /// presents. It is a stepped host's surface.
    embedded,
    /// A connection to another process, which a `zui_wire` host made and
    /// only a `zui_wire` renderer writes frames into.
    wire,

    /// The path each kind's frames take to the screen.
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

/// How a frame reaches the screen, which says who commits it.
pub const PresentPath = enum {
    /// A native window's handle, for the GPU API's own window integration:
    /// the renderer's present commits the frame, carrying what the host
    /// prepared for it in `zuiPresenting`.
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
    /// An embedder's target, such as a texture of its own, which the
    /// embedder shows and commits.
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

/// The present paths `Party`, a host or a renderer, declares: its
/// `zui_present_paths`, or the paths of its `zui_surfaces`.
pub fn declaredPresentPaths(comptime Party: type) PresentPaths {
    return if (@hasDecl(Party, "zui_present_paths")) Party.zui_present_paths else presentPathsOf(Party.zui_surfaces);
}

/// The present paths both `Host` offers and `Renderer` accepts.
pub fn sharedPresentPaths(comptime Host: type, comptime Renderer: type) PresentPaths {
    return declaredPresentPaths(Host).intersectWith(declaredPresentPaths(Renderer));
}

/// Where a child surface sits in its parent window's surface, which commits
/// it with its own frame, so the two are always shown together:
///
/// ```zig
/// const video: zui.ChildPlacement = .{ .parent = .main, .origin = .{ 64, 128 }, .size = .{ 1280, 720 } };
/// ```
pub const ChildPlacement = struct {
    parent: WindowId,
    /// The child's top-left, in pixels from the parent surface's top-left.
    origin: [2]i32,
    /// In pixels.
    size: [2]u32,
    stacking: Stacking = .above,

    /// Whether the child shows over the parent's own pixels or through a
    /// hole the parent leaves transparent.
    pub const Stacking = enum { above, below };
};

/// The pixels a surface's target holds, which its renderer encodes each
/// color into.
pub const OutputFormat = enum {
    /// 8 bits a channel in sRGB, which every host and renderer can use.
    sdr,
    /// Half floats a channel in linear scRGB, as `zui.ExtendedColor`
    /// holds them: 1.0 is SDR white, and above it is HDR.
    scrgb_fp16,
};

/// The output formats a host can open a surface in or a renderer can draw
/// into, which always include `.sdr`:
///
/// ```zig
/// pub const zui_output_formats: zui.OutputFormats = .initMany(&.{ .sdr, .scrgb_fp16 });
/// ```
pub const OutputFormats = std.EnumSet(OutputFormat);

/// What a host hands a renderer to draw one window into: the window, its
/// size and scale, the output format the host opened it in (one of
/// `zui.WindowOptions.output_formats`), and the path its frames take.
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
    /// Set for a surface placed in a window's surface.
    child: ?ChildPlacement = null,

    pub const Path = union(PresentPath) {
        native_window: NativeWindow,
        host_buffers: HostBuffers,
        cells: Cells,
        wire: Wire,
        target: Target,
    };

    /// A handle for the GPU API's own window integration, by its kind.
    pub const NativeWindow = union(enum) {
        win32: struct { hwnd: *anyopaque },
        cocoa: struct { view: *anyopaque },
        /// `transparent`: the compositor blends the surface over what is
        /// behind the window by the alpha it holds, so its renderer keeps
        /// alpha; otherwise every pixel it presents is opaque.
        wayland: struct { display: *anyopaque, surface: *anyopaque, transparent: bool = false },
        /// `transparent`, as on `.wayland`: the window was made with a
        /// 32-bit visual, which a compositing manager blends by its alpha.
        x11: struct { display: *anyopaque, window: u64, transparent: bool = false },
        /// The canvas the web host created, by the id it gave it.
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

    /// Pixel buffers the host lends for a window, which no host lends yet.
    pub const HostBuffers = struct { window: NativeWindow };

    /// The writer the host lets the renderer write the grid's cells through.
    pub const Cells = struct { output: *std.Io.Writer };

    pub const Wire = struct { connection: *anyopaque };

    pub const Target = enum {
        /// An image of the renderer's own.
        offscreen,
        /// The framebuffer the application that embeds zui has bound, which
        /// the embedder presents: a stepped host's surface.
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

    /// The kind of surface this is, as `zui_surfaces` names it. A
    /// `.host_buffers` surface is of its window's kind.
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

    /// The native window this surface presents to, or null for one that
    /// presents another way.
    pub fn nativeWindow(self: Surface) ?NativeWindow {
        return switch (self.path) {
            .native_window => |native| native,
            else => null,
        };
    }
};

/// What a renderer's `init` is started with: the allocator its memory is
/// fixed from, the `Io` it does its I/O through, the window it draws
/// first, and the application's preferences. A renderer that cannot start
/// without a surface returns `error.SurfaceRequired` when `surface` is
/// null.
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
    /// The window drawn first, or null for a renderer started before any
    /// surface exists; it is then given its first window by
    /// `zuiAttachSurface`.
    surface: ?Surface,
    preferences: RendererPreferences = .{},
};

/// How the application would have its renderer start, which a renderer
/// without a choice to make ignores.
pub const RendererPreferences = struct {
    power: PowerPreference = .default,
    /// The graphics API's validation layers, where it has them.
    validation: bool = false,
};

/// Which GPU a renderer that can choose one prefers: the system's
/// default, the one that draws least power, or the fastest.
pub const PowerPreference = enum { default, low_power, high_performance };

/// The output formats `Party`, a host or a renderer, declares: its
/// `zui_output_formats`, or SDR alone.
pub fn declaredOutputFormats(comptime Party: type) OutputFormats {
    return if (@hasDecl(Party, "zui_output_formats")) Party.zui_output_formats else .initOne(.sdr);
}

/// The output formats both `Host` and `Renderer` support, which a window
/// is opened with: SDR, unless both declare more.
pub fn sharedOutputFormats(comptime Host: type, comptime Renderer: type) OutputFormats {
    return declaredOutputFormats(Host).intersectWith(declaredOutputFormats(Renderer));
}
