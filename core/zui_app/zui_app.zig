//! ```zig
//! const App = struct {
//!     pub const Host = zui_host.Host;
//!     pub const Renderer = zui_gpu_renderer.Default;
//!     pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{}));
//!
//!     clicks: u32 = 0,
//!
//!     pub fn zuiDeclare(app: *App, ui: *Ui) void {
//!         if (widgets.button(ui, .of("more"), "More", .{})) app.clicks += 1;
//!     }
//! };
//!
//! pub fn main(init: std.process.Init) !void {
//!     try zui_app.run(App, init, .{ .title = "zui demo", .size = .{ 1280, 720 } });
//! }
//! ```

const std = @import("std");
const zui = @import("zui");
const zui_profile = @import("zui_profile");

/// A `zui.Config` for `Renderer`: its optional commands and corner shapes,
/// whether it draws `zui.ExtendedColor`, its payload types, how it shows
/// content streams, and the renderer itself as the text contract when it declares `zuiMeasure` and
/// `overrides` names no `Text`. Every other field comes from `overrides`, `Color` among them.
///
/// ```zig
/// const Ui = zui.Context(zui_app.contextConfig(zui_gpu_renderer.Default, .{ .Sources = AppSources }));
/// // Fonts that are not the renderer, which the application also names as `pub const Text`:
/// const Ui = zui.Context(zui_app.contextConfig(MyRenderer, .{ .Text = MyFonts }));
/// ```
pub fn contextConfig(comptime Renderer: type, comptime overrides: zui.Config) zui.Config {
    comptime zui.checkRenderer(Renderer);
    var result = overrides;
    result.commands = if (@hasDecl(Renderer, "zui_commands")) Renderer.zui_commands else .initEmpty();
    result.extended_color = @hasDecl(Renderer, "zui_extended_color") and Renderer.zui_extended_color;
    result.corner_shapes = if (@hasDecl(Renderer, "zui_corner_shapes")) Renderer.zui_corner_shapes else .initOne(.round);
    result.ImageHandle = rendererType(Renderer, "ImageHandle", void);
    result.CustomData = rendererType(Renderer, "CustomData", void);
    result.MaterialHandle = rendererType(Renderer, "MaterialHandle", void);
    result.stream_paths = if (@hasDecl(Renderer, "zui_stream_paths")) Renderer.zui_stream_paths else .initEmpty();
    result.FontId = rendererType(Renderer, "FontId", u16);
    if (overrides.Text == void and @hasDecl(Renderer, "zuiMeasure")) result.Text = Renderer;
    return result;
}

fn rendererType(comptime Renderer: type, comptime declaration: []const u8, comptime default: type) type {
    return if (@hasDecl(Renderer, declaration)) @field(Renderer, declaration) else default;
}

pub const Options = struct {
    title: [:0]const u8 = "zui",
    /// The window's content area, in layout units at a scale of 1.
    size: [2]u32 = .{ 1280, 720 },
    visible: bool = true,
    resizable: bool = true,
    /// What shows behind the window where nothing is drawn, when the host
    /// has a system material; `Environment.system_material` says whether
    /// it does on this machine.
    material: zui.SystemMaterial = .none,
    /// Who draws the title bar. `.custom` needs
    /// `Config.features.chrome_regions`, or `start` returns
    /// `error.CustomTitleBarWithoutChromeRegions`; on a host without
    /// `custom_title_bar` the window keeps the system's, and
    /// `Environment.custom_title_bar` stays false.
    title_bar: zui.TitleBar = .native,
    /// The application's zoom, multiplied into layout.
    zoom: f32 = 1,
    /// Submit on a thread of its own when the renderer declares
    /// `zui_render_thread` and the `Config` has more than one frame in
    /// flight.
    render_thread: bool = true,
    /// How long the UI thread waits for the render thread to attach or
    /// detach a surface, to make or destroy a stream, to release a frame when it holds every one, or to
    /// finish its queue when the run stops.
    render_thread_answer_ns: u64 = default_render_thread_answer_ns,
    /// Passed to the renderer's `init` in its `zui.RendererSetup`.
    renderer_preferences: zui.RendererPreferences = .{},
    /// Receives each notice once: what the loop runs with when it starts,
    /// then the first time each limit is exceeded. The default logs them.
    notify: *const fn (Notice) void = logNotice,
};

/// `Options.render_thread_answer_ns` unless set: two seconds, which a slow
/// driver's swap, or a GPU's reset after a lost device, takes well under,
/// and no longer than a hung driver may hold the UI thread.
pub const default_render_thread_answer_ns: u64 = 2 * std.time.ns_per_s;

/// How many frames of one window in a row the renderer may fail and have
/// drawn again, each after its surface is detached and attached again;
/// the next failure ends the run.
pub const max_frame_retries = 3;

/// What `zui_app` asks of the render thread and waits for.
pub const RenderThreadRequest = enum { attach, detach, make_stream, destroy_stream, release, stop };

/// What `zui_app` tells the developer, each at most once a run but a
/// stream's path, which is told each time it changes.
pub const Notice = union(enum) {
    started: Report,
    /// The host's record had no room: raise `limits.max_events_per_frame`,
    /// `limits.max_text_input_bytes` or `limits.max_dropped_path_bytes`.
    input_dropped: struct { events: u32, text_bytes: u32 },
    limit_exceeded: struct { limit: zui.Limit, allowed: u32, needed: u32, first_dropped_id: u64 },
    /// A full source refused publishes; raise the capacity of `source`.
    publishes_refused: struct { source: []const u8, count: u32 },
    duplicate_ids: u32,
    unbalanced_tree,
    /// The host's accessibility bridge had no room for the end of the
    /// list; an assistive technology sees what came before.
    semantics_dropped: zui.SemanticsDropped,
    /// The renderer failed a frame of `window`, which was drawn again after
    /// its surface was detached and attached again. `step` returns the
    /// error once `max_frame_retries` frames in a row have failed.
    frame_failed: struct { window: zui.WindowId, error_name: []const u8 },
    /// The render thread did not answer within
    /// `Options.render_thread_answer_ns`, as a renderer hung in its driver
    /// does not: an attach failed, a window whose every frame it held was
    /// not drawn that turn, or a detach or the stop left what that thread
    /// may still use unfreed.
    render_thread_unanswered: RenderThreadRequest,
    /// The first call of its kind a frame made that the host refused, or
    /// has no service for, where `refusal` is null. It was answered as
    /// failed.
    service_call_refused: struct { call: zui.ServiceCall.Kind, refusal: ?zui.ServiceError },
    /// How a frame first showed a content stream, or shows it now that it
    /// changed.
    stream_path: ShownStream,

    /// How a content stream is shown, and why not otherwise.
    pub const ShownStream = struct {
        stream: zui.StreamId,
        path: zui.StreamPath,
        /// Why it is not a layer.
        not_layer: zui.StreamNotLayer,
        /// Why its texture path is not an earlier one.
        reason: zui.StreamPathReason,
    };

    pub fn format(self: Notice, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (self) {
            .started => |report| try writer.print("{f}", .{report}),
            .input_dropped => |dropped| try writer.print("the host dropped {d} events and {d} bytes of typed text or dropped paths that did not fit the record; raise limits.max_events_per_frame, limits.max_text_input_bytes or limits.max_dropped_path_bytes", .{ dropped.events, dropped.text_bytes }),
            .limit_exceeded => |exceeded| try writer.print("limits.{t} is {d}, but a frame needed {d}; what fit was drawn (first dropped id 0x{x})", .{ exceeded.limit, exceeded.allowed, exceeded.needed, exceeded.first_dropped_id }),
            .publishes_refused => |refused| try writer.print("the full source `{s}` refused {d} publishes; raise its capacity", .{ refused.source, refused.count }),
            .duplicate_ids => |count| try writer.print("{d} ids were declared twice in one frame; the second of each is not interactive", .{count}),
            .unbalanced_tree => try writer.writeAll("open and close were unbalanced; the frame closed what was left open"),
            .semantics_dropped => |dropped| try writer.print("the host's accessibility bridge had no room for {d} semantic nodes and {d} bytes of their text; an assistive technology sees the rest", .{ dropped.nodes, dropped.text_bytes }),
            .frame_failed => |failed| try writer.print("the renderer failed a frame of window {d} with error.{s}; its surface was attached again and the frame drawn again, and {d} failures in a row end the run", .{ @intFromEnum(failed.window), failed.error_name, max_frame_retries + 1 }),
            .service_call_refused => |refused| if (refused.refusal) |refusal|
                try writer.print("the host refused a frame's {t} call with error.{t}, so it was answered as failed", .{ refused.call, refusal })
            else
                try writer.print("the host has no service for a frame's {t} call, so it was answered as failed", .{refused.call}),
            .stream_path => |shown| {
                try writer.print("stream {d} is shown by {t}", .{ @intFromEnum(shown.stream), shown.path });
                if (shown.path == .layer) return;
                if (shown.reason != .first) try writer.print(" ({t})", .{shown.reason});
                if (shown.not_layer != .none and shown.not_layer != .not_asked) try writer.print(", not as the layer it asked for ({t})", .{shown.not_layer});
            },
            .render_thread_unanswered => |request| switch (request) {
                .attach => try writer.writeAll("the render thread did not attach a surface in time, so attaching it failed with error.RenderThreadUnanswered"),
                .detach => try writer.writeAll("the render thread did not detach a surface in time, so the window's context is kept until it does"),
                .make_stream => try writer.writeAll("the render thread did not make a content stream in time, so making it failed with error.RenderThreadUnanswered, and it is destroyed if it is made later"),
                .destroy_stream => try writer.writeAll("the render thread did not destroy a content stream in time; it does when it reaches it, or when the renderer stops"),
                .release => try writer.writeAll("the render thread held every frame of a window past the time it is given, so the window was not drawn that turn and is tried again the next"),
                .stop => try writer.writeAll("the render thread did not finish in time, so stop freed nothing it may still use; call stop again to finish"),
            },
        }
    }
};

pub fn logNotice(notice: Notice) void {
    const log = std.log.scoped(.zui_app);
    switch (notice) {
        .started, .stream_path => log.info("{f}", .{notice}),
        else => log.warn("{f}", .{notice}),
    }
}

/// What the loop runs with, and every fallback in effect.
pub const Report = struct {
    host: []const u8,
    renderer: []const u8,
    /// The kinds of surface both give and draw into.
    surfaces: zui.SurfaceKinds,
    /// The output formats both support, which the window was opened with;
    /// its surface says which one the host chose.
    output_formats: zui.OutputFormats,
    capabilities: zui.HostCapabilities,
    submission: Submission,
    /// Optional commands the renderer does not draw, which zui lowers.
    lowered: zui.CommandSet,
    /// Host services that are absent.
    missing_services: Services,
    accessibility: Accessibility,

    pub fn format(self: Report, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{s} with {s}; {s}", .{ self.host, self.renderer, if (self.capabilities.windows == .many) "many windows" else "one window" });
        if (!self.capabilities.system_material) try writer.writeAll("; no system material, so the root draws its own background");
        switch (self.submission) {
            .render_thread => try writer.writeAll("; submitting on a render thread"),
            .ui_thread => |reason| try writer.print("; submitting on the UI thread, since {s}", .{reason.describe()}),
        }
        try writeSet(writer, "; output: ", self.output_formats);
        try writeSet(writer, "; lowered: ", self.lowered);
        try writeSet(writer, "; no host ", self.missing_services);
        if (self.accessibility == .not_bridged) try writer.writeAll("; semantics on, but the host bridges none to an accessibility API");
    }

    fn writeSet(writer: *std.Io.Writer, comptime prefix: []const u8, set: anytype) std.Io.Writer.Error!void {
        var members = set.iterator();
        var first = true;
        while (members.next()) |member| : (first = false) {
            try writer.print("{s}{t}", .{ if (first) prefix else ", ", member });
        }
    }
};

pub const Accessibility = enum {
    /// `Config.features.semantics` is off.
    off,
    /// The host bridges `Frame.semantics()` to the platform's API.
    bridged,
    /// Semantics are on, but the host declares no `zuiSemantics`, so an
    /// assistive technology sees only the window.
    not_bridged,
};

/// The threads `zui_app`'s tasks last ran on, as the OS numbers them, for a
/// program that keeps its own work off them. `zui_app` starts no thread: the
/// program's `Io` decides where each task runs.
pub const Threads = struct {
    /// The thread that last stepped the session; null before its first step.
    ui: ?std.Thread.Id,
    /// The thread the render task last ran on. Null until that task has run,
    /// and for ever when frames are submitted on the UI thread (see
    /// `Submission`), where there is no render task.
    render: ?std.Thread.Id,
};

const thread_ids_are_available = std.Thread.use_pthreads or switch (@import("builtin").os.tag) {
    .windows, .linux, .wasi => true,
    else => false,
};

