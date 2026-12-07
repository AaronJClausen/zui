const std = @import("std");
const zui = @import("zui");
const linux = std.os.linux;
const wayland = @import("wayland.zig");
const xkb = @import("xkb.zig");
const keys = @import("keys.zig");
const dbus = @import("dbus.zig");
const desktop_bus = @import("desktop_bus.zig");
const data_device = @import("data_device.zig");
const text_input = @import("text_input.zig");
const file_watch = @import("file_watch.zig");
const services = @import("services.zig");
const chrome = @import("chrome.zig");
const cursor_images = @import("cursor.zig");
const shm = @import("shm.zig");
const TitleBar = @import("title_bar.zig").TitleBar;
const material = @import("material.zig");
const session_module = @import("session.zig");
const Session = session_module.Session;
const DesktopSettings = session_module.DesktopSettings;
const ReportedEnvironment = session_module.ReportedEnvironment;
const Inbox = @import("../shared/inbox.zig").Inbox;
const key_translation = @import("keyboard.zig");

const Proxy = wayland.Proxy;

/// zui's host contract on Wayland windows, through libwayland-client and
/// xdg-shell, on the thread that polls them: a Wayland client has no modal
/// loop to escape, so events are read and dispatched in `zuiPoll` and
/// `zuiWait`.
///
/// It reports the scale the compositor prefers, fractional where it
/// offers fractional scales and viewports, the pointer, the wheel, keys
/// through the compositor's keymap with their modifiers, evdev codes and
/// repeats, typed text, focus, files dropped and the close button; the
/// environment the desktop reports over D-Bus (theme, contrast, reduced
/// motion, power); and SIGINT, SIGTERM and SIGHUP as terminate requests
/// and the system sleeping and waking as lifecycle events. It sets the
/// cursor, through cursor shapes where the compositor offers them and as
/// built-in images otherwise, enables an input
/// method's text at the caret of a frame's text-input request where it
/// offers text input, reads and writes the clipboard, watches
/// directories, offers notifications, file dialogs and opening URLs over
/// the session bus, and waits for `nextFrame` on the
/// display, the desktop's buses, its transfers and watches, a wake and a
/// deadline.
///
/// Each window keeps a frame clock. `zuiPresenting` asks the compositor
/// for a frame callback and, through `wp_presentation`, a feedback, both
/// carried by the commit of the frame that follows; the feedback reports
/// the frame shown and the display's refresh, from which the next refresh
/// is predicted. Once a window has had a frame answered, a frame that is
/// due waits for the answer to the callback its last frame carried: frames
/// come at the display's rate, and a window the compositor hides draws only
/// on input, without the renderer's swap ever having to wait. A window left
/// unanswered for longer than an answer takes, as a hidden one is, stops
/// holding the frames of the others, and one never answered, as a surface
/// without a role, holds none. A configure appends `.redraw` to the
/// window's next record.
///
/// `init` opens `.main`, and `zuiOpenWindow` up to `max_windows - 1` more,
/// each a surface with its own events, scale, requests and chrome. The
/// pointer's and the keyboard's events reach the window whose surface
/// they entered. The seat, the clipboard, the watches and the services
/// belong to the host, so they work whichever windows are open, and a
/// terminate request, the system sleeping and the desktop's settings
/// reach every window.
///
/// A window opened with `title_bar = .custom` asks the compositor, through
/// xdg-decoration where it is offered, to leave the decorations to the
/// window. Presses on the frame's chrome regions go to the compositor: the
/// title bar moves the window, maximizes it on a double click and opens
/// the window menu on a secondary click, and the edges resize it. The host
/// works the caption buttons itself, and reports `custom_title_bar` and
/// `window_maximized`. A compositor that insists on drawing its own title
/// bar gets it, and `custom_title_bar` is then false.
///
/// A window with the native title bar gets the compositor's decorations
/// through xdg-decoration. Where the compositor offers none, or answers that
/// the window decorates itself, the host draws a title bar of its own above
/// the window, a `TitleBar`, which moves, maximizes, minimizes, resizes and
/// closes it.
///
/// A protocol error, or the compositor's connection ending, delivers a
/// terminate request to every window, and the poll after it reports each
/// closed; `displayError` says why.
///
/// A window opened with a `material` other than `.none` gets a surface
/// that holds alpha and a blur behind the whole of it, through
/// `ext_background_effect_v1`, or KWin's `org_kde_kwin_blur` where only
/// that is offered, and reports `system_material` true unless reduced
/// transparency is on. Where the compositor blurs through neither, the
/// window stays opaque and reports it false.
///
/// `deinit` closes every window; the host must not move after `init`,
/// since the compositor's listeners and the signal handler hold pointers
/// into it. A window opened with `visible = false` is a surface without a
/// role, which the compositor never shows.
///
/// ```zig
/// const App = struct {
///     pub const Host = zui_host.Host;
///     pub const Renderer = zui_gpu_renderer.Default;
///     // ...
/// };
/// ```
pub const WaylandHost = struct {
    const Host = WaylandHost;
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.wayland);
    pub const zui_capabilities: zui.HostCapabilities = .{ .windows = .many, .system_material = true, .custom_title_bar = true };

    /// The windows open at once, `.main` among them.
    pub const max_windows = 4;

    /// The clipboard's selection, as text. `write` offers it as UTF-8 to
    /// any reader, up to `data_device.DataDevice.clipboard_text_capacity`
    /// bytes. `read` answers from the host's wait once the selection's
    /// owner has written it, with up to that many bytes, `""` when the
    /// clipboard holds no text, or `.failed` when its owner takes longer
    /// than `data_device.DataDevice.transfer_timeout_ns`. While no other
    /// selection has been named since the last `write`, it answers that
    /// text at once.
    pub const zuiClipboard = struct {
        pub fn write(host: *Host, text: []const u8) zui.ServiceError!void {
            try host.data_device.writeSelection(host.globals.data_device_manager, text, host.latest_input_serial);
            _ = wayland.wl_display_flush(host.display);
        }

        pub fn read(host: *Host, request: zui.ServiceRequest, sink: zui.ServiceSink) zui.ServiceError!void {
            try host.data_device.readSelection(request, sink, host.zuiWaker());
            _ = wayland.wl_display_flush(host.display);
        }
    };

    /// Watches up to `file_watch.Watches.capacity` directories, each with
    /// its subdirectories, until `deinit`, publishing from the host's wait.
    pub const zuiFileWatch = struct {
        pub fn watch(host: *Host, directory: []const u8, sink: zui.FileChangeSink) zui.FileWatchError!void {
            return host.session.file_watches.start(directory, sink, host.zuiWaker());
        }
    };

    /// Hands a URL to the XDG desktop portal's `OpenURI`, which opens it
    /// with the handler for its scheme, refusing paths and `file:` URLs and
    /// ones longer than `services.Services.url_capacity` bytes.
    pub const zuiOpenUrl = struct {
        pub fn open(host: *Host, url: []const u8) zui.ServiceError!void {
            return host.session.services.openUrl(host.io, url);
        }
    };

    /// A notification from the desktop's notification daemon, through
    /// `org.freedesktop.Notifications`: its title cut at a character to
    /// `services.Services.notification_title_capacity` bytes and its body
    /// to `notification_body_capacity`. It answers `.notification_activated`
    /// when clicked, `.notification_dismissed` when it expires, is closed,
    /// or the next one replaces it, and `.failed = .unavailable` when no
    /// daemon answers; one still showing at `deinit` is closed and not
    /// answered. Until the daemon has taken one, the next is
    /// `error.Busy`.
    pub const zuiNotifications = struct {
        pub fn show(host: *Host, request: zui.ServiceRequest, notification: zui.Notification, sink: zui.ServiceSink) zui.ServiceError!void {
            return host.session.services.showNotification(host.io, request, notification, sink);
        }
    };

    /// The XDG desktop portal's `FileChooser` dialogs, `OpenFile` and
    /// `SaveFile`, one at a time. They answer `.files_chosen` with
    /// file-system paths, up to `services.Services.chosen_paths_capacity`
    /// bytes of them, `.canceled`, or `.failed = .unavailable` when no
    /// portal answers, naming the window. One still open at `deinit` is
    /// closed and not answered; a window that is not open is
    /// `error.Unavailable`.
    pub const zuiFileDialogs = struct {
        pub fn show(host: *Host, window: zui.WindowId, request: zui.ServiceRequest, dialog: zui.FileDialog, sink: zui.ServiceSink) zui.ServiceError!void {
            const target = host.windowById(window) orelse return error.Unavailable;
            if (target.closed) return error.Unavailable;
            return host.session.services.showFileDialog(host.io, request, window, dialog, sink);
        }
    };

    /// Layout units scrolled per notch of the mouse wheel at a zoom of 1; at
    /// any zoom a notch scrolls the same distance on screen.
    pub const wheel_step = 40;

    io: std.Io,
    /// Physical pixels per layout unit in place of the buffer scale, for
    /// tests that must not depend on the monitor.
    forced_scale: ?f32 = null,
    /// The buses the environment is read from in place of the session's
    /// and the system's, for tests that must not depend on the desktop.
    bus_addresses: ?desktop_bus.Addresses = null,
    /// Answers services as a test says instead of handing them to the
    /// bus, so nothing shows or opens.
    service_fake: ?*services.ServiceFake = null,
    /// Behaves as under a compositor that blurs behind no window, so the
    /// fallback can be seen where one does.
    system_material_unavailable: bool = false,
    /// What the compositor offers to blur through, in place of what it
    /// advertises, for tests that must not depend on the compositor: the
    /// blur managers are then not bound, and nothing is sent.
    forced_blur_offers: ?material.BlurOffers = null,
    /// Globals left unbound as if the compositor did not offer them, so the
    /// fallbacks can be seen where it does; `ZUI_HOST_WAYLAND_IGNORE` adds
    /// to them.
    ignored_globals: IgnoredGlobals = .{},

    display: *wayland.Display,
    /// The errno `wl_display_get_error` gave once the connection failed or
    /// the compositor ended it for a protocol error; null while it holds.
    display_error: ?i32,
    registry: *Proxy,
    globals: Globals,
    /// `wp_presentation` reports times on `CLOCK_MONOTONIC`, the clock
    /// `now` reads; on another, a frame shown takes the instant its report
    /// arrives.
    presentation_clock_is_monotonic: bool = false,
    blur_offers: material.BlurOffers,
    pointer: ?*Proxy,
    keyboard: ?*Proxy,
    cursor_shape_device: ?*Proxy,
    /// Null where the compositor offers cursor shapes, or no shared memory.
    image_cursor: ?cursor_images.ImageCursor,
    /// Null where the compositor offers no shared memory or subsurfaces.
    title_bar_memory: ?TitleBarMemory,
    xkb_context: *xkb.Context,
    keymap: ?*xkb.Keymap,
    key_state: ?*xkb.State,
    /// The locale's compose sequences, which typed text goes through.
    compose: key_translation.Compose,

    windows: [max_windows]Window,
    /// The id the next window opens with; ids are never given twice.
    next_window_id: u32,
    /// The window whose surface the pointer entered, until it leaves.
    pointer_window: ?*Window,
    /// The window whose surface has the keyboard's focus.
    keyboard_window: ?*Window,
    /// The window whose surface has the seat's text-input focus.
    text_input_window: ?*Window,
    /// The window the last drag entered, which its drop's files reach.
    drag_window: ?*Window,

    /// The pointer is over `pointer_window`'s host-drawn title bar, not its
    /// surface.
    pointer_on_title_bar: bool,
    /// In the surface coordinates of `pointer_window`, or of its title bar.
    pointer_position: [2]f32,
    pointer_enter_serial: ?u32,
    /// The serial of the last key, button or focus, which setting the
    /// clipboard's selection names.
    latest_input_serial: u32,
    /// In the surface coordinates of `drag_window`.
    drag_position: [2]f32,
    wheel_notches: [2]?i32,
    modifiers: zui.Modifiers,
    key_repeat: KeyRepeat,

    data_device: data_device.DataDevice,
    text_input: text_input.TextInput,
    session: Session,

    const app_id = "zui";
    const TitleBarMemory = TitleBar.Memory(max_windows);

    /// The value of this variable, a list such as
    /// `xdg-decoration,cursor-shape`, names globals to leave unbound.
    pub const ignore_variable = "ZUI_HOST_WAYLAND_IGNORE";

    pub const IgnoredGlobals = struct {
        /// `zxdg_decoration_manager_v1`: a native title bar is then the host's.
        decoration_manager: bool = false,
        /// `wp_cursor_shape_manager_v1`: the cursor is then a built-in image.
        cursor_shape_manager: bool = false,

        /// Those `value`, the variable's, names, added to these.
        pub fn with(self: IgnoredGlobals, value: ?[]const u8) IgnoredGlobals {
            const names = value orelse return self;
            var ignored = self;
            var each = std.mem.tokenizeAny(u8, names, ", ");
            while (each.next()) |name| {
                if (std.mem.eql(u8, name, "xdg-decoration")) ignored.decoration_manager = true;
                if (std.mem.eql(u8, name, "cursor-shape")) ignored.cursor_shape_manager = true;
            }
            return ignored;
        }
    };
    /// A frame late by more repeats than this gets this many, not a burst.
    const most_repeats_at_once = 4;
    /// Keys per second; a compositor asking for more gets this many.
    const fastest_repeat_rate = 1000;

    const KeyRepeat = struct {
        /// Keys per second; 0 turns repeating off. Until the compositor
        /// says otherwise, which before wl_keyboard version 4 it never
        /// does, X's usual rate and delay.
        rate: u32 = 25,
        delay_ns: u64 = 600 * std.time.ns_per_ms,
        held: ?HeldKey = null,

        const HeldKey = struct { evdev_code: u32, next_at: zui.Instant };
    };

    const Globals = struct {
        compositor: ?*Proxy = null,
        wm_base: ?*Proxy = null,
        seat: ?*Proxy = null,
        shm: ?*Proxy = null,
        subcompositor: ?*Proxy = null,
        cursor_shape_manager: ?*Proxy = null,
        data_device_manager: ?*Proxy = null,
        viewporter: ?*Proxy = null,
        fractional_scale_manager: ?*Proxy = null,
        text_input_manager: ?*Proxy = null,
        decoration_manager: ?*Proxy = null,
        background_effect_manager: ?*Proxy = null,
        kde_blur_manager: ?*Proxy = null,
        presentation: ?*Proxy = null,
    };

    /// One of the host's windows: its surface and the role that shows it,
    /// what it has been told and asked since its last poll, its size and
    /// scale, and its chrome.
    pub const Window = struct {
        host: *Host,
        id: zui.WindowId = .main,
        /// Holds an open window, from `zuiOpenWindow` to `zuiCloseWindow`.
        in_use: bool = false,
        surface: *Proxy = undefined,
        xdg_surface: ?*Proxy = null,
        toplevel: ?*Proxy = null,
        /// Both null unless the compositor offers fractional scales and
        /// viewports, which the host uses together.
        fractional_scale: ?*Proxy = null,
        viewport: ?*Proxy = null,

        inbox: Inbox = .{},
        /// Something reached the inbox, or changed the next frame's size or
        /// scale, since the last poll.
        input_arrived: bool = false,
        closed: bool = false,
        configured: bool = false,
        /// The poll after the one that delivered a terminate request reports
        /// the window closed.
        terminate_delivered: bool = false,
        /// In surface coordinates, which are physical pixels over
        /// `pixelsPerSurfaceCoordinate()`.
        surface_size: [2]u32 = .{ 0, 0 },
        configured_size: ?[2]u32 = null,
        buffer_scale: i32 = 1,
        /// In 120ths, null until the compositor first prefers one; from then
        /// on the buffer scale stays 1 and the viewport sizes the surface.
        preferred_fractional_scale: ?u32 = null,
        /// The surface size the viewport was last given.
        viewport_destination: ?[2]u32 = null,
        /// What the last poll converted surface coordinates to layout units by.
        surface_coordinates_per_unit: f32 = 1,
        requests: zui.HostRequests = .{},
        applied_cursor: ?zui.Cursor = null,
        window_chrome: chrome.WindowChrome = .{},
        /// The host's title bar, where the compositor decorates nothing.
        title_bar: ?TitleBar = null,
        /// The geometry last given to `xdg_surface.set_window_geometry`.
        window_geometry: ?[4]i32 = null,
        window_material: material.WindowMaterial = .{},
        /// Null until the window has reported the whole environment.
        reported_environment: ?ReportedEnvironment = null,
        /// Guards what `zuiPresenting` changes, since a render thread may
        /// call it while the polling thread dispatches the compositor's
        /// answers.
        frame_lock: std.Io.Mutex = .init,
        /// Asked for by `zuiPresenting` and carried by the frame's commit;
        /// null once the compositor has answered it.
        frame_callback: ?*Proxy = null,
        /// The compositor has answered a frame callback, so it paces this
        /// window's frames; it never answers one for a surface it never
        /// shows.
        paced_by_compositor: bool = false,
        /// When the first frame the compositor has not answered yet was
        /// drawn; null once it has.
        unanswered_frame_drawn_at: ?zui.Instant = null,
        feedbacks_in_flight: [feedback_capacity]FeedbackInFlight = @splat(.{}),
        /// Frames presented while every feedback was in flight, which were
        /// given none, so their showing is never reported.
        frames_without_feedback: u32 = 0,
        /// The last frame the compositor reported shown.
        shown: ?zui.FrameShown = null,
        /// When the display last showed one of this window's frames.
        last_presented_at: ?zui.Instant = null,
        /// The display's refresh interval, as the last frame shown
        /// reported it; 0 when unknown.
        refresh_ns: u64 = 0,

        /// How many frames may await their presentation feedback at once.
        pub const feedback_capacity = 4;

        /// A frame's presentation feedback, held until the compositor
        /// answers it; a free slot's `proxy` is null.
        pub const FeedbackInFlight = struct {
            proxy: ?*Proxy = null,
            frame: u64 = 0,
        };

        fn deliver(self: *Window, event: zui.Event) void {
            self.inbox.push(event);
            self.input_arrived = true;
        }

        /// A window that delivered a terminate request awaits the poll that
        /// reports it closed, or a wait after it would never end: a hidden
        /// window's frames are held until the compositor answers one.
        fn awaitsPollAtOnce(self: *const Window) bool {
            return self.in_use and (self.closed or self.terminate_delivered);
        }

        fn deliverText(self: *Window, utf8: []const u8) void {
            self.inbox.pushText(utf8);
            self.input_arrived = true;
        }

        /// The buffer's physical pixels per surface coordinate: the fractional
        /// scale once the compositor prefers one, the buffer scale until then.
        /// The renderer sizes the buffer at the viewport times the scale,
        /// which is the surface's size times this.
        pub fn pixelsPerSurfaceCoordinate(self: *const Window) f32 {
            if (self.preferred_fractional_scale) |scale_120ths| return @as(f32, @floatFromInt(scale_120ths)) / wayland.fractional_scale_denominator;
            return @floatFromInt(self.buffer_scale);
        }

        /// The buffer's size in physical pixels, which the renderer draws at.
        pub fn bufferSize(self: *const Window) [2]u32 {
            const pixels_per_surface_coordinate = self.pixelsPerSurfaceCoordinate();
            var size: [2]u32 = undefined;
            for (&size, self.surface_size) |*pixels, coordinates| pixels.* = std.math.lossyCast(u32, @round(@as(f32, @floatFromInt(coordinates)) * pixels_per_surface_coordinate));
            return size;
        }

        /// At a fractional scale the buffer is drawn at physical pixels, so
        /// the viewport gives the surface its size in surface coordinates; the
        /// renderer's next commit applies it.
        fn sizeViewport(self: *Window) void {
            if (self.preferred_fractional_scale == null) return;
            const viewport = self.viewport orelse return;
            if (std.meta.eql(self.viewport_destination, @as(?[2]u32, self.surface_size))) return;
            self.viewport_destination = self.surface_size;
            wayland.send(viewport, wayland.viewport_set_destination, .{ @as(i32, @intCast(self.surface_size[0])), @as(i32, @intCast(self.surface_size[1])) });
        }

        /// A native title bar the compositor does not draw, as it offers no
        /// decorations or answers that the window draws its own.
        fn needsHostTitleBar(self: *const Window) bool {
            if (self.window_chrome.asked_for_custom or self.toplevel == null) return false;
            return self.window_chrome.decoration == null or self.window_chrome.decoration_mode == .client_side;
        }

        fn windowManager(self: *const Window) chrome.WindowManager {
            return .{ .toplevel = self.toplevel, .seat = self.host.globals.seat };
        }

        fn workCaptionButton(self: *Window, kind: zui.ChromeKind) void {
            switch (kind) {
                .minimize_button => self.window_chrome.minimize(self.windowManager()),
                .maximize_button => self.window_chrome.toggleMaximized(self.windowManager()),
                .close_button => self.onClose(),
                else => {},
            }
        }

        /// Until the host reports the whole environment, a change waits for it.
        fn reportEnvironmentOnceReported(self: *Window) void {
            if (self.reported_environment != null) self.reportEnvironment(self.host.session.settings);
        }

        /// Reports each setting that differs from what the window last
        /// reported, or every one the first time.
        fn reportEnvironment(self: *Window, settings: DesktopSettings) void {
            const current: ReportedEnvironment = .of(settings, .{
                .shows_material = self.showsBlur(),
                .custom_title_bar = self.window_chrome.isCustom(),
                .maximized = self.window_chrome.maximized,
            });
            if (ReportedEnvironment.deliverChanges(self.reported_environment, current, &self.inbox)) self.input_arrived = true;
            self.reported_environment = current;
        }

        /// The window holds alpha and the compositor still offers the blur
        /// it was opened with.
        fn showsBlur(self: *const Window) bool {
            const protocol = self.window_material.protocol orelse return false;
            return self.host.blur_offers.offers(protocol);
        }

        fn coverWithBlur(self: *Window) void {
            self.window_material.cover(self.host.globals.compositor.?, self.surface_size);
        }

        /// Asks for the frame callback and the feedback that the commit of
        /// frame `frame`, drawn at `at`, carries.
        fn prepareCommit(self: *Window, frame: u64, at: zui.Instant) void {
            self.frame_lock.lockUncancelable(self.host.io);
            defer self.frame_lock.unlock(self.host.io);
            if (self.frame_callback == null) {
                if (wayland.create(self.surface, wayland.surface_frame, &wayland.wl_callback_interface, 1, .{wayland.no_id})) |callback| {
                    wayland.addListener(callback, &frame_callback_listener, self);
                    self.frame_callback = callback;
                }
            }
            if (self.unanswered_frame_drawn_at == null) self.unanswered_frame_drawn_at = at;
            self.requestFeedback(frame);
        }

        fn requestFeedback(self: *Window, frame: u64) void {
            const presentation = self.host.globals.presentation orelse return;
            const slot = for (&self.feedbacks_in_flight) |*slot| {
                if (slot.proxy == null) break slot;
            } else {
                self.frames_without_feedback +|= 1;
                return;
            };
            const feedback = wayland.create(presentation, wayland.presentation_feedback, &wayland.presentation_feedback_interface, 1, .{ self.surface, wayland.no_id }) orelse return;
            wayland.addListener(feedback, &presentation_feedback_listener, self);
            slot.* = .{ .proxy = feedback, .frame = frame };
        }

        /// The frame `feedback` was asked for, its slot freed; null for a
        /// feedback the window no longer holds.
        fn releaseFeedback(self: *Window, feedback: *Proxy) ?u64 {
            self.frame_lock.lockUncancelable(self.host.io);
            defer self.frame_lock.unlock(self.host.io);
            for (&self.feedbacks_in_flight) |*slot| {
                if (slot.proxy != feedback) continue;
                wayland.wl_proxy_destroy(feedback);
                slot.proxy = null;
                return slot.frame;
            }
            return null;
        }

        /// The instant this window stops holding the frames of others
        /// while the compositor has not answered its last one, or null when
        /// it is not waiting.
        fn waitsForCompositorUntil(self: *Window) ?zui.Instant {
            self.frame_lock.lockUncancelable(self.host.io);
            defer self.frame_lock.unlock(self.host.io);
            if (!self.paced_by_compositor) return null;
            const drawn_at = self.unanswered_frame_drawn_at orelse return null;
            return drawn_at.addNanoseconds(answer_expected_within_ns);
        }

        /// Whether the window takes a frame now: not while the compositor
        /// has yet to answer its last one, and once that answer is later
        /// than an answer takes, as a hidden window's is, only for input.
        fn takesFrame(self: *Window, now_instant: zui.Instant) bool {
            if (self.awaitsPollAtOnce()) return true;
            const release_at = self.waitsForCompositorUntil() orelse return true;
            return !now_instant.isBefore(release_at) and self.input_arrived;
        }

        /// The first refresh of the window's display after `instant`, or
        /// null before the compositor has reported a frame shown with its
        /// refresh.
        fn nextRefreshAfter(self: *const Window, instant: zui.Instant) ?zui.Instant {
            const presented_at = self.last_presented_at orelse return null;
            if (self.refresh_ns == 0) return null;
            const refreshes_since = (instant.nanoseconds -| presented_at.nanoseconds) / self.refresh_ns;
            return presented_at.addNanoseconds((refreshes_since + 1) * self.refresh_ns);
        }

        fn destroyObjects(self: *Window) void {
            self.frame_lock.lockUncancelable(self.host.io);
            if (self.frame_callback) |callback| wayland.wl_proxy_destroy(callback);
            self.frame_callback = null;
            for (&self.feedbacks_in_flight) |*slot| {
                if (slot.proxy) |feedback| wayland.wl_proxy_destroy(feedback);
                slot.proxy = null;
            }
            self.frame_lock.unlock(self.host.io);
            self.window_material.deinit();
            if (self.title_bar) |*bar| bar.close();
            self.title_bar = null;
            if (self.fractional_scale) |fractional_scale| wayland.destroy(fractional_scale, wayland.fractional_scale_destroy);
            if (self.viewport) |viewport| wayland.destroy(viewport, wayland.viewport_destroy);
            self.window_chrome.deinit();
            if (self.toplevel) |toplevel| wayland.destroy(toplevel, wayland.xdg_toplevel_destroy);
            if (self.xdg_surface) |xdg_surface| wayland.destroy(xdg_surface, wayland.xdg_surface_destroy);
            wayland.destroy(self.surface, wayland.surface_destroy);
            self.fractional_scale = null;
            self.viewport = null;
            self.toplevel = null;
            self.xdg_surface = null;
        }

        // =============================================================
        // What the compositor reports about this window. A harness calls
        // these as the compositor's events would.
        // =============================================================

        pub fn onConfigure(self: *Window, serial: u32) void {
            if (self.xdg_surface) |xdg_surface| wayland.send(xdg_surface, wayland.xdg_surface_ack_configure, .{serial});
            if (self.configured_size) |size| {
                const bar_height: u32 = if (self.title_bar != null) TitleBar.height else 0;
                self.surface_size = .{ size[0], @max(size[1] -| bar_height, 1) };
            }
            self.configured = true;
            self.deliver(.redraw);
            if (self.window_chrome.applyConfigure()) self.reportEnvironmentOnceReported();
            self.host.refreshTitleBar(self);
        }

        /// A size of zero leaves the window's size to the client. `states` are
        /// `xdg_toplevel.state`s, of which the host reads `maximized`.
        pub fn onToplevelConfigure(self: *Window, width: i32, height: i32, states: []const u32) void {
            self.configured_size = if (width > 0 and height > 0) .{ @intCast(width), @intCast(height) } else null;
            self.window_chrome.configured_maximized = chrome.statesHoldMaximized(states);
        }

        /// The compositor says who draws the decorations. Drawing its own, it
        /// takes the title bar back from a custom window.
        pub fn onDecorationConfigure(self: *Window, mode: chrome.DecorationMode) void {
            const was_custom = self.window_chrome.isCustom();
            self.window_chrome.onDecorationMode(mode);
            if (was_custom != self.window_chrome.isCustom()) self.reportEnvironmentOnceReported();
            self.host.updateTitleBar(self);
        }

        pub fn onClose(self: *Window) void {
            self.closed = true;
            self.input_arrived = true;
        }

        /// The compositor would show another frame.
        pub fn onFrameDone(self: *Window) void {
            self.frame_lock.lockUncancelable(self.host.io);
            defer self.frame_lock.unlock(self.host.io);
            if (self.frame_callback) |callback| wayland.wl_proxy_destroy(callback);
            self.frame_callback = null;
            self.paced_by_compositor = true;
            self.unanswered_frame_drawn_at = null;
        }

        /// The compositor showed the frame `feedback` was asked for at
        /// `at`, on a display that refreshes every `refresh_ns`, 0 when
        /// unknown.
        pub fn onFramePresented(self: *Window, feedback: *Proxy, at: zui.Instant, refresh_ns: u32) void {
            const frame = self.releaseFeedback(feedback) orelse return;
            self.shown = .{ .frame = frame, .at = at };
            self.last_presented_at = at;
            self.refresh_ns = refresh_ns;
        }

        /// The compositor will never show the frame `feedback` was asked
        /// for, as a later commit replaced it.
        pub fn onFrameDiscarded(self: *Window, feedback: *Proxy) void {
            _ = self.releaseFeedback(feedback);
        }

        /// Ignored once the compositor has preferred a fractional scale.
        pub fn onPreferredBufferScale(self: *Window, factor: i32) void {
            if (self.preferred_fractional_scale != null) return;
            if (factor < 1 or factor == self.buffer_scale) return;
            self.buffer_scale = factor;
            if (wayland.wl_proxy_get_version(self.surface) >= 3) wayland.send(self.surface, wayland.surface_set_buffer_scale, .{factor});
            self.input_arrived = true;
        }

        /// In 120ths. The buffer scale returns to 1, since the buffer is then
        /// drawn at physical pixels.
        pub fn onPreferredFractionalScale(self: *Window, scale_120ths: u32) void {
            if (scale_120ths == 0 or self.preferred_fractional_scale == scale_120ths) return;
            if (self.buffer_scale != 1 and wayland.wl_proxy_get_version(self.surface) >= 3) wayland.send(self.surface, wayland.surface_set_buffer_scale, .{@as(i32, 1)});
            self.buffer_scale = 1;
            self.preferred_fractional_scale = scale_120ths;
            self.input_arrived = true;
        }
    };

    pub fn init(self: *Host, io: std.Io, options: zui.WindowOptions) !void {
        const display = wayland.wl_display_connect(null) orelse return error.NoWaylandDisplay;
        errdefer wayland.wl_display_disconnect(display);
        const forced_scale = self.forced_scale;
        const bus_addresses = self.bus_addresses;
        const service_fake = self.service_fake;
        const system_material_unavailable = self.system_material_unavailable;
        const forced_blur_offers = self.forced_blur_offers;
        const ignored_globals = self.ignored_globals.with(if (std.c.getenv(ignore_variable)) |value| std.mem.span(value) else null);
        self.* = .{
            .io = io,
            .forced_scale = forced_scale,
            .bus_addresses = bus_addresses,
            .service_fake = service_fake,
            .system_material_unavailable = system_material_unavailable,
            .forced_blur_offers = forced_blur_offers,
            .ignored_globals = ignored_globals,
            .display = display,
            .display_error = null,
            .registry = undefined,
            .globals = .{},
            .blur_offers = forced_blur_offers orelse .{},
            .pointer = null,
            .keyboard = null,
            .cursor_shape_device = null,
            .image_cursor = null,
            .title_bar_memory = null,
            .xkb_context = xkb.xkb_context_new(0) orelse return error.NoKeyboardContext,
            .keymap = null,
            .key_state = null,
            .compose = .{},
            .windows = @splat(.{ .host = self }),
            .next_window_id = @intFromEnum(zui.WindowId.main) + 1,
            .pointer_window = null,
            .pointer_on_title_bar = false,
            .keyboard_window = null,
            .text_input_window = null,
            .drag_window = null,
            .pointer_position = .{ 0, 0 },
            .pointer_enter_serial = null,
            .latest_input_serial = 0,
            .drag_position = .{ 0, 0 },
            .wheel_notches = .{ null, null },
            .modifiers = .{},
            .key_repeat = .{},
            .data_device = .{ .io = io },
            .text_input = .{},
            .session = undefined,
        };
        errdefer xkb.xkb_context_unref(self.xkb_context);
        self.compose = .fromLocale(self.xkb_context);
        errdefer self.compose.deinit();
        try self.session.open(io, service_fake, .ofProcess());
        errdefer self.session.close();

        self.registry = wayland.create(wayland.displayProxy(display), wayland.display_get_registry, &wayland.wl_registry_interface, 1, .{wayland.no_id}) orelse return error.NoRegistry;
        wayland.addListener(self.registry, &registry_listener, self);
        if (wayland.wl_display_roundtrip(display) < 0) return error.CompositorUnreachable;
        if (self.globals.compositor == null) return error.NoCompositor;
        const wm_base = self.globals.wm_base orelse return error.NoXdgShell;
        wayland.addListener(wm_base, &wm_base_listener, self);
        if (self.globals.presentation) |presentation| wayland.addListener(presentation, &presentation_listener, self);
        if (self.globals.seat) |seat| wayland.addListener(seat, &seat_listener, self);
        self.openSharedMemory();
        self.openDataDevice();
        self.openTextInput();

        // The seat's devices and their keymap each answer what the round
        // trip before them asked for.
        try self.openWindowIn(&self.windows[0], .main, options, 2);

        self.session.readDesktop(self.bus_addresses, self);
        for (&self.windows) |*window| if (window.in_use) window.reportEnvironment(self.session.settings);
        self.session.handleTerminationSignals();
    }

    /// Opens a window as `init` opens `.main`, hidden or shown as `options`
    /// say, and returns once the compositor has configured it.
    pub fn zuiOpenWindow(self: *Host, options: zui.WindowOptions) zui.OpenWindowError!zui.WindowId {
        const window = for (&self.windows) |*window| {
            if (!window.in_use) break window;
        } else return error.TooManyWindows;
        const id: zui.WindowId = @enumFromInt(self.next_window_id);
        self.openWindowIn(window, id, options, 0) catch return error.WindowNotCreated;
        self.next_window_id += 1;
        window.reportEnvironment(self.session.settings);
        return id;
    }

    /// Destroys `window`'s surface and frees its slot; its id polls false
    /// from now on.
    pub fn zuiCloseWindow(self: *Host, id: zui.WindowId) void {
        const window = self.windowById(id) orelse return;
        if (self.pointer_window == window) {
            self.pointer_window = null;
            self.pointer_on_title_bar = false;
        }
        if (self.keyboard_window == window) {
            self.keyboard_window = null;
            self.key_repeat.held = null;
        }
        if (self.text_input_window == window) {
            self.text_input_window = null;
            self.text_input.onLeave();
        }
        if (self.drag_window == window) self.drag_window = null;
        window.destroyObjects();
        window.in_use = false;
        _ = wayland.wl_display_flush(self.display);
    }

    /// The open window `id` names, or null.
    pub fn windowById(self: *Host, id: zui.WindowId) ?*Window {
        for (&self.windows) |*window| if (window.in_use and window.id == id) return window;
        return null;
    }

    fn windowOfSurface(self: *Host, surface: ?*Proxy) ?*Window {
        const entered = surface orelse return null;
        for (&self.windows) |*window| if (window.in_use and window.surface == entered) return window;
        return null;
    }

    fn windowOfTitleBar(self: *Host, surface: ?*Proxy) ?*Window {
        const entered = surface orelse return null;
        for (&self.windows) |*window| if (window.in_use) if (window.title_bar) |bar| if (bar.surface == entered) return window;
        return null;
    }

    /// Opens or closes the window's own title bar as `needsHostTitleBar`
    /// says.
    fn updateTitleBar(self: *Host, window: *Window) void {
        const wanted = window.needsHostTitleBar();
        if (wanted == (window.title_bar != null)) return;
        if (wanted) {
            const compositor = self.globals.compositor orelse return;
            const subcompositor = self.globals.subcompositor orelse return;
            if (self.title_bar_memory == null) return;
            const index = for (&self.windows, 0..) |*slot, index| {
                if (slot == window) break index;
            } else unreachable;
            window.title_bar = TitleBar.open(compositor, subcompositor, window.surface, 2 * index) orelse return;
        } else {
            window.title_bar.?.close();
            window.title_bar = null;
            if (self.pointer_window == window) self.pointer_on_title_bar = false;
        }
        self.refreshTitleBar(window);
    }

    /// Draws the window's own title bar for its size, scale and theme, and
    /// gives the window a geometry that holds it.
    fn refreshTitleBar(self: *Host, window: *Window) void {
        const xdg_surface = window.xdg_surface orelse return;
        const bar_height: i32 = if (window.title_bar != null) TitleBar.height else 0;
        const width: i32 = @intCast(window.surface_size[0]);
        const height: i32 = @intCast(window.surface_size[1]);
        const geometry: [4]i32 = .{ 0, -bar_height, width, height + bar_height };
        if (window.title_bar != null or window.window_geometry != null) {
            if (!std.meta.eql(window.window_geometry, @as(?[4]i32, geometry))) {
                window.window_geometry = geometry;
                wayland.send(xdg_surface, wayland.xdg_surface_set_window_geometry, .{ geometry[0], geometry[1], geometry[2], geometry[3] });
            }
        }
        const bar = if (window.title_bar) |*bar| bar else return;
        const memory = if (self.title_bar_memory) |*memory| memory else return;
        bar.draw(memory, .{
            .width = window.surface_size[0],
            .scale = shm.bufferScaleFor(bar.surface, window.pixelsPerSurfaceCoordinate(), TitleBar.largest_scale),
            .theme = self.session.settings.theme,
            .resizable = window.window_chrome.resizable,
        });
    }

    /// Round trips until the compositor has configured the window, and at
    /// least `least_round_trips` times.
    fn openWindowIn(self: *Host, window: *Window, id: zui.WindowId, options: zui.WindowOptions, least_round_trips: u32) !void {
        window.* = .{
            .host = self,
            .id = id,
            .in_use = true,
            .surface_size = options.size,
            .window_chrome = .{ .asked_for_custom = options.title_bar == .custom, .resizable = options.resizable },
        };
        errdefer window.in_use = false;
        window.deliver(.{ .environment = .{ .window_focused = false } });

        const compositor = self.globals.compositor.?;
        window.surface = wayland.create(compositor, wayland.compositor_create_surface, &wayland.wl_surface_interface, wayland.wl_proxy_get_version(compositor), .{wayland.no_id}) orelse return error.NoSurface;
        errdefer window.destroyObjects();
        wayland.addListener(window.surface, &surface_listener, window);
        self.useFractionalScale(window);
        if (options.visible) {
            try self.giveToplevelRole(window, options);
        } else {
            window.configured = true;
        }
        wayland.send(window.surface, wayland.surface_commit, .{});

        const most_round_trips = 3;
        var round_trips: u32 = 0;
        while (round_trips < most_round_trips and (!window.configured or round_trips < least_round_trips)) : (round_trips += 1) {
            if (wayland.wl_display_roundtrip(self.display) < 0) return error.CompositorUnreachable;
        }
        if (!window.configured) return error.WindowNotConfigured;
        // After the round trips, which bring the background effect's
        // capabilities.
        const offers: material.BlurOffers = if (self.system_material_unavailable) .{} else self.blur_offers;
        window.window_material.begin(options.material, offers, .{ .background_effect = self.globals.background_effect_manager, .kde_blur = self.globals.kde_blur_manager }, window.surface);
        window.coverWithBlur();
    }

    fn giveToplevelRole(self: *Host, window: *Window, options: zui.WindowOptions) !void {
        const wm_base = self.globals.wm_base.?;
        const xdg_surface = wayland.create(wm_base, wayland.xdg_wm_base_get_xdg_surface, &wayland.xdg_surface_interface, 1, .{ wayland.no_id, window.surface }) orelse return error.NoXdgSurface;
        window.xdg_surface = xdg_surface;
        wayland.addListener(xdg_surface, &xdg_surface_listener, window);
        const toplevel = wayland.create(xdg_surface, wayland.xdg_surface_get_toplevel, &wayland.xdg_toplevel_interface, 1, .{wayland.no_id}) orelse return error.NoToplevel;
        window.toplevel = toplevel;
        wayland.addListener(toplevel, &toplevel_listener, window);
        if (self.globals.decoration_manager) |manager| {
            if (window.window_chrome.decorate(manager, toplevel)) |decoration| wayland.addListener(decoration, &toplevel_decoration_listener, window);
        }
        self.updateTitleBar(window);
        var title: [256:0]u8 = @splat(0);
        const title_len = @min(options.title.len, title.len);
        @memcpy(title[0..title_len], options.title[0..title_len]);
        wayland.send(toplevel, wayland.xdg_toplevel_set_title, .{@as([*:0]const u8, &title)});
        wayland.send(toplevel, wayland.xdg_toplevel_set_app_id, .{@as([*:0]const u8, app_id)});
        if (!options.resizable) {
            const width: i32 = @intCast(options.size[0]);
            const height: i32 = @intCast(options.size[1]);
            wayland.send(toplevel, wayland.xdg_toplevel_set_min_size, .{ width, height });
            wayland.send(toplevel, wayland.xdg_toplevel_set_max_size, .{ width, height });
        }
    }

    fn useFractionalScale(self: *Host, window: *Window) void {
        const manager = self.globals.fractional_scale_manager orelse return;
        const viewporter = self.globals.viewporter orelse return;
        const viewport = wayland.create(viewporter, wayland.viewporter_get_viewport, &wayland.viewport_interface, 1, .{ wayland.no_id, window.surface }) orelse return;
        const fractional_scale = wayland.create(manager, wayland.fractional_scale_manager_get_fractional_scale, &wayland.fractional_scale_interface, 1, .{ wayland.no_id, window.surface }) orelse {
            wayland.destroy(viewport, wayland.viewport_destroy);
            return;
        };
        window.viewport = viewport;
        window.fractional_scale = fractional_scale;
        wayland.addListener(fractional_scale, &fractional_scale_listener, window);
    }

    /// Maps the memory the built-in cursor images and the host's title bars
    /// are drawn into, once, where the compositor needs them.
    fn openSharedMemory(self: *Host) void {
        const wl_shm = self.globals.shm orelse return;
        const compositor = self.globals.compositor.?;
        if (self.globals.cursor_shape_manager == null) self.image_cursor = .init(compositor, wl_shm);
        if (self.globals.subcompositor != null) self.title_bar_memory = TitleBarMemory.init(wl_shm) catch null;
    }

    fn openDataDevice(self: *Host) void {
        const manager = self.globals.data_device_manager orelse return;
        const seat = self.globals.seat orelse return;
        const device = wayland.create(manager, wayland.data_device_manager_get_data_device, &wayland.wl_data_device_interface, wayland.wl_proxy_get_version(manager), .{ wayland.no_id, seat }) orelse return;
        self.data_device.device = device;
        wayland.addListener(device, &data_device_listener, self);
    }

    fn openTextInput(self: *Host) void {
        const manager = self.globals.text_input_manager orelse return;
        const seat = self.globals.seat orelse return;
        const proxy = self.text_input.open(manager, seat) orelse return;
        wayland.addListener(proxy, &text_input_listener, self);
    }

    /// Call after the renderer's `deinit`, whose EGL objects live on this
    /// display.
    pub fn deinit(self: *Host) void {
        self.session.close();
        self.data_device.deinit();
        if (self.globals.data_device_manager) |manager| wayland.wl_proxy_destroy(manager);
        if (self.image_cursor) |*image_cursor| image_cursor.deinit();
        self.text_input.deinit();
        if (self.globals.text_input_manager) |manager| wayland.destroy(manager, wayland.text_input_manager_destroy);
        for (&self.windows) |*window| if (window.in_use) window.destroyObjects();
        if (self.globals.presentation) |presentation| wayland.destroy(presentation, wayland.presentation_destroy);
        if (self.title_bar_memory) |*memory| memory.deinit();
        if (self.globals.subcompositor) |subcompositor| wayland.destroy(subcompositor, wayland.subcompositor_destroy);
        if (self.globals.shm) |wl_shm| wayland.wl_proxy_destroy(wl_shm);
        if (self.globals.fractional_scale_manager) |manager| wayland.destroy(manager, wayland.fractional_scale_manager_destroy);
        if (self.globals.viewporter) |viewporter| wayland.destroy(viewporter, wayland.viewporter_destroy);
        self.releaseDevices(.{});
        if (self.globals.decoration_manager) |manager| wayland.destroy(manager, wayland.decoration_manager_destroy);
        if (self.globals.background_effect_manager) |manager| wayland.destroy(manager, wayland.background_effect_manager_destroy);
        if (self.globals.kde_blur_manager) |manager| wayland.wl_proxy_destroy(manager);
        if (self.globals.cursor_shape_manager) |manager| wayland.destroy(manager, wayland.cursor_shape_manager_destroy);
        if (self.globals.seat) |seat| {
            if (wayland.wl_proxy_get_version(seat) >= 5) wayland.destroy(seat, wayland.seat_release) else wayland.wl_proxy_destroy(seat);
        }
        if (self.globals.wm_base) |wm_base| wayland.destroy(wm_base, wayland.xdg_wm_base_destroy);
        if (self.globals.compositor) |compositor| wayland.wl_proxy_destroy(compositor);
        wayland.wl_proxy_destroy(self.registry);
        _ = wayland.wl_display_flush(self.display);
        if (self.key_state) |state| xkb.xkb_state_unref(state);
        if (self.keymap) |keymap| xkb.xkb_keymap_unref(keymap);
        self.compose.deinit();
        xkb.xkb_context_unref(self.xkb_context);
        wayland.wl_display_disconnect(self.display);
    }

    pub fn now(self: *const Host) zui.Instant {
        return .fromTimestamp(std.Io.Timestamp.now(self.io, .awake));
    }

    pub fn zuiPoll(self: *Host, id: zui.WindowId, record: *zui.RecordBuilder) bool {
        const window = self.windowById(id) orelse return false;
        if (window.terminate_delivered) return false;
        self.readAvailableEvents();
        if (window.closed) return false;

        const pixels_per_surface_coordinate = window.pixelsPerSurfaceCoordinate();
        const scale = self.forced_scale orelse pixels_per_surface_coordinate;
        const surface_coordinates_per_unit = scale * record.params.zoom / pixels_per_surface_coordinate;
        window.surface_coordinates_per_unit = surface_coordinates_per_unit;
        window.sizeViewport();
        window.coverWithBlur();
        self.refreshTitleBar(window);
        const polled_at = self.now();
        record.begin(.{
            .now = polled_at,
            .viewport = .{ @as(f32, @floatFromInt(window.surface_size[0])) / surface_coordinates_per_unit, @as(f32, @floatFromInt(window.surface_size[1])) / surface_coordinates_per_unit },
            .scale = @splat(scale),
            .predicted = window.nextRefreshAfter(polled_at),
        });
        if (window.inbox.drainInto(record, .{ .surface_coordinates_per_unit = surface_coordinates_per_unit, .wheel_deltas_in = .surface_coordinates })) window.terminate_delivered = true;
        if (self.display_error != null) window.terminate_delivered = true;
        window.input_arrived = false;
        return true;
    }

    /// Why the connection to the compositor ended, as an errno: `EPROTO` for
    /// a protocol error. Null while it holds.
    pub fn displayError(self: *const Host) ?i32 {
        return self.display_error;
    }

    /// What the last poll of `id` converted surface coordinates to layout
    /// units by, or 1 for a window that is not open.
    pub fn surfaceCoordinatesPerUnit(self: *Host, id: zui.WindowId) f32 {
        const window = self.windowById(id) orelse return 1;
        return window.surface_coordinates_per_unit;
    }

    /// Reads whatever the compositor and the desktop have sent, without
    /// waiting, and dispatches it, with any repeats and signals that came due.
    fn readAvailableEvents(self: *Host) void {
        _ = self.waitForEvents(0);
        self.deliverDueRepeats();
        self.deliverTerminationSignal();
    }

    pub fn zuiWaker(self: *Host) zui.Waker {
        return self.session.waker();
    }

    /// When what reached the windows since their last polls ends a wait,
    /// or null when nothing did: a close or a terminate request at once,
    /// and input once no window's last frame is held for the compositor to
    /// answer it, so a flood of moves merges in the inbox instead of
    /// drawing frames the display never shows.
    fn pollWantedAt(self: *Host, now_instant: zui.Instant) ?zui.Instant {
        var input_arrived = false;
        for (&self.windows) |*window| {
            if (window.awaitsPollAtOnce()) return now_instant;
            if (window.in_use and window.input_arrived) input_arrived = true;
        }
        if (!input_arrived) return null;
        return switch (self.frameHold(now_instant)) {
            .until => |release_at| release_at,
            .released, .until_answered => now_instant,
        };
    }

    /// Long enough for a compositor that shows a window to answer its
    /// frame at the slowest display's rate; one that takes longer is taken
    /// to hide it, and stops holding the frames of the others.
    const answer_expected_within_ns = 100 * std.time.ns_per_ms;

    const FrameHold = union(enum) {
        released,
        /// Until a window's frame is answered, or the instant comes.
        until: zui.Instant,
        until_answered,
    };

    /// A due frame waits while the compositor has not answered a window's
    /// last frame within `answer_expected_within_ns`, or has answered no
    /// window's.
    fn frameHold(self: *Host, now_instant: zui.Instant) FrameHold {
        var soonest_release: ?zui.Instant = null;
        var every_window_waits = true;
        var any_open = false;
        for (&self.windows) |*window| if (window.in_use) {
            any_open = true;
            const release_at = window.waitsForCompositorUntil() orelse {
                every_window_waits = false;
                continue;
            };
            if (now_instant.isBefore(release_at)) soonest_release = earlier(soonest_release, release_at);
        };
        if (soonest_release) |instant| return .{ .until = instant };
        return if (any_open and every_window_waits) .until_answered else .released;
    }

    /// Returns on a wake, a signal or a window closing; on input in any
    /// window, a key's repeat, or a change of size, scale or environment
    /// once the frame is not held for the compositor to answer the last
    /// one, or at once while no frame awaits an answer; and for
    /// `.immediately` and `.at` also once the instant has come and the
    /// frame is not held. `.next_display_frame` waits as `.immediately`
    /// while a frame is held, and otherwise until the soonest refresh a
    /// window's clock predicts, or not at all before any clock predicts one.
    /// Whatever `next` is, a held wait ends within
    /// `answer_expected_within_ns` of the frame it holds for. The
    /// compositor's and the buses' other messages, such as a ping or a
    /// buffer released after each frame, are dispatched without ending it.
    pub fn zuiWait(self: *Host, next: zui.NextFrame) void {
        defer self.session.clearWake();
        const frame_at: ?zui.Instant = switch (next) {
            .immediately => if (self.frameHold(self.now()) == .released) return else self.now(),
            .next_display_frame => self.nextDisplayFrameAt(self.now()) orelse return,
            .on_event => null,
            .at => |instant| instant,
        };
        while (self.display_error == null) {
            self.deliverDueRepeats();
            self.deliverTerminationSignal();
            const now_instant = self.now();
            const poll_at = self.pollWantedAt(now_instant);
            if (poll_at) |instant| if (!now_instant.isBefore(instant)) return;
            const hold = self.frameHold(now_instant);
            if (frame_at) |instant| if (hold == .released and !now_instant.isBefore(instant)) return;
            const frame_wake_at: ?zui.Instant = if (frame_at == null) null else switch (hold) {
                .released => frame_at,
                .until => |release_at| release_at,
                .until_answered => null,
            };
            const wake_at = earlier(earlier(earlier(frame_wake_at, poll_at), self.nextRepeatAt()), self.data_device.nextDeadline());
            const timeout_ns: ?u64 = if (wake_at) |instant| instant.nanoseconds -| now_instant.nanoseconds else null;
            if (self.waitForEvents(timeout_ns) == .woken) return;
        }
    }

    /// Now while a frame is held for the compositor to answer it; with
    /// none held, the soonest refresh a window's clock predicts, or null
    /// when none predicts one.
    fn nextDisplayFrameAt(self: *Host, now_instant: zui.Instant) ?zui.Instant {
        if (self.frameHold(now_instant) != .released) return now_instant;
        var soonest: ?zui.Instant = null;
        for (&self.windows) |*window| if (window.in_use) {
            soonest = earlier(soonest, window.nextRefreshAfter(now_instant));
        };
        return soonest;
    }

    fn earlier(first: ?zui.Instant, second: ?zui.Instant) ?zui.Instant {
        const one = first orelse return second;
        const other = second orelse return one;
        return if (other.isBefore(one)) other else one;
    }

    const Waited = enum { events, woken, timed_out };

    /// Waits up to `timeout_ns` (forever for null) for the display, the
    /// desktop's buses, a transfer, a watch or a wake, then reads and
    /// dispatches what they sent.
    fn waitForEvents(self: *Host, timeout_ns: ?u64) Waited {
        self.session.publishPending();
        if (self.display_error != null) return .events;
        const display = self.display;
        while (wayland.wl_display_prepare_read(display) != 0) {
            if (wayland.wl_display_dispatch_pending(display) < 0) {
                self.endAfterDisplayError();
                return .events;
            }
        }
        var wait_ns = timeout_ns;
        if (timeout_ns != 0) {
            const now_instant = self.now();
            if (self.pollWantedAt(now_instant)) |instant| {
                if (!now_instant.isBefore(instant)) {
                    wayland.wl_display_cancel_read(display);
                    return .events;
                }
                wait_ns = @min(timeout_ns orelse std.math.maxInt(u64), instant.nanoseconds - now_instant.nanoseconds);
            }
        }
        _ = wayland.wl_display_flush(display);
        const first_session = 1;
        const first_transfer = first_session + Session.descriptor_count;
        var descriptors = [_]linux.pollfd{
            .{ .fd = wayland.wl_display_get_fd(display), .events = linux.POLL.IN, .revents = 0 },
        } ++ self.session.pollDescriptors() ++ self.data_device.descriptors();
        var timeout: linux.timespec = undefined;
        if (wait_ns) |nanoseconds| timeout = Session.timespecOf(nanoseconds);
        const ready = linux.ppoll(&descriptors, descriptors.len, if (wait_ns != null) &timeout else null, null);
        const polled = linux.errno(ready) == .SUCCESS;
        const display_events = descriptors[0].revents;
        if (polled and display_events & linux.POLL.IN != 0) {
            if (wayland.wl_display_read_events(display) < 0) self.endAfterDisplayError();
        } else {
            wayland.wl_display_cancel_read(display);
            if (polled and display_events & (linux.POLL.HUP | linux.POLL.ERR) != 0) self.endAfterDisplayError();
        }
        if (self.display_error == null and wayland.wl_display_dispatch_pending(display) < 0) self.endAfterDisplayError();
        const woken = polled and self.session.receive(descriptors[first_session..first_transfer].*, self);
        if (!polled) for (descriptors[first_transfer..]) |*descriptor| {
            descriptor.revents = 0;
        };
        if (self.data_device.transfer(descriptors[first_transfer..])) |drop| {
            if (self.drag_window) |window| {
                data_device.pushReceivedDrop(&window.inbox, self.drag_position, drop, self.now());
                window.input_arrived = true;
            }
        }
        _ = wayland.wl_display_flush(display);
        if (woken) return .woken;
        return if (polled and ready > 0) .events else .timed_out;
    }

    /// Every window is told to terminate, and the poll after the one that
    /// tells it reports it closed; the display is never read again, so no
    /// wait spins on it.
    fn endAfterDisplayError(self: *Host) void {
        if (self.display_error != null) return;
        const errno = wayland.wl_display_get_error(self.display);
        self.display_error = if (errno != 0) errno else @intFromEnum(linux.E.PIPE);
        self.deliverToEveryWindow(.{ .lifecycle = .terminate_requested });
    }

    /// Asking for a window that is not open panics.
    pub fn zuiSurface(self: *Host, id: zui.WindowId) zui.Surface {
        const window = self.windowById(id) orelse std.debug.panic("zui_host: window {d} is not open", .{@intFromEnum(id)});
        return .{
            .window = id,
            .pixel_size = window.bufferSize(),
            .scale = self.forced_scale orelse window.pixelsPerSurfaceCoordinate(),
            .path = .{ .native_window = .{ .wayland = .{ .display = self.display, .surface = window.surface, .transparent = window.window_material.holdsAlpha() } } },
        };
    }

    /// Takes the requests of each frame drawn for `id`.
    pub fn zuiApply(self: *Host, id: zui.WindowId, requests: zui.HostRequests) void {
        const window = self.windowById(id) orelse return;
        window.requests = requests;
        if (self.pointer_window == window) self.applyCursor();
        if (self.text_input_window == window) self.applyTextInput();
        _ = wayland.wl_display_flush(self.display);
    }

    /// `id`'s frame clock: `ready` unless the compositor has yet to answer
    /// its last frame, or, later than an answer takes, without input since
    /// its last poll; the next refresh and the refresh interval once a
    /// frame has been reported shown; and the last frame shown. A window
    /// that is not open reports the defaults.
    pub fn zuiFrameClock(self: *Host, id: zui.WindowId) zui.FrameClock {
        const window = self.windowById(id) orelse return .{};
        const now_instant = self.now();
        return .{
            .ready = window.takesFrame(now_instant),
            .predicted = window.nextRefreshAfter(now_instant),
            .refresh_ns = window.refresh_ns,
            .shown = window.shown,
        };
    }

    /// Asks for the frame callback and the presentation feedback the commit
    /// of `frame` carries, on the thread that submits it. At most
    /// `Window.feedback_capacity` feedbacks are in flight; a frame
    /// presented past them gets none, counted in the window's
    /// `frames_without_feedback`.
    pub fn zuiPresenting(self: *Host, id: zui.WindowId, frame: zui.PresentedFrame) void {
        const window = self.windowById(id) orelse return;
        window.prepareCommit(frame.frame, self.now());
    }

    /// Answers services through `fake` instead of the bus, from the next
    /// call on.
    pub fn fakeServices(self: *Host, fake: *services.ServiceFake) void {
        self.service_fake = fake;
        self.session.services.fake = fake;
    }

    /// Keeps up to `chrome.ChromeSnapshot.capacity` of `regions`, in
    /// surface coordinates, to hit-test presses against; the rest are cut
    /// from the end and counted in the window's
    /// `window_chrome.snapshot.dropped`. A window without a custom title bar
    /// keeps none.
    pub fn zuiChromeRegions(self: *Host, id: zui.WindowId, regions: []const zui.ChromeRegion) void {
        const window = self.windowById(id) orelse return;
        window.window_chrome.publish(regions, window.surface_coordinates_per_unit);
    }

    /// What a press at `position`, in `id`'s surface coordinates, would be
    /// to the window manager, from the window's last frame's chrome
    /// regions: null where it reaches zui.
    pub fn chromeKindAt(self: *Host, id: zui.WindowId, position: [2]f32) ?zui.ChromeKind {
        const window = self.windowById(id) orelse return null;
        return window.window_chrome.kindAt(position);
    }

    /// Closes the main window as its close button does: the next poll
    /// returns false.
    pub fn close(self: *Host) void {
        const window = self.windowById(.main) orelse return;
        window.onClose();
    }

    /// Asks the compositor to minimize the main window, as its minimize
    /// button does, for an application that works its drawn caption buttons
    /// from `clicked`, as the keyboard and a screen reader press them.
    pub fn minimize(self: *Host) void {
        const window = self.windowById(.main) orelse return;
        window.window_chrome.minimize(window.windowManager());
        _ = wayland.wl_display_flush(self.display);
    }

    /// Asks the compositor to maximize the main window, or to restore it
    /// when it is maximized.
    pub fn toggleMaximized(self: *Host) void {
        const window = self.windowById(.main) orelse return;
        window.window_chrome.toggleMaximized(window.windowManager());
        _ = wayland.wl_display_flush(self.display);
    }

    fn deliverToEveryWindow(self: *Host, event: zui.Event) void {
        for (&self.windows) |*window| if (window.in_use) window.deliver(event);
    }

    // =================================================================
    // What the compositor reports about the seat. A harness calls these
    // as the compositor's events would.
    // =================================================================

    /// The seat's text-input focus came to `surface`; on one of the
    /// windows', the input method is enabled again if its last frame asked
    /// for it.
    pub fn onTextInputEnter(self: *Host, surface: ?*Proxy) void {
        const window = self.windowOfSurface(surface) orelse return;
        self.text_input_window = window;
        self.text_input.onEnter();
        self.applyTextInput();
    }

    pub fn onTextInputLeave(self: *Host, surface: ?*Proxy) void {
        const window = self.windowOfSurface(surface) orelse return;
        if (self.text_input_window != window) return;
        self.text_input_window = null;
        self.text_input.onLeave();
    }

    /// Kept, not reported, from the next `done` on.
    pub fn onPreeditString(self: *Host, utf8: ?[]const u8, cursor_begin: i32, cursor_end: i32) void {
        self.text_input.onPreeditString(utf8, cursor_begin, cursor_end);
    }

    /// Typed at the next `done`.
    pub fn onCommitString(self: *Host, utf8: ?[]const u8) void {
        self.text_input.onCommitString(utf8);
    }

    /// Text committed since the last `done` is typed into the window with
    /// the text-input focus, and ends a wait; a `done` that commits none
    /// does not. The serial is not compared with the commits: text is
    /// applied whatever it is, and the host answers no `done` with requests
    /// whose state a stale one would change.
    pub fn onTextInputDone(self: *Host, serial: u32) void {
        _ = serial;
        const applied = self.text_input.onDone();
        const window = self.text_input_window orelse return;
        window.inbox.dropped_bytes +|= applied.left_out_bytes;
        if (applied.committed_text.len > 0) window.deliverText(applied.committed_text);
    }

    /// A drag entered `surface`, at `position` in its surface coordinates;
    /// one that offers a URI list is accepted.
    pub fn onDragEnter(self: *Host, serial: u32, surface: ?*Proxy, offer: ?*Proxy, position: [2]f32) void {
        self.drag_window = self.windowOfSurface(surface);
        self.data_device.onDragEnter(serial, offer);
        self.drag_position = position;
    }

    /// In surface coordinates.
    pub fn onDragMotion(self: *Host, position: [2]f32) void {
        self.drag_position = position;
    }

    /// The drag left without dropping.
    pub fn onDragLeave(self: *Host) void {
        self.data_device.onDragLeave();
    }

    /// The files arrive as `files_dropped`, at the drag's last position,
    /// once the drag's source has written their URI list.
    pub fn onDrop(self: *Host) void {
        self.data_device.onDrop();
    }

    /// Reads a URI list from `read_fd` as if it had been dropped at the
    /// drag's last position; a harness calls this as a drop's transfer
    /// would. `read_fd` is then the host's to close.
    pub fn receiveDropFrom(self: *Host, read_fd: i32) void {
        self.data_device.receiveDropFrom(read_fd);
    }

    /// The pointer entered `surface`, at `position` in its surface
    /// coordinates; until it leaves, its events reach that surface's window.
    pub fn onPointerEnter(self: *Host, surface: ?*Proxy, serial: u32, position: [2]f32) void {
        if (self.windowOfTitleBar(surface)) |owner| {
            self.pointer_window = owner;
            self.pointer_on_title_bar = true;
            self.pointer_enter_serial = serial;
            self.pointer_position = position;
            owner.title_bar.?.presses.onPointerEnter();
            owner.applied_cursor = null;
            self.applyCursor();
            return;
        }
        self.pointer_on_title_bar = false;
        const window = self.windowOfSurface(surface);
        self.pointer_window = window;
        self.pointer_enter_serial = serial;
        if (window) |entered| {
            entered.applied_cursor = null;
            self.applyCursor();
            entered.window_chrome.onPointerEnter();
        }
        self.onPointerMotion(position);
    }

    pub fn onPointerLeave(self: *Host) void {
        self.pointer_enter_serial = null;
        const window = self.pointer_window orelse return;
        self.pointer_window = null;
        if (self.pointer_on_title_bar) {
            self.pointer_on_title_bar = false;
            if (window.title_bar) |*bar| _ = bar.presses.onPointerLeave();
            return;
        }
        if (window.window_chrome.onPointerLeave()) window.deliver(.{ .pointer_cancel = .mouse });
        window.deliver(.{ .pointer_leave = .mouse });
    }

    pub fn onPointerMotion(self: *Host, position: [2]f32) void {
        self.pointer_position = position;
        const window = self.pointer_window orelse return;
        if (self.pointer_on_title_bar) return self.applyCursor();
        window.deliver(.{ .pointer_move = .{ .pointer = self.mouseAt(self.now()) } });
    }

    /// A press on the title bar or an edge goes to the compositor, with
    /// the serial `onInputSerial` gave last, and neither it nor its release
    /// reaches zui. A caption button's press does, and its release arrives
    /// as `pointer_cancel`: the host works the button, so zui shows the
    /// press and reports no click.
    pub fn onPointerButton(self: *Host, evdev_button: u32, pressed: bool) void {
        const window = self.pointer_window orelse return;
        const button = keys.buttonFromEvdev(evdev_button) orelse return;
        if (self.pointer_on_title_bar) return self.onTitleBarButton(window, button, pressed);
        const press: zui.PointerButton = .{ .pointer = self.mouseAt(self.now()), .button = button };
        if (pressed) {
            const handled = window.window_chrome.press(button, self.pointer_position, self.latest_input_serial, press.pointer.at, window.windowManager());
            if (handled == .handed_to_window_manager) {
                _ = wayland.wl_display_flush(self.display);
                return;
            }
        } else switch (window.window_chrome.release(button, self.pointer_position)) {
            .reaches_zui => {},
            .swallowed => return,
            .cancels_press => |worked| {
                window.deliver(.{ .pointer_cancel = .mouse });
                if (worked) |kind| {
                    window.workCaptionButton(kind);
                    _ = wayland.wl_display_flush(self.display);
                }
                return;
            },
        }
        window.deliver(if (pressed) .{ .pointer_down = press } else .{ .pointer_up = press });
    }

    /// A press on the host's title bar goes to the compositor as one on a
    /// custom title bar's chrome does, and a caption button works on its
    /// release; none of it reaches zui.
    fn onTitleBarButton(self: *Host, window: *Window, button: zui.Button, pressed: bool) void {
        const bar = if (window.title_bar) |*bar| bar else return;
        const kind = TitleBar.kindAt(window.surface_size[0], window.window_chrome.resizable, self.pointer_position);
        if (pressed) {
            switch (bar.presses.press(button, kind, self.pointer_position, self.now())) {
                .reaches_zui => {},
                .handed_to_window_manager => |gesture| {
                    const in_window_coordinates: chrome.ChromeGesture = switch (gesture) {
                        .show_window_menu => |point| .{ .show_window_menu = .{ point[0], point[1] - TitleBar.height } },
                        else => gesture,
                    };
                    window.window_chrome.workGesture(in_window_coordinates, self.latest_input_serial, window.windowManager());
                },
            }
        } else switch (bar.presses.release(button, kind)) {
            .cancels_press => |worked| if (worked) |caption_button| window.workCaptionButton(caption_button),
            .reaches_zui, .swallowed => {},
        }
        _ = wayland.wl_display_flush(self.display);
    }

    /// Wheels move in notches, reported before the axis they turn.
    pub fn onPointerAxisNotches(self: *Host, axis: u32, notches: i32) void {
        if (axis > wayland.pointer_axis_horizontal) return;
        self.wheel_notches[axis] = notches;
    }

    /// Positive scrolls toward the end of the content, as zui's wheel does.
    pub fn onPointerAxis(self: *Host, axis: u32, value: f32) void {
        if (axis > wayland.pointer_axis_horizontal) return;
        const notches = self.wheel_notches[axis];
        self.wheel_notches[axis] = null;
        const window = self.pointer_window orelse return;
        if (self.pointer_on_title_bar) return;
        const distance = if (notches) |count| @as(f32, @floatFromInt(count)) * wheel_step * self.surfaceCoordinatesPerUnzoomedUnit(window) else value;
        const delta: [2]f32 = if (axis == wayland.pointer_axis_vertical) .{ 0, distance } else .{ distance, 0 };
        window.deliver(.{ .wheel = .{ .position = self.pointer_position, .delta = delta, .at = self.now() } });
    }

    fn mouseAt(self: *const Host, at: zui.Instant) zui.Pointer {
        return .{ .id = .mouse, .kind = .mouse, .position = self.pointer_position, .at = at };
    }

    fn surfaceCoordinatesPerUnzoomedUnit(self: *const Host, window: *const Window) f32 {
        const pixels_per_surface_coordinate = window.pixelsPerSurfaceCoordinate();
        return (self.forced_scale orelse pixels_per_surface_coordinate) / pixels_per_surface_coordinate;
    }

    /// Takes the keymap as the compositor sent it, or the system's
    /// default for null, which a harness without a seat uses.
    pub fn useKeymap(self: *Host, text: ?[*:0]const u8) error{InvalidKeymap}!void {
        const keymap = if (text) |keymap_text|
            xkb.xkb_keymap_new_from_string(self.xkb_context, keymap_text, xkb.keymap_format_text_v1, 0)
        else
            xkb.xkb_keymap_new_from_names(self.xkb_context, null, 0);
        const new_keymap = keymap orelse return error.InvalidKeymap;
        const state = xkb.xkb_state_new(new_keymap) orelse {
            xkb.xkb_keymap_unref(new_keymap);
            return error.InvalidKeymap;
        };
        if (self.key_state) |old| xkb.xkb_state_unref(old);
        if (self.keymap) |old| xkb.xkb_keymap_unref(old);
        self.keymap = new_keymap;
        self.key_state = state;
    }

    /// The serial of the input event a clipboard write that follows
    /// answers.
    pub fn onInputSerial(self: *Host, serial: u32) void {
        self.latest_input_serial = serial;
    }

    /// The keyboard's focus came to `surface`; until it leaves, keys reach
    /// that surface's window.
    pub fn onKeyboardEnter(self: *Host, surface: ?*Proxy) void {
        const window = self.windowOfSurface(surface) orelse return;
        self.keyboard_window = window;
        window.deliver(.{ .environment = .{ .window_focused = true } });
    }

    pub fn onKeyboardLeave(self: *Host) void {
        self.compose.reset();
        self.modifiers = .{};
        self.key_repeat.held = null;
        const window = self.keyboard_window orelse return;
        self.keyboard_window = null;
        window.deliver(.{ .environment = .{ .window_focused = false } });
    }

    pub fn onModifiers(self: *Host, depressed: u32, latched: u32, locked: u32, group: u32) void {
        const state = self.key_state orelse return;
        _ = xkb.xkb_state_update_mask(state, depressed, latched, locked, 0, 0, group);
        self.modifiers = key_translation.modifiersOf(state);
    }

    /// A key held past the repeat delay repeats until it is released or
    /// another key that repeats is pressed; a modifier pressed meanwhile
    /// leaves it repeating.
    pub fn onKey(self: *Host, evdev_code: u32, pressed: bool) void {
        const at = self.now();
        self.deliverKey(evdev_code, pressed, false, at);
        const repeat = &self.key_repeat;
        if (pressed and repeat.rate > 0 and self.keyboard_window != null and self.keyRepeats(evdev_code)) {
            repeat.held = .{ .evdev_code = evdev_code, .next_at = at.addNanoseconds(repeat.delay_ns) };
        } else if (!pressed) if (repeat.held) |held| if (held.evdev_code == evdev_code) {
            repeat.held = null;
        };
    }

    /// Keys per second and the delay before the first repeat, in
    /// milliseconds; a rate of 0 turns repeating off.
    pub fn onRepeatInfo(self: *Host, rate: i32, delay_ms: i32) void {
        self.key_repeat.rate = @intCast(std.math.clamp(rate, 0, fastest_repeat_rate));
        self.key_repeat.delay_ns = @as(u64, @intCast(@max(delay_ms, 0))) * std.time.ns_per_ms;
        if (self.key_repeat.rate == 0) self.key_repeat.held = null;
    }

    /// When the held key repeats next, or null when none is held.
    pub fn nextRepeatAt(self: *const Host) ?zui.Instant {
        const held = self.key_repeat.held orelse return null;
        return held.next_at;
    }

    fn deliverKey(self: *Host, evdev_code: u32, pressed: bool, repeat: bool, at: zui.Instant) void {
        const window = self.keyboard_window orelse return;
        const key_event: zui.KeyEvent = .{ .key = self.keyOf(evdev_code), .modifiers = self.modifiers, .repeat = repeat, .scancode = evdev_code, .at = at };
        window.deliver(if (pressed) .{ .key_down = key_event } else .{ .key_up = key_event });
        if (pressed) self.typeKey(window, evdev_code, repeat);
    }

    fn keyRepeats(self: *const Host, evdev_code: u32) bool {
        const keymap = self.keymap orelse return false;
        return xkb.xkb_keymap_key_repeats(keymap, evdev_code + xkb.evdev_offset) != 0;
    }

    /// Each repeat is delivered at the instant it was due.
    fn deliverDueRepeats(self: *Host) void {
        const held = if (self.key_repeat.held) |*held| held else return;
        const interval_ns = std.time.ns_per_s / self.key_repeat.rate;
        const now_instant = self.now();
        var delivered: u32 = 0;
        while (!now_instant.isBefore(held.next_at)) : (held.next_at = held.next_at.addNanoseconds(interval_ns)) {
            if (delivered == most_repeats_at_once) {
                held.next_at = now_instant.addNanoseconds(interval_ns);
                break;
            }
            self.deliverKey(held.evdev_code, true, true, held.next_at);
            delivered += 1;
        }
    }

    /// The logical key at an evdev code in the current keymap.
    pub fn keyOf(self: *const Host, evdev_code: u32) zui.Key {
        return key_translation.keyOf(self.keymap, self.key_state, evdev_code);
    }

    fn typeKey(self: *Host, window: *Window, evdev_code: u32, repeat: bool) void {
        const state = self.key_state orelse return;
        var utf8: [64]u8 = undefined;
        if (key_translation.composedText(state, &self.compose, self.modifiers, evdev_code, repeat, &utf8)) |typed| window.deliverText(typed);
    }

    /// What the desktop reports, to every window; a harness calls this as
    /// the buses' replies and signals would.
    pub fn onDesktopReport(self: *Host, report: desktop_bus.Report) void {
        if (self.session.settle(report)) |lifecycle| return self.deliverToEveryWindow(.{ .lifecycle = lifecycle });
        for (&self.windows) |*window| if (window.in_use) window.reportEnvironmentOnceReported();
    }

    /// Which of the desktop's services answered. The settings of one that
    /// did not, or of a bus that could not be reached, as in a container
    /// or under a compositor without a session bus, stay at zui's defaults.
    pub fn environmentSources(self: *const Host) desktop_bus.Sources {
        return self.session.desktop.sources;
    }

    /// Whether this host turns `signal` into a terminate request.
    pub fn handlesSignal(self: *const Host, signal: std.posix.SIG) bool {
        return self.session.handlesSignal(signal);
    }

    fn deliverTerminationSignal(self: *Host) void {
        if (self.session.takeTerminationSignal()) self.deliverToEveryWindow(.{ .lifecycle = .terminate_requested });
    }

    fn applyTextInput(self: *Host) void {
        const window = self.text_input_window orelse return;
        const area = window.requests.text_input orelse return self.text_input.apply(null);
        self.text_input.apply(.covering(area.caret, window.surface_coordinates_per_unit));
    }

    fn applyCursor(self: *Host) void {
        const window = self.pointer_window orelse return;
        const serial = self.pointer_enter_serial orelse return;
        const cursor = if (self.pointer_on_title_bar) TitleBar.cursorOver(TitleBar.kindAt(window.surface_size[0], window.window_chrome.resizable, self.pointer_position)) else window.requests.cursor;
        if (window.applied_cursor == cursor) return;
        if (self.cursor_shape_device) |device| {
            wayland.send(device, wayland.cursor_shape_device_set_shape, .{ serial, cursorShape(cursor) });
        } else if (self.image_cursor) |*image_cursor| {
            const pointer = self.pointer orelse return;
            image_cursor.show(pointer, serial, cursor, window.pixelsPerSurfaceCoordinate());
        } else return;
        window.applied_cursor = cursor;
    }

    /// The cursor the pointer shows, null before it entered a window.
    pub fn shownCursor(self: *const Host) ?zui.Cursor {
        const window = self.pointer_window orelse return null;
        return window.applied_cursor;
    }

    /// wp_cursor_shape_device_v1's shapes, named as CSS names cursors.
    fn cursorShape(cursor: zui.Cursor) u32 {
        return switch (cursor) {
            .default => 1,
            .help => 3,
            .pointer => 4,
            .progress => 5,
            .wait => 6,
            .crosshair => 8,
            .text => 9,
            .move => 13,
            .not_allowed => 15,
            .grab => 16,
            .grabbing => 17,
            .resize_horizontal => 26,
            .resize_vertical => 27,
            .resize_nesw => 28,
            .resize_nwse => 29,
        };
    }

    const Devices = struct { keep_pointer: bool = false, keep_keyboard: bool = false };

    fn releaseDevices(self: *Host, devices: Devices) void {
        if (!devices.keep_pointer) if (self.pointer) |pointer| {
            if (self.cursor_shape_device) |device| wayland.destroy(device, wayland.cursor_shape_device_destroy);
            self.cursor_shape_device = null;
            if (wayland.wl_proxy_get_version(pointer) >= 3) wayland.destroy(pointer, wayland.pointer_release) else wayland.wl_proxy_destroy(pointer);
            self.pointer = null;
            self.pointer_enter_serial = null;
        };
        if (!devices.keep_keyboard) if (self.keyboard) |keyboard| {
            if (wayland.wl_proxy_get_version(keyboard) >= 3) wayland.destroy(keyboard, wayland.keyboard_release) else wayland.wl_proxy_destroy(keyboard);
            self.keyboard = null;
        };
    }

    fn onSeatCapabilities(self: *Host, seat: *Proxy, capabilities: u32) void {
        const has_pointer = capabilities & wayland.seat_capability_pointer != 0;
        const has_keyboard = capabilities & wayland.seat_capability_keyboard != 0;
        self.releaseDevices(.{ .keep_pointer = has_pointer, .keep_keyboard = has_keyboard });
        const version = wayland.wl_proxy_get_version(seat);
        if (has_pointer and self.pointer == null) {
            if (wayland.create(seat, wayland.seat_get_pointer, &wayland.wl_pointer_interface, version, .{wayland.no_id})) |pointer| {
                self.pointer = pointer;
                wayland.addListener(pointer, &pointer_listener, self);
                if (self.globals.cursor_shape_manager) |manager| {
                    self.cursor_shape_device = wayland.create(manager, wayland.cursor_shape_manager_get_pointer, &wayland.cursor_shape_device_interface, 1, .{ wayland.no_id, pointer });
                }
            }
        }
        if (has_keyboard and self.keyboard == null) {
            if (wayland.create(seat, wayland.seat_get_keyboard, &wayland.wl_keyboard_interface, version, .{wayland.no_id})) |keyboard| {
                self.keyboard = keyboard;
                wayland.addListener(keyboard, &keyboard_listener, self);
            }
        }
    }

    fn onKeymap(self: *Host, format: u32, fd: i32, size: u32) void {
        defer _ = linux.close(fd);
        if (format != wayland.keymap_format_xkb_v1 or size == 0) return;
        const mapped = std.posix.mmap(null, size, .{ .READ = true }, .{ .TYPE = .PRIVATE }, fd, 0) catch return;
        defer std.posix.munmap(mapped);
        // The compositor's keymap ends with a 0 byte inside `size`.
        if (mapped[size - 1] != 0) return;
        self.useKeymap(@ptrCast(mapped.ptr)) catch {};
    }

    /// Whether `ext_background_effect_manager_v1` blurs, as its
    /// `capabilities` event says; a change reaches every window.
    pub fn onBackgroundEffectCapabilities(self: *Host, capabilities: u32) void {
        self.blur_offers.background_effect_blurs = capabilities & wayland.background_effect_capability_blur != 0;
        for (&self.windows) |*window| if (window.in_use) window.reportEnvironmentOnceReported();
    }

    /// Which clock `wp_presentation` reports times on.
    pub fn onPresentationClock(self: *Host, clock_id: u32) void {
        self.presentation_clock_is_monotonic = clock_id == @intFromEnum(linux.CLOCK.MONOTONIC);
    }

    /// The instant a frame was shown at, from its feedback's time.
    fn presentedAt(self: *const Host, seconds_high: u32, seconds_low: u32, nanoseconds: u32) zui.Instant {
        if (!self.presentation_clock_is_monotonic) return self.now();
        const seconds = (@as(u64, seconds_high) << 32) | seconds_low;
        return .fromNanoseconds(seconds *| std.time.ns_per_s +| nanoseconds);
    }

    fn onGlobal(self: *Host, registry: *Proxy, name: u32, interface_name: []const u8, version: u32) void {
        const Wanted = struct { interface: *const wayland.Interface, slot: *?*Proxy, highest_version: u32 };
        const wanted = [_]Wanted{
            .{ .interface = &wayland.wl_compositor_interface, .slot = &self.globals.compositor, .highest_version = 6 },
            .{ .interface = &wayland.xdg_wm_base_interface, .slot = &self.globals.wm_base, .highest_version = 1 },
            .{ .interface = &wayland.wl_seat_interface, .slot = &self.globals.seat, .highest_version = 5 },
            .{ .interface = &wayland.wl_shm_interface, .slot = &self.globals.shm, .highest_version = 1 },
            .{ .interface = &wayland.wl_subcompositor_interface, .slot = &self.globals.subcompositor, .highest_version = 1 },
            .{ .interface = &wayland.cursor_shape_manager_interface, .slot = &self.globals.cursor_shape_manager, .highest_version = 1 },
            .{ .interface = &wayland.wl_data_device_manager_interface, .slot = &self.globals.data_device_manager, .highest_version = 3 },
            .{ .interface = &wayland.viewporter_interface, .slot = &self.globals.viewporter, .highest_version = 1 },
            .{ .interface = &wayland.fractional_scale_manager_interface, .slot = &self.globals.fractional_scale_manager, .highest_version = 1 },
            .{ .interface = &wayland.text_input_manager_interface, .slot = &self.globals.text_input_manager, .highest_version = 1 },
            .{ .interface = &wayland.decoration_manager_interface, .slot = &self.globals.decoration_manager, .highest_version = 1 },
            .{ .interface = &wayland.presentation_interface, .slot = &self.globals.presentation, .highest_version = 1 },
        };
        for (wanted) |global| {
            if (global.slot.* != null or !std.mem.eql(u8, interface_name, std.mem.span(global.interface.name))) continue;
            if (self.ignored_globals.decoration_manager and global.slot == &self.globals.decoration_manager) continue;
            if (self.ignored_globals.cursor_shape_manager and global.slot == &self.globals.cursor_shape_manager) continue;
            global.slot.* = wayland.bind(registry, name, global.interface, @min(version, global.highest_version));
        }
        if (self.forced_blur_offers == null) self.bindBlurManager(registry, name, interface_name);
    }

    fn bindBlurManager(self: *Host, registry: *Proxy, name: u32, interface_name: []const u8) void {
        const globals = &self.globals;
        if (globals.background_effect_manager == null and std.mem.eql(u8, interface_name, std.mem.span(wayland.background_effect_manager_interface.name))) {
            const manager = wayland.bind(registry, name, &wayland.background_effect_manager_interface, 1) orelse return;
            globals.background_effect_manager = manager;
            wayland.addListener(manager, &background_effect_manager_listener, self);
        } else if (globals.kde_blur_manager == null and std.mem.eql(u8, interface_name, std.mem.span(wayland.kde_blur_manager_interface.name))) {
            globals.kde_blur_manager = wayland.bind(registry, name, &wayland.kde_blur_manager_interface, 1);
            self.blur_offers.kde_blur = globals.kde_blur_manager != null;
        }
    }

    fn hostFrom(data: ?*anyopaque) *Host {
        return @ptrCast(@alignCast(data.?));
    }

    fn windowFrom(data: ?*anyopaque) *Window {
        return @ptrCast(@alignCast(data.?));
    }

    const registry_listener: wayland.RegistryListener = .{
        .global = struct {
            fn global(data: ?*anyopaque, registry: ?*Proxy, name: u32, interface_name: [*:0]const u8, version: u32) callconv(.c) void {
                hostFrom(data).onGlobal(registry.?, name, std.mem.span(interface_name), version);
            }
        }.global,
        .global_remove = struct {
            fn globalRemove(_: ?*anyopaque, _: ?*Proxy, _: u32) callconv(.c) void {}
        }.globalRemove,
    };

    const wm_base_listener: wayland.XdgWmBaseListener = .{
        .ping = struct {
            fn ping(_: ?*anyopaque, wm_base: ?*Proxy, serial: u32) callconv(.c) void {
                wayland.send(wm_base.?, wayland.xdg_wm_base_pong, .{serial});
            }
        }.ping,
    };

    const xdg_surface_listener: wayland.XdgSurfaceListener = .{
        .configure = struct {
            fn configure(data: ?*anyopaque, _: ?*Proxy, serial: u32) callconv(.c) void {
                windowFrom(data).onConfigure(serial);
            }
        }.configure,
    };

    const toplevel_listener: wayland.XdgToplevelListener = .{
        .configure = struct {
            fn configure(data: ?*anyopaque, _: ?*Proxy, width: i32, height: i32, states: ?*wayland.Array) callconv(.c) void {
                windowFrom(data).onToplevelConfigure(width, height, wayland.Array.slice(states, u32));
            }
        }.configure,
        .close = struct {
            fn close(data: ?*anyopaque, _: ?*Proxy) callconv(.c) void {
                windowFrom(data).onClose();
            }
        }.close,
    };

    const background_effect_manager_listener: wayland.BackgroundEffectManagerListener = .{
        .capabilities = struct {
            fn capabilities(data: ?*anyopaque, _: ?*Proxy, flags: u32) callconv(.c) void {
                hostFrom(data).onBackgroundEffectCapabilities(flags);
            }
        }.capabilities,
    };

    const toplevel_decoration_listener: wayland.ToplevelDecorationListener = .{
        .configure = struct {
            fn configure(data: ?*anyopaque, _: ?*Proxy, mode: u32) callconv(.c) void {
                windowFrom(data).onDecorationConfigure(@enumFromInt(mode));
            }
        }.configure,
    };

    const frame_callback_listener: wayland.CallbackListener = .{
        .done = struct {
            fn done(data: ?*anyopaque, _: ?*Proxy, _: u32) callconv(.c) void {
                windowFrom(data).onFrameDone();
            }
        }.done,
    };

    const presentation_listener: wayland.PresentationListener = .{
        .clock_id = struct {
            fn clockId(data: ?*anyopaque, _: ?*Proxy, clock_id: u32) callconv(.c) void {
                hostFrom(data).onPresentationClock(clock_id);
            }
        }.clockId,
    };

    const presentation_feedback_listener: wayland.PresentationFeedbackListener = .{
        .sync_output = ignoreOutput,
        .presented = struct {
            fn presented(data: ?*anyopaque, feedback: ?*Proxy, seconds_high: u32, seconds_low: u32, nanoseconds: u32, refresh_ns: u32, _: u32, _: u32, _: u32) callconv(.c) void {
                const window = windowFrom(data);
                window.onFramePresented(feedback.?, window.host.presentedAt(seconds_high, seconds_low, nanoseconds), refresh_ns);
            }
        }.presented,
        .discarded = struct {
            fn discarded(data: ?*anyopaque, feedback: ?*Proxy) callconv(.c) void {
                windowFrom(data).onFrameDiscarded(feedback.?);
            }
        }.discarded,
    };

    const surface_listener: wayland.SurfaceListener = .{
        .enter = ignoreOutput,
        .leave = ignoreOutput,
        .preferred_buffer_scale = struct {
            fn preferredBufferScale(data: ?*anyopaque, _: ?*Proxy, factor: i32) callconv(.c) void {
                windowFrom(data).onPreferredBufferScale(factor);
            }
        }.preferredBufferScale,
        .preferred_buffer_transform = struct {
            fn preferredBufferTransform(_: ?*anyopaque, _: ?*Proxy, _: u32) callconv(.c) void {}
        }.preferredBufferTransform,
    };

    fn ignoreOutput(_: ?*anyopaque, _: ?*Proxy, _: ?*Proxy) callconv(.c) void {}

    const fractional_scale_listener: wayland.FractionalScaleListener = .{
        .preferred_scale = struct {
            fn preferredScale(data: ?*anyopaque, _: ?*Proxy, scale_120ths: u32) callconv(.c) void {
                windowFrom(data).onPreferredFractionalScale(scale_120ths);
            }
        }.preferredScale,
    };

    const data_device_listener: wayland.DataDeviceListener = .{
        .data_offer = struct {
            fn dataOffer(data: ?*anyopaque, _: ?*Proxy, offer: ?*Proxy) callconv(.c) void {
                hostFrom(data).data_device.onDataOffer(offer.?);
            }
        }.dataOffer,
        .enter = struct {
            fn enter(data: ?*anyopaque, _: ?*Proxy, serial: u32, surface: ?*Proxy, x: wayland.Fixed, y: wayland.Fixed, offer: ?*Proxy) callconv(.c) void {
                hostFrom(data).onDragEnter(serial, surface, offer, .{ wayland.fixedToFloat(x), wayland.fixedToFloat(y) });
            }
        }.enter,
        .leave = struct {
            fn leave(data: ?*anyopaque, _: ?*Proxy) callconv(.c) void {
                hostFrom(data).onDragLeave();
            }
        }.leave,
        .motion = struct {
            fn motion(data: ?*anyopaque, _: ?*Proxy, _: u32, x: wayland.Fixed, y: wayland.Fixed) callconv(.c) void {
                hostFrom(data).onDragMotion(.{ wayland.fixedToFloat(x), wayland.fixedToFloat(y) });
            }
        }.motion,
        .drop = struct {
            fn drop(data: ?*anyopaque, _: ?*Proxy) callconv(.c) void {
                hostFrom(data).onDrop();
            }
        }.drop,
        .selection = struct {
            fn selection(data: ?*anyopaque, _: ?*Proxy, offer: ?*Proxy) callconv(.c) void {
                hostFrom(data).data_device.onSelection(offer);
            }
        }.selection,
    };

    const text_input_listener: wayland.TextInputListener = .{
        .enter = struct {
            fn enter(data: ?*anyopaque, _: ?*Proxy, surface: ?*Proxy) callconv(.c) void {
                hostFrom(data).onTextInputEnter(surface);
            }
        }.enter,
        .leave = struct {
            fn leave(data: ?*anyopaque, _: ?*Proxy, surface: ?*Proxy) callconv(.c) void {
                hostFrom(data).onTextInputLeave(surface);
            }
        }.leave,
        .preedit_string = struct {
            fn preeditString(data: ?*anyopaque, _: ?*Proxy, utf8: ?[*:0]const u8, cursor_begin: i32, cursor_end: i32) callconv(.c) void {
                hostFrom(data).onPreeditString(if (utf8) |text| std.mem.span(text) else null, cursor_begin, cursor_end);
            }
        }.preeditString,
        .commit_string = struct {
            fn commitString(data: ?*anyopaque, _: ?*Proxy, utf8: ?[*:0]const u8) callconv(.c) void {
                hostFrom(data).onCommitString(if (utf8) |text| std.mem.span(text) else null);
            }
        }.commitString,
        .delete_surrounding_text = struct {
            fn ignoredSinceNoSurroundingTextIsSent(_: ?*anyopaque, _: ?*Proxy, _: u32, _: u32) callconv(.c) void {}
        }.ignoredSinceNoSurroundingTextIsSent,
        .done = struct {
            fn done(data: ?*anyopaque, _: ?*Proxy, serial: u32) callconv(.c) void {
                hostFrom(data).onTextInputDone(serial);
            }
        }.done,
    };

    const seat_listener: wayland.SeatListener = .{
        .capabilities = struct {
            fn capabilities(data: ?*anyopaque, seat: ?*Proxy, flags: u32) callconv(.c) void {
                hostFrom(data).onSeatCapabilities(seat.?, flags);
            }
        }.capabilities,
        .name = struct {
            fn name(_: ?*anyopaque, _: ?*Proxy, _: [*:0]const u8) callconv(.c) void {}
        }.name,
    };

    const pointer_listener: wayland.PointerListener = .{
        .enter = struct {
            fn enter(data: ?*anyopaque, _: ?*Proxy, serial: u32, surface: ?*Proxy, x: wayland.Fixed, y: wayland.Fixed) callconv(.c) void {
                hostFrom(data).onPointerEnter(surface, serial, .{ wayland.fixedToFloat(x), wayland.fixedToFloat(y) });
            }
        }.enter,
        .leave = struct {
            fn leave(data: ?*anyopaque, _: ?*Proxy, _: u32, _: ?*Proxy) callconv(.c) void {
                hostFrom(data).onPointerLeave();
            }
        }.leave,
        .motion = struct {
            fn motion(data: ?*anyopaque, _: ?*Proxy, _: u32, x: wayland.Fixed, y: wayland.Fixed) callconv(.c) void {
                hostFrom(data).onPointerMotion(.{ wayland.fixedToFloat(x), wayland.fixedToFloat(y) });
            }
        }.motion,
        .button = struct {
            fn button(data: ?*anyopaque, _: ?*Proxy, serial: u32, _: u32, evdev_button: u32, state: u32) callconv(.c) void {
                hostFrom(data).onInputSerial(serial);
                hostFrom(data).onPointerButton(evdev_button, state == wayland.pointer_button_pressed);
            }
        }.button,
        .axis = struct {
            fn axis(data: ?*anyopaque, _: ?*Proxy, _: u32, which: u32, value: wayland.Fixed) callconv(.c) void {
                hostFrom(data).onPointerAxis(which, wayland.fixedToFloat(value));
            }
        }.axis,
        .frame = struct {
            fn frame(_: ?*anyopaque, _: ?*Proxy) callconv(.c) void {}
        }.frame,
        .axis_source = struct {
            fn axisSource(_: ?*anyopaque, _: ?*Proxy, _: u32) callconv(.c) void {}
        }.axisSource,
        .axis_stop = struct {
            fn axisStop(_: ?*anyopaque, _: ?*Proxy, _: u32, _: u32) callconv(.c) void {}
        }.axisStop,
        .axis_discrete = struct {
            fn axisDiscrete(data: ?*anyopaque, _: ?*Proxy, which: u32, notches: i32) callconv(.c) void {
                hostFrom(data).onPointerAxisNotches(which, notches);
            }
        }.axisDiscrete,
    };

    const keyboard_listener: wayland.KeyboardListener = .{
        .keymap = struct {
            fn keymap(data: ?*anyopaque, _: ?*Proxy, format: u32, fd: i32, size: u32) callconv(.c) void {
                hostFrom(data).onKeymap(format, fd, size);
            }
        }.keymap,
        .enter = struct {
            fn enter(data: ?*anyopaque, _: ?*Proxy, serial: u32, surface: ?*Proxy, _: ?*wayland.Array) callconv(.c) void {
                hostFrom(data).onInputSerial(serial);
                hostFrom(data).onKeyboardEnter(surface);
            }
        }.enter,
        .leave = struct {
            fn leave(data: ?*anyopaque, _: ?*Proxy, _: u32, _: ?*Proxy) callconv(.c) void {
                hostFrom(data).onKeyboardLeave();
            }
        }.leave,
        .key = struct {
            fn key(data: ?*anyopaque, _: ?*Proxy, serial: u32, _: u32, evdev_code: u32, state: u32) callconv(.c) void {
                hostFrom(data).onInputSerial(serial);
                hostFrom(data).onKey(evdev_code, state == wayland.keyboard_key_pressed);
            }
        }.key,
        .modifiers = struct {
            fn modifiers(data: ?*anyopaque, _: ?*Proxy, _: u32, depressed: u32, latched: u32, locked: u32, group: u32) callconv(.c) void {
                hostFrom(data).onModifiers(depressed, latched, locked, group);
            }
        }.modifiers,
        .repeat_info = struct {
            fn repeatInfo(data: ?*anyopaque, _: ?*Proxy, rate: i32, delay_ms: i32) callconv(.c) void {
                hostFrom(data).onRepeatInfo(rate, delay_ms);
            }
        }.repeatInfo,
    };
};
