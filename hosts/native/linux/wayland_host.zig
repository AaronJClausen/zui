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
const HostTitleBar = @import("host_title_bar.zig").HostTitleBar;
const material = @import("material.zig");
const session_module = @import("session.zig");
const Session = session_module.Session;
const session_services = @import("session_services.zig");
const DesktopSettings = session_module.DesktopSettings;
const ReportedEnvironment = session_module.ReportedEnvironment;
const deliverInteractionChanges = session_module.deliverInteractionChanges;
const Inbox = @import("../shared/inbox.zig").Inbox;
const InteractionSettings = @import("../shared/interaction_settings.zig").InteractionSettings;
const OutsideDrag = @import("../shared/outside_drag.zig").OutsideDrag;
const ApplicationVisibility = @import("../shared/application_visibility.zig").ApplicationVisibility;
const TextSession = @import("../shared/text_session.zig").TextSession;
const field_defaults = @import("../shared/field_defaults.zig");
const earlier = @import("../shared/refresh_timing.zig").earlier;
const frame_pacing = @import("frame_pacing.zig");
const key_translation = @import("keyboard.zig");

const Proxy = wayland.Proxy;

/// zui's host on Wayland. Must not move after `init`: listeners and the signal
/// handler point into it.
pub const WaylandHost = struct {
    const Host = WaylandHost;
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.wayland);
    pub const zui_capabilities: zui.HostCapabilities = .{ .windows = .many, .system_material = true, .custom_title_bar = true };

    pub const max_windows = 4;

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

    pub const zuiFileWatch = session_services.FileWatch(Host);
    pub const zuiOpenUrl = session_services.OpenUrl(Host);
    pub const zuiNotifications = session_services.Notifications(Host);
    pub const zuiFileDialogs = session_services.FileDialogs(Host);

    io: std.Io,
    forced_scale: ?f32 = null,
    forced_bus_addresses: ?desktop_bus.Addresses = null,
    service_fake: ?*services.ServiceFake = null,
    system_material_unavailable: bool = false,
    forced_blur_offers: ?material.BlurOffers = null,
    ignored_globals: IgnoredGlobals = .{},

    display: *wayland.Display,
    display_error: ?i32,
    registry: *Proxy,
    globals: Globals,
    /// `now` reads `CLOCK_MONOTONIC`. On another clock, a frame shown takes the
    /// instant its report arrives.
    presentation_clock_is_monotonic: bool = false,
    blur_offers: material.BlurOffers,
    pointer: ?*Proxy,
    keyboard_device: ?*Proxy,
    cursor_shape_device: ?*Proxy,
    image_cursor: ?cursor_images.ImageCursor,
    host_title_bar_memory: ?HostTitleBarMemory,
    keyboard: key_translation.Keyboard,

    windows: [max_windows]Window,
    next_window_id: u32,
    pointer_window: ?*Window,
    keyboard_window: ?*Window,
    text_input_window: ?*Window,
    /// Outlives the drag, whose dropped data arrives later.
    drag_window: ?*Window,

    pointer_on_host_title_bar: bool,
    /// In the surface coordinates of `pointer_window`, or of its host title bar.
    pointer_position: [2]f32,
    held_buttons: zui.Buttons,
    pointer_enter_serial: ?u32,
    latest_input_serial: u32,
    /// In the surface coordinates of `drag_window`.
    outside_drag: OutsideDrag,
    wheel_frame: WheelFrame,
    touchpad_scrolls: [2]bool,
    visibility: ApplicationVisibility,
    key_repeat: KeyRepeat,

    data_device: data_device.DataDevice,
    text_input: text_input.TextInput,
    session: Session,

    const app_id = "zui";
    const HostTitleBarMemory = HostTitleBar.Memory(max_windows);

    /// Names globals to leave unbound, such as `xdg-decoration,cursor-shape`.
    pub const ignore_variable = "ZUI_HOST_WAYLAND_IGNORE";

    pub const IgnoredGlobals = struct {
        decoration_manager: bool = false,
        cursor_shape_manager: bool = false,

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
    const most_repeats_at_once = 4;
    const highest_keys_per_second = 1000;

    /// What the events of one `wl_pointer.frame` say of the wheel, each pair by
    /// `wl_pointer.axis`.
    const WheelFrame = struct {
        source: ?wayland.PointerAxisSource = null,
        notches: [2]?f32 = .{ null, null },
        distance: [2]?f32 = .{ null, null },
        stopped: [2]bool = .{ false, false },

        fn unit(self: *const WheelFrame) zui.WheelUnit {
            return if (self.notches[0] != null or self.notches[1] != null) .steps else .units;
        }

        fn delta(self: *const WheelFrame) [2]f32 {
            const moved = if (self.unit() == .steps) &self.notches else &self.distance;
            return .{ moved[wayland.pointer_axis_horizontal] orelse 0, moved[wayland.pointer_axis_vertical] orelse 0 };
        }

        fn device(self: *const WheelFrame) zui.WheelDevice {
            if (self.unit() == .steps) return .wheel;
            return switch (self.source orelse return .unknown) {
                .wheel, .wheel_tilt => .wheel,
                .finger => .touchpad,
                .continuous, _ => .unknown,
            };
        }
    };

    const KeyRepeat = struct {
        /// Compositors send no `repeat_info` before wl_keyboard version 4.
        keys_per_second: u32 = 25,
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

    pub const Window = struct {
        host: *Host,
        id: zui.WindowId = .main,
        in_use: bool = false,
        surface: *Proxy = undefined,
        xdg_surface: ?*Proxy = null,
        toplevel: ?*Proxy = null,
        fractional_scale: ?*Proxy = null,
        viewport: ?*Proxy = null,

        inbox: Inbox = .{},
        changed_since_poll: bool = false,
        closed: bool = false,
        configured: bool = false,
        configured_suspended: bool = false,
        suspended: bool = false,
        terminate_delivered: bool = false,
        surface_size: [2]u32 = .{ 0, 0 },
        configured_size: ?[2]u32 = null,
        buffer_scale: i32 = 1,
        /// In 120ths. Once set, the buffer scale stays 1 and the viewport sizes the surface.
        preferred_fractional_scale: ?u32 = null,
        viewport_destination: ?[2]u32 = null,
        surface_coordinates_per_unit: f32 = 1,
        requested_cursor: zui.Cursor = .default,
        text_session: ?TextSession = null,
        input_method_changed_text: bool = false,
        composing: bool = false,
        applied_cursor: ?zui.Cursor = null,
        window_chrome: chrome.WindowChrome = .{},
        host_title_bar: ?HostTitleBar = null,
        window_geometry: ?[4]i32 = null,
        window_material: material.WindowMaterial = .{},
        reported_environment: ?ReportedEnvironment = null,
        reported_interaction: InteractionSettings = .{},
        frame_lock: std.Io.Mutex = .init,
        frame_callback: ?*Proxy = null,
        /// No frame callback comes for a surface never shown.
        frame_answers: frame_pacing.FrameAnswers = .{},
        feedbacks_in_flight: [feedback_capacity]FeedbackInFlight = @splat(.{}),
        frames_without_feedback: u32 = 0,
        shown: ?zui.FrameShown = null,
        last_presented_at: ?zui.Instant = null,
        /// 0 when unknown.
        refresh_ns: u64 = 0,

        pub const feedback_capacity = 4;

        pub const FeedbackInFlight = struct {
            proxy: ?*Proxy = null,
            frame: u64 = 0,
        };

        fn deliver(self: *Window, event: zui.Event) void {
            self.inbox.push(event);
            self.changed_since_poll = true;
        }

        /// Without the poll after a terminate request, a wait would never end: a hidden
        /// window's frames are held until the compositor answers one.
        fn awaitsPollAtOnce(self: *const Window) bool {
            return self.in_use and (self.closed or self.terminate_delivered);
        }

        fn deliverText(self: *Window, utf8: []const u8) void {
            self.inbox.pushText(utf8);
            self.composing = false;
            self.changed_since_poll = true;
        }

        fn deliverPreedit(self: *Window, preedit: TextSession.Preedit) void {
            const session = if (self.text_session) |*session| session else return;
            self.inbox.pushComposition(session.composition(preedit, self.host.now()));
            self.composing = preedit.text.len > 0;
            self.changed_since_poll = true;
        }

        fn endComposition(self: *Window) void {
            self.composing = false;
            self.inbox.pushComposition(.{ .field = if (self.text_session) |session| session.field else 0, .text = "", .caret = 0, .at = self.host.now() });
            self.changed_since_poll = true;
        }

        pub fn pixelsPerSurfaceCoordinate(self: *const Window) f32 {
            if (self.preferred_fractional_scale) |scale_120ths| return @as(f32, @floatFromInt(scale_120ths)) / wayland.fractional_scale_denominator;
            return @floatFromInt(self.buffer_scale);
        }

        pub fn bufferSize(self: *const Window) [2]u32 {
            const pixels_per_surface_coordinate = self.pixelsPerSurfaceCoordinate();
            var size: [2]u32 = undefined;
            for (&size, self.surface_size) |*pixels, coordinates| pixels.* = std.math.lossyCast(u32, @round(@as(f32, @floatFromInt(coordinates)) * pixels_per_surface_coordinate));
            return size;
        }

        /// The renderer's next commit applies it.
        fn sizeViewport(self: *Window) void {
            if (self.preferred_fractional_scale == null) return;
            const viewport = self.viewport orelse return;
            if (std.meta.eql(self.viewport_destination, @as(?[2]u32, self.surface_size))) return;
            self.viewport_destination = self.surface_size;
            wayland.send(viewport, wayland.viewport_set_destination, .{ @as(i32, @intCast(self.surface_size[0])), @as(i32, @intCast(self.surface_size[1])) });
        }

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

        /// The first full report covers earlier changes.
        fn reportEnvironmentChanges(self: *Window) void {
            if (self.reported_environment != null) self.reportEnvironment(self.host.session.settings);
        }

        fn reportEnvironment(self: *Window, settings: DesktopSettings) void {
            const current: ReportedEnvironment = .of(settings, .{
                .shows_material = self.showsBlur(),
                .custom_title_bar = self.window_chrome.isCustom(),
                .fullscreen = self.window_chrome.fullscreen,
                .maximized = self.window_chrome.maximized,
            });
            if (ReportedEnvironment.deliverChanges(self.reported_environment, current, &self.inbox)) self.changed_since_poll = true;
            self.reported_environment = current;
            if (deliverInteractionChanges(&self.reported_interaction, &settings.interaction, &self.inbox)) self.changed_since_poll = true;
            self.window_chrome.presses.double_click_seconds = settings.doubleClickSeconds();
            if (self.host_title_bar) |*bar| bar.presses.double_click_seconds = settings.doubleClickSeconds();
        }

        fn showsBlur(self: *const Window) bool {
            const protocol = self.window_material.protocol orelse return false;
            return self.host.blur_offers.offers(protocol);
        }

        fn coverWithBlur(self: *Window) void {
            self.window_material.cover(self.host.globals.compositor.?, self.surface_size);
        }

        fn prepareCommit(self: *Window, frame: u64, at: zui.Instant) void {
            self.frame_lock.lockUncancelable(self.host.io);
            defer self.frame_lock.unlock(self.host.io);
            if (self.frame_callback == null) {
                if (wayland.create(self.surface, wayland.surface_frame, &wayland.wl_callback_interface, 1, .{wayland.no_id})) |callback| {
                    wayland.addListener(callback, &frame_callback_listener, self);
                    self.frame_callback = callback;
                }
            }
            self.frame_answers.presented(at);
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

        fn pacingFacts(self: *Window) frame_pacing.WindowFacts {
            self.frame_lock.lockUncancelable(self.host.io);
            defer self.frame_lock.unlock(self.host.io);
            return .{
                .awaits_poll_at_once = self.awaitsPollAtOnce(),
                .changed_since_poll = self.changed_since_poll,
                .held_until = self.frame_answers.heldUntil(),
            };
        }

        fn takesFrame(self: *Window, now_instant: zui.Instant) bool {
            if (self.awaitsPollAtOnce()) return true;
            self.frame_lock.lockUncancelable(self.host.io);
            defer self.frame_lock.unlock(self.host.io);
            return self.frame_answers.takesFrame(now_instant, self.changed_since_poll);
        }

        fn nextRefreshAfter(self: *const Window, instant: zui.Instant) ?zui.Instant {
            const presented_at = self.last_presented_at orelse return null;
            return frame_pacing.nextRefreshAfter(.{ .refresh_at = presented_at, .refresh_ns = self.refresh_ns }, instant);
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
            if (self.host_title_bar) |*bar| bar.close();
            self.host_title_bar = null;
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

        pub fn onConfigure(self: *Window, serial: u32) void {
            if (self.xdg_surface) |xdg_surface| wayland.send(xdg_surface, wayland.xdg_surface_ack_configure, .{serial});
            if (self.configured_size) |size| {
                const bar_height: u32 = if (self.host_title_bar != null) HostTitleBar.height else 0;
                self.surface_size = .{ size[0], @max(size[1] -| bar_height, 1) };
            }
            self.configured = true;
            self.suspended = self.configured_suspended;
            self.host.reportVisibility();
            self.deliver(.redraw);
            if (self.window_chrome.applyConfigure()) self.reportEnvironmentChanges();
            self.host.updateWindowGeometryAndHostTitleBar(self);
        }

        pub fn onToplevelConfigure(self: *Window, width: i32, height: i32, states: []const u32) void {
            self.configured_size = if (width > 0 and height > 0) .{ @intCast(width), @intCast(height) } else null;
            self.window_chrome.configured_maximized = chrome.statesHold(states, .maximized);
            self.window_chrome.configured_fullscreen = chrome.statesHold(states, .fullscreen);
            self.configured_suspended = chrome.statesHold(states, .suspended);
        }

        pub fn onDecorationConfigure(self: *Window, mode: chrome.DecorationMode) void {
            const was_custom = self.window_chrome.isCustom();
            self.window_chrome.onDecorationMode(mode);
            if (was_custom != self.window_chrome.isCustom()) self.reportEnvironmentChanges();
            self.host.openOrCloseHostTitleBar(self);
        }

        pub fn onClose(self: *Window) void {
            self.closed = true;
            self.changed_since_poll = true;
        }

        pub fn onFrameDone(self: *Window) void {
            self.frame_lock.lockUncancelable(self.host.io);
            defer self.frame_lock.unlock(self.host.io);
            if (self.frame_callback) |callback| wayland.wl_proxy_destroy(callback);
            self.frame_callback = null;
            self.frame_answers.answered();
        }

        pub fn onFramePresented(self: *Window, feedback: *Proxy, at: zui.Instant, refresh_ns: u32) void {
            const frame = self.releaseFeedback(feedback) orelse return;
            self.shown = .{ .frame = frame, .at = at };
            self.last_presented_at = at;
            self.refresh_ns = refresh_ns;
        }

        pub fn onFrameDiscarded(self: *Window, feedback: *Proxy) void {
            _ = self.releaseFeedback(feedback);
        }

        pub fn onPreferredBufferScale(self: *Window, factor: i32) void {
            if (self.preferred_fractional_scale != null) return;
            if (factor < 1 or factor == self.buffer_scale) return;
            self.buffer_scale = factor;
            if (wayland.wl_proxy_get_version(self.surface) >= 3) wayland.send(self.surface, wayland.surface_set_buffer_scale, .{factor});
            self.changed_since_poll = true;
        }

        pub fn onPreferredFractionalScale(self: *Window, scale_120ths: u32) void {
            if (scale_120ths == 0 or self.preferred_fractional_scale == scale_120ths) return;
            if (self.buffer_scale != 1 and wayland.wl_proxy_get_version(self.surface) >= 3) wayland.send(self.surface, wayland.surface_set_buffer_scale, .{@as(i32, 1)});
            self.buffer_scale = 1;
            self.preferred_fractional_scale = scale_120ths;
            self.changed_since_poll = true;
        }
    };

    /// Call before `init` on a host made from undefined memory.
    pub fn setFieldsToDefaults(self: *Host) void {
        field_defaults.setToDefaults(Host, self);
    }

    pub fn init(self: *Host, io: std.Io, options: zui.WindowOptions) !void {
        const display = wayland.wl_display_connect(null) orelse return error.NoWaylandDisplay;
        errdefer wayland.wl_display_disconnect(display);
        const forced_scale = self.forced_scale;
        const forced_bus_addresses = self.forced_bus_addresses;
        const service_fake = self.service_fake;
        const system_material_unavailable = self.system_material_unavailable;
        const forced_blur_offers = self.forced_blur_offers;
        const ignored_globals = self.ignored_globals.with(if (std.c.getenv(ignore_variable)) |value| std.mem.span(value) else null);
        self.* = .{
            .io = io,
            .forced_scale = forced_scale,
            .forced_bus_addresses = forced_bus_addresses,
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
            .keyboard_device = null,
            .cursor_shape_device = null,
            .image_cursor = null,
            .host_title_bar_memory = null,
            .keyboard = try .open(),
            .windows = @splat(.{ .host = self }),
            .next_window_id = @intFromEnum(zui.WindowId.main) + 1,
            .pointer_window = null,
            .pointer_on_host_title_bar = false,
            .keyboard_window = null,
            .text_input_window = null,
            .drag_window = null,
            .pointer_position = .{ 0, 0 },
            .held_buttons = .{},
            .pointer_enter_serial = null,
            .latest_input_serial = 0,
            .outside_drag = .{},
            .wheel_frame = .{},
            .touchpad_scrolls = .{ false, false },
            .visibility = .{},
            .key_repeat = .{},
            .data_device = .{ .io = io },
            .text_input = .{},
            .session = undefined,
        };
        errdefer self.keyboard.close();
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

        // Two round trips: the seat's devices, then their keymap.
        try self.openWindowIn(&self.windows[0], .main, options, 2);

        self.session.connectDesktop(self.forced_bus_addresses, self);
        for (&self.windows) |*window| if (window.in_use) window.reportEnvironment(self.session.settings);
        self.session.handleTerminationSignals();
    }

    pub fn zuiOpenWindow(self: *Host, options: zui.WindowOptions) zui.OpenWindowError!zui.WindowId {
        const window = for (&self.windows) |*window| {
            if (!window.in_use) break window;
        } else return error.TooManyWindows;
        const id: zui.WindowId = @enumFromInt(self.next_window_id);
        self.openWindowIn(window, id, options, 0) catch return error.WindowNotCreated;
        self.next_window_id += 1;
        self.reportVisibility();
        window.reportEnvironment(self.session.settings);
        return id;
    }

    pub fn zuiCloseWindow(self: *Host, id: zui.WindowId) void {
        const window = self.windowById(id) orelse return;
        if (self.pointer_window == window) {
            self.pointer_window = null;
            self.pointer_on_host_title_bar = false;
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
        self.reportVisibility();
        _ = wayland.wl_display_flush(self.display);
    }

    pub fn desktopSession(self: *Host) *Session {
        return &self.session;
    }

    pub fn hasOpenWindow(self: *Host, id: zui.WindowId) bool {
        const window = self.windowById(id) orelse return false;
        return !window.closed;
    }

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
        for (&self.windows) |*window| if (window.in_use) if (window.host_title_bar) |bar| if (bar.surface == entered) return window;
        return null;
    }

    fn openOrCloseHostTitleBar(self: *Host, window: *Window) void {
        const wanted = window.needsHostTitleBar();
        if (wanted == (window.host_title_bar != null)) return;
        if (wanted) {
            const compositor = self.globals.compositor orelse return;
            const subcompositor = self.globals.subcompositor orelse return;
            if (self.host_title_bar_memory == null) return;
            const index = for (&self.windows, 0..) |*slot, index| {
                if (slot == window) break index;
            } else unreachable;
            window.host_title_bar = HostTitleBar.open(compositor, subcompositor, window.surface, index) orelse return;
            window.host_title_bar.?.presses.double_click_seconds = self.session.settings.doubleClickSeconds();
        } else {
            window.host_title_bar.?.close();
            window.host_title_bar = null;
            if (self.pointer_window == window) self.pointer_on_host_title_bar = false;
        }
        self.updateWindowGeometryAndHostTitleBar(window);
    }

    fn updateWindowGeometryAndHostTitleBar(self: *Host, window: *Window) void {
        const xdg_surface = window.xdg_surface orelse return;
        const bar_height: i32 = if (window.host_title_bar != null) HostTitleBar.height else 0;
        const width: i32 = @intCast(window.surface_size[0]);
        const height: i32 = @intCast(window.surface_size[1]);
        const geometry: [4]i32 = .{ 0, -bar_height, width, height + bar_height };
        if (window.host_title_bar != null or window.window_geometry != null) {
            if (!std.meta.eql(window.window_geometry, @as(?[4]i32, geometry))) {
                window.window_geometry = geometry;
                wayland.send(xdg_surface, wayland.xdg_surface_set_window_geometry, .{ geometry[0], geometry[1], geometry[2], geometry[3] });
            }
        }
        const bar = if (window.host_title_bar) |*bar| bar else return;
        const memory = if (self.host_title_bar_memory) |*memory| memory else return;
        bar.draw(memory, .{
            .width = window.surface_size[0],
            .scale = shm.bufferScaleFor(bar.surface, window.pixelsPerSurfaceCoordinate(), HostTitleBar.largest_scale),
            .theme = self.session.settings.theme,
            .resizable = window.window_chrome.resizable,
        });
    }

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
        // The round trips bring the background effect's capabilities.
        const offers: material.BlurOffers = if (self.system_material_unavailable) .{} else self.blur_offers;
        window.window_material.begin(options.material, offers, .{ .background_effect = self.globals.background_effect_manager, .kde_blur = self.globals.kde_blur_manager }, window.surface);
        window.coverWithBlur();
    }

    fn giveToplevelRole(self: *Host, window: *Window, options: zui.WindowOptions) !void {
        const wm_base = self.globals.wm_base.?;
        const xdg_surface = wayland.create(wm_base, wayland.xdg_wm_base_get_xdg_surface, &wayland.xdg_surface_interface, wayland.wl_proxy_get_version(wm_base), .{ wayland.no_id, window.surface }) orelse return error.NoXdgSurface;
        window.xdg_surface = xdg_surface;
        wayland.addListener(xdg_surface, &xdg_surface_listener, window);
        const toplevel = wayland.create(xdg_surface, wayland.xdg_surface_get_toplevel, &wayland.xdg_toplevel_interface, wayland.wl_proxy_get_version(xdg_surface), .{wayland.no_id}) orelse return error.NoToplevel;
        window.toplevel = toplevel;
        wayland.addListener(toplevel, &toplevel_listener, window);
        if (self.globals.decoration_manager) |manager| {
            if (window.window_chrome.decorate(manager, toplevel)) |decoration| wayland.addListener(decoration, &toplevel_decoration_listener, window);
        }
        self.openOrCloseHostTitleBar(window);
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

    fn openSharedMemory(self: *Host) void {
        const wl_shm = self.globals.shm orelse return;
        const compositor = self.globals.compositor.?;
        if (self.globals.cursor_shape_manager == null) self.image_cursor = .init(compositor, wl_shm);
        if (self.globals.subcompositor != null) self.host_title_bar_memory = HostTitleBarMemory.init(wl_shm) catch null;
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

    /// Call after the renderer's `deinit`: its EGL objects live on this display.
    pub fn deinit(self: *Host) void {
        self.session.close();
        self.data_device.deinit();
        if (self.globals.data_device_manager) |manager| wayland.wl_proxy_destroy(manager);
        if (self.image_cursor) |*image_cursor| image_cursor.deinit();
        self.text_input.deinit();
        if (self.globals.text_input_manager) |manager| wayland.destroy(manager, wayland.text_input_manager_destroy);
        for (&self.windows) |*window| if (window.in_use) window.destroyObjects();
        if (self.globals.presentation) |presentation| wayland.destroy(presentation, wayland.presentation_destroy);
        if (self.host_title_bar_memory) |*memory| memory.deinit();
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
        self.keyboard.close();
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
        self.updateWindowGeometryAndHostTitleBar(window);
        const polled_at = self.now();
        record.begin(.{
            .now = polled_at,
            .viewport = .{ @as(f32, @floatFromInt(window.surface_size[0])) / surface_coordinates_per_unit, @as(f32, @floatFromInt(window.surface_size[1])) / surface_coordinates_per_unit },
            .scale = @splat(scale),
            .predicted = window.nextRefreshAfter(polled_at),
        });
        if (window.inbox.drainInto(record, surface_coordinates_per_unit)) window.terminate_delivered = true;
        if (self.display_error != null) window.terminate_delivered = true;
        window.changed_since_poll = false;
        return true;
    }

    /// An errno, `EPROTO` for a protocol error. Null while connected.
    pub fn displayError(self: *const Host) ?i32 {
        return self.display_error;
    }

    pub fn surfaceCoordinatesPerUnit(self: *Host, id: zui.WindowId) f32 {
        const window = self.windowById(id) orelse return 1;
        return window.surface_coordinates_per_unit;
    }

    fn readAvailableEvents(self: *Host) void {
        _ = self.waitForEvents(0);
        self.deliverDueRepeats();
        self.deliverTerminationSignal();
    }

    pub fn zuiWaker(self: *Host) zui.Waker {
        return self.session.waker();
    }

    fn openWindowFacts(self: *Host, buffer: *[max_windows]frame_pacing.WindowFacts) []const frame_pacing.WindowFacts {
        var open_count: usize = 0;
        for (&self.windows) |*window| if (window.in_use) {
            buffer[open_count] = window.pacingFacts();
            open_count += 1;
        };
        return buffer[0..open_count];
    }

    pub fn zuiWait(self: *Host, next: zui.NextFrame) void {
        defer self.session.clearWake();
        var facts_buffer: [max_windows]frame_pacing.WindowFacts = undefined;
        const started_at = self.now();
        const frame_due: frame_pacing.FrameDue = .of(next, started_at, self.openWindowFacts(&facts_buffer), self.soonestRefreshAfter(started_at));
        if (frame_due == .at_once) return;
        while (self.display_error == null) {
            self.deliverDueRepeats();
            self.deliverTerminationSignal();
            const now_instant = self.now();
            const pacing_wake_at = switch (frame_pacing.decide(now_instant, self.openWindowFacts(&facts_buffer), frame_due)) {
                .end_wait => return,
                .wake_at => |instant| instant,
            };
            const wake_at = earlier(earlier(pacing_wake_at, self.nextRepeatAt()), self.data_device.nextDeadline());
            const timeout_ns: ?u64 = if (wake_at) |instant| instant.nanoseconds -| now_instant.nanoseconds else null;
            if (self.waitForEvents(timeout_ns) == .woken) return;
        }
    }

    fn soonestRefreshAfter(self: *const Host, instant: zui.Instant) ?zui.Instant {
        var soonest: ?zui.Instant = null;
        for (&self.windows) |*window| if (window.in_use) {
            soonest = earlier(soonest, window.nextRefreshAfter(instant));
        };
        return soonest;
    }

    const Waited = enum { events, woken, timed_out };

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
        self.drawWhatAwaitedBufferRelease();
        var wait_ns = timeout_ns;
        if (timeout_ns != 0) {
            const now_instant = self.now();
            var facts_buffer: [max_windows]frame_pacing.WindowFacts = undefined;
            if (frame_pacing.pollWantedAt(now_instant, self.openWindowFacts(&facts_buffer))) |instant| {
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
        self.drawWhatAwaitedBufferRelease();
        const woken = polled and self.session.receive(descriptors[first_session..first_transfer].*, self);
        if (!polled) for (descriptors[first_transfer..]) |*descriptor| {
            descriptor.revents = 0;
        };
        if (self.data_device.transfer(descriptors[first_transfer..])) |drop| {
            if (self.drag_window) |window| {
                data_device.pushReceivedDrop(&window.inbox, self.outside_drag.position, drop, self.now());
                window.changed_since_poll = true;
            }
        }
        _ = wayland.wl_display_flush(display);
        if (woken) return .woken;
        return if (polled and ready > 0) .events else .timed_out;
    }

    fn drawWhatAwaitedBufferRelease(self: *Host) void {
        for (&self.windows) |*window| if (window.in_use) if (window.host_title_bar) |bar| {
            if (bar.awaits_buffer_release) self.updateWindowGeometryAndHostTitleBar(window);
        };
        if (self.image_cursor) |image_cursor| if (image_cursor.awaits_buffer_release) self.applyCursor();
    }

    /// The display is never read again, so no wait spins on it.
    fn endAfterDisplayError(self: *Host) void {
        if (self.display_error != null) return;
        const errno = wayland.wl_display_get_error(self.display);
        self.display_error = if (errno != 0) errno else @intFromEnum(linux.E.PIPE);
        self.deliverToEveryWindow(.{ .lifecycle = .terminate_requested });
    }

    pub fn zuiSurface(self: *Host, id: zui.WindowId) zui.Surface {
        const window = self.windowById(id) orelse std.debug.panic("zui_host: window {d} is not open", .{@intFromEnum(id)});
        return .{
            .window = id,
            .pixel_size = window.bufferSize(),
            .scale = self.forced_scale orelse window.pixelsPerSurfaceCoordinate(),
            .path = .{ .native_window = .{ .wayland = .{ .display = self.display, .surface = window.surface, .transparent = window.window_material.holdsAlpha() } } },
        };
    }

    pub fn zuiApply(self: *Host, id: zui.WindowId, requests: zui.HostRequests) void {
        const window = self.windowById(id) orelse return;
        window.requested_cursor = requests.cursor;
        window.text_session = if (requests.text_input) |session| .of(session) else null;
        if (self.pointer_window == window) self.applyCursor();
        if (self.text_input_window == window) self.applyTextInput();
        window.input_method_changed_text = false;
        _ = wayland.wl_display_flush(self.display);
    }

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

    pub fn zuiPresenting(self: *Host, id: zui.WindowId, frame: zui.PresentedFrame) void {
        const window = self.windowById(id) orelse return;
        window.prepareCommit(frame.frame, self.now());
    }

    pub fn fakeServices(self: *Host, fake: *services.ServiceFake) void {
        self.service_fake = fake;
        self.session.services.fake = fake;
    }

    pub fn zuiChromeRegions(self: *Host, id: zui.WindowId, regions: []const zui.ChromeRegion) void {
        const window = self.windowById(id) orelse return;
        window.window_chrome.publish(regions, window.surface_coordinates_per_unit);
    }

    pub fn chromeKindAt(self: *Host, id: zui.WindowId, position: [2]f32) ?zui.ChromeKind {
        const window = self.windowById(id) orelse return null;
        return window.window_chrome.kindAt(position);
    }

    pub fn close(self: *Host) void {
        const window = self.windowById(.main) orelse return;
        window.onClose();
    }

    pub fn minimize(self: *Host) void {
        const window = self.windowById(.main) orelse return;
        window.window_chrome.minimize(window.windowManager());
        _ = wayland.wl_display_flush(self.display);
    }

    pub fn toggleMaximized(self: *Host) void {
        const window = self.windowById(.main) orelse return;
        window.window_chrome.toggleMaximized(window.windowManager());
        _ = wayland.wl_display_flush(self.display);
    }

    fn deliverToEveryWindow(self: *Host, event: zui.Event) void {
        for (&self.windows) |*window| if (window.in_use) window.deliver(event);
    }

    fn reportVisibility(self: *Host) void {
        var windows: ApplicationVisibility.Windows = .{};
        for (&self.windows) |*window| if (window.in_use) {
            windows.open += 1;
            windows.seen += @intFromBool(!window.suspended);
        };
        if (self.visibility.update(windows)) |change| self.deliverToEveryWindow(.{ .lifecycle = change });
    }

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
        self.endForgottenComposition();
    }

    fn endForgottenComposition(self: *Host) void {
        if (self.text_input.preeditText().len > 0) return;
        for (&self.windows) |*window| if (window.in_use and window.composing) window.endComposition();
    }

    pub fn onPreeditString(self: *Host, utf8: ?[]const u8, cursor_begin: i32, cursor_end: i32) void {
        self.text_input.onPreeditString(utf8, cursor_begin, cursor_end);
    }

    pub fn onCommitString(self: *Host, utf8: ?[]const u8) void {
        self.text_input.onCommitString(utf8);
    }

    pub fn onDeleteSurroundingText(self: *Host, bytes_before: u32, bytes_after: u32) void {
        self.text_input.onDeleteSurroundingText(bytes_before, bytes_after);
    }

    /// Ignores `serial`: changes apply whatever it is, and the next frame sends the
    /// field as it then is, since no later `done` is promised to send it after.
    pub fn onTextInputDone(self: *Host, serial: u32) void {
        _ = serial;
        const applied = self.text_input.onDone();
        const window = self.text_input_window orelse return;
        window.inbox.dropped_bytes +|= applied.left_out_bytes;
        if (window.text_session) |*session| if (applied.deletion.before | applied.deletion.after != 0) {
            session.deleteAroundSelection(&window.inbox, applied.deletion.before, applied.deletion.after, self.now());
            window.input_method_changed_text = true;
            window.changed_since_poll = true;
        };
        if (applied.committed_text.len > 0) {
            window.deliverText(applied.committed_text);
            window.input_method_changed_text = true;
        }
        if (applied.preedit) |preedit| window.deliverPreedit(preedit);
    }

    pub fn onDragEnter(self: *Host, serial: u32, surface: ?*Proxy, offer: ?*Proxy, position: [2]f32) void {
        self.drag_window = self.windowOfSurface(surface);
        self.data_device.onDragEnter(serial, offer);
        self.outside_drag = .{ .kinds = self.data_device.draggedKinds() };
        self.onDragMotion(position);
    }

    pub fn onDragMotion(self: *Host, position: [2]f32) void {
        self.deliverDrag(self.outside_drag.moveTo(position, self.keyboard.modifiers, self.now()));
    }

    pub fn onDragLeave(self: *Host) void {
        self.deliverDrag(self.outside_drag.leave(self.now()));
        self.data_device.onDragLeave();
    }

    pub fn onDrop(self: *Host) void {
        self.deliverDrag(self.outside_drag.leave(self.now()));
        self.data_device.onDrop();
    }

    fn deliverDrag(self: *Host, change: ?zui.Event) void {
        const window = self.drag_window orelse return;
        window.deliver(change orelse return);
    }

    /// Takes ownership of `read_fd`.
    pub fn receiveDropFrom(self: *Host, format: data_device.DropFormat, read_fd: i32) void {
        self.data_device.receiveDropFrom(format, read_fd);
    }

    pub fn onPointerEnter(self: *Host, surface: ?*Proxy, serial: u32, position: [2]f32) void {
        self.held_buttons = .{};
        if (self.windowOfTitleBar(surface)) |owner| {
            self.pointer_window = owner;
            self.pointer_on_host_title_bar = true;
            self.pointer_enter_serial = serial;
            self.pointer_position = position;
            owner.host_title_bar.?.presses.onPointerEnter();
            owner.applied_cursor = null;
            self.applyCursor();
            return;
        }
        self.pointer_on_host_title_bar = false;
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
        self.endTouchpadScroll();
        self.held_buttons = .{};
        const window = self.pointer_window orelse return;
        self.pointer_window = null;
        if (self.pointer_on_host_title_bar) {
            self.pointer_on_host_title_bar = false;
            if (window.host_title_bar) |*bar| _ = bar.presses.onPointerLeave();
            return;
        }
        if (window.window_chrome.onPointerLeave()) window.deliver(.{ .pointer_cancel = .mouse });
        window.deliver(.{ .pointer_leave = .mouse });
    }

    pub fn onPointerMotion(self: *Host, position: [2]f32) void {
        self.pointer_position = position;
        const window = self.pointer_window orelse return;
        if (self.pointer_on_host_title_bar) return self.applyCursor();
        window.deliver(.{ .pointer_move = .{ .pointer = self.mouseAt(self.now()) } });
    }

    /// A caption button's release arrives as `pointer_cancel`: the host works the
    /// button, so zui reports no click.
    pub fn onPointerButton(self: *Host, evdev_button: u32, pressed: bool) void {
        const window = self.pointer_window orelse return;
        const button = keys.buttonFromEvdev(evdev_button) orelse return;
        if (self.pointer_on_host_title_bar) return self.onTitleBarButton(window, button, pressed);
        const at = self.now();
        if (!pressed) self.held_buttons = self.held_buttons.without(button);
        if (pressed) {
            const handled = window.window_chrome.press(button, self.pointer_position, self.latest_input_serial, at, window.windowManager());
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
        if (pressed) self.held_buttons = self.held_buttons.with(button);
        const press: zui.PointerButton = .{ .pointer = self.mouseAt(at), .button = button };
        window.deliver(if (pressed) .{ .pointer_down = press } else .{ .pointer_up = press });
    }

    fn onTitleBarButton(self: *Host, window: *Window, button: zui.Button, pressed: bool) void {
        const bar = if (window.host_title_bar) |*bar| bar else return;
        const kind = HostTitleBar.kindAt(window.surface_size[0], window.window_chrome.resizable, self.pointer_position);
        if (pressed) {
            switch (bar.presses.press(button, kind, self.pointer_position, self.now())) {
                .reaches_zui => {},
                .handed_to_window_manager => |gesture| {
                    const in_window_coordinates: chrome.ChromeGesture = switch (gesture) {
                        .show_window_menu => |point| .{ .show_window_menu = .{ point[0], point[1] - HostTitleBar.height } },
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

    pub fn onPointerAxisSource(self: *Host, source: wayland.PointerAxisSource) void {
        self.wheel_frame.source = source;
    }

    pub fn onPointerAxisNotches(self: *Host, axis: u32, notches: f32) void {
        if (axis > wayland.pointer_axis_horizontal) return;
        self.wheel_frame.notches[axis] = notches;
    }

    pub fn onPointerAxis(self: *Host, axis: u32, distance: f32) void {
        if (axis > wayland.pointer_axis_horizontal) return;
        self.wheel_frame.distance[axis] = (self.wheel_frame.distance[axis] orelse 0) + distance;
    }

    pub fn onPointerAxisStop(self: *Host, axis: u32) void {
        if (axis > wayland.pointer_axis_horizontal) return;
        self.wheel_frame.stopped[axis] = true;
    }

    /// Ends the group of events that happened together.
    pub fn onPointerFrame(self: *Host) void {
        const frame = self.wheel_frame;
        self.wheel_frame = .{};
        const phase = self.touchpadPhase(&frame);
        const delta = frame.delta();
        if (phase == .none and delta[0] == 0 and delta[1] == 0) return;
        self.deliverWheel(.{ .position = self.pointer_position, .delta = delta, .unit = frame.unit(), .phase = phase, .device = if (phase == .none) frame.device() else .touchpad, .modifiers = self.keyboard.modifiers, .at = self.now() });
    }

    fn touchpadPhase(self: *Host, frame: *const WheelFrame) zui.WheelPhase {
        const was_scrolling = self.isTouchpadScrolling();
        for (&self.touchpad_scrolls, frame.distance, frame.stopped) |*scrolls, distance, stopped| {
            if (frame.source == .finger and distance != null) scrolls.* = true;
            if (stopped) scrolls.* = false;
        }
        if (self.isTouchpadScrolling()) {
            if (!was_scrolling) return .began;
            return if (frame.source == .finger) .moved else .none;
        }
        return if (was_scrolling) .ended else .none;
    }

    fn isTouchpadScrolling(self: *const Host) bool {
        return self.touchpad_scrolls[0] or self.touchpad_scrolls[1];
    }

    /// For a pointer taken away mid-scroll, whose stop never comes.
    fn endTouchpadScroll(self: *Host) void {
        self.wheel_frame = .{};
        if (!self.isTouchpadScrolling()) return;
        self.touchpad_scrolls = .{ false, false };
        self.deliverWheel(.{ .position = self.pointer_position, .delta = .{ 0, 0 }, .phase = .ended, .device = .touchpad, .modifiers = self.keyboard.modifiers, .at = self.now() });
    }

    fn deliverWheel(self: *Host, wheel: zui.Wheel) void {
        const window = self.pointer_window orelse return;
        if (!self.pointer_on_host_title_bar) window.deliver(.{ .wheel = wheel });
    }

    fn mouseAt(self: *const Host, at: zui.Instant) zui.Pointer {
        return .{ .id = .mouse, .kind = .mouse, .position = self.pointer_position, .buttons = self.held_buttons, .modifiers = self.keyboard.modifiers, .at = at };
    }

    pub fn useKeymap(self: *Host, text: ?[*:0]const u8) error{InvalidKeymap}!void {
        const keymap = if (text) |keymap_text|
            xkb.xkb_keymap_new_from_string(self.keyboard.context, keymap_text, xkb.keymap_format_text_v1, 0)
        else
            xkb.xkb_keymap_new_from_names(self.keyboard.context, null, 0);
        const new_keymap = keymap orelse return error.InvalidKeymap;
        try self.keyboard.replaceKeymap(new_keymap, xkb.xkb_state_new(new_keymap));
    }

    pub fn onInputSerial(self: *Host, serial: u32) void {
        self.latest_input_serial = serial;
    }

    pub fn onKeyboardEnter(self: *Host, surface: ?*Proxy) void {
        const window = self.windowOfSurface(surface) orelse return;
        self.keyboard_window = window;
        window.deliver(.{ .environment = .{ .window_focused = true } });
    }

    pub fn onKeyboardLeave(self: *Host) void {
        self.keyboard.compose.reset();
        self.keyboard.releaseModifierKeys();
        self.key_repeat.held = null;
        const window = self.keyboard_window orelse return;
        self.keyboard_window = null;
        window.deliver(.{ .environment = .{ .window_focused = false } });
    }

    pub fn onModifiers(self: *Host, depressed: u32, latched: u32, locked: u32, group: u32) void {
        self.keyboard.updateModifiers(depressed, latched, locked, 0, 0, group);
    }

    pub fn onKey(self: *Host, evdev_code: u32, pressed: bool) void {
        const at = self.now();
        self.deliverKey(evdev_code, pressed, false, at);
        const repeat = &self.key_repeat;
        if (pressed and repeat.keys_per_second > 0 and self.keyboard_window != null and self.keyboard.keyRepeats(evdev_code)) {
            repeat.held = .{ .evdev_code = evdev_code, .next_at = at.addNanoseconds(repeat.delay_ns) };
        } else if (!pressed) if (repeat.held) |held| if (held.evdev_code == evdev_code) {
            repeat.held = null;
        };
    }

    pub fn onRepeatInfo(self: *Host, rate: i32, delay_ms: i32) void {
        self.key_repeat.keys_per_second = @intCast(std.math.clamp(rate, 0, highest_keys_per_second));
        const delay_milliseconds: u32 = @intCast(@max(delay_ms, 0));
        self.key_repeat.delay_ns = @as(u64, delay_milliseconds) * std.time.ns_per_ms;
        if (self.key_repeat.keys_per_second == 0) self.key_repeat.held = null;
        self.session.settings.useKeyRepeat(.ofRate(self.key_repeat.keys_per_second, delay_milliseconds));
        for (&self.windows) |*window| if (window.in_use) window.reportEnvironmentChanges();
    }

    pub fn nextRepeatAt(self: *const Host) ?zui.Instant {
        const held = self.key_repeat.held orelse return null;
        return held.next_at;
    }

    fn deliverKey(self: *Host, evdev_code: u32, pressed: bool, repeat: bool, at: zui.Instant) void {
        const window = self.keyboard_window orelse return;
        const key_event: zui.KeyEvent = .{ .key = self.keyOf(evdev_code), .physical = keys.physicalFromEvdev(evdev_code), .modifiers = self.keyboard.modifiers, .repeat = repeat, .scancode = evdev_code, .at = at };
        window.deliver(if (pressed) .{ .key_down = key_event } else .{ .key_up = key_event });
        if (pressed) self.typeKey(window, evdev_code, repeat);
    }

    fn deliverDueRepeats(self: *Host) void {
        const held = if (self.key_repeat.held) |*held| held else return;
        const interval_ns = std.time.ns_per_s / self.key_repeat.keys_per_second;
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

    pub fn keyOf(self: *const Host, evdev_code: u32) zui.Key {
        return self.keyboard.keyOf(evdev_code);
    }

    fn typeKey(self: *Host, window: *Window, evdev_code: u32, repeat: bool) void {
        const state = self.keyboard.state orelse return;
        var utf8: [64]u8 = undefined;
        if (key_translation.composedText(state, &self.keyboard.compose, self.keyboard.modifiers, evdev_code, repeat, &utf8)) |typed| window.deliverText(typed);
    }

    pub fn onDesktopReport(self: *Host, report: desktop_bus.Report) void {
        if (self.session.applyDesktopReport(report)) |lifecycle| return self.deliverToEveryWindow(.{ .lifecycle = lifecycle });
        for (&self.windows) |*window| if (window.in_use) window.reportEnvironmentChanges();
    }

    pub fn environmentSources(self: *const Host) desktop_bus.AnsweredServices {
        return self.session.desktop.sources;
    }

    pub fn handlesSignal(self: *const Host, signal: std.posix.SIG) bool {
        return self.session.handlesSignal(signal);
    }

    fn deliverTerminationSignal(self: *Host) void {
        if (self.session.takeTerminationSignal()) self.deliverToEveryWindow(.{ .lifecycle = .terminate_requested });
    }

    fn applyTextInput(self: *Host) void {
        const window = self.text_input_window orelse return;
        const wanted: ?text_input.TextInput.Wanted = if (window.text_session) |*session| .{ .session = session, .caret = .covering(session.caret, window.surface_coordinates_per_unit) } else null;
        self.text_input.apply(wanted, if (window.input_method_changed_text) .input_method else .other);
        self.endForgottenComposition();
    }

    fn applyCursor(self: *Host) void {
        const window = self.pointer_window orelse return;
        const serial = self.pointer_enter_serial orelse return;
        const cursor = if (self.pointer_on_host_title_bar) HostTitleBar.cursorOver(HostTitleBar.kindAt(window.surface_size[0], window.window_chrome.resizable, self.pointer_position)) else window.requested_cursor;
        if (window.applied_cursor == cursor) return;
        if (self.cursor_shape_device) |device| {
            wayland.send(device, wayland.cursor_shape_device_set_shape, .{ serial, cursorShape(cursor) });
        } else if (self.image_cursor) |*image_cursor| {
            const pointer = self.pointer orelse return;
            image_cursor.show(pointer, serial, cursor, window.pixelsPerSurfaceCoordinate()) catch return;
        } else return;
        window.applied_cursor = cursor;
    }

    pub fn shownCursor(self: *const Host) ?zui.Cursor {
        const window = self.pointer_window orelse return null;
        return window.applied_cursor;
    }

    /// `wp_cursor_shape_device_v1.shape` values.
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
            self.endTouchpadScroll();
            self.held_buttons = .{};
        };
        if (!devices.keep_keyboard) if (self.keyboard_device) |device| {
            if (wayland.wl_proxy_get_version(device) >= 3) wayland.destroy(device, wayland.keyboard_release) else wayland.wl_proxy_destroy(device);
            self.keyboard_device = null;
            self.key_repeat.held = null;
        };
    }

    pub fn onSeatCapabilities(self: *Host, seat: *Proxy, capabilities: u32) void {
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
        if (has_keyboard and self.keyboard_device == null) {
            if (wayland.create(seat, wayland.seat_get_keyboard, &wayland.wl_keyboard_interface, version, .{wayland.no_id})) |device| {
                self.keyboard_device = device;
                wayland.addListener(device, &keyboard_listener, self);
            }
        }
    }

    fn onKeymap(self: *Host, format: u32, fd: i32, size: u32) void {
        defer _ = linux.close(fd);
        if (format != wayland.keymap_format_xkb_v1 or size == 0) return;
        const mapped = std.posix.mmap(null, size, .{ .READ = true }, .{ .TYPE = .PRIVATE }, fd, 0) catch return;
        defer std.posix.munmap(mapped);
        // The keymap's 0 byte is inside `size`.
        if (mapped[size - 1] != 0) return;
        self.useKeymap(@ptrCast(mapped.ptr)) catch {};
    }

    pub fn onBackgroundEffectCapabilities(self: *Host, capabilities: u32) void {
        self.blur_offers.background_effect_blurs = capabilities & wayland.background_effect_capability_blur != 0;
        for (&self.windows) |*window| if (window.in_use) window.reportEnvironmentChanges();
    }

    pub fn onPresentationClock(self: *Host, clock_id: u32) void {
        self.presentation_clock_is_monotonic = clock_id == @intFromEnum(linux.CLOCK.MONOTONIC);
    }

    fn presentedAt(self: *const Host, seconds_high: u32, seconds_low: u32, nanoseconds: u32) zui.Instant {
        if (!self.presentation_clock_is_monotonic) return self.now();
        const seconds = (@as(u64, seconds_high) << 32) | seconds_low;
        return .fromNanoseconds(seconds *| std.time.ns_per_s +| nanoseconds);
    }

    fn onGlobal(self: *Host, registry: *Proxy, name: u32, interface_name: []const u8, version: u32) void {
        const Wanted = struct { interface: *const wayland.Interface, slot: *?*Proxy, highest_version: u32 };
        const wanted = [_]Wanted{
            .{ .interface = &wayland.wl_compositor_interface, .slot = &self.globals.compositor, .highest_version = wayland.SurfaceListener.highest_version },
            .{ .interface = &wayland.xdg_wm_base_interface, .slot = &self.globals.wm_base, .highest_version = wayland.XdgToplevelListener.highest_version },
            .{ .interface = &wayland.wl_seat_interface, .slot = &self.globals.seat, .highest_version = wayland.SeatListener.highest_version },
            .{ .interface = &wayland.wl_shm_interface, .slot = &self.globals.shm, .highest_version = 1 },
            .{ .interface = &wayland.wl_subcompositor_interface, .slot = &self.globals.subcompositor, .highest_version = 1 },
            .{ .interface = &wayland.cursor_shape_manager_interface, .slot = &self.globals.cursor_shape_manager, .highest_version = 1 },
            .{ .interface = &wayland.wl_data_device_manager_interface, .slot = &self.globals.data_device_manager, .highest_version = wayland.DataOfferListener.highest_version },
            .{ .interface = &wayland.viewporter_interface, .slot = &self.globals.viewporter, .highest_version = 1 },
            .{ .interface = &wayland.fractional_scale_manager_interface, .slot = &self.globals.fractional_scale_manager, .highest_version = 1 },
            .{ .interface = &wayland.text_input_manager_interface, .slot = &self.globals.text_input_manager, .highest_version = wayland.TextInputListener.highest_version },
            .{ .interface = &wayland.decoration_manager_interface, .slot = &self.globals.decoration_manager, .highest_version = 1 },
            .{ .interface = &wayland.presentation_interface, .slot = &self.globals.presentation, .highest_version = 1 },
        };
        for (wanted) |global| {
            if (global.slot.* != null or !std.mem.eql(u8, interface_name, std.mem.span(global.interface.name))) continue;
            if (self.ignored_globals.decoration_manager and global.slot == &self.globals.decoration_manager) continue;
            if (self.ignored_globals.cursor_shape_manager and global.slot == &self.globals.cursor_shape_manager) continue;
            // An older libwayland knows fewer of its interfaces' events.
            const library_version: u32 = @intCast(global.interface.version);
            global.slot.* = wayland.bind(registry, name, global.interface, @min(version, global.highest_version, library_version));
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
        .configure_bounds = struct {
            fn configureBounds(_: ?*anyopaque, _: ?*Proxy, _: i32, _: i32) callconv(.c) void {}
        }.configureBounds,
        .wm_capabilities = struct {
            fn wmCapabilities(_: ?*anyopaque, _: ?*Proxy, _: ?*wayland.Array) callconv(.c) void {}
        }.wmCapabilities,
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
            fn deleteSurroundingText(data: ?*anyopaque, _: ?*Proxy, bytes_before: u32, bytes_after: u32) callconv(.c) void {
                hostFrom(data).onDeleteSurroundingText(bytes_before, bytes_after);
            }
        }.deleteSurroundingText,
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
            fn axis(data: ?*anyopaque, pointer: ?*Proxy, _: u32, which: u32, value: wayland.Fixed) callconv(.c) void {
                hostFrom(data).onPointerAxis(which, wayland.fixedToFloat(value));
                if (wayland.wl_proxy_get_version(pointer.?) < wayland.pointer_frame_since) hostFrom(data).onPointerFrame();
            }
        }.axis,
        .frame = struct {
            fn frame(data: ?*anyopaque, _: ?*Proxy) callconv(.c) void {
                hostFrom(data).onPointerFrame();
            }
        }.frame,
        .axis_source = struct {
            fn axisSource(data: ?*anyopaque, _: ?*Proxy, source: u32) callconv(.c) void {
                hostFrom(data).onPointerAxisSource(@enumFromInt(source));
            }
        }.axisSource,
        .axis_stop = struct {
            fn axisStop(data: ?*anyopaque, _: ?*Proxy, _: u32, which: u32) callconv(.c) void {
                hostFrom(data).onPointerAxisStop(which);
            }
        }.axisStop,
        .axis_discrete = struct {
            fn axisDiscrete(data: ?*anyopaque, _: ?*Proxy, which: u32, notches: i32) callconv(.c) void {
                hostFrom(data).onPointerAxisNotches(which, @floatFromInt(notches));
            }
        }.axisDiscrete,
        .axis_value120 = struct {
            fn axisValue120(data: ?*anyopaque, _: ?*Proxy, which: u32, value: i32) callconv(.c) void {
                hostFrom(data).onPointerAxisNotches(which, @as(f32, @floatFromInt(value)) / wayland.axis_units_per_notch);
            }
        }.axisValue120,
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