/// A thread id that an atomic can hold before any thread has recorded one.
const RecordedThread = struct {
    const none = 0;
    stored: std.atomic.Value(usize) = .init(none),

    fn recordCurrent(self: *RecordedThread) void {
        if (!thread_ids_are_available) return;
        self.stored.store(@as(usize, @intCast(std.Thread.getCurrentId())) +% 1, .monotonic);
    }

    fn read(self: *const RecordedThread) ?std.Thread.Id {
        const stored = self.stored.load(.monotonic);
        if (stored == none) return null;
        return @intCast(stored -% 1);
    }
};

pub const Submission = union(enum) {
    render_thread,
    ui_thread: Reason,

    pub const Reason = enum {
        /// It does not declare `zui_render_thread`.
        renderer_needs_its_thread,
        one_frame_in_flight,
        turned_off_in_options,
        io_cannot_run_concurrently,

        fn describe(self: Reason) []const u8 {
            return switch (self) {
                .renderer_needs_its_thread => "the renderer does not declare zui_render_thread",
                .one_frame_in_flight => "the Config has one frame in flight",
                .turned_off_in_options => "Options.render_thread is false",
                .io_cannot_run_concurrently => "the Io cannot run a task concurrently",
            };
        }
    };
};

pub const Service = enum { clipboard, notifications, file_dialogs, open_url, menus, file_watch };
pub const Services = std.EnumSet(Service);

/// The host's services, each behind a guard known at compile time, so a
/// call inside it is not compiled for a host without the service, and a
/// call outside it is a compile error naming the guard. Services are work:
/// call them between frames, as from `zuiLoader`, never from declaration,
/// which asks with `ui.call`. A source that takes answers from both needs
/// more than one producer, as `zui_async.Stream`'s `.producers = .many`.
///
/// ```zig
/// const services = zui_app.ServicesOf(App.Host);
///
/// pub fn zuiLoader(app: *App, _: *const Ui, _: std.Io) void {
///     if (services.has_file_dialogs and app.wants_theme) {
///         app.wants_theme = false;
///         services.file_dialogs.show(app.host, .main, open_theme, .{ .filters = &.{themes} }, .of(&app.sources.replies)) catch {};
///     }
/// }
/// ```
pub fn ServicesOf(comptime Host: type) type {
    return struct {
        pub const has_clipboard = @hasDecl(Host, "zuiClipboard");
        pub const has_notifications = @hasDecl(Host, "zuiNotifications");
        pub const has_file_dialogs = @hasDecl(Host, "zuiFileDialogs");
        pub const has_open_url = @hasDecl(Host, "zuiOpenUrl");
        pub const has_menus = @hasDecl(Host, "zuiMenus");
        pub const has_menu_bar = if (has_menus) @hasDecl(Host.zuiMenus, "setBar") else false;
        pub const has_file_watch = @hasDecl(Host, "zuiFileWatch");

        pub const clipboard = serviceOrGuardError(Host, .clipboard);
        pub const notifications = serviceOrGuardError(Host, .notifications);
        pub const file_dialogs = serviceOrGuardError(Host, .file_dialogs);
        pub const open_url = serviceOrGuardError(Host, .open_url);
        pub const menus = serviceOrGuardError(Host, .menus);
        pub const file_watch = serviceOrGuardError(Host, .file_watch);
    };
}

fn serviceOrGuardError(comptime Host: type, comptime service: Service) type {
    const declaration = serviceDeclaration(service);
    if (@hasDecl(Host, declaration)) return @field(Host, declaration);
    @compileError("zui_app: " ++ @typeName(Host) ++ " has no `" ++ declaration ++ "`; guard the call with `if (zui_app.ServicesOf(" ++
        @typeName(Host) ++ ").has_" ++ @tagName(service) ++ ")`");
}

fn serviceDeclaration(service: Service) []const u8 {
    return switch (service) {
        .clipboard => "zuiClipboard",
        .notifications => "zuiNotifications",
        .file_dialogs => "zuiFileDialogs",
        .open_url => "zuiOpenUrl",
        .menus => "zuiMenus",
        .file_watch => "zuiFileWatch",
    };
}

/// Publishes a frame's answers one at a time: a host may answer one call on
/// a thread of its own while the UI thread answers another it refused, and
/// a source may take one producer. The lock is static because a host may
/// answer after the window, or the session, that asked has gone.
const AnswersInTurn = struct {
    var publishing: std.atomic.Value(bool) = .init(false);

    fn sinkInto(source: anytype) zui.ServiceSink {
        const Source = @typeInfo(@TypeOf(source)).pointer.child;
        const in_turn = struct {
            fn publish(context: *anyopaque, answer: *const zui.ServiceAnswer) zui.Wake {
                const target: *Source = @ptrCast(@alignCast(context));
                while (publishing.swap(true, .acquire)) std.atomic.spinLoopHint();
                defer publishing.store(false, .release);
                return zui.ServiceSink.of(target).publish(answer);
            }
        };
        return .{ .context = source, .publishFn = in_turn.publish };
    }
};

const dropped_answers: zui.ServiceSink = .{ .context = undefined, .publishFn = dropAnswer };

fn dropAnswer(_: *anyopaque, _: *const zui.ServiceAnswer) zui.Wake {
    return .already_pending;
}

/// What an application's `init` receives.
pub fn Start(comptime App: type) type {
    return struct {
        gpa: std.mem.Allocator,
        io: std.Io,
        /// Null when a test or the application's own loop starts the
        /// `Session`.
        process: ?std.process.Init,
        host: *App.Host,
        /// For the renderer's own settings. While frames are submitted on a
        /// render thread, that thread uses it too.
        renderer: *App.Renderer,
        /// The `App.Text` `zui_app` made, which the context measures with
        /// and the renderer draws: for fonts the application adds and the
        /// ids they are given. `void` when the application declares no
        /// `Text`, or names the renderer as it.
        text: if (SeparateText(App) != void) *SeparateText(App) else void,
        /// For the application's producers, as a source's publish asks.
        waker: zui.Waker,
        /// Opens and closes windows, for an application whose `zuiDeclare`
        /// takes a `zui.WindowId`; `void` for one with one window.
        windows: if (declaresWindows(App)) Windows(App) else void,
        /// Makes and destroys content streams; `void` when the renderer
        /// shows none.
        streams: if (showsStreams(App.Renderer)) Streams(App) else void = if (showsStreams(App.Renderer)) .none else {},
    };
}

/// The content streams of an application whose renderer shows them, from
/// `Start(App).streams`. Keep it to make and destroy streams from `init`,
/// `zuiLoader`, `zuiWindowClosed` or `deinit`: either call during
/// `zuiDeclare` panics, since declaration does no I/O. Both run on the
/// thread that submits: with a render thread the caller waits for it, for
/// at most `Options.render_thread_answer_ns`.
///
/// ```zig
/// pub fn init(app: *App, start: zui_app.Start(App)) !void {
///     app.streams = start.streams;
///     app.minimap = try start.streams.make(.{ .producer = .cpu, .max_pixel_size = .{ 512, 512 } });
///     app.drawing = try start.io.concurrent(drawMinimap, .{app.minimap.producer});
/// }
///
/// pub fn deinit(app: *App) void {
///     app.drawing.cancel(app.io);
///     app.streams.destroy(app.minimap.handle.id);
/// }
/// ```
pub fn Streams(comptime App: type) type {
    return struct {
        const Self = @This();

        /// The graphics API's device a `.gpu` producer draws with, as the
        /// renderer's `nativeDevice` gives it; `void` when it declares none.
        pub const Device = if (@hasDecl(App.Renderer, "nativeDevice")) @typeInfo(@TypeOf(App.Renderer.nativeDevice)).@"fn".return_type.? else void;

        pub const Made = struct {
            /// What `ui.stream` declares.
            handle: zui.StreamHandle,
            /// The producer's side, for one thread of its own.
            producer: zui.StreamProducer,
            /// Null for a producer that is not `.gpu`.
            device: Device,
        };

        pub const MakeError = zui.StreamError || error{RenderThreadUnanswered};

        /// Makes no stream: `make` fails with `error.Unsupported`.
        pub const none: Self = .{ .session = undefined, .makeFn = makeNone, .destroyFn = destroyNone };

        session: *anyopaque,
        makeFn: *const fn (*anyopaque, zui.StreamOptions) MakeError!Made,
        destroyFn: *const fn (*anyopaque, zui.StreamId) void,

        /// `options.waker` is `zui_app`'s: a finished frame is drawn at the
        /// next display frame. After `error.RenderThreadUnanswered` a
        /// stream made late is destroyed.
        pub fn make(self: Self, options: zui.StreamOptions) MakeError!Made {
            return self.makeFn(self.session, options);
        }

        /// Called once the stream's producer has made its last call.
        pub fn destroy(self: Self, stream: zui.StreamId) void {
            self.destroyFn(self.session, stream);
        }

        fn makeNone(_: *anyopaque, _: zui.StreamOptions) MakeError!Made {
            return error.Unsupported;
        }

        fn destroyNone(_: *anyopaque, _: zui.StreamId) void {}
    };
}

fn showsStreams(comptime Renderer: type) bool {
    return @hasDecl(Renderer, "zui_stream_paths") and Renderer.zui_stream_paths.count() > 0;
}

/// How many windows `zui_app` runs at once: opening one more fails with
/// `error.TooManyWindows`.
pub const max_windows = 8;

/// The windows of an application whose `zuiDeclare` takes a
/// `zui.WindowId`, from `Start(App).windows`. Keep it to open and close
/// windows from `init`, `zuiLoader` or `zuiWindowClosed`: opening one
/// during `zuiDeclare` panics, since declaration does no I/O and a
/// replayed frame must open no window.
///
/// ```zig
/// pub fn zuiLoader(app: *App, _: *const Ui, window: zui.WindowId, _: std.Io) void {
///     if (window == .main and app.wants_inspector) {
///         app.wants_inspector = false;
///         app.inspector_window = app.windows.open(.{ .title = "Inspector", .size = .{ 480, 720 } }) catch null;
///     }
/// }
/// ```
pub fn Windows(comptime App: type) type {
    return struct {
        const Self = @This();
        /// The host opens more than one window; guard `open` with it.
        pub const has_many_windows = hostOpensManyWindows(App.Host);

        session: *anyopaque,
        openFn: *const fn (*anyopaque, zui.WindowOptions) anyerror!zui.WindowId,
        closeFn: *const fn (*anyopaque, zui.WindowId) void,

        /// Opens a window and its context, which allocates as `init` does;
        /// its first frame runs by the next turn. `output_formats` and
        /// `semantics` are `zui_app`'s. On a host with one window this is a
        /// compile error.
        pub fn open(self: Self, options: zui.WindowOptions) anyerror!zui.WindowId {
            if (comptime !has_many_windows) {
                @compileError("zui_app: " ++ @typeName(App.Host) ++ " opens one window (its zui_capabilities.windows is .one), so " ++ @typeName(App) ++ " cannot open another");
            }
            return self.openFn(self.session, options);
        }

        /// Closes `window` once this turn's frames are done; then
        /// `zuiWindowClosed` runs. A window that is not open is ignored.
        pub fn close(self: Self, window: zui.WindowId) void {
            self.closeFn(self.session, window);
        }
    };
}

/// What `Session.start` takes; `run` fills it from the process.
pub const Setup = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    process: ?std.process.Init = null,
};

/// Who turns a host's loop, by the loop half it declares.
pub const Loop = enum {
    /// It declares `zuiWait`: `run` steps a `Session` and waits on the
    /// host for the frame each step names.
    pulled,
    /// It declares `zuiRun`: `run` hands the host a `zui.Driver`, which the
    /// host steps from the platform's callbacks.
    pushed,
    /// It declares neither: only the application's own loop steps a
    /// `Session` on it, and `run` is a compile error.
    stepped,
};

pub fn loopOf(comptime Host: type) Loop {
    if (@hasDecl(Host, "zuiWait")) return .pulled;
    if (@hasDecl(Host, "zuiRun")) return .pushed;
    return .stepped;
}

