const std = @import("std");
const Wake = @import("sources.zig").Wake;
const NextFrame = @import("record.zig").NextFrame;
const OutputFormats = @import("surface.zig").OutputFormats;
const SemanticsCapacity = @import("semantics.zig").SemanticsCapacity;

/// One of a host's windows. `init` opens `.main`; an id is never reused in a run.
pub const WindowId = enum(u32) {
    main = 0,
    _,
};

/// What a host offers beyond the required contract. What this machine
/// lacks at run time is reported by the call's status.
pub const HostCapabilities = struct {
    /// `.many`: the host declares `zuiOpenWindow` and `zuiCloseWindow`.
    windows: Windows = .one,
    /// The desktop can show through the window, as Mica or vibrancy.
    system_material: bool = false,
    /// The application may draw the title bar; the host then declares `zuiChromeRegions`.
    custom_title_bar: bool = false,
    /// Stream layers per window; any means the host declares `zuiStreamSurface`.
    stream_layers: StreamLayers = .{},

    pub const Windows = enum { one, many };
};

/// How many content streams the system composites above zui's pixels, and
/// how many below.
pub const StreamLayers = struct {
    above: u8 = 0,
    below: u8 = 0,

    pub fn any(layers: StreamLayers) bool {
        return layers.above != 0 or layers.below != 0;
    }
};

/// What a host opens a window with, in `init` and `zuiOpenWindow`.
pub const WindowOptions = struct {
    /// UTF-8.
    title: [:0]const u8 = "zui",
    /// The window's content area, in layout units at a scale of 1.
    size: [2]u32 = .{ 1280, 720 },
    /// False for a window that never shows, such as in tests.
    visible: bool = true,
    resizable: bool = true,
    /// Shown behind undrawn content when `zui_capabilities.system_material`
    /// is true; `Environment.system_material` says whether it shows.
    material: SystemMaterial = .none,
    /// The formats the host may open the surface in (`zui.sharedOutputFormats`);
    /// it picks the best its display shows, else `.sdr`.
    output_formats: OutputFormats = .initOne(.sdr),
    /// Room for the accessibility bridge; without it the window gets the
    /// OS's default accessibility.
    semantics: SemanticsCapacity = .{},
    /// With `.custom` and `zui_capabilities.custom_title_bar`, the application
    /// draws the title bar; `Environment.custom_title_bar` says whether it got one.
    title_bar: TitleBar = .native,
};

/// Why `zuiOpenWindow` could not open a window.
pub const OpenWindowError = error{
    /// The host has as many windows open as it holds.
    TooManyWindows,
    /// The OS refused the window, or its surface.
    WindowNotCreated,
};

pub const TitleBar = enum {
    /// The system, with its own caption buttons.
    native,
    /// The application, inside the window's content.
    custom,
};

/// The system's backdrop for a window, by role; each host maps it to the
/// closest its OS has.
pub const SystemMaterial = enum {
    /// The window draws its own background.
    none,
    /// A long-lived main window: Mica on Windows 11.
    window,
    /// A short-lived or floating window, more see-through: Acrylic on
    /// Windows 11.
    transient,
};

/// One change a host's file watch saw. Plain data, so it can be relayed,
/// replayed and sent over the wire.
pub const FileChange = struct {
    kind: Kind,
    /// Relative to the watched directory, in UTF-8, with `/` between
    /// directories; empty for `.rescan`.
    path: Path = .{},

    pub const Kind = enum(u8) {
        /// The path is there; a host may report one new path more than once.
        added,
        removed,
        modified,
        /// The path's old name; a `.renamed_to` with the new one follows.
        renamed_from,
        renamed_to,
        /// Changes were lost (the OS's buffer overflowed, or a path was
        /// longer than `Path.capacity`): read the directory again.
        rescan,
    };

    pub const Path = struct {
        bytes: [capacity]u8 = @splat(0),
        len: u8 = 0,

        pub const capacity = 255;

        pub fn slice(self: *const Path) []const u8 {
            return self.bytes[0..self.len];
        }
    };

    /// A change to `path`, or `.rescan` when `path` does not fit, since a
    /// path cut short would name another file.
    pub fn of(kind: Kind, path: []const u8) FileChange {
        if (path.len > Path.capacity) return .{ .kind = .rescan };
        var change: FileChange = .{ .kind = kind, .path = .{ .len = @intCast(path.len) } };
        @memcpy(change.path.bytes[0..path.len], path);
        return change;
    }

    pub fn pathBytes(self: *const FileChange) []const u8 {
        return self.path.slice();
    }
};

