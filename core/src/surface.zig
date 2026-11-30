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

/// What a host hands a renderer to draw into, by its kind. A surface of
/// pixels carries the output format the host opened it in, one of
/// `zui.WindowOptions.output_formats`.
pub const Surface = union(SurfaceKind) {
    win32: struct { hwnd: *anyopaque, format: OutputFormat = .sdr },
    cocoa: struct { view: *anyopaque, format: OutputFormat = .sdr },
    /// `transparent`: the compositor blends the surface over what is behind
    /// the window by the alpha it holds, so its renderer keeps alpha;
    /// otherwise every pixel it presents is opaque.
    wayland: struct { display: *anyopaque, surface: *anyopaque, format: OutputFormat = .sdr, transparent: bool = false },
    /// `transparent`, as on `.wayland`: the window was made with a 32-bit
    /// visual, which a compositing manager blends by its alpha, so its
    /// renderer draws it in a configuration of that visual that keeps alpha.
    x11: struct { display: *anyopaque, window: u64, format: OutputFormat = .sdr, transparent: bool = false },
    /// The canvas the web host created, by the id it gave it.
    web: struct { canvas: u32, format: OutputFormat = .sdr },
    /// Physical pixels.
    offscreen: struct { size: [2]u32, format: OutputFormat = .sdr },
    /// The terminal's size in cells, and where the host lets the renderer
    /// write the sequences that draw them.
    terminal: struct { columns: u16, rows: u16, output: *std.Io.Writer },
    /// The bound framebuffer's size, in physical pixels.
    embedded: struct { size: [2]u32, format: OutputFormat = .sdr },
    wire: struct { connection: *anyopaque },

    /// `.sdr` for a surface that carries no format.
    pub fn outputFormat(self: Surface) OutputFormat {
        return switch (self) {
            inline .win32, .cocoa, .wayland, .x11, .web, .offscreen, .embedded => |carrying_format| carrying_format.format,
            .terminal, .wire => .sdr,
        };
    }
};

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