/// Opens `App.Host`'s window and runs the loop of SPEC.md §6.1 until it
/// closes. `App` declares:
/// - `pub const Host` and `pub const Renderer`, which share a surface kind;
/// - `pub fn zuiDeclare(app: *App, ui: *Ui) void`, where `Ui` is a
///   `zui.Context` built with `contextConfig(Renderer, ...)`;
/// - `pub const Text` when the `Config`'s text contract is not the
///   renderer: `zui_app` makes one and gives the context and the renderer
///   a pointer to it;
/// - optionally `pub fn zuiRecord(app: *App, record: *zui.RecordBuilder) void`,
///   run after the host's poll, for the application's zoom and the events
///   it makes itself, after the host's and of the `application` origin;
/// - optionally `pub fn zuiObserve(app: *App, ui: *const Ui, frame: *const
///   Ui.Frame) void`, run on the UI thread with each frame `endFrame`
///   returns, before it is submitted, for an inspector that reads it:
///
///   ```zig
///   pub fn zuiObserve(app: *App, ui: *const Ui, frame: *const Ui.Frame) void {
///       app.inspector.observe(frame, if (ui.primaryPointer()) |pointer| pointer.position else null);
///   }
///   ```
/// - optionally `pub fn zuiLoader(app: *App, ui: *const Ui, io: std.Io) void`,
///   run after each frame and before the wait;
/// - a field `sources` when the `Config` has `Sources`, holding them or
///   pointing to them;
/// - optionally `pub fn init(app: *App, start: zui_app.Start(App)) !void`
///   and `pub fn deinit(app: *App) void`; without `init`, every field
///   needs a default;
/// - optionally `pub const profile: zui_profile.Config`, the run that a
///   build with `-Dzui-profile=true` records into `zui-profile.trace` in
///   the working directory, from before the first frame to after the last.
///
/// An application with many windows declares `zuiDeclare(app: *App, ui:
/// *Ui, window: zui.WindowId)`, and each hook takes the window too:
/// `zuiRecord(app, window, record)`, `zuiObserve(app, ui, window, frame)`
/// and `zuiLoader(app, ui, window, io)`. Each window has a context of its
/// own, and a source has one reader, so with `Sources` it declares
/// `zuiSources(app: *App, window: zui.WindowId) *Ui.Sources` in place of
/// the field, and optionally `zuiWindowClosed(app: *App, window:
/// zui.WindowId) void`, run once a window's context is freed. Each turn
/// polls every window and declares only those with input, a new viewport,
/// scale, zoom or output format, or a `nextFrame` that is due, then waits
/// once for the earliest `nextFrame` of all. A window the user closes is
/// closed, and `run` returns once none is open.
///
/// On a host that declares `zuiFrameClock` and `zuiPresenting`, a window
/// whose clock is not `ready` is not polled or declared, and waits for
/// `.next_display_frame`; the host is told of each frame in
/// `zuiPresenting` on the thread that submits, just before `zuiSubmit`,
/// and never before the frames handed over ahead of it are submitted.
/// `zuiApply` carries only a frame's requests, on the UI thread, before
/// the frame is handed to a render thread. A frame the renderer fails is
/// drawn again on a surface detached and attached again, up to
/// `max_frame_retries` times in a row (`Session.step`).
///
/// Who turns the loop follows the host's loop half (`Loop`). A host that
/// declares `zuiWait` is stepped and waited on until its windows close. A
/// host that declares `zuiRun` is handed a `zui.Driver` and runs the
/// loop itself, opening and closing its window there, and `run` returns
/// as `zuiRun` does: when `zuiRun` is `noreturn`, so is `run`, and
/// nothing after the call runs, not even a `defer`. Zig does not reject
/// code after a `noreturn` call, so the caller keeps none there. A host
/// that declares neither is a compile error naming `Session`.
///
/// A host that waits, or declares neither, declares `pub fn init(self:
/// *Host, io: std.Io, window: zui.WindowOptions) !void` and `pub fn
/// deinit(self: *Host) void`; one that runs declares neither. With
/// `features.semantics`, a host that declares `zuiSemantics` opens the
/// window with room for `Config.limits`' elements and text, and is handed
/// each frame's list on the UI thread, after `zuiObserve` and before the
/// frame is submitted. With `features.chrome_regions`, a host that declares
/// `zuiChromeRegions` is handed each frame's chrome regions at the same
/// point. The renderer may declare `pub fn init(self: *Renderer, setup:
/// zui.RendererSetup) !void`, or with `App.Text` `pub fn init(self:
/// *Renderer, setup: zui.RendererSetup, text: *const Text) !void`, or with
/// `text: anytype` for a renderer that draws any text's fonts, and `pub fn
/// deinit(self: *Renderer) void`. `App.Text` may declare `pub fn init(self:
/// *Text) !void` and `pub fn deinit(self: *Text) void`. Without `init`,
/// every field needs a default; with it, the fields that have a default
/// hold it when `init` is called.
pub fn run(comptime App: type, init: std.process.Init, options: Options) RunResult(App) {
    return runWith(App, .{ .gpa = init.gpa, .io = init.io, .process = init }, options);
}

/// `run`, given the allocator and `Io` it would take from the process:
/// for tests, and for a process that keeps its own.
pub fn runWith(comptime App: type, setup: Setup, options: Options) RunResult(App) {
    switch (comptime loopOf(App.Host)) {
        .pulled => {
            const session = try setup.gpa.create(Session(App));
            session.start(setup, options) catch |err| {
                setup.gpa.destroy(session);
                return err;
            };
            // A render thread that never finished may still use the session.
            defer if (session.stopIfRenderThreadFinishes()) setup.gpa.destroy(session);
            while (try session.step()) |next| session.wait(next);
        },
        .pushed => return runPushed(App, setup, options),
        .stepped => @compileError("zui_app: " ++ @typeName(App.Host) ++ " declares neither `zuiWait` nor `zuiRun`, so only the application's own loop can turn it: step a zui_app.Session(" ++ @typeName(App) ++ ") from that loop"),
    }
}

/// What `run` can fail with before a host that runs takes the loop.
pub const PushedStartError = error{ OutOfMemory, CustomTitleBarWithoutChromeRegions };

/// `run`'s return type: `zuiRun`'s, when it is `noreturn`.
fn RunResult(comptime App: type) type {
    comptime checkApp(App);
    if (loopOf(App.Host) == .pushed and @typeInfo(@TypeOf(App.Host.zuiRun)).@"fn".return_type.? == noreturn) return PushedStartError!noreturn;
    return anyerror!void;
}

fn runPushed(comptime App: type, setup: Setup, options: Options) RunResult(App) {
    if (options.title_bar == .custom and !UiOf(App).features.chrome_regions) return error.CustomTitleBarWithoutChromeRegions;
    const pushed = try setup.gpa.create(Pushed(App));
    // Still started after the driver stops: a render thread that never
    // finished may still use the session.
    defer if (!pushed.started) setup.gpa.destroy(pushed);
    pushed.* = .{ .session = undefined, .setup = setup, .options = options };
    setFieldDefaults(App.Host, &pushed.session.host);
    const driver = pushed.driver();
    defer driver.stop();
    return pushed.session.host.zuiRun(setup.io, Session(App).windowOptions(options), driver);
}

/// A `Session` behind the `zui.Driver` a host that runs is handed, with
/// what its `start` waits for the host to give.
fn Pushed(comptime App: type) type {
    return struct {
        const Self = @This();

        session: Session(App),
        setup: Setup,
        options: Options,
        started: bool = false,

        const calls: zui.Driver.Calls = .{
            .start = start,
            .step = step,
            .suspendSurfaces = suspendSurfaces,
            .resumeSurfaces = resumeSurfaces,
            .stop = stop,
        };

        fn driver(self: *Self) zui.Driver {
            return .{ .context = self, .calls = &calls };
        }

        fn of(context: *anyopaque) *Self {
            return @ptrCast(@alignCast(context));
        }

        fn start(context: *anyopaque, io: std.Io) anyerror!void {
            const self = of(context);
            if (self.started) @panic("zui_app: a host called Driver.start twice; a lost surface is Driver.suspendSurfaces and resumeSurfaces");
            var setup = self.setup;
            setup.io = io;
            try self.session.startOnOpenHost(setup, self.options);
            self.started = true;
        }

        fn step(context: *anyopaque) anyerror!?zui.NextFrame {
            const self = of(context);
            if (!self.started) @panic("zui_app: a host called Driver.step before Driver.start");
            return self.session.step();
        }

        fn suspendSurfaces(context: *anyopaque) void {
            const self = of(context);
            if (self.started) self.session.suspendSurfaces();
        }

        fn resumeSurfaces(context: *anyopaque) anyerror!void {
            const self = of(context);
            if (self.started) try self.session.resumeSurfaces();
        }

        fn stop(context: *anyopaque) void {
            const self = of(context);
            if (!self.started) return;
            self.started = !self.session.stopKeepingHost();
        }
    };
}