/// Where a host's file watch publishes each change, from a host thread;
/// usually a source in the application's `Sources`.
///
/// ```zig
/// try Host.zuiFileWatch.watch(host, "themes", .of(&app.sources.theme_files));
/// ```
pub const FileChangeSink = struct {
    context: *anyopaque,
    publishFn: *const fn (*anyopaque, FileChange) Wake,

    pub fn publish(self: FileChangeSink, change: FileChange) Wake {
        return self.publishFn(self.context, change);
    }

    /// A sink into a source whose `publish(change)` returns `zui.Wake` or
    /// `error{Full}!zui.Wake`; the source counts what it refuses.
    pub fn of(source: anytype) FileChangeSink {
        const Source = @typeInfo(@TypeOf(source)).pointer.child;
        const adapter = struct {
            fn publish(context: *anyopaque, change: FileChange) Wake {
                const target: *Source = @ptrCast(@alignCast(context));
                const published = target.publish(change);
                return if (@typeInfo(@TypeOf(published)) == .error_union) published catch .already_pending else published;
            }
        };
        return .{ .context = source, .publishFn = adapter.publish };
    }
};

/// Why a host's file watch could not start.
pub const FileWatchError = error{
    /// The host watches as many directories as it can.
    TooManyWatches,
    /// The directory does not exist or cannot be opened.
    DirectoryUnavailable,
};

/// What `zuiRun` gets, for a host that runs its own loop. Every call is
/// made on the thread that polls.
///
/// ```zig
/// pub fn zuiRun(self: *Host, io: std.Io, window: zui.WindowOptions, driver: zui.Driver) !void {
///     try self.openCanvas(window);
///     try driver.start(io);
///     defer driver.stop();
///     while (self.nextAnimationFrame()) {
///         const next = try driver.step() orelse return;
///         self.schedule(next);
///     }
/// }
/// ```
pub const Driver = struct {
    context: *anyopaque,
    calls: *const Calls,

    pub const Calls = struct {
        start: *const fn (*anyopaque, std.Io) anyerror!void,
        step: *const fn (*anyopaque) anyerror!?NextFrame,
        suspendSurfaces: *const fn (*anyopaque) void,
        resumeSurfaces: *const fn (*anyopaque) anyerror!void,
        stop: *const fn (*anyopaque) void,
    };

    /// Starts the text, renderer and application once `zuiSurface(.main)`
    /// names a surface; their tasks run on `io`.
    pub fn start(self: Driver, io: std.Io) anyerror!void {
        return self.calls.start(self.context, io);
    }

    /// One turn that never blocks. Returns when the next turn is due, or
    /// null once every window has closed; then call `stop`.
    pub fn step(self: Driver) anyerror!?NextFrame {
        return self.calls.step(self.context);
    }

    /// The platform took the surfaces away, as on Android pause or GPU
    /// device loss. The renderer releases them, and turns declare nothing
    /// until `resumeSurfaces`.
    pub fn suspendSurfaces(self: Driver) void {
        self.calls.suspendSurfaces(self.context);
    }

    /// Each window has a surface again; every window is due.
    pub fn resumeSurfaces(self: Driver) anyerror!void {
        return self.calls.resumeSurfaces(self.context);
    }

    /// Frees what `start` made, the application first. Call it before
    /// the window closes; a call after one that freed everything, or one
    /// without `start`, does nothing. When the render thread does not
    /// answer in time, nothing is freed and a later call tries again.
    pub fn stop(self: Driver) void {
        self.calls.stop(self.context);
    }
};