/// One run's state, turned one step at a time by whichever loop owns it:
/// `run`'s, waiting on the host between steps; a host's that runs, through
/// its `zui.Driver`; or the application's own, on a host that declares
/// neither loop call. It must not move after `start`.
///
/// ```zig
/// var session: zui_app.Session(App) = undefined;
/// try session.start(.{ .gpa = gpa, .io = io }, .{ .title = "panel" });
/// defer session.stop();
/// while (editor.running()) {
///     editor.beginFrame();
///     if (try session.step()) |next| editor.redrawAt(next) else break;
///     editor.endFrame();
/// }
/// ```
pub fn Session(comptime App: type) type {
    comptime checkApp(App);
    return struct {
        const Self = @This();
        pub const Ui = UiOf(App);
        pub const Host = App.Host;
        pub const Renderer = App.Renderer;
        /// The text contract `zui_app` makes; `void` when the renderer
        /// measures, or nothing does.
        pub const Text = SeparateText(App);

        pub const loop = loopOf(Host);
        const windowed = declaresWindows(App);
        const host_opens_many_windows = hostOpensManyWindows(Host);
        const renderer_keeps_surfaces = @hasDecl(Renderer, "zuiAttachSurface");
        const host_keeps_frame_clock = @hasDecl(Host, "zuiFrameClock");
        const makes_streams = showsStreams(Renderer);
        const declares_streams = makes_streams and @hasField(Ui.RenderCommand.Payload, "stream");
        /// The host places layers that the renderer lends to producers.
        const hands_over_layers = declares_streams and @hasDecl(Host, "zuiStreamSurface") and @hasDecl(Renderer, "zuiStreamSurface");
        const EventBuffer = [Ui.limits.max_events_per_frame]zui.Event;
        const TextBuffer = [Ui.limits.max_text_input_bytes + Ui.limits.max_dropped_path_bytes]u8;

        /// What a window's last frame was declared with, against which the
        /// next turn judges whether it is due.
        const Drawn = struct { params: zui.FrameParams, format: zui.OutputFormat };

        /// A window's recovery from a frame the renderer failed.
        const Recovery = struct {
            /// The failed frame's error, as `@intFromError`, written by the
            /// thread that submits; 0 for none. While it is set, that thread
            /// releases the window's frames without drawing them.
            failed_frame_error: std.atomic.Value(u16) = .init(0),
            /// Frames failed since one was drawn: counted by the UI thread,
            /// cleared by the thread that submits when one is.
            failed_in_a_row: std.atomic.Value(u8) = .init(0),
            /// The surface was detached after a failed frame, and is
            /// attached again on the next turn.
            surface_detached: bool = false,

            fn isRecovering(self: *const Recovery) bool {
                return self.surface_detached or self.failed_frame_error.load(.acquire) != 0;
            }
        };

        /// One open window of an application with many: its context and
        /// what the loop keeps for it between turns.
        const Window = struct {
            id: zui.WindowId,
            ui: Ui,
            event_buffer: EventBuffer,
            text_buffer: TextBuffer,
            builder: zui.RecordBuilder,
            drawn: ?Drawn = null,
            closing: bool = false,
            /// Its frame clock was not ready this turn, so it was not polled.
            waiting_for_clock: bool = false,
            stream_frame: StreamFrame = .{},
            recovery: Recovery = .{},
            /// A detach of a closing window that the render thread did not
            /// answer in time: the window and its context are kept until it
            /// is done.
            unanswered_detach: ?*SurfaceChange = null,
        };

        /// The frame a window owes to a stream's finished one.
        const StreamFrame = struct {
            /// The window's last frame shows a stream.
            shows_stream: bool = false,
            /// Drawn by the turn after the wait for a display frame.
            waits_for_display: bool = false,
        };

        /// The streams `Streams(App).make` made, for `.stream_path`
        /// notices; those past it are made and shown without one.
        const KnownStream = struct {
            id: zui.StreamId,
            report: zui.StreamReport,
            noticed: ?struct { path: zui.StreamPath, not_layer: zui.StreamNotLayer } = null,
        };
        const known_stream_capacity = 32;

        /// What the UI thread asks of the render thread for a stream. It
        /// lives in the session, as `SurfaceChange` does.
        const StreamChange = struct {
            request: union(enum) { make: zui.StreamOptions, destroy: zui.StreamId },
            made: StreamsOfApp.MakeError!MadeOnThread = error.RenderThreadUnanswered,
            /// Whichever thread moves it from `asked` first decides whether
            /// the caller has the stream made.
            answer: std.atomic.Value(enum(u8) { asked, answered, given_up }) = .init(.asked),
            done: std.Io.Event = .unset,
        };
        const MadeOnThread = struct { stream: StreamsOfApp.Made, report: zui.StreamReport };
        const StreamsOfApp = if (makes_streams) Streams(App) else struct {
            const MakeError = error{RenderThreadUnanswered};
            const Made = void;
        };
        const stream_change_capacity = if (makes_streams) 4 else 0;

        /// Layers the host placed or removed, for the renderer to be handed
        /// on the thread that submits.
        const LayerChanges = struct {
            const capacity = if (hands_over_layers) 2 * @as(usize, Ui.limits.max_streams) else 0;

            changes: [capacity]struct { stream: zui.StreamId, surface: ?zui.Surface } = undefined,
            count: usize = 0,

            fn add(self: *LayerChanges, stream: zui.StreamId, surface: ?zui.Surface) void {
                self.changes[self.count] = .{ .stream = stream, .surface = surface };
                self.count += 1;
            }
        };
        /// A layer the renderer has.
        const HandedLayer = struct { stream: zui.StreamId, window: zui.WindowId, surface: zui.Surface };
        const handed_layer_capacity = if (hands_over_layers) @as(usize, Ui.limits.max_streams) * (if (windowed) max_windows else 1) else 0;

        /// What the UI thread asks of the render thread for a window, which
        /// it waits for, so the renderer is used by one thread at a time.
        /// It lives in the session, not on the waiting stack, since a
        /// change the render thread does not answer in time is answered
        /// after the wait has given up.
        const SurfaceChange = struct {
            surface: zui.Surface = undefined,
            /// Handed over before a detach.
            layers: LayerChanges = .{},
            done: std.Io.Event = .unset,
            error_code: u16 = 0,
            /// Queued, and not yet seen done by the UI thread.
            queued: bool = false,

            fn isFree(self: *const SurfaceChange) bool {
                return !self.queued or self.done.isSet();
            }
        };
        const surface_change_capacity = (if (windowed) max_windows else 1) + 1;
        const Pending = union(enum) {
            frame: struct { frame: *const Ui.Frame, surface: zui.Surface, ui: *Ui, window: zui.WindowId, recovery: *Recovery, layers: LayerChanges },
            attach: *SurfaceChange,
            /// Comes after the window's last frame, so when it is done every
            /// frame of the window has been released.
            detach: *SurfaceChange,
            stream: *StreamChange,
        };
        const pending_capacity = Ui.frames_in_flight * (if (windowed) max_windows else 1) + surface_change_capacity + stream_change_capacity;

        app: App,
        host: Host,
        text: Text,
        renderer: Renderer,
        ui: if (windowed) void else Ui,
        gpa: std.mem.Allocator,
        io: std.Io,
        notify: *const fn (Notice) void,
        report: Report,
        event_buffer: if (windowed) void else EventBuffer,
        text_buffer: if (windowed) void else TextBuffer,
        builder: if (windowed) void else zui.RecordBuilder,
        drawn: if (windowed) void else ?Drawn,
        recovery: if (windowed) void else Recovery,
        stream_frame: if (windowed) void else StreamFrame,
        /// Set by `wait`, so the next turn of an application with one
        /// window is due.
        host_waited: bool,
        surfaces_suspended: bool,
        windows: if (windowed) [max_windows]?*Window else void,
        /// Set while `zuiDeclare` runs, when opening a window or making a
        /// stream panics.
        declaring: bool,
        /// Set by a stream's finished frame, on its producer's thread.
        stream_finished_frame: std.atomic.Value(bool),
        known_streams: [if (makes_streams) known_stream_capacity else 0]?KnownStream,
        stream_changes: [stream_change_capacity]?StreamChange,
        handed_layers: [handed_layer_capacity]?HandedLayer,
        /// Ends the host's wait when a frame fails on the render thread.
        waker: zui.Waker,
        pending_buffer: [pending_capacity]Pending,
        pending: std.Io.Queue(Pending),
        surface_changes: [surface_change_capacity]SurfaceChange,
        render_task: std.Io.Group,
        ui_thread_recorded: RecordedThread,
        render_thread_recorded: RecordedThread,
        /// True until `stop` has seen the render thread finish.
        render_thread_started: bool,
        render_thread_finished: std.Io.Event,
        render_thread_released_frame: std.Io.Event,
        render_thread_answer_ns: u64,
        noticed: Noticed,
        /// Whether `start` began the profiler's run, which `stop` ends.
        profiling: if (zui_profile.enabled) bool else void,

        const Noticed = struct {
            input_dropped: bool = false,
            limits: std.EnumSet(zui.Limit) = .initEmpty(),
            publishes_refused: bool = false,
            duplicate_ids: bool = false,
            unbalanced_tree: bool = false,
            semantics_dropped: bool = false,
            frame_failed: bool = false,
            render_thread_unanswered: bool = false,
            service_calls_refused: std.EnumSet(zui.ServiceCall.Kind) = .initEmpty(),
        };

        /// Opens the host's window, then makes the text, the renderer, the
        /// contexts and the application.
        pub fn start(self: *Self, setup: Setup, options: Options) !void {
            if (comptime loop == .pushed) {
                @compileError("zui_app: " ++ @typeName(Host) ++ " declares `zuiRun`, so it opens its own window and runs its own loop: start it with zui_app.run(" ++ @typeName(App) ++ ", ...)");
            }
            if (options.title_bar == .custom and !Ui.features.chrome_regions) return error.CustomTitleBarWithoutChromeRegions;
            setFieldDefaults(Host, &self.host);
            try self.host.init(setup.io, windowOptions(options));
            errdefer self.host.deinit();
            try self.startOnOpenHost(setup, options);
        }

        fn windowOptions(options: Options) zui.WindowOptions {
            return .{ .title = options.title, .size = options.size, .visible = options.visible, .resizable = options.resizable, .material = options.material, .output_formats = output_formats, .semantics = window_semantics, .title_bar = options.title_bar };
        }

        fn startOnOpenHost(self: *Self, setup: Setup, options: Options) !void {
            if (zui_profile.enabled) self.profiling = try startProfiling(setup);
            errdefer if (zui_profile.enabled and self.profiling) zui_profile.deinit();
            self.gpa = setup.gpa;
            self.io = setup.io;
            self.notify = options.notify;
            self.noticed = .{};
            self.render_task = .init;
            self.ui_thread_recorded = .{};
            self.render_thread_recorded = .{};
            self.render_thread_started = false;
            self.render_thread_finished = .unset;
            self.render_thread_released_frame = .unset;
            self.render_thread_answer_ns = options.render_thread_answer_ns;
            self.declaring = false;
            self.stream_finished_frame = .init(false);
            self.known_streams = @splat(null);
            self.stream_changes = @splat(null);
            self.handed_layers = @splat(null);
            self.host_waited = false;
            self.surfaces_suspended = false;
            self.waker = self.host.zuiWaker();
            self.pending = .init(&self.pending_buffer);
            self.surface_changes = @splat(.{});

            if (Text != void) {
                if (@hasDecl(Text, "init")) {
                    setFieldDefaults(Text, &self.text);
                    try self.text.init();
                } else {
                    self.text = .{};
                }
            }
            errdefer if (Text != void and @hasDecl(Text, "deinit")) self.text.deinit();
            if (@hasDecl(Renderer, "init")) {
                setFieldDefaults(Renderer, &self.renderer);
                const renderer_setup: zui.RendererSetup = .{ .gpa = setup.gpa, .io = setup.io, .surface = self.host.zuiSurface(.main), .preferences = options.renderer_preferences };
                if (comptime rendererInitTakesText(App)) {
                    try self.renderer.init(renderer_setup, &self.text);
                } else {
                    try self.renderer.init(renderer_setup);
                }
            } else {
                self.renderer = .{};
            }
            errdefer if (@hasDecl(Renderer, "deinit")) self.renderer.deinit();
            if (windowed) {
                self.windows = @splat(null);
                self.windows[0] = try self.makeWindow(.main, options.zoom);
            } else {
                self.ui = try self.initUi();
                self.drawn = null;
                self.recovery = .{};
                self.stream_frame = .{};
                self.builder = .init(&self.event_buffer, &self.text_buffer);
                self.builder.params.zoom = options.zoom;
            }
            errdefer self.freeWindows();
            if (@hasDecl(App, "init")) {
                try self.app.init(.{
                    .gpa = setup.gpa,
                    .io = zui_profile.Io(setup.io),
                    .process = setup.process,
                    .host = &self.host,
                    .renderer = &self.renderer,
                    .text = if (Text != void) &self.text else {},
                    .waker = self.waker,
                    .windows = if (windowed) .{ .session = self, .openFn = openWindow, .closeFn = closeWindow } else {},
                    .streams = if (makes_streams) .{ .session = self, .makeFn = makeStream, .destroyFn = destroyStream } else {},
                });
            } else {
                self.app = .{};
            }
            errdefer if (@hasDecl(App, "deinit")) self.app.deinit();

            self.report = .{
                .host = @typeName(Host),
                .renderer = @typeName(Renderer),
                .surfaces = Host.zui_surfaces.intersectWith(Renderer.zui_surfaces),
                .output_formats = output_formats,
                .capabilities = if (@hasDecl(Host, "zui_capabilities")) Host.zui_capabilities else .{},
                .submission = self.startRenderThread(options),
                .lowered = lowered,
                .missing_services = missing_services,
                .accessibility = accessibility,
            };
            self.notify(.{ .started = self.report });
        }

        /// False when the application began a run of its own.
        fn startProfiling(setup: Setup) !bool {
            const config: zui_profile.Config = if (@hasDecl(App, "profile")) App.profile else .{};
            zui_profile.init(setup.gpa, setup.io, .{ .path = "zui-profile.trace" }, config) catch |err| switch (err) {
                error.AlreadyRunning => return false,
                else => |other| return other,
            };
            return true;
        }

        const output_formats = zui.sharedOutputFormats(Host, Renderer);
        const bridges_semantics = Ui.features.semantics and @hasDecl(Host, "zuiSemantics");
        const hands_over_chrome = Ui.features.chrome_regions and @hasDecl(Host, "zuiChromeRegions");
        const window_semantics: zui.SemanticsCapacity = if (bridges_semantics) .{ .nodes = Ui.limits.max_elements, .text_bytes = Ui.limits.max_text_bytes } else .{};
        const accessibility: Accessibility = if (!Ui.features.semantics) .off else if (bridges_semantics) .bridged else .not_bridged;
        const lowered = lowered: {
            var not_drawn = if (@hasDecl(Renderer, "zui_commands")) Renderer.zui_commands.complement() else zui.CommandSet.initFull();
            if (!Ui.has_paths) not_drawn.remove(.path);
            break :lowered not_drawn;
        };
        const missing_services = blk: {
            var missing: Services = .initEmpty();
            for (std.enums.values(Service)) |service| {
                if (!@hasDecl(Host, serviceDeclaration(service))) missing.insert(service);
            }
            break :blk missing;
        };
        /// A wake can be told apart only when every source reports what it
        /// holds: otherwise every window is due on every turn.
        const sources_report_pending = blk: {
            if (!Ui.has_sources) break :blk true;
            for (@typeInfo(Ui.Sources).@"struct".fields) |field| {
                if (!@hasDecl(field.type, "zuiPending")) break :blk false;
            }
            break :blk true;
        };

        fn initUi(self: *Self) !Ui {
            if (!Ui.has_text) return Ui.init(self.gpa, self.io);
            if (Text != void) return Ui.init(self.gpa, self.io, &self.text);
            return Ui.init(self.gpa, self.io, &self.renderer);
        }

        fn makeWindow(self: *Self, id: zui.WindowId, zoom: f32) !*Window {
            const window = try self.gpa.create(Window);
            errdefer self.gpa.destroy(window);
            window.* = .{ .id = id, .ui = try self.initUi(), .event_buffer = undefined, .text_buffer = undefined, .builder = undefined };
            window.builder = .init(&window.event_buffer, &window.text_buffer);
            window.builder.params.zoom = zoom;
            return window;
        }

        fn destroyWindow(self: *Self, window: *Window) void {
            window.ui.deinit(self.gpa);
            self.gpa.destroy(window);
        }

        fn freeWindows(self: *Self) void {
            if (!windowed) return self.ui.deinit(self.gpa);
            for (&self.windows) |*slot| if (slot.*) |window| {
                self.destroyWindow(window);
                slot.* = null;
            };
        }

        fn startRenderThread(self: *Self, options: Options) Submission {
            if (!(@hasDecl(Renderer, "zui_render_thread") and Renderer.zui_render_thread)) return .{ .ui_thread = .renderer_needs_its_thread };
            if (Ui.frames_in_flight < 2) return .{ .ui_thread = .one_frame_in_flight };
            if (!options.render_thread) return .{ .ui_thread = .turned_off_in_options };
            self.render_task.concurrent(self.io, submitPending, .{self}) catch return .{ .ui_thread = .io_cannot_run_concurrently };
            self.render_thread_started = true;
            return .render_thread;
        }

        /// The threads the UI task and the render task last ran on. Safe to
        /// call from any thread, and after `stop`.
        pub fn threads(self: *const Self) Threads {
            return .{ .ui = self.ui_thread_recorded.read(), .render = self.render_thread_recorded.read() };
        }

        /// One turn, which never blocks: polls each window, runs
        /// `zuiRecord`, and declares, ends and submits each window that is
        /// due. Returns when the next turn is wanted, or null once every
        /// window has closed. A window is due with an event, a new
        /// viewport, scale, zoom or output format, a `nextFrame` that has
        /// come, or no frame yet, and every window is due on every turn
        /// when a source lacks `zuiPending`. An application with one
        /// window is also due on the turn after `wait`. A stream's finished
        /// frame alone makes a window that shows one due at the next
        /// display frame: the turn it wakes returns `.next_display_frame`,
        /// and the turn after draws. While the surfaces
        /// are suspended a turn polls nothing and returns `.on_event`.
        /// When the render thread holds every frame of a window, a turn on a
        /// host that is waited on waits for it to release one, for at most
        /// `Options.render_thread_answer_ns`, reporting
        /// `.render_thread_unanswered` the first time it does not; on any
        /// other host, or past that time, the window is not polled this
        /// turn, so its input stays with the host, and the turn returns
        /// `.immediately`. On a host that keeps a frame clock, a window
        /// whose clock is not `ready` is not polled either, and waits for
        /// `.next_display_frame`.
        ///
        /// A frame the renderer fails is drawn again: the turn that finds
        /// the failure detaches the window's surface, after the frames
        /// queued for it, which are released undrawn, and the next turn
        /// attaches it again and declares the window. The failure after
        /// `max_frame_retries` in a row is returned, as is
        /// `error.OutOfMemory` at once, which ends the run.
        pub fn step(self: *Self) !?zui.NextFrame {
            self.ui_thread_recorded.recordCurrent();
            if (self.surfaces_suspended) return .on_event;
            if (windowed) return self.stepEveryWindow();

            if (!try self.recoverFromFailedFrame(&self.recovery, .main, &self.drawn)) return .immediately;
            if (!self.hasFrameToBegin(&self.ui, true)) return .immediately;
            const draws_stream_frame = self.stream_frame.waits_for_display;
            const woken_by_stream = self.noteFinishedStreamFrames();
            if (!self.frameClockReady(.main)) return .next_display_frame;
            const waited = self.host_waited and !woken_by_stream;
            self.host_waited = false;
            if (!self.host.zuiPoll(.main, &self.builder)) return null;
            if (@hasDecl(App, "zuiRecord")) {
                self.builder.handTo(.application);
                self.app.zuiRecord(&self.builder);
            }
            self.noticeDroppedInput(&self.builder);
            const format = self.host.zuiSurface(.main).format;
            if (waited or draws_stream_frame or self.isDue(&self.ui, .main, &self.builder, self.drawn, format)) {
                self.drawn = .{ .params = self.builder.params, .format = format };
                self.frameWindow(&self.ui, &self.builder, .main, &self.recovery, &self.stream_frame);
            }
            if (self.recovery.isRecovering()) return .immediately;
            const next = self.nextFrameOf(&self.ui, .main);
            return if (self.stream_frame.waits_for_display) next.sooner(.next_display_frame) else next;
        }

        /// Whether a stream finished a frame since the last turn, which each
        /// window showing a stream then owes one for.
        fn noteFinishedStreamFrames(self: *Self) bool {
            if (!declares_streams or !self.stream_finished_frame.swap(false, .acq_rel)) return false;
            if (!windowed) {
                self.stream_frame.waits_for_display = self.stream_frame.shows_stream;
                return true;
            }
            for (self.windows) |slot| if (slot) |window| {
                window.stream_frame.waits_for_display = window.stream_frame.shows_stream;
            };
            return true;
        }

        fn streamWaker(self: *Self) zui.Waker {
            const waking = struct {
                fn wake(context: *anyopaque) void {
                    const session: *Self = @ptrCast(@alignCast(context));
                    session.stream_finished_frame.store(true, .release);
                    session.waker.wake();
                }
            };
            return .{ .context = self, .wakeFn = waking.wake };
        }

        fn frameClockReady(self: *Self, window: zui.WindowId) bool {
            if (!host_keeps_frame_clock) return true;
            return self.host.zuiFrameClock(window).ready;
        }

        /// False while `window` recovers from a failed frame, when it is not
        /// polled this turn and the next turn is wanted at once.
        fn recoverFromFailedFrame(self: *Self, recovery: *Recovery, window: zui.WindowId, drawn: *?Drawn) !bool {
            if (recovery.surface_detached) {
                self.attachSurface(self.host.zuiSurface(window)) catch |err| {
                    try self.countFailedFrame(recovery, window, err);
                    return false;
                };
                recovery.surface_detached = false;
                drawn.* = null;
                return true;
            }
            const error_code = recovery.failed_frame_error.load(.acquire);
            if (error_code == 0) return true;
            try self.countFailedFrame(recovery, window, @errorFromInt(error_code));
            if (self.detachSurface(self.host.zuiSurface(window)) != .detached) return error.RenderThreadUnanswered;
            recovery.surface_detached = true;
            recovery.failed_frame_error.store(0, .release);
            return false;
        }

        /// Returns `failure` when it ends the run.
        fn countFailedFrame(self: *Self, recovery: *Recovery, window: zui.WindowId, failure: anyerror) !void {
            if (failure == error.OutOfMemory) return failure;
            const failed = recovery.failed_in_a_row.load(.monotonic) + 1;
            if (failed > max_frame_retries) return failure;
            recovery.failed_in_a_row.store(failed, .monotonic);
            if (self.noticed.frame_failed) return;
            self.noticed.frame_failed = true;
            self.notify(.{ .frame_failed = .{ .window = window, .error_name = @errorName(failure) } });
        }

        /// Blocks in the host's `zuiWait` until `next`. The turn after it
        /// declares an application with one window whatever its record
        /// holds, since a wait may end for a repaint the record does not
        /// show; each of many windows is still judged, since one wait does
        /// not say which window it was for.
        pub fn wait(self: *Self, next: zui.NextFrame) void {
            if (comptime loop != .pulled) {
                @compileError("zui_app: " ++ @typeName(Host) ++ " declares no `zuiWait`, so zui_app cannot wait on it; the loop that calls step waits as the zui.NextFrame it returns says");
            }
            const waiting = zui_profile.waitForEvents();
            self.host.zuiWait(next);
            waiting.end();
            if (!windowed) self.host_waited = true;
        }

        /// `step`, then `wait` for the frame it names: false once every
        /// window has closed.
        pub fn frame(self: *Self) !bool {
            const next = try self.step() orelse return false;
            self.wait(next);
            return true;
        }

        /// Whether `beginFrame` would find a frame of `ui` without waiting.
        /// A loop that is waited on first waits, when `may_wait`, for the
        /// render thread to release one.
        fn hasFrameToBegin(self: *Self, ui: *const Ui, may_wait: bool) bool {
            if (ui.hasFreeFrame()) return true;
            if (loop != .pulled or !may_wait) return false;
            if (self.renderThreadReleasedFrame(ui)) return true;
            self.noticeUnanswered(.release);
            return false;
        }

        fn stepEveryWindow(self: *Self) !?zui.NextFrame {
            var held_back = false;
            var draws_stream_frame: [max_windows]bool = @splat(false);
            for (&draws_stream_frame, self.windows) |*draws, slot| if (slot) |window| {
                draws.* = window.stream_frame.waits_for_display;
            };
            _ = self.noteFinishedStreamFrames();
            for (&self.windows, draws_stream_frame) |*slot, draws_now| {
                const window = slot.* orelse continue;
                window.waiting_for_clock = false;
                if (window.closing) continue;
                if (!try self.recoverFromFailedFrame(&window.recovery, window.id, &window.drawn)) continue;
                if (!self.hasFrameToBegin(&window.ui, !held_back)) {
                    held_back = true;
                    continue;
                }
                if (!self.frameClockReady(window.id)) {
                    window.waiting_for_clock = true;
                    continue;
                }
                if (!self.host.zuiPoll(window.id, &window.builder)) {
                    window.closing = true;
                    continue;
                }
                if (@hasDecl(App, "zuiRecord")) {
                    window.builder.handTo(.application);
                    self.app.zuiRecord(window.id, &window.builder);
                }
                self.noticeDroppedInput(&window.builder);
                const format = self.host.zuiSurface(window.id).format;
                if (!draws_now and !self.isDue(&window.ui, window.id, &window.builder, window.drawn, format)) continue;
                window.drawn = .{ .params = window.builder.params, .format = format };
                self.frameWindow(&window.ui, &window.builder, window.id, &window.recovery, &window.stream_frame);
            }
            while (self.closeOneClosingWindow()) {}
            const next = self.earliestNextFrame() orelse return null;
            return if (held_back) .immediately else next;
        }

        fn isDue(self: *Self, ui: *const Ui, window: zui.WindowId, builder: *const zui.RecordBuilder, drawn: ?Drawn, format: zui.OutputFormat) bool {
            if (!sources_report_pending) return true;
            const last = drawn orelse return true;
            const params = builder.params;
            if (builder.events().len != 0) return true;
            if (!std.meta.eql(params.viewport, last.params.viewport) or !std.meta.eql(params.scale, last.params.scale) or params.zoom != last.params.zoom) return true;
            if (format != last.format) return true;
            return switch (self.nextFrameOf(ui, window)) {
                .immediately, .next_display_frame => true,
                .at => |instant| !params.now.isBefore(instant),
                .on_event => false,
            };
        }

        /// The soonest any open window needs a frame; null when none is
        /// open, though a closed window whose detach the render thread has
        /// not answered may still be kept.
        fn earliestNextFrame(self: *Self) ?zui.NextFrame {
            var earliest: ?zui.NextFrame = null;
            for (self.windows) |slot| {
                const window = slot orelse continue;
                if (window.closing) continue;
                const next: zui.NextFrame = if (window.recovery.isRecovering())
                    .immediately
                else if (window.waiting_for_clock or (window.drawn != null and window.stream_frame.waits_for_display))
                    .next_display_frame
                else if (window.drawn == null)
                    .immediately
                else
                    self.nextFrameOf(&window.ui, window.id);
                earliest = if (earliest) |so_far| so_far.sooner(next) else next;
            }
            return earliest;
        }

        /// The platform took every window's surface away: the renderer
        /// detaches each, after the frames it holds for it, and turns
        /// declare nothing until `resumeSurfaces`.
        pub fn suspendSurfaces(self: *Self) void {
            if (self.surfaces_suspended) return;
            self.surfaces_suspended = true;
            if (!windowed) {
                if (!self.recovery.surface_detached) _ = self.detachSurface(self.host.zuiSurface(.main));
                return;
            }
            for (self.windows) |slot| if (slot) |window| {
                if (window.unanswered_detach == null and !window.recovery.surface_detached) _ = self.detachSurface(self.host.zuiSurface(window.id));
            };
        }

        /// Attaches each window's surface as the host now names it, and
        /// makes every window due. On an error the surfaces stay
        /// suspended, and those attached are detached again.
        pub fn resumeSurfaces(self: *Self) !void {
            if (!self.surfaces_suspended) return;
            if (!windowed) {
                try self.attachSurface(self.host.zuiSurface(.main));
                self.drawn = null;
                self.recovery.surface_detached = false;
            } else {
                for (self.windows, 0..) |slot, index| if (slot) |window| {
                    if (window.unanswered_detach != null) continue;
                    self.attachSurface(self.host.zuiSurface(window.id)) catch |err| {
                        for (self.windows[0..index]) |attached_slot| if (attached_slot) |attached| {
                            if (attached.unanswered_detach == null) _ = self.detachSurface(self.host.zuiSurface(attached.id));
                        };
                        return err;
                    };
                    window.drawn = null;
                    window.recovery.surface_detached = false;
                };
            }
            self.surfaces_suspended = false;
        }

        /// Begins, declares and ends one frame of `ui`, hands it to the host
        /// and the renderer, and runs the loader.
        fn frameWindow(self: *Self, ui: *Ui, builder: *zui.RecordBuilder, window: zui.WindowId, recovery: *Recovery, stream_frame: *StreamFrame) void {
            if (Ui.has_sources) {
                ui.beginFrame(&builder.recordWith(Ui.Deliveries), self.sourcesOf(window));
            } else {
                ui.beginFrame(&builder.record());
            }
            self.declaring = true;
            if (windowed) self.app.zuiDeclare(ui, window) else self.app.zuiDeclare(ui);
            self.declaring = false;
            const drawn = ui.endFrame();
            zui_profile.observe(Ui, &drawn.diagnostics);
            self.noticeDiagnostics(drawn.diagnostics);
            if (@hasDecl(App, "zuiObserve")) {
                if (windowed) self.app.zuiObserve(ui, window, drawn) else self.app.zuiObserve(ui, drawn);
            }
            if (bridges_semantics) self.noticeDroppedSemantics(self.host.zuiSemantics(window, drawn.semantics()));
            if (hands_over_chrome) self.host.zuiChromeRegions(window, drawn.chromeRegions());

            const surface = self.host.zuiSurface(window);
            if (declares_streams) stream_frame.* = .{ .shows_stream = self.noticeShownStreams(drawn) };
            if (self.render_thread_started) {
                self.host.zuiApply(window, drawn.requests());
                self.carryOutServiceCalls(window, drawn);
                const layers = self.layersChangedBy(window, drawn);
                self.pending.putOneUncancelable(self.io, .{ .frame = .{ .frame = drawn, .surface = surface, .ui = ui, .window = window, .recovery = recovery, .layers = layers } }) catch unreachable;
            } else {
                if (hands_over_layers) {
                    self.host.zuiApply(window, drawn.requests());
                    self.handOverLayers(&self.layersChangedBy(window, drawn));
                }
                _ = self.submit(window, surface, drawn, recovery);
                if (!hands_over_layers) self.host.zuiApply(window, drawn.requests());
                self.carryOutServiceCalls(window, drawn);
                ui.release(drawn);
            }

            if (@hasDecl(App, "zuiLoader")) {
                const io = zui_profile.Io(self.io);
                if (windowed) self.app.zuiLoader(ui, window, io) else self.app.zuiLoader(ui, io);
            }
        }

        fn carryOutServiceCalls(self: *Self, window: zui.WindowId, drawn: *const Ui.Frame) void {
            if (Ui.limits.max_service_calls == 0) return;
            for (drawn.requests().services) |recorded| {
                const sink = self.answerSink(window, recorded.answer_source);
                const refusal: ?zui.ServiceError = if (self.carryOut(window, recorded, sink)) |outcome| switch (outcome) {
                    .called => continue,
                    .no_service => null,
                } else |refused| refused;
                self.waker.wakeIf(sink.publish(&.{ .request = recorded.request, .window = window, .outcome = .{ .failed = .unavailable } }));
                if (self.noticed.service_calls_refused.contains(recorded.call)) continue;
                self.noticed.service_calls_refused.insert(recorded.call);
                self.notify(.{ .service_call_refused = .{ .call = recorded.call, .refusal = refusal } });
            }
        }

        fn carryOut(self: *Self, window: zui.WindowId, recorded: zui.RecordedServiceCall, sink: zui.ServiceSink) zui.ServiceError!enum { called, no_service } {
            const services = ServicesOf(Host);
            const host = &self.host;
            const request = recorded.request;
            switch (recorded.call) {
                .write_clipboard => |text| if (services.has_clipboard) try services.clipboard.write(host, text) else return .no_service,
                .read_clipboard => if (services.has_clipboard) try services.clipboard.read(host, request, sink) else return .no_service,
                .show_notification => |notification| if (services.has_notifications) try services.notifications.show(host, request, notification, sink) else return .no_service,
                .show_file_dialog => |dialog| if (services.has_file_dialogs) try services.file_dialogs.show(host, window, request, dialog, sink) else return .no_service,
                .open_url => |url| if (services.has_open_url) try services.open_url.open(host, url) else return .no_service,
                .show_popup_menu => |menu| if (services.has_menus) try services.menus.popup(host, window, request, menu.items, menu.position, sink) else return .no_service,
                .set_menu_bar => |items| if (services.has_menu_bar) try services.menus.setBar(host, window, request, items, sink) else return .no_service,
            }
            return .called;
        }

        fn answerSink(self: *Self, window: zui.WindowId, answer_source: ?u16) zui.ServiceSink {
            if (Ui.has_sources) if (answer_source) |source_index| {
                const sources = self.sourcesOf(window);
                inline for (@typeInfo(Ui.Sources).@"struct".fields, 0..) |field, index| {
                    if (comptime zui.takesServiceReplies(field.type)) {
                        if (index == source_index) return AnswersInTurn.sinkInto(&@field(sources, field.name));
                    }
                }
            };
            return dropped_answers;
        }

        fn nextFrameOf(self: *Self, ui: *const Ui, window: zui.WindowId) zui.NextFrame {
            return if (Ui.has_sources) ui.nextFrame(self.sourcesOf(window)) else ui.nextFrame();
        }

        fn sourcesOf(self: *Self, window: zui.WindowId) *Ui.Sources {
            if (windowed) return self.app.zuiSources(window);
            return if (@FieldType(App, "sources") == Ui.Sources) &self.app.sources else self.app.sources;
        }

        /// Tells of each stream of `drawn` shown another way than it was;
        /// false when it shows none.
        fn noticeShownStreams(self: *Self, drawn: *const Ui.Frame) bool {
            const any_made = for (self.known_streams) |known| {
                if (known != null) break true;
            } else false;
            if (!any_made) return false;
            var shows_any = false;
            for (drawn.commands()) |*command| {
                if (command.payload != .stream) continue;
                const stream = command.payload.stream;
                shows_any = true;
                if (stream.not_layer == .second_element) continue;
                const known = for (&self.known_streams) |*slot| {
                    if (slot.*) |*known| if (known.id == stream.id) break known;
                } else continue;
                const path: zui.StreamPath = if (stream.path == .texture) known.report.path else .layer;
                if (known.noticed) |noticed| if (noticed.path == path and noticed.not_layer == stream.not_layer) continue;
                known.noticed = .{ .path = path, .not_layer = stream.not_layer };
                self.notify(.{ .stream_path = .{ .stream = stream.id, .path = path, .not_layer = stream.not_layer, .reason = known.report.reason } });
            }
            return shows_any;
        }

        /// The layers the host placed or removed as it applied `drawn`.
        fn layersChangedBy(self: *Self, window: zui.WindowId, drawn: *const Ui.Frame) LayerChanges {
            var changed: LayerChanges = .{};
            if (!hands_over_layers) return changed;
            var layer_count: usize = 0;
            for (&self.handed_layers) |*slot| if (slot.*) |*handed| {
                if (handed.window != window) continue;
                const placed = self.host.zuiStreamSurface(window, handed.stream);
                if (placed) |surface| {
                    layer_count += 1;
                    if (std.meta.eql(surface, handed.surface)) continue;
                    handed.surface = surface;
                }
                changed.add(handed.stream, placed);
                if (placed == null) slot.* = null;
            };
            for (drawn.commands()) |*command| {
                if (command.payload != .stream) continue;
                const stream = command.payload.stream.id;
                if (layer_count == Ui.limits.max_streams) break;
                if (self.hasLayer(window, stream)) continue;
                const surface = self.host.zuiStreamSurface(window, stream) orelse continue;
                const free = for (&self.handed_layers) |*slot| {
                    if (slot.* == null) break slot;
                } else break;
                free.* = .{ .stream = stream, .window = window, .surface = surface };
                changed.add(stream, surface);
                layer_count += 1;
            }
            return changed;
        }

        fn hasLayer(self: *const Self, window: zui.WindowId, stream: zui.StreamId) bool {
            for (self.handed_layers) |slot| if (slot) |handed| {
                if (handed.window == window and handed.stream == stream) return true;
            };
            return false;
        }

        fn layersTakenFrom(self: *const Self, window: zui.WindowId) LayerChanges {
            var removed: LayerChanges = .{};
            for (self.handed_layers) |slot| if (slot) |handed| if (handed.window == window) removed.add(handed.stream, null);
            return removed;
        }

        fn forgetLayersOf(self: *Self, window: zui.WindowId) void {
            for (&self.handed_layers) |*slot| if (slot.*) |handed| if (handed.window == window) {
                slot.* = null;
            };
        }

        /// On the thread that submits.
        fn handOverLayers(self: *Self, layers: *const LayerChanges) void {
            if (!hands_over_layers) return;
            for (layers.changes[0..layers.count]) |change| self.renderer.zuiStreamSurface(change.stream, change.surface);
        }

        fn makeStream(context: *anyopaque, options: zui.StreamOptions) StreamsOfApp.MakeError!StreamsOfApp.Made {
            const self: *Self = @ptrCast(@alignCast(context));
            if (self.declaring) @panic("zui_app: a stream was made during zuiDeclare; declaration does no I/O, so make it from init, zuiLoader or zuiWindowClosed");
            var woken_options = options;
            woken_options.waker = self.streamWaker();
            const made = try self.makeOnSubmittingThread(woken_options);
            for (&self.known_streams) |*slot| if (slot.* == null) {
                slot.* = .{ .id = made.stream.handle.id, .report = made.report };
                break;
            };
            return made.stream;
        }

        fn makeOnSubmittingThread(self: *Self, options: zui.StreamOptions) StreamsOfApp.MakeError!MadeOnThread {
            if (!self.render_thread_started) return self.makeStreamHere(options);
            const change = self.queueStreamChange(.{ .request = .{ .make = options } }) orelse {
                self.noticeUnanswered(.make_stream);
                return error.RenderThreadUnanswered;
            };
            if (!self.renderThreadAnswered(&change.done) and change.answer.cmpxchgStrong(.asked, .given_up, .acq_rel, .acquire) == null) {
                self.noticeUnanswered(.make_stream);
                return error.RenderThreadUnanswered;
            }
            return change.made;
        }

        fn makeStreamHere(self: *Self, options: zui.StreamOptions) StreamsOfApp.MakeError!MadeOnThread {
            const handle = try self.renderer.zuiMakeStream(options);
            return .{
                .stream = .{
                    .handle = handle,
                    .producer = self.renderer.zuiStreamProducer(handle.id),
                    .device = if (StreamsOfApp.Device == void) {} else if (options.producer == .gpu) self.renderer.nativeDevice() else null,
                },
                .report = self.renderer.zuiStreamReport(handle.id),
            };
        }

        fn destroyStream(context: *anyopaque, stream: zui.StreamId) void {
            const self: *Self = @ptrCast(@alignCast(context));
            if (self.declaring) @panic("zui_app: a stream was destroyed during zuiDeclare; declaration does no I/O, so destroy it from zuiLoader, zuiWindowClosed or deinit");
            for (&self.known_streams) |*slot| if (slot.*) |known| if (known.id == stream) {
                slot.* = null;
            };
            if (!self.render_thread_started) return self.renderer.zuiDestroyStream(stream);
            const change = self.queueStreamChange(.{ .request = .{ .destroy = stream } });
            if (change == null or !self.renderThreadAnswered(&change.?.done)) self.noticeUnanswered(.destroy_stream);
        }

        /// Null, with nothing queued, when every change or the queue is
        /// still held by a render thread that did not answer.
        fn queueStreamChange(self: *Self, requested: StreamChange) ?*StreamChange {
            const slot = for (&self.stream_changes) |*slot| {
                if (slot.* == null or slot.*.?.done.isSet()) break slot;
            } else return null;
            slot.* = requested;
            const change = &slot.*.?;
            const queued = self.pending.putUncancelable(self.io, &.{.{ .stream = change }}, 0) catch 0;
            if (queued == 1) return change;
            slot.* = null;
            return null;
        }

        /// On the render thread.
        fn changeStream(self: *Self, change: *StreamChange) void {
            if (!makes_streams) unreachable;
            switch (change.request) {
                .destroy => |stream| self.renderer.zuiDestroyStream(stream),
                .make => |options| {
                    change.made = self.makeStreamHere(options);
                    const given_up = change.answer.cmpxchgStrong(.asked, .answered, .acq_rel, .acquire) != null;
                    if (given_up) if (change.made) |made| self.renderer.zuiDestroyStream(made.stream.handle.id) else |_| {};
                },
            }
            change.done.set(self.io);
        }

        fn openWindow(context: *anyopaque, options: zui.WindowOptions) anyerror!zui.WindowId {
            const self: *Self = @ptrCast(@alignCast(context));
            if (!host_opens_many_windows) unreachable;
            if (self.declaring) @panic("zui_app: a window was opened during zuiDeclare; declaration does no I/O, so open it from init, zuiLoader or zuiWindowClosed");
            const slot = for (&self.windows) |*slot| {
                if (slot.* == null) break slot;
            } else return error.TooManyWindows;
            if (options.title_bar == .custom and !Ui.features.chrome_regions) return error.CustomTitleBarWithoutChromeRegions;
            var window_options = options;
            window_options.output_formats = output_formats;
            window_options.semantics = window_semantics;
            const id = try self.host.zuiOpenWindow(window_options);
            errdefer self.host.zuiCloseWindow(id);
            const window = try self.makeWindow(id, 1);
            errdefer self.destroyWindow(window);
            try self.attachSurface(self.host.zuiSurface(id));
            slot.* = window;
            return id;
        }

        fn closeWindow(context: *anyopaque, id: zui.WindowId) void {
            const self: *Self = @ptrCast(@alignCast(context));
            for (self.windows) |slot| if (slot) |window| if (window.id == id) {
                window.closing = true;
            };
        }

        /// Closes one window marked closing, and false when there is none
        /// the renderer has let go of. The application's `zuiWindowClosed`
        /// may mark another.
        fn closeOneClosingWindow(self: *Self) bool {
            const slot = for (&self.windows) |*slot| {
                if (slot.*) |window| if (window.closing and self.letGoOfSurface(window)) break slot;
            } else return false;
            const window = slot.*.?;
            const id = window.id;
            slot.* = null;
            self.destroyWindow(window);
            if (host_opens_many_windows) self.host.zuiCloseWindow(id);
            if (@hasDecl(App, "zuiWindowClosed")) self.app.zuiWindowClosed(id);
            return true;
        }

        /// Whether the renderer has let go of `window`'s surface and of
        /// every frame queued for it, detaching the surface the first time
        /// it is asked. When the render thread does not answer in time, the
        /// window and its context are kept, since its frames may still be
        /// queued there, and a later turn looks again without waiting.
        fn letGoOfSurface(self: *Self, window: *Window) bool {
            if (window.unanswered_detach) |change| {
                if (!change.done.isSet()) return false;
                window.unanswered_detach = null;
                return true;
            }
            if (window.recovery.surface_detached) return true;
            switch (self.detachSurface(self.host.zuiSurface(window.id))) {
                .detached => return true,
                .unanswered => |change| window.unanswered_detach = change,
                .not_queued => {},
            }
            return false;
        }

        /// Fails with `error.RenderThreadUnanswered` when the render thread
        /// does not attach it within `Options.render_thread_answer_ns`; it
        /// may still attach it later.
        fn attachSurface(self: *Self, surface: zui.Surface) !void {
            if (!renderer_keeps_surfaces) return;
            if (!self.render_thread_started) return self.renderer.zuiAttachSurface(surface);
            const change = self.queueSurfaceChange(.attach, surface) orelse return error.RenderThreadUnanswered;
            if (!self.renderThreadAnswered(&change.done)) {
                self.noticeUnanswered(.attach);
                return error.RenderThreadUnanswered;
            }
            if (change.error_code != 0) return @errorFromInt(change.error_code);
        }

        const Detach = union(enum) {
            detached,
            /// The render thread did not answer within
            /// `Options.render_thread_answer_ns`; the change stays queued.
            unanswered: *SurfaceChange,
            /// The render thread still holds every change, or the queue.
            not_queued,
        };

        /// On the render thread, also waits until it has released every
        /// frame queued before.
        fn detachSurface(self: *Self, surface: zui.Surface) Detach {
            if (!self.render_thread_started) {
                self.handOverLayers(&self.layersTakenFrom(surface.window));
                self.forgetLayersOf(surface.window);
                if (renderer_keeps_surfaces) self.renderer.zuiDetachSurface(surface);
                return .detached;
            }
            const change = self.queueSurfaceChange(.detach, surface) orelse return .not_queued;
            if (self.renderThreadAnswered(&change.done)) return .detached;
            self.noticeUnanswered(.detach);
            return .{ .unanswered = change };
        }

        /// Null, with nothing queued, when every change or the queue is
        /// still held by a render thread that did not answer.
        fn queueSurfaceChange(self: *Self, comptime request: enum { attach, detach }, surface: zui.Surface) ?*SurfaceChange {
            const change = for (&self.surface_changes) |*change| {
                if (change.isFree()) break change;
            } else {
                self.noticeUnanswered(@field(RenderThreadRequest, @tagName(request)));
                return null;
            };
            change.* = .{ .surface = surface, .queued = true };
            if (request == .detach) change.layers = self.layersTakenFrom(surface.window);
            const pending = @unionInit(Pending, @tagName(request), change);
            const queued = self.pending.putUncancelable(self.io, &.{pending}, 0) catch 0;
            if (queued == 0) {
                change.queued = false;
                self.noticeUnanswered(@field(RenderThreadRequest, @tagName(request)));
                return null;
            }
            if (request == .detach) self.forgetLayersOf(surface.window);
            return change;
        }

        /// Waits for the render thread to set `answered`, for at most
        /// `Options.render_thread_answer_ns`.
        fn renderThreadAnswered(self: *Self, answered: *std.Io.Event) bool {
            const deadline = self.answerDeadline();
            while (!answered.isSet()) {
                if (!self.waitForRenderThread(answered, deadline)) return answered.isSet();
            }
            return true;
        }

        /// Waits for the render thread to release a frame of `ui`, for at
        /// most `Options.render_thread_answer_ns`. Resetting the event
        /// before looking closes the race with a release that lands between
        /// the look and the wait.
        fn renderThreadReleasedFrame(self: *Self, ui: *const Ui) bool {
            const deadline = self.answerDeadline();
            while (true) {
                self.render_thread_released_frame.reset();
                if (ui.hasFreeFrame()) return true;
                if (!self.waitForRenderThread(&self.render_thread_released_frame, deadline)) return ui.hasFreeFrame();
            }
        }

        fn answerDeadline(self: *Self) std.Io.Clock.Timestamp {
            return .fromNow(self.io, .{ .raw = .fromNanoseconds(self.render_thread_answer_ns), .clock = .awake });
        }

        /// False once `deadline` has passed without `event` being set.
        fn waitForRenderThread(self: *Self, event: *std.Io.Event, deadline: std.Io.Clock.Timestamp) bool {
            const cancel_protection = self.io.swapCancelProtection(.blocked);
            defer _ = self.io.swapCancelProtection(cancel_protection);
            event.waitTimeout(self.io, .{ .deadline = deadline }) catch |err| switch (err) {
                error.Canceled => unreachable,
                error.Timeout => return std.Io.Clock.Timestamp.now(self.io, .awake).compare(.lt, deadline),
            };
            return true;
        }

        fn noticeUnanswered(self: *Self, request: RenderThreadRequest) void {
            if (self.noticed.render_thread_unanswered) return;
            self.noticed.render_thread_unanswered = true;
            self.notify(.{ .render_thread_unanswered = request });
        }

        /// Submits what is left on the render thread, then frees everything
        /// `start` made, the application first, so it can join its work
        /// before its sources go, and closes the host's window.
        ///
        /// When the render thread does not finish within
        /// `Options.render_thread_answer_ns`, as when its renderer hangs in
        /// a driver, `stop` reports `.render_thread_unanswered` and returns
        /// having freed nothing and closed nothing: the thread is left
        /// running rather than joined, since freeing what it uses under it
        /// would corrupt memory. The session must then stay where it is,
        /// not freed or reused, and a later `stop` tries again. `run`
        /// leaves such a session allocated for the rest of the process.
        pub fn stop(self: *Self) void {
            _ = self.stopIfRenderThreadFinishes();
        }

        /// `stop`, and whether it finished.
        fn stopIfRenderThreadFinishes(self: *Self) bool {
            if (!self.stopKeepingHost()) return false;
            if (loop != .pushed) self.host.deinit();
            return true;
        }

        fn stopKeepingHost(self: *Self) bool {
            if (self.render_thread_started) {
                self.pending.close(self.io);
                if (!self.renderThreadAnswered(&self.render_thread_finished)) {
                    self.noticeUnanswered(.stop);
                    return false;
                }
                self.render_task.await(self.io) catch {};
                self.render_thread_started = false;
            }
            if (@hasDecl(App, "deinit")) self.app.deinit();
            self.freeWindows();
            if (@hasDecl(Renderer, "deinit")) self.renderer.deinit();
            if (Text != void and @hasDecl(Text, "deinit")) self.text.deinit();
            if (zui_profile.enabled and self.profiling) zui_profile.deinit();
            return true;
        }

        fn submitPending(self: *Self) void {
            self.render_thread_recorded.recordCurrent();
            defer self.render_thread_finished.set(self.io);
            while (self.pending.getOneUncancelable(self.io)) |pending| {
                switch (pending) {
                    .frame => |queued| {
                        self.handOverLayers(&queued.layers);
                        if (self.submit(queued.window, queued.surface, queued.frame, queued.recovery) == .failed) self.waker.wake();
                        queued.ui.release(queued.frame);
                        self.render_thread_released_frame.set(self.io);
                    },
                    .attach => |change| {
                        if (renderer_keeps_surfaces) self.renderer.zuiAttachSurface(change.surface) catch |err| {
                            change.error_code = @intFromError(err);
                        };
                        change.done.set(self.io);
                    },
                    .stream => |change| self.changeStream(change),
                    .detach => |change| {
                        self.handOverLayers(&change.layers);
                        if (renderer_keeps_surfaces) self.renderer.zuiDetachSurface(change.surface);
                        change.done.set(self.io);
                    },
                }
            } else |_| {}
        }

        const Submitted = enum { drawn, failed, skipped };

        /// On the thread that submits: tells a host that keeps a frame
        /// clock of the frame, just before the renderer presents it, and
        /// records a failure for the UI thread. A window recovering from a
        /// failed frame has its frames skipped.
        fn submit(self: *Self, window: zui.WindowId, surface: zui.Surface, drawn: *const Ui.Frame, recovery: *Recovery) Submitted {
            if (recovery.failed_frame_error.load(.acquire) != 0) return .skipped;
            if (host_keeps_frame_clock) self.host.zuiPresenting(window, .{ .frame = drawn.number, .pixel_size = surface.pixel_size });
            self.renderer.zuiSubmit(surface, drawn) catch |err| {
                recovery.failed_frame_error.store(@intFromError(err), .release);
                return .failed;
            };
            if (recovery.failed_in_a_row.load(.monotonic) != 0) recovery.failed_in_a_row.store(0, .monotonic);
            return .drawn;
        }

        fn noticeDroppedSemantics(self: *Self, dropped: zui.SemanticsDropped) void {
            if (self.noticed.semantics_dropped or !dropped.any()) return;
            self.noticed.semantics_dropped = true;
            self.notify(.{ .semantics_dropped = dropped });
        }

        fn noticeDroppedInput(self: *Self, builder: *const zui.RecordBuilder) void {
            if (self.noticed.input_dropped) return;
            if (builder.dropped_events == 0 and builder.dropped_text_bytes == 0) return;
            self.noticed.input_dropped = true;
            self.notify(.{ .input_dropped = .{ .events = builder.dropped_events, .text_bytes = builder.dropped_text_bytes } });
        }

        fn noticeDiagnostics(self: *Self, diagnostics: zui.Diagnostics) void {
            var newly_exceeded = diagnostics.exceeded.differenceWith(self.noticed.limits).iterator();
            while (newly_exceeded.next()) |limit| {
                self.noticed.limits.insert(limit);
                self.notify(.{ .limit_exceeded = .{ .limit = limit, .allowed = allowed(limit), .needed = diagnostics.needed.get(limit), .first_dropped_id = diagnostics.first_dropped_id } });
            }
            if (diagnostics.refused_publishes != 0 and !self.noticed.publishes_refused) {
                self.noticed.publishes_refused = true;
                self.notify(.{ .publishes_refused = .{ .source = std.mem.span(diagnostics.first_refusing_source), .count = diagnostics.refused_publishes } });
            }
            if (diagnostics.duplicate_ids != 0 and !self.noticed.duplicate_ids) {
                self.noticed.duplicate_ids = true;
                self.notify(.{ .duplicate_ids = diagnostics.duplicate_ids });
            }
            if (diagnostics.unbalanced and !self.noticed.unbalanced_tree) {
                self.noticed.unbalanced_tree = true;
                self.notify(.unbalanced_tree);
            }
        }

        fn allowed(limit: zui.Limit) u32 {
            return switch (limit) {
                inline else => |field| @intCast(@field(Ui.limits, @tagName(field))),
            };
        }
    };
}

/// The application's `zuiDeclare` takes a `zui.WindowId`, so it declares
/// each of many windows.
fn declaresWindows(comptime App: type) bool {
    if (!@hasDecl(App, "zuiDeclare")) return false;
    const info = @typeInfo(@TypeOf(App.zuiDeclare));
    return info == .@"fn" and info.@"fn".params.len == 3 and info.@"fn".params[2].type == zui.WindowId;
}

fn hostOpensManyWindows(comptime Host: type) bool {
    return @hasDecl(Host, "zui_capabilities") and Host.zui_capabilities.windows == .many;
}

fn UiOf(comptime App: type) type {
    return @typeInfo(@typeInfo(@TypeOf(App.zuiDeclare)).@"fn".params[1].type.?).pointer.child;
}

fn SeparateText(comptime App: type) type {
    return if (@hasDecl(App, "Text") and App.Text != App.Renderer) App.Text else void;
}

fn rendererInitTakesText(comptime App: type) bool {
    if (SeparateText(App) == void or !@hasDecl(App.Renderer, "init")) return false;
    const init = @typeInfo(@TypeOf(App.Renderer.init));
    return init == .@"fn" and init.@"fn".params.len == 3;
}

/// Leaves the fields without a default undefined, for `init` to set.
fn setFieldDefaults(comptime T: type, value: *T) void {
    inline for (@typeInfo(T).@"struct".fields) |field| {
        if (field.is_comptime) continue;
        if (field.default_value_ptr) |pointer| {
            const default: *const field.type = @ptrCast(@alignCast(pointer));
            @field(value, field.name) = default.*;
        }
    }
}

/// `zui_app`'s part of the composition root: what `Session(App)` needs of
/// `App`, its host and its renderer, each mistake a compile error.
pub fn checkApp(comptime App: type) void {
    const name = @typeName(App);
    if (@typeInfo(App) != .@"struct") @compileError("zui_app: an application must be a struct type, got " ++ name);
    for (@typeInfo(App).@"struct".decls) |declaration| {
        if (!std.mem.startsWith(u8, declaration.name, "zui")) continue;
        const known = for ([_][]const u8{ "zuiDeclare", "zuiLoader", "zuiObserve", "zuiRecord", "zuiSources", "zuiWindowClosed" }) |known_name| {
            if (std.mem.eql(u8, declaration.name, known_name)) break true;
        } else false;
        if (!known) {
            @compileError("zui_app: " ++ name ++ " declares unknown `" ++ declaration.name ++ "`");
        }
    }
    if (!@hasDecl(App, "Host")) @compileError("zui_app: " ++ name ++ " must declare `pub const Host`, the host it runs on");
    if (!@hasDecl(App, "Renderer")) @compileError("zui_app: " ++ name ++ " must declare `pub const Renderer`, the renderer that draws it");
    if (!@hasDecl(App, "zuiDeclare")) @compileError("zui_app: " ++ name ++ " does not implement zui_app's application: missing `zuiDeclare`");
    zui.checkHostAndRenderer(App.Host, App.Renderer);

    const expected_declare = "fn (*" ++ name ++ ", *Ui) void, or fn (*" ++ name ++ ", *Ui, zui.WindowId) void for many windows, where Ui is a zui.Context";
    const Declare = @TypeOf(App.zuiDeclare);
    const declares_a_frame = switch (@typeInfo(Declare)) {
        .@"fn" => |function| (function.params.len == 2 or (function.params.len == 3 and function.params[2].type == zui.WindowId)) and
            function.return_type == void and function.params[0].type == *App and function.params[1].type != null and isContextPointer(function.params[1].type.?),
        else => false,
    };
    // Not "found ...": a Context's type name spells out its whole Config.
    if (!declares_a_frame) @compileError("zui_app: " ++ name ++ ".zuiDeclare must be " ++ expected_declare);
    const Ui = UiOf(App);
    const windowed = declaresWindows(App);
    const window_parameter = if (windowed) ", zui.WindowId" else "";
    const because_windowed = if (windowed) ", since its zuiDeclare takes a zui.WindowId" else "";
    const Loader = if (windowed) fn (*App, *const Ui, zui.WindowId, std.Io) void else fn (*App, *const Ui, std.Io) void;
    if (@hasDecl(App, "zuiLoader") and @TypeOf(App.zuiLoader) != Loader) {
        @compileError("zui_app: " ++ name ++ ".zuiLoader must be fn (*" ++ name ++ ", *const Ui" ++ window_parameter ++ ", std.Io) void" ++ because_windowed ++ ", found " ++ @typeName(@TypeOf(App.zuiLoader)));
    }
    const Observe = if (windowed) fn (*App, *const Ui, zui.WindowId, *const Ui.Frame) void else fn (*App, *const Ui, *const Ui.Frame) void;
    if (@hasDecl(App, "zuiObserve") and @TypeOf(App.zuiObserve) != Observe) {
        @compileError("zui_app: " ++ name ++ ".zuiObserve must be fn (*" ++ name ++ ", *const Ui" ++ window_parameter ++ ", *const Ui.Frame) void" ++ because_windowed);
    }
    const Record = if (windowed) fn (*App, zui.WindowId, *zui.RecordBuilder) void else fn (*App, *zui.RecordBuilder) void;
    if (@hasDecl(App, "zuiRecord") and @TypeOf(App.zuiRecord) != Record) {
        @compileError("zui_app: " ++ name ++ ".zuiRecord must be fn (*" ++ name ++ window_parameter ++ ", *zui.RecordBuilder) void" ++ because_windowed ++ ", found " ++ @typeName(@TypeOf(App.zuiRecord)));
    }
    for ([_][]const u8{ "zuiSources", "zuiWindowClosed" }) |window_hook| {
        if (!windowed and @hasDecl(App, window_hook)) {
            @compileError("zui_app: " ++ name ++ " declares `" ++ window_hook ++ "`, but its zuiDeclare takes no zui.WindowId, so it has one window");
        }
    }
    if (@hasDecl(App, "zuiWindowClosed") and @TypeOf(App.zuiWindowClosed) != fn (*App, zui.WindowId) void) {
        @compileError("zui_app: " ++ name ++ ".zuiWindowClosed must be fn (*" ++ name ++ ", zui.WindowId) void, found " ++ @typeName(@TypeOf(App.zuiWindowClosed)));
    }
    if (@hasDecl(App, "Text")) {
        if (Ui.Text != App.Text) @compileError("zui_app: " ++ name ++ ".Text is " ++ @typeName(App.Text) ++ ", but its Ui measures text with " ++ @typeName(Ui.Text));
    } else if (Ui.Text != void and Ui.Text != App.Renderer) {
        @compileError("zui_app: " ++ name ++ "'s Ui measures text with " ++ @typeName(Ui.Text) ++ ", which zui_app makes only when " ++ name ++ " declares `pub const Text = " ++ @typeName(Ui.Text) ++ "`");
    }
    const Text = SeparateText(App);
    if (Text != void) {
        const text_name = @typeName(Text);
        if (@hasDecl(Text, "init")) {
            expectFunction(Text, "init", fn (*Text) anyerror!void, "fn (*" ++ text_name ++ ") !void");
        } else for (@typeInfo(Text).@"struct".fields) |field| {
            if (field.default_value_ptr == null) @compileError("zui_app: " ++ text_name ++ " has no `init`, so every field needs a default; `" ++ field.name ++ "` has none");
        }
        if (@hasDecl(Text, "deinit")) expectFunction(Text, "deinit", fn (*Text) void, "fn (*" ++ text_name ++ ") void");
    }
    if (windowed and Ui.has_sources) {
        const expected_sources = "fn (*" ++ name ++ ", zui.WindowId) *" ++ @typeName(Ui.Sources);
        if (!@hasDecl(App, "zuiSources")) {
            @compileError("zui_app: " ++ name ++ " declares each window's UI, so it needs `pub fn zuiSources(app: *" ++ name ++ ", window: zui.WindowId) *" ++ @typeName(Ui.Sources) ++ "`, the sources of each window's context");
        }
        if (@TypeOf(App.zuiSources) != fn (*App, zui.WindowId) *Ui.Sources) {
            @compileError("zui_app: " ++ name ++ ".zuiSources must be " ++ expected_sources ++ ", found " ++ @typeName(@TypeOf(App.zuiSources)));
        }
    }
    const holds_sources = @hasField(App, "sources") and (@FieldType(App, "sources") == Ui.Sources or @FieldType(App, "sources") == *Ui.Sources);
    if (!windowed and Ui.has_sources and !holds_sources) {
        @compileError("zui_app: " ++ name ++ " needs a field `sources: " ++ @typeName(Ui.Sources) ++ "`, the Config's Sources or a pointer to them, for zui_app to swap");
    }
    if (@hasDecl(App, "init")) {
        expectFunction(App, "init", fn (*App, Start(App)) anyerror!void, "fn (*" ++ name ++ ", zui_app.Start(" ++ name ++ ")) !void");
    } else for (@typeInfo(App).@"struct".fields) |field| {
        if (field.default_value_ptr == null) @compileError("zui_app: " ++ name ++ " has no `init`, so every field needs a default; `" ++ field.name ++ "` has none");
    }
    if (@hasDecl(App, "deinit")) expectFunction(App, "deinit", fn (*App) void, "fn (*" ++ name ++ ") void");

    const host_name = @typeName(App.Host);
    if (loopOf(App.Host) == .pushed) {
        for ([_][]const u8{ "init", "deinit" }) |declaration| {
            if (@hasDecl(App.Host, declaration)) @compileError("zui_app: " ++ host_name ++ " declares `zuiRun`, which opens and closes its window, so it declares no `" ++ declaration ++ "`");
        }
    } else {
        if (!@hasDecl(App.Host, "init")) @compileError("zui_app: " ++ host_name ++ " must declare `pub fn init(self: *" ++ host_name ++ ", io: std.Io, window: zui.WindowOptions) !void`, which opens its window");
        expectFunction(App.Host, "init", fn (*App.Host, std.Io, zui.WindowOptions) anyerror!void, "fn (*" ++ host_name ++ ", std.Io, zui.WindowOptions) !void");
        if (!@hasDecl(App.Host, "deinit")) @compileError("zui_app: " ++ host_name ++ " must declare `pub fn deinit(self: *" ++ host_name ++ ") void`, which closes its window");
        expectFunction(App.Host, "deinit", fn (*App.Host) void, "fn (*" ++ host_name ++ ") void");
    }

    const renderer_name = @typeName(App.Renderer);
    if (rendererInitTakesText(App)) {
        const expected_name = "fn (*" ++ renderer_name ++ ", zui.RendererSetup, *const " ++ @typeName(Text) ++ ") !void";
        const parameters = @typeInfo(@TypeOf(App.Renderer.init)).@"fn".params;
        if (parameters[2].type == null) {
            if (parameters[0].type != *App.Renderer or parameters[1].type != zui.RendererSetup) @compileError("zui_app: " ++ renderer_name ++ ".init must be " ++ expected_name ++ ", or take its text as `anytype`");
        } else if (parameters[2].type == *Text) {
            expectFunction(App.Renderer, "init", fn (*App.Renderer, zui.RendererSetup, *Text) anyerror!void, expected_name);
        } else {
            expectFunction(App.Renderer, "init", fn (*App.Renderer, zui.RendererSetup, *const Text) anyerror!void, expected_name);
        }
    } else if (@hasDecl(App.Renderer, "init")) {
        expectFunction(App.Renderer, "init", fn (*App.Renderer, zui.RendererSetup) anyerror!void, "fn (*" ++ renderer_name ++ ", zui.RendererSetup) !void");
    } else for (@typeInfo(App.Renderer).@"struct".fields) |field| {
        if (field.default_value_ptr == null) @compileError("zui_app: " ++ renderer_name ++ " has no `init`, so every field needs a default; `" ++ field.name ++ "` has none");
    }
    if (@hasDecl(App.Renderer, "deinit")) expectFunction(App.Renderer, "deinit", fn (*App.Renderer) void, "fn (*" ++ renderer_name ++ ") void");
}

fn isContextPointer(comptime Pointer: type) bool {
    const info = @typeInfo(Pointer);
    if (info != .pointer or info.pointer.size != .one or info.pointer.is_const) return false;
    const Child = info.pointer.child;
    return @typeInfo(Child) == .@"struct" and @hasDecl(Child, "beginFrame") and @hasDecl(Child, "endFrame") and @hasDecl(Child, "FrameRecord");
}

/// `Expected`'s error set, if any, is `anyerror`: any error set matches.
fn expectFunction(comptime Implementer: type, comptime declaration: []const u8, comptime Expected: type, comptime expected_name: []const u8) void {
    const Found = @TypeOf(@field(Implementer, declaration));
    const found = @typeInfo(Found);
    const expected = @typeInfo(Expected).@"fn";
    const matches = found == .@"fn" and found.@"fn".params.len == expected.params.len and blk: {
        for (found.@"fn".params, expected.params) |found_parameter, expected_parameter| {
            if (found_parameter.type != expected_parameter.type) break :blk false;
        }
        const Returned = found.@"fn".return_type orelse break :blk false;
        if (expected.return_type.? == void) break :blk Returned == void;
        break :blk @typeInfo(Returned) == .error_union and @typeInfo(Returned).error_union.payload == void;
    };
    if (!matches) @compileError("zui_app: " ++ @typeName(Implementer) ++ "." ++ declaration ++ " must be " ++ expected_name ++ ", found " ++ @typeName(Found));
}

test {
    _ = @import("tests.zig");
}
