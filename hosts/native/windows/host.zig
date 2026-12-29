const std = @import("std");
const zui = @import("zui");
pub const win32 = @import("win32.zig");
pub const keys = @import("keys.zig");
pub const file_watch = @import("file_watch.zig");
pub const display = @import("display.zig");
pub const uia = @import("uia.zig");
pub const accessibility = @import("accessibility.zig");
pub const services = @import("services.zig");
pub const file_dialog = @import("file_dialog.zig");
pub const menu = @import("menu.zig");
pub const chrome = @import("chrome.zig");
pub const regional = @import("regional.zig");
pub const frame_clock = @import("frame_clock.zig");
pub const ime = @import("ime.zig");
const Inbox = @import("../shared/inbox.zig").Inbox;
const TextSession = @import("../shared/text_session.zig").TextSession;
const ApplicationVisibility = @import("../shared/application_visibility.zig").ApplicationVisibility;
const chrome_regions = @import("../shared/chrome_regions.zig");
const cursor_shapes = @import("../shared/cursor_shapes.zig");
const field_defaults = @import("../shared/field_defaults.zig");
const refresh_timing = @import("../shared/refresh_timing.zig");
const environment_changes = @import("../shared/environment_changes.zig");
const InteractionSettings = @import("../shared/interaction_settings.zig").InteractionSettings;
const windows_interaction = @import("../shared/windows_interaction.zig");
const RefreshTiming = refresh_timing.RefreshTiming;
const earlier = refresh_timing.earlier;
const mica = @import("mica.zig");
const RegistryWatch = @import("registry_watch.zig").RegistryWatch;

const W = std.unicode.utf8ToUtf16LeStringLiteral;

/// zui's host on Win32 windows. The host must not move between `init` and
/// `deinit`: its window thread holds pointers into it.
///
/// ```zig
/// const App = struct {
///     pub const Host = zui_host.Host;
///     pub const Renderer = zui_gpu_renderer.Default;
///     // ...
/// };
/// ```
pub const Host = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.win32);
    pub const zui_capabilities: zui.HostCapabilities = .{ .windows = .many, .system_material = true, .custom_title_bar = true };
    pub const zui_output_formats: zui.OutputFormats = .initMany(&.{ .sdr, .scrgb_fp16 });

    /// `.main` included.
    pub const max_windows = 4;

    /// `read` answers with up to `services.Services.clipboard_text_capacity` bytes,
    /// or `.failed` while another application holds the clipboard open.
    pub const zuiClipboard = struct {
        pub fn write(host: *Host, text: []const u8) zui.ServiceError!void {
            const units = std.unicode.calcUtf16LeLen(text) catch return error.InvalidUtf8;
            const memory = win32.GlobalAlloc(win32.GMEM_MOVEABLE, (units + 1) * 2) orelse return error.Unavailable;
            {
                const locked = win32.GlobalLock(memory) orelse {
                    _ = win32.GlobalFree(memory);
                    return error.Unavailable;
                };
                defer _ = win32.GlobalUnlock(memory);
                const destination: [*]u16 = @ptrCast(@alignCast(locked));
                _ = std.unicode.utf8ToUtf16Le(destination[0..units], text) catch unreachable;
                destination[units] = 0;
            }
            if (win32.OpenClipboard(host.message_window) == 0) {
                _ = win32.GlobalFree(memory);
                return error.Unavailable;
            }
            defer _ = win32.CloseClipboard();
            _ = win32.EmptyClipboard();
            // On success the clipboard owns the memory.
            if (win32.SetClipboardData(win32.CF_UNICODETEXT, memory) == null) {
                _ = win32.GlobalFree(memory);
                return error.Unavailable;
            }
        }

        pub fn read(host: *Host, request: zui.ServiceRequest, sink: zui.ServiceSink) zui.ServiceError!void {
            try host.services.claimClipboardRead(request, sink);
            if (win32.PostMessageW(host.message_window, wm_read_clipboard, 0, 0) == 0) {
                host.services.releaseClipboardRead();
                return error.Unavailable;
            }
        }
    };

    /// Refuses paths and `file:` URLs.
    pub const zuiOpenUrl = struct {
        pub fn open(host: *Host, url: []const u8) zui.ServiceError!void {
            try host.services.claimUrl(url);
            if (win32.PostMessageW(host.message_window, wm_open_url, 0, 0) == 0) {
                host.services.releaseUrl();
                return error.Unavailable;
            }
        }
    };

    /// Cuts the title to 63 UTF-16 units and the body to 255. A notification
    /// still showing at `deinit` is not answered.
    pub const zuiNotifications = struct {
        pub fn show(host: *Host, request: zui.ServiceRequest, notification: zui.Notification, sink: zui.ServiceSink) zui.ServiceError!void {
            try host.services.claimNotification(request, notification, sink);
            if (win32.PostMessageW(host.message_window, wm_show_notification, 0, 0) == 0) {
                host.services.releaseNotification();
                return error.Unavailable;
            }
        }
    };

    /// One file dialog or popup menu is open at a time, over all windows. It is
    /// not answered if its window closes. Answers with up to
    /// `services.Services.chosen_paths_capacity` bytes of paths.
    pub const zuiFileDialogs = struct {
        pub fn show(host: *Host, window: zui.WindowId, request: zui.ServiceRequest, dialog: zui.FileDialog, sink: zui.ServiceSink) zui.ServiceError!void {
            const target = host.windowById(window) orelse return error.Unavailable;
            try host.services.claimFileDialog(request, window, dialog, sink);
            if (win32.PostMessageW(target.hwnd, wm_show_file_dialog, 0, 0) == 0) {
                host.services.releaseFileDialog();
                return error.Unavailable;
            }
        }
    };

    /// One popup menu or file dialog is open at a time, over all windows. It is
    /// not answered if its window closes. `setBar` is `error.Unavailable` under a
    /// custom title bar, which would hide the menu bar.
    pub const zuiMenus = struct {
        pub fn popup(host: *Host, window: zui.WindowId, request: zui.ServiceRequest, items: []const zui.MenuItem, position: [2]f32, sink: zui.ServiceSink) zui.ServiceError!void {
            const target = host.windowById(window) orelse return error.Unavailable;
            const in_client_pixels: win32.POINT = .{
                .x = std.math.lossyCast(i32, @round(position[0] * target.pixels_per_unit)),
                .y = std.math.lossyCast(i32, @round(position[1] * target.pixels_per_unit)),
            };
            try host.services.claimPopupMenu(request, window, items, in_client_pixels, sink);
            if (win32.PostMessageW(target.hwnd, wm_show_popup_menu, 0, 0) == 0) {
                host.services.releasePopupMenu();
                return error.Unavailable;
            }
        }

        pub fn setBar(host: *Host, window: zui.WindowId, request: zui.ServiceRequest, items: []const zui.MenuItem, sink: zui.ServiceSink) zui.ServiceError!void {
            const target = host.windowById(window) orelse return error.Unavailable;
            if (target.custom_title_bar) return error.Unavailable;
            try target.menu_bar.claim(request, window, items, sink);
            if (win32.PostMessageW(target.hwnd, wm_set_menu_bar, 0, 0) == 0) {
                target.menu_bar.release();
                return error.Unavailable;
            }
        }
    };

    /// Watches up to `file_watch.Watches.capacity` directories, with their
    /// subdirectories, until `deinit`.
    pub const zuiFileWatch = struct {
        pub fn watch(host: *Host, directory: []const u8, sink: zui.FileChangeSink) zui.FileWatchError!void {
            return host.file_watches.start(directory, sink, host.zuiWaker());
        }
    };

    pub const layout_units_per_wheel_notch = 40;
    pub const default_text_scale_registry_key = W("Software\\Microsoft\\Accessibility");
    /// Windows' own wait for an application that holds up the session's end.
    pub const default_session_end_wait_ms = 5 * std.time.ms_per_s;

    io: std.Io,
    /// Physical pixels per layout unit, in place of the display's.
    forced_scale: ?f32 = null,
    /// Simulates Windows 10, which has no Mica or Acrylic for a window.
    system_material_unavailable: bool = false,
    /// In place of every monitor's color.
    forced_display_color: ?display.DisplayColor = null,
    /// In place of the user's accent.
    forced_accent: ?zui.Color = null,
    /// In place of `GetDoubleClickTime`'s.
    forced_double_click_seconds: ?f32 = null,
    /// Answers services as a test says, so nothing opens or shows.
    service_fake: ?*services.ServiceFake = null,
    /// In place of what the IME composes.
    ime_fake: ?*ime.ImeFake = null,
    /// In place of the user's locale. Windows still gives its reading direction.
    forced_locale: ?zui.Locale = null,
    /// In place of asking Windows whether each window shows its frames.
    forced_window_shows_frames: ?bool = null,
    /// Under `HKEY_CURRENT_USER`.
    text_scale_registry_key: [:0]const u16 = default_text_scale_registry_key,
    /// The longest the session's end waits for a poll to report it.
    session_end_wait_ms: u32 = default_session_end_wait_ms,
    /// Valid while the main window is open.
    main_hwnd: win32.HWND,
    /// Owns the clipboard, the notification icon and the registry watches, so services work whichever windows are open.
    message_window: win32.HWND,
    window_thread: std.Thread,
    window_created: win32.HANDLE,
    woken: win32.HANDLE,
    input_arrived: win32.HANDLE,
    terminate_polled: win32.HANDLE,
    timer: win32.HANDLE,
    low_memory: ?win32.HANDLE,
    next_window_id: u32,
    notification_tip: [128]u16,

    /// Guards each window's `inbox`, `requests`, `requested_session`,
    /// `requested_pixels_per_unit`, `in_use`, `close_requested`,
    /// `client_size`, `dpi`, `output_format`, `pixels_per_unit`,
    /// `has_something_to_poll`, `terminate_delivered` and `frame_clock`.
    lock: win32.SRWLOCK,
    windows: [max_windows]Window,

    // Only the window thread uses these, except that `init` reads
    // `message_window_init_error` once `window_created` is set.
    dropped_path_utf16: [longest_path]u16,
    message_window_init_error: ?anyerror,
    closing: bool,
    visibility: ApplicationVisibility,
    message_window_destroyed: bool,
    /// Windows has neither hand of its own.
    open_hand: ?win32.HCURSOR,
    closed_hand: ?win32.HCURSOR,

    file_watches: file_watch.Watches,
    text_scale_watch: RegistryWatch,
    scroll_bars_watch: RegistryWatch,

    services: services.Services,

    const longest_path = 32 * 1024;
    const wm_apply_requests = win32.WM_APP + 1;
    const wm_close_window = win32.WM_APP + 2;
    const wm_semantics_changed = win32.WM_APP + 3;
    const wm_read_clipboard = win32.WM_APP + 4;
    const wm_open_url = win32.WM_APP + 5;
    const wm_show_notification = win32.WM_APP + 6;
    pub const wm_notify_icon = win32.WM_APP + 7;
    const wm_show_file_dialog = win32.WM_APP + 8;
    const wm_show_popup_menu = win32.WM_APP + 9;
    const wm_set_menu_bar = win32.WM_APP + 10;
    /// Sent, not posted. `wparam` is the slot to open the window in.
    const wm_open_window = win32.WM_APP + 11;
    const wm_close_host = win32.WM_APP + 12;
    const wm_text_scale_changed = win32.WM_APP + 13;
    const wm_scroll_bars_changed = win32.WM_APP + 14;
    const scroll_bars_registry_key = W("Control Panel\\Accessibility");

    const ReportedSettings = struct {
        theme: zui.Environment.Theme,
        contrast: zui.Environment.Contrast,
        reduced_motion: bool,
        power: zui.Environment.Power,
        reduced_transparency: bool,
        system_material: bool,
        system_material_range: ?zui.ColorRange,
        accent: ?zui.Color,
        text_scale: f32,
        locale: zui.Locale,
        direction: zui.ReadingDirection,
        custom_title_bar: bool,
        window_state: zui.Environment.WindowState,

        fn of(environment: zui.Environment) ReportedSettings {
            var settings: ReportedSettings = undefined;
            inline for (std.meta.fields(ReportedSettings)) |field| @field(settings, field.name) = @field(environment, field.name);
            return settings;
        }
    };

    const WindowThreadState = struct {
        tracking_mouse: bool = false,
        buttons_down: u8 = 0,
        high_surrogate: ?u16 = null,
        environment: zui.Environment = .{},
        reported_interaction: InteractionSettings = .{},
        cursors: std.EnumArray(zui.Cursor, ?win32.HCURSOR) = .initFill(null),
        applied: zui.HostRequests = .{},
        applied_pixels_per_unit: f32 = 1,
        text_session: ?TextSession = null,
        ime_enabled: bool = true,
        composing: bool = false,
        canceling_composition: bool = false,
        /// The field's range the IME converts again, which the text it commits replaces.
        reconverting: ?[2]u32 = null,
        /// By scan code.
        keys_taken_by_ime: std.StaticBitSet(512) = .initEmpty(),
        init_error: ?anyerror = null,
        options: zui.WindowOptions = .{},
        backdrop_applied: bool = false,
        monitor: ?win32.HMONITOR = null,
        title: [256:0]u16 = @splat(0),
        tracking_non_client: bool = false,
        pressed_caption_button: ?usize = null,
        session_ending: bool = false,
    };

    pub const Window = struct {
        host: *Host,
        id: zui.WindowId = .main,
        in_use: bool = false,
        hwnd: win32.HWND = undefined,
        close_requested: bool = false,
        client_size: [2]u32 = .{ 0, 0 },
        dpi: u32 = win32.USER_DEFAULT_SCREEN_DPI,
        output_format: zui.OutputFormat = .sdr,
        pixels_per_unit: f32 = 1,
        was_low_on_memory: bool = false,
        terminate_delivered: bool = false,
        has_something_to_poll: bool = false,
        custom_title_bar: bool = false,
        chrome_snapshot: chrome.ChromeSnapshot = .{},
        inbox: Inbox = .{},
        /// Without the slices, which the frame owns.
        requests: zui.HostRequests = .{},
        requested_session: ?TextSession = null,
        requested_pixels_per_unit: f32 = 1,
        frame_clock: frame_clock.WindowFrameClock = .{},
        thread_state: WindowThreadState = .{},
        accessibility: accessibility.Bridge = undefined,
        menu_bar: services.MenuBar = .{},

        fn isSeen(self: *const Window) bool {
            return self.thread_state.environment.window_state != .minimized;
        }

        fn deliver(self: *Window, event_to_queue: zui.Event) void {
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            self.inbox.push(event_to_queue);
            self.endWaitsUntilPolled();
        }

        fn deliverText(self: *Window, utf8: []const u8) void {
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            self.inbox.pushText(utf8);
            self.thread_state.composing = false;
            self.endWaitsUntilPolled();
        }

        const longest_ime_text = Inbox.text_capacity;

        /// Reads the committed text first: a message can hold both it and the
        /// start of the next composition.
        fn receiveComposition(self: *Window, hwnd: win32.HWND, changes: win32.LPARAM) void {
            if (self.thread_state.canceling_composition) return;
            if (changes == 0) return self.endComposition();
            const context = ime.Context.open(hwnd, self.host.ime_fake) orelse return;
            defer context.close();
            var units: [longest_ime_text]u16 = undefined;
            if (changes & win32.GCS_RESULTSTR != 0) self.deliverCommitted(context.result(&units));
            if (changes & (win32.GCS_COMPSTR | win32.GCS_COMPATTR | win32.GCS_CURSORPOS) == 0) return;
            const composing = context.composing(&units);
            var attributes: [longest_ime_text]u8 = undefined;
            self.deliverPreedit(.{ .units = composing.kept, .attributes = context.attributes(&attributes), .caret = context.caret() }, composing.left_out);
        }

        fn deliverCommitted(self: *Window, committed: ime.Context.Units) void {
            const state = &self.thread_state;
            var buffer: [ime.utf8Capacity(longest_ime_text)]u8 = undefined;
            const utf8 = ime.utf8FromUtf16(committed.kept, &buffer);
            if (utf8.len == 0) return;
            const at = self.host.now();
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            if (state.reconverting) |range| if (state.text_session) |*session| session.deleteForReplacement(&self.inbox, range, at);
            state.reconverting = null;
            // A character at a time, so the inbox keeps the characters that fit.
            var characters: std.unicode.Utf8Iterator = .{ .bytes = utf8, .i = 0 };
            while (characters.nextCodepointSlice()) |character| self.inbox.pushText(character);
            self.inbox.dropped_bytes +|= std.math.lossyCast(u32, committed.left_out);
            state.composing = false;
            self.endWaitsUntilPolled();
        }

        fn deliverPreedit(self: *Window, shown: ime.Composition, units_left_out: usize) void {
            const state = &self.thread_state;
            const session = if (state.text_session) |*session| session else return;
            if (session.isConcealed()) return;
            var buffer: [ime.utf8Capacity(longest_ime_text)]u8 = undefined;
            const preedit = shown.preedit(&buffer);
            if (preedit.text.len == 0) return self.endComposition();
            var composition = session.composition(preedit, self.host.now());
            composition.replace = state.reconverting;
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            self.inbox.pushComposition(composition);
            self.inbox.dropped_bytes +|= std.math.lossyCast(u32, units_left_out);
            state.composing = true;
            self.endWaitsUntilPolled();
        }

        fn endComposition(self: *Window) void {
            const state = &self.thread_state;
            state.reconverting = null;
            if (!state.composing) return;
            state.composing = false;
            const field = if (state.text_session) |session| session.field else 0;
            const at = self.host.now();
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            self.inbox.pushComposition(.{ .field = field, .text = "", .caret = 0, .at = at });
            self.endWaitsUntilPolled();
        }

        fn cancelComposition(self: *Window, hwnd: win32.HWND) void {
            self.endComposition();
            const context = ime.Context.open(hwnd, self.host.ime_fake) orelse return;
            defer context.close();
            // An IME may answer by committing its text, which would land in the next field.
            self.thread_state.canceling_composition = true;
            defer self.thread_state.canceling_composition = false;
            context.cancel();
        }

        /// Null leaves the request to Windows.
        fn answerImeRequest(self: *Window, hwnd: win32.HWND, request: win32.WPARAM, lparam: win32.LPARAM) ?win32.LRESULT {
            const state = &self.thread_state;
            switch (request) {
                win32.IMR_DOCUMENTFEED, win32.IMR_RECONVERTSTRING, win32.IMR_CONFIRMRECONVERTSTRING, win32.IMR_QUERYCHARPOSITION => {},
                else => return null,
            }
            const session = if (state.text_session) |*session| session else return 0;
            if (session.isConcealed()) return 0;
            const address: usize = @bitCast(lparam);
            if (request == win32.IMR_QUERYCHARPOSITION) {
                if (address == 0) return 0;
                return @intFromBool(self.placeComposedCharacter(hwnd, @ptrFromInt(address)));
            }
            if (request == win32.IMR_CONFIRMRECONVERTSTRING) {
                if (address == 0) return 0;
                const asked: *const win32.RECONVERTSTRING = @ptrFromInt(address);
                const range = ime.reconversionRange(asked, session.text()) orelse return 0;
                const start: u32 = @intCast(range[0]);
                const end: u32 = @intCast(range[1]);
                state.reconverting = if (start == end) null else .{ session.text_start + start, session.text_start + end };
                return 1;
            }
            if (address == 0) return @intCast(ime.reconversionSize(session.text()));
            const destination: *win32.RECONVERTSTRING = @ptrFromInt(address);
            return if (ime.fillReconversion(destination, session.text(), session.selectionInText())) lparam else 0;
        }

        /// Answers the caret for every character, since the host does not lay the text out.
        fn placeComposedCharacter(self: *const Window, hwnd: win32.HWND, position: *win32.IMECHARPOSITION) bool {
            if (position.dwSize < @sizeOf(win32.IMECHARPOSITION)) return false;
            const requested = self.thread_state.applied.text_input orelse return false;
            const caret = self.inClientPixels(requested.caret);
            var field = self.inClientPixels(requested.bounds);
            position.pt = .{ .x = caret.left, .y = caret.top };
            position.cLineHeight = @intCast(@max(caret.bottom -| caret.top, 0));
            _ = win32.ClientToScreen(hwnd, &position.pt);
            var origin: win32.POINT = .{};
            _ = win32.ClientToScreen(hwnd, &origin);
            for ([_]*win32.LONG{ &field.left, &field.right }) |x| x.* +|= origin.x;
            for ([_]*win32.LONG{ &field.top, &field.bottom }) |y| y.* +|= origin.y;
            position.rcDocument = field;
            return true;
        }

        fn inClientPixels(self: *const Window, rect: zui.Rect) win32.RECT {
            const pixels_per_unit = self.thread_state.applied_pixels_per_unit;
            return .{
                .left = std.math.lossyCast(i32, rect.x * pixels_per_unit),
                .top = std.math.lossyCast(i32, rect.y * pixels_per_unit),
                .right = std.math.lossyCast(i32, (rect.x + rect.width) * pixels_per_unit),
                .bottom = std.math.lossyCast(i32, (rect.y + rect.height) * pixels_per_unit),
            };
        }

        /// Whether the IME took the key, so that the application must not see it.
        /// The release of a key the application saw pressed is never taken.
        fn imeTookKey(self: *Window, virtual_key: win32.WPARAM, scancode: u9, down: bool, repeat: bool) bool {
            const taken = &self.thread_state.keys_taken_by_ime;
            if (!down) {
                defer taken.unset(scancode);
                return taken.isSet(scancode);
            }
            const takes = virtual_key == win32.VK_PROCESSKEY;
            if (!takes) taken.unset(scancode) else if (!repeat) taken.set(scancode);
            return takes;
        }

        /// Call with the host's `lock` held. False when nothing the window thread
        /// applies has changed.
        fn keepRequests(self: *Window, requests: zui.HostRequests) bool {
            var kept = requests;
            kept.services = &.{};
            if (kept.text_input) |*session| session.surrounding = "";
            const surrounding = if (requests.text_input) |session| session.surrounding else "";
            const kept_surrounding = if (self.requested_session) |*session| session.text() else "";
            const same_requests = std.meta.eql(self.requests, kept) and self.requested_pixels_per_unit == self.pixels_per_unit;
            if (same_requests and std.mem.eql(u8, surrounding, kept_surrounding)) return false;
            const session: ?TextSession = if (requests.text_input) |requested| .of(requested) else null;
            // Text the session leaves out differs from what was kept on every frame.
            if (same_requests and std.mem.eql(u8, if (session) |*made| made.text() else "", kept_surrounding)) return false;
            self.requests = kept;
            self.requested_session = session;
            self.requested_pixels_per_unit = self.pixels_per_unit;
            return true;
        }

        /// Call with the host's `lock` held.
        fn endWaitsUntilPolled(self: *Window) void {
            if (self.terminate_delivered or self.close_requested) return;
            self.has_something_to_poll = true;
            _ = win32.SetEvent(self.host.input_arrived);
        }

        fn deliverAction(context: *anyopaque, action: zui.ActionEvent) void {
            const self: *Window = @ptrCast(@alignCast(context));
            self.deliver(.{ .action = action });
        }

        fn signalInput(self: *Window) void {
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            self.endWaitsUntilPolled();
        }

        fn recordClientSize(self: *Window, hwnd: win32.HWND, dpi: u32) void {
            var client: win32.RECT = .{};
            _ = win32.GetClientRect(hwnd, &client);
            const size: [2]u32 = .{ @intCast(@max(client.right - client.left, 0)), @intCast(@max(client.bottom - client.top, 0)) };
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            const minimized = size[0] == 0 or size[1] == 0;
            if (!minimized and (!std.meta.eql(size, self.client_size) or dpi != self.dpi)) self.inbox.push(.redraw);
            self.client_size = size;
            self.dpi = dpi;
            self.endWaitsUntilPolled();
        }

        fn handleMessage(self: *Window, hwnd: win32.HWND, message: win32.UINT, wparam: win32.WPARAM, lparam: win32.LPARAM) win32.LRESULT {
            const host = self.host;
            const at = host.now();
            const state = &self.thread_state;
            switch (message) {
                win32.WM_CLOSE => {
                    win32.AcquireSRWLockExclusive(&host.lock);
                    self.endWaitsUntilPolled();
                    self.close_requested = true;
                    win32.ReleaseSRWLockExclusive(&host.lock);
                    return 0;
                },
                wm_close_window => {
                    if (host.services.closeDialogOrMenuFirst(hwnd)) return 0;
                    _ = win32.DestroyWindow(hwnd);
                    return 0;
                },
                win32.WM_DESTROY => {
                    self.accessibility.disconnect(hwnd);
                    return 0;
                },
                win32.WM_NCDESTROY => {
                    host.freeWindow(self);
                    return 0;
                },
                win32.WM_SIZE => {
                    self.recordClientSize(hwnd, win32.GetDpiForWindow(hwnd));
                    switch (wparam) {
                        win32.SIZE_RESTORED => self.reportState(.normal),
                        win32.SIZE_MINIMIZED => self.reportState(.minimized),
                        win32.SIZE_MAXIMIZED => self.reportState(.maximized),
                        else => {},
                    }
                },
                win32.WM_NCCALCSIZE => if (self.custom_title_bar and wparam != 0) return calculateClientWithoutCaption(hwnd, lparam),
                win32.WM_NCHITTEST => if (self.custom_title_bar) return self.hitTestNonClient(hwnd, lparam),
                win32.WM_NCMOUSEMOVE => if (self.custom_title_bar and !chrome.isResizeCode(@bitCast(wparam))) {
                    if (!state.tracking_non_client) {
                        var track: win32.TRACKMOUSEEVENT = .{ .dwFlags = win32.TME_LEAVE | win32.TME_NONCLIENT, .hwndTrack = hwnd };
                        state.tracking_non_client = win32.TrackMouseEvent(&track) != 0;
                    }
                    self.deliver(.{ .pointer_move = .{ .pointer = nonClientMouse(hwnd, lparam, at) } });
                },
                win32.WM_NCMOUSELEAVE => if (self.custom_title_bar) {
                    state.tracking_non_client = false;
                    if (state.pressed_caption_button != null) {
                        state.pressed_caption_button = null;
                        self.deliver(.{ .pointer_cancel = .mouse });
                    }
                    if (!state.tracking_mouse) self.deliver(.{ .pointer_leave = .mouse });
                },
                win32.WM_NCLBUTTONDOWN, win32.WM_NCLBUTTONDBLCLK => if (self.custom_title_bar and chrome.isCaptionButtonCode(wparam)) {
                    state.pressed_caption_button = wparam;
                    var pressed = nonClientMouse(hwnd, lparam, at);
                    pressed.buttons = pressed.buttons.with(.primary);
                    self.deliver(.{ .pointer_down = .{ .pointer = pressed, .button = .primary } });
                    return 0;
                },
                // The host works the button, so the press ends as a cancel. A release would
                // also report `clicked`, and the application could work the button twice.
                win32.WM_NCLBUTTONUP => if (self.custom_title_bar and chrome.isCaptionButtonCode(wparam)) {
                    self.deliver(.{ .pointer_cancel = .mouse });
                    const pressed = state.pressed_caption_button;
                    state.pressed_caption_button = null;
                    if (pressed == wparam) workCaptionButton(hwnd, wparam);
                    return 0;
                },
                win32.WM_MOVE => if (win32.MonitorFromWindow(hwnd, win32.MONITOR_DEFAULTTONEAREST) != state.monitor) self.reportDisplayColor(hwnd, false),
                win32.WM_DISPLAYCHANGE => self.reportDisplayColor(hwnd, false),
                win32.WM_DPICHANGED => {
                    const suggested: *const win32.RECT = @ptrFromInt(@as(usize, @bitCast(lparam)));
                    _ = win32.SetWindowPos(hwnd, null, suggested.left, suggested.top, suggested.right - suggested.left, suggested.bottom - suggested.top, win32.SWP_NOZORDER | win32.SWP_NOACTIVATE);
                    self.recordClientSize(hwnd, win32.hiword(wparam));
                    return 0;
                },
                win32.WM_PAINT => {
                    var paint: win32.PAINTSTRUCT = undefined;
                    const hdc = win32.BeginPaint(hwnd, &paint);
                    // Black is transparent where the frame is extended, so the
                    // backdrop shows behind the renderer's swapchain, not white.
                    if (state.backdrop_applied) if (hdc) |painted| if (win32.GetStockObject(win32.BLACK_BRUSH)) |black| {
                        _ = win32.FillRect(painted, &paint.rcPaint, black);
                    };
                    _ = win32.EndPaint(hwnd, &paint);
                    self.deliver(.redraw);
                    return 0;
                },
                win32.WM_ERASEBKGND => return 1,
                win32.WM_MOUSEMOVE => {
                    if (!state.tracking_mouse) {
                        var track: win32.TRACKMOUSEEVENT = .{ .dwFlags = win32.TME_LEAVE, .hwndTrack = hwnd };
                        state.tracking_mouse = win32.TrackMouseEvent(&track) != 0;
                    }
                    self.deliver(.{ .pointer_move = .{ .pointer = mouse(wparam, lparam, at) } });
                    return 0;
                },
                win32.WM_MOUSELEAVE => {
                    state.tracking_mouse = false;
                    self.deliver(.{ .pointer_leave = .mouse });
                    return 0;
                },
                win32.WM_LBUTTONDOWN, win32.WM_RBUTTONDOWN, win32.WM_MBUTTONDOWN => {
                    if (state.buttons_down == 0) _ = win32.SetCapture(hwnd);
                    state.buttons_down += 1;
                    self.deliver(.{ .pointer_down = .{ .pointer = mouse(wparam, lparam, at), .button = buttonOf(message) } });
                    return 0;
                },
                win32.WM_LBUTTONUP, win32.WM_RBUTTONUP, win32.WM_MBUTTONUP => {
                    state.buttons_down -|= 1;
                    if (state.buttons_down == 0) _ = win32.ReleaseCapture();
                    self.deliver(.{ .pointer_up = .{ .pointer = mouse(wparam, lparam, at), .button = buttonOf(message) } });
                    return 0;
                },
                // Another window took the capture, so the button's release will not arrive.
                win32.WM_CAPTURECHANGED => {
                    const gaining: ?win32.HWND = @ptrFromInt(@as(usize, @bitCast(lparam)));
                    if (state.buttons_down > 0 and gaining != hwnd) {
                        state.buttons_down = 0;
                        self.deliver(.{ .pointer_cancel = .mouse });
                    }
                    return 0;
                },
                win32.WM_MOUSEWHEEL, win32.WM_MOUSEHWHEEL => {
                    const screen = win32.pointFromLparam(lparam);
                    var point: win32.POINT = .{ .x = screen[0], .y = screen[1] };
                    _ = win32.ScreenToClient(hwnd, &point);
                    const notches = @as(f32, @floatFromInt(@as(i16, @bitCast(win32.hiword(wparam))))) / 120;
                    // Positive is away from the user on the vertical wheel, and to
                    // the right on the horizontal one.
                    const delta: [2]f32 = if (message == win32.WM_MOUSEWHEEL) .{ 0, -notches } else .{ notches, 0 };
                    self.deliver(.{ .wheel = .{ .position = .{ @floatFromInt(point.x), @floatFromInt(point.y) }, .delta = delta, .unit = .steps, .modifiers = heldModifiers(), .at = at } });
                    return 0;
                },
                win32.WM_KEYDOWN, win32.WM_SYSKEYDOWN, win32.WM_KEYUP, win32.WM_SYSKEYUP => {
                    const scancode: u9 = @truncate(@as(usize, @bitCast(lparam)) >> 16);
                    const down = message == win32.WM_KEYDOWN or message == win32.WM_SYSKEYDOWN;
                    const repeat = down and lparam & (1 << 30) != 0;
                    const system_key = message == win32.WM_SYSKEYDOWN or message == win32.WM_SYSKEYUP;
                    if (self.imeTookKey(wparam, scancode, down, repeat)) return if (system_key) win32.DefWindowProcW(hwnd, message, wparam, lparam) else 0;
                    if (down and !state.composing) state.reconverting = null;
                    const virtual_key = if (wparam == win32.VK_PROCESSKEY) virtualKeyOf(scancode) else wparam;
                    const key_event: zui.KeyEvent = .{
                        .key = keys.keyFromMessage(virtual_key, scancode),
                        .physical = keys.physicalKey(scancode),
                        .modifiers = heldModifiers(),
                        .repeat = repeat,
                        .scancode = scancode,
                        .at = at,
                    };
                    self.deliver(if (down) .{ .key_down = key_event } else .{ .key_up = key_event });
                    // `DefWindowProcW` handles Alt+F4 and the system menu.
                    if (system_key) return win32.DefWindowProcW(hwnd, message, wparam, lparam);
                    return 0;
                },
                win32.WM_IME_SETCONTEXT => {
                    const shown_by_ime = @as(usize, @bitCast(lparam)) & ~@as(usize, win32.ISC_SHOWUICOMPOSITIONWINDOW);
                    return win32.DefWindowProcW(hwnd, message, wparam, @bitCast(shown_by_ime));
                },
                // Handled, these open no composition window and send no `WM_IME_CHAR`.
                win32.WM_IME_STARTCOMPOSITION => {
                    self.placeImeWindows(hwnd);
                    return 0;
                },
                win32.WM_IME_COMPOSITION => {
                    self.receiveComposition(hwnd, lparam);
                    return 0;
                },
                win32.WM_IME_ENDCOMPOSITION => {
                    self.endComposition();
                    return 0;
                },
                win32.WM_IME_REQUEST => if (self.answerImeRequest(hwnd, wparam, lparam)) |answer| return answer,
                win32.WM_CHAR => {
                    self.typeCharacter(@truncate(wparam));
                    return 0;
                },
                // Windows handles Alt+Space and a menu bar's mnemonics. Without a menu
                // bar, it beeps at any other Alt+character.
                win32.WM_SYSCHAR => if (wparam != ' ' and win32.GetMenu(hwnd) == null) return 0,
                win32.WM_SETFOCUS, win32.WM_KILLFOCUS => {
                    self.deliver(.{ .environment = .{ .window_focused = message == win32.WM_SETFOCUS } });
                    if (message == win32.WM_KILLFOCUS and state.text_session != null) self.cancelComposition(hwnd);
                    return 0;
                },
                win32.WM_SETCURSOR => if (win32.loword(lparam) == win32.HTCLIENT) {
                    _ = win32.SetCursor(state.cursors.get(state.applied.cursor));
                    return 1;
                },
                wm_apply_requests => {
                    self.applyRequests(hwnd);
                    return 0;
                },
                wm_semantics_changed => {
                    self.accessibility.announceChanges();
                    return 0;
                },
                wm_show_file_dialog => {
                    host.services.showFileDialog(hwnd, wm_close_window, host.zuiWaker());
                    return 0;
                },
                wm_show_popup_menu => {
                    host.services.showPopupMenu(hwnd, wm_close_window, host.anyMenuBarOpen(), host.zuiWaker());
                    return 0;
                },
                wm_set_menu_bar => {
                    self.menu_bar.set(hwnd, host.zuiWaker());
                    return 0;
                },
                win32.WM_COMMAND => {
                    const from_a_menu = win32.hiword(wparam) == 0 and lparam == 0;
                    if (from_a_menu) self.menu_bar.answerCommand(win32.loword(wparam), host.zuiWaker());
                    return 0;
                },
                win32.WM_ENTERMENULOOP => self.menu_bar.beginMenuLoop(wparam != 0),
                win32.WM_EXITMENULOOP => self.menu_bar.endMenuLoop(hwnd, wm_set_menu_bar),
                win32.WM_GETOBJECT => if (self.accessibility.answerGetObject(hwnd, wparam, lparam)) |answered| return answered,
                win32.WM_DROPFILES => {
                    self.receiveDrop(@ptrFromInt(wparam), at);
                    return 0;
                },
                win32.WM_QUERYENDSESSION => {
                    self.reportSessionEnding();
                    return 1;
                },
                // The process may end as soon as this returns.
                win32.WM_ENDSESSION => {
                    if (wparam == 0) {
                        state.session_ending = false;
                        self.revokeSessionEndRequest();
                        return 0;
                    }
                    self.reportSessionEnding();
                    if (!self.isTerminateDelivered()) host.awaitTerminatePolled();
                    return 0;
                },
                win32.WM_POWERBROADCAST => switch (wparam) {
                    win32.PBT_APMSUSPEND => self.deliver(.{ .lifecycle = .@"suspend" }),
                    win32.PBT_APMRESUMEAUTOMATIC => self.deliver(.{ .lifecycle = .@"resume" }),
                    win32.PBT_APMPOWERSTATUSCHANGE => self.reportEnvironment(hwnd, false),
                    else => {},
                },
                win32.WM_SETTINGCHANGE, win32.WM_THEMECHANGED, win32.WM_DWMCOLORIZATIONCOLORCHANGED => self.reportEnvironment(hwnd, false),
                else => {},
            }
            return win32.DefWindowProcW(hwnd, message, wparam, lparam);
        }

        fn hitTestNonClient(self: *Window, hwnd: win32.HWND, lparam: win32.LPARAM) win32.LRESULT {
            const system_answer = win32.DefWindowProcW(hwnd, win32.WM_NCHITTEST, 0, lparam);
            if (chrome.isResizeCode(system_answer)) return system_answer;
            const screen = win32.pointFromLparam(lparam);
            var point: win32.POINT = .{ .x = screen[0], .y = screen[1] };
            _ = win32.ScreenToClient(hwnd, &point);
            const resizable = self.thread_state.options.resizable;
            if (resizable and win32.IsZoomed(hwnd) == 0) {
                const band = resizeBandThickness(win32.GetDpiForWindow(hwnd));
                if (point.y >= 0 and point.y < band) {
                    var client: win32.RECT = .{};
                    _ = win32.GetClientRect(hwnd, &client);
                    if (point.x < band) return win32.HTTOPLEFT;
                    if (point.x >= client.right - band) return win32.HTTOPRIGHT;
                    return win32.HTTOP;
                }
            }
            const kind = chrome_regions.windowManagerKind(self.chrome_snapshot.kindAt(point), resizable) orelse return win32.HTCLIENT;
            return chrome.hitTestCode(kind);
        }

        fn reportSessionEnding(self: *Window) void {
            if (self.thread_state.session_ending) return;
            self.thread_state.session_ending = true;
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            self.inbox.pushRevocableTerminateRequest();
            self.endWaitsUntilPolled();
        }

        fn revokeSessionEndRequest(self: *Window) void {
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            self.inbox.revokeTerminateRequest();
            // Left set by another window's poll, it would end the next session end's wait at once.
            _ = win32.ResetEvent(self.host.terminate_polled);
        }

        fn isTerminateDelivered(self: *Window) bool {
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            return self.terminate_delivered;
        }

        fn reportState(self: *Window, window_state: zui.Environment.WindowState) void {
            const environment = &self.thread_state.environment;
            if (window_state == environment.window_state) return;
            environment.window_state = window_state;
            self.deliver(.{ .environment = .{ .window_state = window_state } });
            self.host.reportVisibility();
        }

        fn typeCharacter(self: *Window, unit: u16) void {
            const state = &self.thread_state;
            if (std.unicode.utf16IsHighSurrogate(unit)) {
                state.high_surrogate = unit;
                return;
            }
            const high = state.high_surrogate;
            state.high_surrogate = null;
            // Control characters already arrived as keys.
            if (unit < 0x20 or unit == 0x7F) return;
            const codepoint: u21 = if (std.unicode.utf16IsLowSurrogate(unit))
                std.unicode.utf16DecodeSurrogatePair(&.{ high orelse return, unit }) catch return
            else
                unit;
            var utf8: [4]u8 = undefined;
            const len = std.unicode.utf8Encode(codepoint, &utf8) catch return;
            self.deliverText(utf8[0..len]);
        }

        fn receiveDrop(self: *Window, drop: win32.HDROP, at: zui.Instant) void {
            defer win32.DragFinish(drop);
            var point: win32.POINT = .{};
            _ = win32.DragQueryPoint(drop, &point);
            const count = win32.DragQueryFileW(drop, 0xFFFFFFFF, null, 0);

            const host = self.host;
            win32.AcquireSRWLockExclusive(&host.lock);
            defer win32.ReleaseSRWLockExclusive(&host.lock);
            const inbox = &self.inbox;
            const items = inbox.unusedItemBytes();
            var items_len: usize = 0;
            for (0..count) |index| {
                const path_utf16 = &host.dropped_path_utf16;
                const len = win32.DragQueryFileW(drop, @intCast(index), path_utf16, path_utf16.len);
                const kind_and_end_len = 2;
                const needed = std.unicode.calcWtf8Len(path_utf16[0..len]) + kind_and_end_len;
                if (len == 0 or needed > items.len - items_len) {
                    inbox.dropped_bytes +|= @intCast(needed);
                    continue;
                }
                items[items_len] = @intFromEnum(zui.DataKind.path);
                items_len += 1;
                items_len += std.unicode.wtf16LeToWtf8(items[items_len..], path_utf16[0..len]);
                items[items_len] = 0;
                items_len += 1;
            }
            if (items_len == 0) return;
            inbox.pushDataDropped(.{ @floatFromInt(point.x), @floatFromInt(point.y) }, items_len, at);
            self.endWaitsUntilPolled();
        }

        fn applyRequests(self: *Window, hwnd: win32.HWND) void {
            const state = &self.thread_state;
            win32.AcquireSRWLockExclusive(&self.host.lock);
            const requests = self.requests;
            const session = self.requested_session;
            state.applied_pixels_per_unit = self.requested_pixels_per_unit;
            win32.ReleaseSRWLockExclusive(&self.host.lock);

            if (requests.cursor != state.applied.cursor and state.tracking_mouse) {
                _ = win32.SetCursor(state.cursors.get(requests.cursor));
            }
            state.applied = requests;

            if (state.text_session) |*previous| {
                const continued = if (session) |*next| next.continues(previous) else false;
                if (!continued) {
                    self.cancelComposition(hwnd);
                } else if (session.?.revision != previous.revision or !session.?.showsSameTextAs(previous)) {
                    state.reconverting = null;
                }
            }
            state.text_session = session;
            self.setImeEnabled(hwnd, if (session) |*asking| !asking.isConcealed() else false);
            if (state.ime_enabled) self.placeImeWindows(hwnd);
        }

        fn placeImeWindows(self: *Window, hwnd: win32.HWND) void {
            const requested = self.thread_state.applied.text_input orelse return;
            const context = ime.Context.open(hwnd, self.host.ime_fake) orelse return;
            defer context.close();
            context.placeWindowsAt(self.inClientPixels(requested.caret));
        }

        /// Without a focused editable, an IME would take keys meant for the
        /// application, and in a concealed one it would learn what is typed.
        fn setImeEnabled(self: *Window, hwnd: win32.HWND, enabled: bool) void {
            if (self.thread_state.ime_enabled == enabled) return;
            self.thread_state.ime_enabled = enabled;
            _ = win32.ImmAssociateContextEx(hwnd, null, if (enabled) win32.IACE_DEFAULT else 0);
        }

        /// Windows before 11 22H2 refuses `DWMWA_SYSTEMBACKDROP_TYPE`.
        fn applyMaterial(self: *const Window, hwnd: win32.HWND, material: zui.SystemMaterial) bool {
            if (material == .none or self.host.system_material_unavailable) return false;
            const backdrop: win32.DWORD = switch (material) {
                .none => unreachable,
                .window => win32.DWMSBT_MAINWINDOW,
                .transient => win32.DWMSBT_TRANSIENTWINDOW,
            };
            if (win32.DwmSetWindowAttribute(hwnd, win32.DWMWA_SYSTEMBACKDROP_TYPE, &backdrop, @sizeOf(win32.DWORD)) != 0) return false;
            // Extended from the top, or as a whole sheet, the frame brings the
            // system's caption and its buttons, which show through a clear
            // custom title bar. Extended from the bottom it brings neither.
            const taller_than_any_window = 0x4000;
            const frame_margins: win32.MARGINS = if (self.custom_title_bar)
                .{ .left = 0, .right = 0, .top = 0, .bottom = taller_than_any_window }
            else
                .{ .left = -1, .right = -1, .top = -1, .bottom = -1 };
            return win32.DwmExtendFrameIntoClientArea(hwnd, &frame_margins) == 0;
        }

        fn reportEnvironment(self: *Window, hwnd: win32.HWND, first: bool) void {
            const reported = &self.thread_state.environment;
            const locale = readLocale(self.host.forced_locale);
            const reduced_transparency = !readTransparencyEnabled();
            const theme = readTheme();
            const shows_material = self.thread_state.backdrop_applied and !reduced_transparency;
            const current: ReportedSettings = .{
                .theme = theme,
                .contrast = readContrast(),
                .reduced_motion = readReducedMotion(),
                .power = readPower(),
                .reduced_transparency = reduced_transparency,
                .system_material = shows_material,
                .system_material_range = if (shows_material and self.thread_state.options.material == .window) mica.ranges.get(theme) else null,
                .accent = self.host.forced_accent orelse readAccent(),
                .text_scale = readTextScale(self.host.text_scale_registry_key),
                .locale = locale.locale,
                .direction = locale.direction,
                .custom_title_bar = if (first) self.custom_title_bar else reported.custom_title_bar,
                .window_state = if (!first) reported.window_state else if (win32.IsZoomed(hwnd) != 0) .maximized else .normal,
            };
            const theme_changed = first or current.theme != reported.theme;
            const previous: ?ReportedSettings = if (first) null else .of(reported.*);
            _ = environment_changes.deliverChanges(ReportedSettings, previous, current, self, deliverEnvironmentChange);
            inline for (std.meta.fields(ReportedSettings)) |field| @field(reported, field.name) = @field(current, field.name);
            const interaction = readInteraction(self.host.forced_locale, self.host.forced_double_click_seconds, current.text_scale);
            _ = InteractionSettings.deliverChanges(&self.thread_state.reported_interaction, &interaction, self, deliverEnvironmentChange);
            self.thread_state.reported_interaction = interaction;
            if (theme_changed) {
                const dark: win32.BOOL = @intFromBool(current.theme == .dark);
                _ = win32.DwmSetWindowAttribute(hwnd, win32.DWMWA_USE_IMMERSIVE_DARK_MODE, &dark, @sizeOf(win32.BOOL));
            }
            self.reportDisplayColor(hwnd, first);
        }

        fn deliverEnvironmentChange(self: *Window, change: zui.EnvironmentChange) void {
            win32.AcquireSRWLockExclusive(&self.host.lock);
            defer win32.ReleaseSRWLockExclusive(&self.host.lock);
            self.inbox.pushEnvironmentChange(change);
            self.endWaitsUntilPolled();
        }

        fn reportDisplayColor(self: *Window, hwnd: win32.HWND, first: bool) void {
            const state = &self.thread_state;
            const monitor = win32.MonitorFromWindow(hwnd, win32.MONITOR_DEFAULTTONEAREST);
            state.monitor = monitor;
            const color: display.DisplayColor = self.host.forced_display_color orelse if (monitor) |shown_on| .read(shown_on) else .sdr;
            const format: zui.OutputFormat = if (color.hdr and state.options.output_formats.contains(.scrgb_fp16)) .scrgb_fp16 else .sdr;
            win32.AcquireSRWLockExclusive(&self.host.lock);
            const format_changed = format != self.output_format;
            self.output_format = format;
            win32.ReleaseSRWLockExclusive(&self.host.lock);

            const reported = &state.environment;
            const headroom = if (format == .scrgb_fp16) color.headroom() else 1;
            if (first or headroom != reported.hdr_headroom) {
                reported.hdr_headroom = headroom;
                self.deliver(.{ .environment = .{ .hdr_headroom = headroom } });
            } else if (format_changed) {
                self.signalInput();
            }
        }
    };

    /// Call before `init` on a host made with `create`, whose fields are undefined.
    ///
    /// ```zig
    /// const host = try gpa.create(Host);
    /// host.setFieldsToDefaults();
    /// host.forced_scale = 1;
    /// try host.init(io, .{ .title = "zui", .size = .{ 640, 320 } });
    /// ```
    pub fn setFieldsToDefaults(self: *Host) void {
        field_defaults.setToDefaults(Host, self);
    }

    pub fn init(self: *Host, io: std.Io, options: zui.WindowOptions) !void {
        const forced_scale = self.forced_scale;
        const system_material_unavailable = self.system_material_unavailable;
        const forced_display_color = self.forced_display_color;
        const forced_accent = self.forced_accent;
        const forced_double_click_seconds = self.forced_double_click_seconds;
        const service_fake = self.service_fake;
        const ime_fake = self.ime_fake;
        const forced_locale = self.forced_locale;
        const text_scale_registry_key = self.text_scale_registry_key;
        const session_end_wait_ms = self.session_end_wait_ms;
        const forced_window_shows_frames = self.forced_window_shows_frames;
        self.* = .{
            .io = io,
            .forced_scale = forced_scale,
            .system_material_unavailable = system_material_unavailable,
            .forced_display_color = forced_display_color,
            .forced_accent = forced_accent,
            .forced_double_click_seconds = forced_double_click_seconds,
            .service_fake = service_fake,
            .ime_fake = ime_fake,
            .forced_locale = forced_locale,
            .text_scale_registry_key = text_scale_registry_key,
            .session_end_wait_ms = session_end_wait_ms,
            .forced_window_shows_frames = forced_window_shows_frames,
            .main_hwnd = undefined,
            .message_window = undefined,
            .window_thread = undefined,
            .window_created = try manualResetEvent(),
            .woken = try manualResetEvent(),
            .input_arrived = try manualResetEvent(),
            .terminate_polled = try manualResetEvent(),
            .timer = win32.CreateWaitableTimerExW(null, null, win32.CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, win32.TIMER_ALL_ACCESS) orelse
                win32.CreateWaitableTimerExW(null, null, 0, win32.TIMER_ALL_ACCESS) orelse return error.NoTimer,
            .low_memory = win32.CreateMemoryResourceNotification(0),
            .next_window_id = 1,
            .notification_tip = @splat(0),
            .lock = .{},
            .windows = undefined,
            .dropped_path_utf16 = undefined,
            .message_window_init_error = null,
            .closing = false,
            .visibility = .{},
            .message_window_destroyed = false,
            .open_hand = null,
            .closed_hand = null,
            .file_watches = .{},
            .text_scale_watch = .{},
            .scroll_bars_watch = .{},
            .services = .{ .fake = service_fake },
        };
        for (&self.windows) |*window| window.* = .{ .host = self };
        titleCutToFit(options.title, &self.notification_tip);
        try self.prepareWindow(&self.windows[0], .main, options);
        errdefer self.windows[0].accessibility.deinit();
        _ = win32.SetProcessDpiAwarenessContext(win32.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        self.window_thread = try std.Thread.spawn(.{}, runWindowThread, .{self});
        if (win32.WaitForSingleObject(self.window_created, 10 * std.time.ms_per_s) != win32.WAIT_OBJECT_0) return error.WindowThreadDidNotStart;
        const init_error: ?anyerror = if (self.message_window_init_error != null) self.message_window_init_error else self.windows[0].thread_state.init_error;
        if (init_error) |err| {
            self.window_thread.join();
            return err;
        }
        self.main_hwnd = self.windows[0].hwnd;
        _ = console_host.cmpxchgStrong(null, self, .acq_rel, .monotonic);
        _ = win32.SetConsoleCtrlHandler(onConsoleControl, 1);
    }

    pub fn deinit(self: *Host) void {
        if (console_host.cmpxchgStrong(self, null, .acq_rel, .monotonic) == null) _ = win32.SetConsoleCtrlHandler(onConsoleControl, 0);
        self.file_watches.stopAll();
        _ = win32.PostMessageW(self.message_window, wm_close_host, 0, 0);
        self.window_thread.join();
        self.text_scale_watch.stop();
        self.scroll_bars_watch.stop();
        for ([_]?win32.HANDLE{ self.window_created, self.woken, self.input_arrived, self.terminate_polled, self.timer, self.low_memory }) |handle| {
            if (handle) |open| _ = win32.CloseHandle(open);
        }
    }

    pub fn zuiOpenWindow(self: *Host, options: zui.WindowOptions) zui.OpenWindowError!zui.WindowId {
        const slot = self.freeSlot() orelse return error.TooManyWindows;
        const window = &self.windows[slot];
        const id: zui.WindowId = @enumFromInt(self.next_window_id);
        self.prepareWindow(window, id, options) catch return error.WindowNotCreated;
        _ = win32.SendMessageW(self.message_window, wm_open_window, slot, 0);
        if (window.thread_state.init_error != null) {
            window.accessibility.deinit();
            return error.WindowNotCreated;
        }
        self.next_window_id += 1;
        return id;
    }

    pub fn zuiCloseWindow(self: *Host, id: zui.WindowId) void {
        const window = self.windowById(id) orelse return;
        win32.AcquireSRWLockExclusive(&self.lock);
        window.close_requested = true;
        win32.ReleaseSRWLockExclusive(&self.lock);
        _ = win32.SendMessageW(window.hwnd, wm_close_window, 0, 0);
    }

    fn freeSlot(self: *Host) ?usize {
        win32.AcquireSRWLockExclusive(&self.lock);
        defer win32.ReleaseSRWLockExclusive(&self.lock);
        for (self.windows, 0..) |window, slot| if (!window.in_use) return slot;
        return null;
    }

    fn prepareWindow(self: *Host, window: *Window, id: zui.WindowId, options: zui.WindowOptions) !void {
        window.* = .{ .host = self, .id = id, .custom_title_bar = options.title_bar == .custom, .thread_state = .{ .options = options } };
        try window.accessibility.init(options.semantics, .{ .context = window, .deliverFn = Window.deliverAction }, layout_units_per_wheel_notch);
    }

    pub fn windowById(self: *Host, id: zui.WindowId) ?*Window {
        win32.AcquireSRWLockExclusive(&self.lock);
        defer win32.ReleaseSRWLockExclusive(&self.lock);
        for (&self.windows) |*window| if (window.in_use and window.id == id) return window;
        return null;
    }

    fn openWindowOrPanic(self: *Host, id: zui.WindowId) *Window {
        return self.windowById(id) orelse std.debug.panic("zui_host: window {d} is not open", .{@intFromEnum(id)});
    }

    /// Sets `service_fake` after `init`. Call it before the first service call,
    /// from the thread that makes them.
    ///
    /// ```zig
    /// pub fn init(app: *App, start: zui_app.Start(App)) !void {
    ///     if (app.checking) start.host.fakeServices(&app.service_fake);
    /// }
    /// ```
    pub fn fakeServices(self: *Host, fake: *services.ServiceFake) void {
        win32.AcquireSRWLockExclusive(&self.services.lock);
        defer win32.ReleaseSRWLockExclusive(&self.services.lock);
        self.service_fake = fake;
        self.services.fake = fake;
    }

    fn manualResetEvent() !win32.HANDLE {
        return win32.CreateEventW(null, 1, 0, null) orelse error.NoEvent;
    }

    pub fn now(self: *const Host) zui.Instant {
        return .fromTimestamp(std.Io.Timestamp.now(self.io, .awake));
    }

    pub fn zuiPoll(self: *Host, id: zui.WindowId, record: *zui.RecordBuilder) bool {
        const window = self.windowById(id) orelse return false;
        if (window.terminate_delivered) return false;
        const timing = self.compositorTiming();
        win32.AcquireSRWLockExclusive(&self.lock);
        defer win32.ReleaseSRWLockExclusive(&self.lock);
        window.has_something_to_poll = false;
        if (!self.anyWindowHasSomethingToPoll()) _ = win32.ResetEvent(self.input_arrived);
        if (window.close_requested) return false;

        const scale = self.forced_scale orelse @as(f32, @floatFromInt(window.dpi)) / win32.USER_DEFAULT_SCREEN_DPI;
        const pixels_per_unit = scale * record.params.zoom;
        window.pixels_per_unit = pixels_per_unit;
        const polled_at = self.now();
        record.begin(.{
            .now = polled_at,
            .viewport = .{ @as(f32, @floatFromInt(window.client_size[0])) / pixels_per_unit, @as(f32, @floatFromInt(window.client_size[1])) / pixels_per_unit },
            .scale = @splat(scale),
            .predicted = if (timing) |compositor| compositor.nextRefreshAfter(polled_at) else null,
        });
        if (window.inbox.drainInto(record, pixels_per_unit)) {
            window.terminate_delivered = true;
            _ = win32.SetEvent(self.terminate_polled);
        }

        if (self.low_memory) |notification| {
            var low: win32.BOOL = 0;
            _ = win32.QueryMemoryResourceNotification(notification, &low);
            if (low != 0 and !window.was_low_on_memory) record.append(.{ .lifecycle = .low_memory });
            window.was_low_on_memory = low != 0;
        }
        return true;
    }

    /// Call with `lock` held.
    fn anyWindowHasSomethingToPoll(self: *const Host) bool {
        for (self.windows) |window| if (window.in_use and window.has_something_to_poll) return true;
        return false;
    }

    /// Handles messages other threads send while it waits, so a waiting window
    /// thread cannot deadlock the poll.
    fn awaitTerminatePolled(self: *Host) void {
        const deadline = self.now().addNanoseconds(@as(u64, self.session_end_wait_ms) * std.time.ns_per_ms);
        const handles = [_]win32.HANDLE{self.terminate_polled};
        while (self.now().isBefore(deadline)) {
            const remaining_ns = deadline.nanoseconds -| self.now().nanoseconds;
            const remaining_ms = std.math.lossyCast(win32.DWORD, (remaining_ns + std.time.ns_per_ms - 1) / std.time.ns_per_ms);
            switch (win32.MsgWaitForMultipleObjects(handles.len, &handles, 0, remaining_ms, win32.QS_SENDMESSAGE)) {
                win32.WAIT_OBJECT_0 + handles.len => {
                    var message: win32.MSG = undefined;
                    _ = win32.PeekMessageW(&message, null, 0, 0, win32.PM_NOREMOVE | win32.PM_QS_SENDMESSAGE);
                },
                else => return,
            }
        }
    }

    pub fn zuiWaker(self: *Host) zui.Waker {
        return .{ .context = self, .wakeFn = wake };
    }

    fn wake(context: *anyopaque) void {
        const self: *Host = @ptrCast(@alignCast(context));
        _ = win32.SetEvent(self.woken);
    }

    pub fn zuiWait(self: *Host, next: zui.NextFrame) void {
        // Cleared after the wait, so a wake that came before it ends it.
        defer _ = win32.ResetEvent(self.woken);
        const any_event = [_]win32.HANDLE{ self.woken, self.input_arrived };
        switch (next) {
            .immediately => {},
            .next_display_frame => {
                const wait = self.displayFrameWait() orelse return;
                if (wait.input_ends_it) self.waitUntil(wait.until, &any_event) else self.waitUntil(wait.until, &.{self.woken});
            },
            .on_event => self.waitUntil(null, &any_event),
            .at => |instant| self.waitUntil(instant, &any_event),
        }
    }

    fn waitUntil(self: *Host, deadline: ?zui.Instant, events: []const win32.HANDLE) void {
        const instant = deadline orelse {
            _ = win32.WaitForMultipleObjects(@intCast(events.len), events.ptr, 0, win32.INFINITE);
            return;
        };
        const remaining = instant.nanoseconds -| self.now().nanoseconds;
        if (remaining == 0) return;
        // Negative is relative, in 100 ns units, rounded up.
        const due: i64 = -@as(i64, @intCast((remaining + 99) / 100));
        if (win32.SetWaitableTimer(self.timer, &due, 0, null, null, 0) == 0) return;
        var handles: [3]win32.HANDLE = undefined;
        @memcpy(handles[0..events.len], events);
        handles[events.len] = self.timer;
        _ = win32.WaitForMultipleObjects(@intCast(events.len + 1), &handles, 0, win32.INFINITE);
        _ = win32.CancelWaitableTimer(self.timer);
        // A high-resolution timer can fire a few microseconds early.
        while (self.now().isBefore(instant) and win32.WaitForMultipleObjects(@intCast(events.len), events.ptr, 0, 0) == win32.WAIT_TIMEOUT) {
            std.atomic.spinLoopHint();
        }
    }

    const DisplayFrameWait = struct {
        until: ?zui.Instant,
        input_ends_it: bool,
    };

    fn displayFrameWait(self: *Host) ?DisplayFrameWait {
        const timing = self.compositorTiming() orelse return null;
        var shows_frames: [max_windows]bool = undefined;
        for (&self.windows, &shows_frames) |*window, *shows| shows.* = self.windowShowsFrames(window);
        const now_instant = self.now();
        win32.AcquireSRWLockExclusive(&self.lock);
        defer win32.ReleaseSRWLockExclusive(&self.lock);
        var wait: DisplayFrameWait = .{ .until = null, .input_ends_it = true };
        var any_open = false;
        for (&self.windows, shows_frames) |*window, shows| if (window.in_use) {
            any_open = true;
            window.frame_clock.settle(now_instant, shows);
            switch (window.frame_clock.hold(now_instant, shows)) {
                .released => wait.until = earlier(wait.until, timing.nextRefreshAfter(now_instant)),
                .until => |instant| {
                    wait.until = earlier(wait.until, instant);
                    wait.input_ends_it = false;
                },
                .until_input => {},
            }
        };
        return if (any_open) wait else null;
    }

    fn compositorTiming(self: *const Host) ?RefreshTiming {
        var info: win32.DWM_TIMING_INFO = .{};
        if (win32.DwmGetCompositionTimingInfo(null, &info) < 0 or info.qpcRefreshPeriod == 0) return null;
        var frequency: i64 = 0;
        var counter: i64 = 0;
        if (win32.QueryPerformanceFrequency(&frequency) == 0 or frequency <= 0) return null;
        _ = win32.QueryPerformanceCounter(&counter);
        const now_instant = self.now();
        const ticks_per_second: u64 = @intCast(frequency);
        const counter_now: u64 = @intCast(@max(counter, 0));
        const refresh_at: zui.Instant = if (info.qpcVBlank <= counter_now)
            .fromNanoseconds(now_instant.nanoseconds -| nanosecondsOfTicks(counter_now - info.qpcVBlank, ticks_per_second))
        else
            now_instant.addNanoseconds(nanosecondsOfTicks(info.qpcVBlank - counter_now, ticks_per_second));
        return .{ .refresh_at = refresh_at, .refresh_ns = @max(1, nanosecondsOfTicks(info.qpcRefreshPeriod, ticks_per_second)) };
    }

    fn nanosecondsOfTicks(ticks: u64, ticks_per_second: u64) u64 {
        return std.math.lossyCast(u64, @as(u128, ticks) * std.time.ns_per_s / ticks_per_second);
    }

    fn windowShowsFrames(self: *Host, window: *const Window) bool {
        if (self.forced_window_shows_frames) |forced| return forced;
        win32.AcquireSRWLockExclusive(&self.lock);
        const open = window.in_use;
        const hwnd = window.hwnd;
        win32.ReleaseSRWLockExclusive(&self.lock);
        if (!open) return false;
        if (win32.IsWindowVisible(hwnd) == 0 or win32.IsIconic(hwnd) != 0) return false;
        // A window on another virtual desktop is cloaked.
        var cloaked: win32.DWORD = 0;
        if (win32.DwmGetWindowAttribute(hwnd, win32.DWMWA_CLOAKED, &cloaked, @sizeOf(win32.DWORD)) < 0) return true;
        return cloaked == 0;
    }

    pub fn zuiFrameClock(self: *Host, id: zui.WindowId) zui.FrameClock {
        const window = self.windowById(id) orelse return .{};
        const timing = self.compositorTiming() orelse return .{};
        const shows = self.windowShowsFrames(window);
        const now_instant = self.now();
        win32.AcquireSRWLockExclusive(&self.lock);
        defer win32.ReleaseSRWLockExclusive(&self.lock);
        return window.frame_clock.settleAndRead(now_instant, timing, shows, window.has_something_to_poll);
    }

    pub fn zuiPresenting(self: *Host, id: zui.WindowId, frame: zui.PresentedFrame) void {
        const window = self.windowById(id) orelse return;
        const timing = self.compositorTiming() orelse return;
        const now_instant = self.now();
        win32.AcquireSRWLockExclusive(&self.lock);
        defer win32.ReleaseSRWLockExclusive(&self.lock);
        window.frame_clock.presenting(frame.frame, now_instant, timing);
    }

    /// Panics if the window is not open.
    pub fn zuiSurface(self: *Host, id: zui.WindowId) zui.Surface {
        const window = self.openWindowOrPanic(id);
        win32.AcquireSRWLockExclusive(&self.lock);
        defer win32.ReleaseSRWLockExclusive(&self.lock);
        return .{
            .window = id,
            .pixel_size = window.client_size,
            .scale = self.forced_scale orelse @as(f32, @floatFromInt(window.dpi)) / win32.USER_DEFAULT_SCREEN_DPI,
            .format = window.output_format,
            .path = .{ .native_window = .{ .win32 = .{ .hwnd = window.hwnd } } },
        };
    }

    /// Panics if the window is not open.
    pub fn zuiSurfaceAdapter(self: *Host, id: zui.WindowId) ?zui.AdapterId {
        return @import("surface_adapter.zig").ofWindow(self.openWindowOrPanic(id).hwnd);
    }

    pub fn zuiApply(self: *Host, id: zui.WindowId, requests: zui.HostRequests) void {
        const window = self.windowById(id) orelse return;
        win32.AcquireSRWLockExclusive(&self.lock);
        const changed = window.keepRequests(requests);
        win32.ReleaseSRWLockExclusive(&self.lock);
        if (changed) _ = win32.PostMessageW(window.hwnd, wm_apply_requests, 0, 0);
    }

    pub fn zuiSemantics(self: *Host, id: zui.WindowId, nodes: []const zui.SemanticNode) zui.SemanticsDropped {
        const window = self.windowById(id) orelse return .{};
        const dropped = window.accessibility.publish(nodes, window.pixels_per_unit);
        if (window.accessibility.hasRoom() and uia.UiaClientsAreListening() != 0) _ = win32.PostMessageW(window.hwnd, wm_semantics_changed, 0, 0);
        return dropped;
    }

    pub fn zuiChromeRegions(self: *Host, id: zui.WindowId, regions: []const zui.ChromeRegion) void {
        const window = self.windowById(id) orelse return;
        if (!window.custom_title_bar) return;
        window.chrome_snapshot.publish(regions, window.pixels_per_unit);
    }

    /// Closes the main window as its close button does: the next poll
    /// returns false.
    pub fn close(self: *Host) void {
        const window = self.windowById(.main) orelse return;
        _ = win32.SendMessageW(window.hwnd, win32.WM_CLOSE, 0, 0);
    }

    /// Minimizes the main window as its minimize button does.
    pub fn minimize(self: *Host) void {
        const window = self.windowById(.main) orelse return;
        _ = win32.PostMessageW(window.hwnd, win32.WM_SYSCOMMAND, win32.SC_MINIMIZE, 0);
    }

    /// Maximizes the main window, or restores it when it is maximized.
    pub fn toggleMaximized(self: *Host) void {
        const window = self.windowById(.main) orelse return;
        _ = win32.PostMessageW(window.hwnd, win32.WM_SYSCOMMAND, if (win32.IsZoomed(window.hwnd) != 0) win32.SC_RESTORE else win32.SC_MAXIMIZE, 0);
    }

    /// The main window's client area, in physical pixels.
    pub fn clientSize(self: *Host) [2]u32 {
        const window = self.windowById(.main) orelse return .{ 0, 0 };
        win32.AcquireSRWLockExclusive(&self.lock);
        defer win32.ReleaseSRWLockExclusive(&self.lock);
        return window.client_size;
    }

    /// As of the last poll of the window.
    pub fn pixelsPerUnit(self: *Host, id: zui.WindowId) f32 {
        const window = self.windowById(id) orelse return 1;
        return window.pixels_per_unit;
    }

    fn deliverToEveryWindow(self: *Host, event: zui.Event) void {
        win32.AcquireSRWLockExclusive(&self.lock);
        defer win32.ReleaseSRWLockExclusive(&self.lock);
        for (&self.windows) |*window| if (window.in_use) {
            window.inbox.push(event);
            window.endWaitsUntilPolled();
        };
    }

    const class_name = W("zui_host_window");
    const message_window_class_name = W("zui_host_message_window");

    fn runWindowThread(self: *Host) void {
        // The shell's dialogs need a single-threaded apartment.
        const com_initialized = win32.succeeded(win32.CoInitializeEx(null, win32.COINIT_APARTMENTTHREADED));
        defer if (com_initialized) win32.CoUninitialize();
        self.message_window = self.createMessageWindow() catch |err| {
            self.message_window_init_error = err;
            _ = win32.SetEvent(self.window_created);
            return;
        };
        self.open_hand = self.createCursor(.grab);
        self.closed_hand = self.createCursor(.grabbing);
        defer for ([_]?win32.HCURSOR{ self.open_hand, self.closed_hand }) |hand| {
            if (hand) |created| _ = win32.DestroyCursor(created);
        };
        self.createWindow(&self.windows[0]);
        if (self.windows[0].thread_state.init_error != null) {
            _ = win32.DestroyWindow(self.message_window);
        } else {
            self.text_scale_watch.start(self.text_scale_registry_key, self.message_window, wm_text_scale_changed);
            self.scroll_bars_watch.start(scroll_bars_registry_key, self.message_window, wm_scroll_bars_changed);
        }
        _ = win32.SetEvent(self.window_created);

        var message: win32.MSG = undefined;
        while (win32.GetMessageW(&message, null, 0, 0) > 0) {
            _ = win32.TranslateMessage(&message);
            _ = win32.DispatchMessageW(&message);
        }
    }

    fn createMessageWindow(self: *Host) !win32.HWND {
        const instance = win32.GetModuleHandleW(null);
        const class: win32.WNDCLASSEXW = .{ .lpfnWndProc = messageWindowProcedure, .hInstance = instance, .lpszClassName = message_window_class_name };
        // Fails harmlessly when an earlier host registered it.
        _ = win32.RegisterClassExW(&class);
        const message_window = win32.CreateWindowExW(0, message_window_class_name, W("zui host"), 0, 0, 0, 0, 0, win32.HWND_MESSAGE, null, instance, null) orelse return error.WindowNotCreated;
        _ = win32.SetWindowLongPtrW(message_window, win32.GWLP_USERDATA, @bitCast(@intFromPtr(self)));
        return message_window;
    }

    fn messageWindowProcedure(hwnd: win32.HWND, message: win32.UINT, wparam: win32.WPARAM, lparam: win32.LPARAM) callconv(.winapi) win32.LRESULT {
        const address: usize = @bitCast(win32.GetWindowLongPtrW(hwnd, win32.GWLP_USERDATA));
        if (address == 0) return win32.DefWindowProcW(hwnd, message, wparam, lparam);
        const self: *Host = @ptrFromInt(address);
        return self.handleMessageWindowMessage(hwnd, message, wparam, lparam);
    }

    fn handleMessageWindowMessage(self: *Host, hwnd: win32.HWND, message: win32.UINT, wparam: win32.WPARAM, lparam: win32.LPARAM) win32.LRESULT {
        switch (message) {
            wm_open_window => {
                self.createWindow(&self.windows[wparam]);
                return 0;
            },
            wm_close_host => {
                self.closing = true;
                for (&self.windows) |*window| if (window.in_use) {
                    _ = win32.SendMessageW(window.hwnd, wm_close_window, 0, 0);
                };
                self.destroyMessageWindowOnceEveryWindowIs();
                return 0;
            },
            win32.WM_DESTROY => {
                self.services.removeNotifyIcon(hwnd);
                win32.PostQuitMessage(0);
                return 0;
            },
            wm_read_clipboard => {
                self.services.answerClipboardRead(hwnd, self.zuiWaker());
                return 0;
            },
            wm_open_url => {
                self.services.openUrl(hwnd);
                return 0;
            },
            wm_show_notification => {
                self.services.showNotification(hwnd, wm_notify_icon, &self.notification_tip, self.zuiWaker());
                return 0;
            },
            wm_notify_icon => {
                self.services.answerNotifyIconEvent(hwnd, lparam, self.zuiWaker());
                return 0;
            },
            wm_text_scale_changed => {
                self.text_scale_watch.rearm();
                for (&self.windows) |*window| if (window.in_use) window.reportEnvironment(window.hwnd, false);
                return 0;
            },
            wm_scroll_bars_changed => {
                self.scroll_bars_watch.rearm();
                for (&self.windows) |*window| if (window.in_use) window.reportEnvironment(window.hwnd, false);
                return 0;
            },
            else => {},
        }
        return win32.DefWindowProcW(hwnd, message, wparam, lparam);
    }

    fn freeWindow(self: *Host, window: *Window) void {
        window.accessibility.deinit();
        win32.AcquireSRWLockExclusive(&self.lock);
        window.in_use = false;
        window.has_something_to_poll = false;
        win32.ReleaseSRWLockExclusive(&self.lock);
        if (self.closing) self.destroyMessageWindowOnceEveryWindowIs() else self.reportVisibility();
    }

    fn reportVisibility(self: *Host) void {
        const windows = ApplicationVisibility.Windows.count(&self.windows, Window.isSeen);
        if (self.visibility.update(windows)) |change| self.deliverToEveryWindow(.{ .lifecycle = change });
    }

    fn destroyMessageWindowOnceEveryWindowIs(self: *Host) void {
        if (self.message_window_destroyed) return;
        for (self.windows) |window| if (window.in_use) return;
        self.message_window_destroyed = true;
        _ = win32.DestroyWindow(self.message_window);
    }

    fn anyMenuBarOpen(self: *const Host) bool {
        for (self.windows) |window| if (window.in_use and window.menu_bar.menus_open) return true;
        return false;
    }

    fn createWindow(self: *Host, window: *Window) void {
        const hwnd = createWin32Window(window) catch |err| {
            window.thread_state.init_error = err;
            return;
        };
        window.hwnd = hwnd;
        win32.AcquireSRWLockExclusive(&self.lock);
        window.in_use = true;
        win32.ReleaseSRWLockExclusive(&self.lock);
        self.reportVisibility();
    }

    fn createWin32Window(window: *Window) !win32.HWND {
        const instance = win32.GetModuleHandleW(null);
        const state = &window.thread_state;
        for (std.enums.values(zui.Cursor)) |cursor| state.cursors.set(cursor, window.host.cursorHandle(cursor));
        const class: win32.WNDCLASSEXW = .{
            .style = win32.CS_OWNDC | win32.CS_HREDRAW | win32.CS_VREDRAW,
            .lpfnWndProc = windowProcedure,
            .hInstance = instance,
            .hCursor = state.cursors.get(.default),
            .lpszClassName = class_name,
        };
        // Fails harmlessly when an earlier host registered it.
        _ = win32.RegisterClassExW(&class);

        const options = state.options;
        titleCutToFit(options.title, &state.title);
        const style = windowStyle(options);

        const hwnd = win32.CreateWindowExW(0, class_name, &state.title, style, win32.CW_USEDEFAULT, win32.CW_USEDEFAULT, win32.CW_USEDEFAULT, win32.CW_USEDEFAULT, null, null, instance, null) orelse return error.WindowNotCreated;
        window.accessibility.hwnd = hwnd;
        _ = win32.SetWindowLongPtrW(hwnd, win32.GWLP_USERDATA, @bitCast(@intFromPtr(window)));

        const dpi = win32.GetDpiForWindow(hwnd);
        var frame: win32.RECT = .{
            .right = @intCast(options.size[0] * dpi / win32.USER_DEFAULT_SCREEN_DPI),
            .bottom = @intCast(options.size[1] * dpi / win32.USER_DEFAULT_SCREEN_DPI),
        };
        _ = win32.AdjustWindowRectExForDpi(&frame, style, 0, 0, dpi);
        _ = win32.SetWindowPos(hwnd, null, 0, 0, frame.right - frame.left, frame.bottom - frame.top, win32.SWP_NOMOVE | win32.SWP_NOZORDER | win32.SWP_NOACTIVATE);
        if (window.custom_title_bar) dropCaption(hwnd, .{ frame.right - frame.left, frame.bottom - frame.top }, options.size, dpi);
        window.recordClientSize(hwnd, dpi);

        win32.DragAcceptFiles(hwnd, 1);
        state.backdrop_applied = window.applyMaterial(hwnd, options.material);
        window.setImeEnabled(hwnd, false);
        window.reportEnvironment(hwnd, true);
        if (options.visible) _ = win32.ShowWindow(hwnd, win32.SW_SHOWNORMAL);
        return hwnd;
    }

    /// A title that is not UTF-8 is left out, and its window still opens.
    fn titleCutToFit(title: []const u8, buffer: []u16) void {
        services.utf16CutToFit(if (std.unicode.utf8ValidateSlice(title)) title else "", buffer);
    }

    fn dropCaption(hwnd: win32.HWND, window_size: [2]i32, size: [2]u32, dpi: u32) void {
        const unchanged = win32.SWP_NOMOVE | win32.SWP_NOZORDER | win32.SWP_NOACTIVATE;
        // `SWP_FRAMECHANGED` makes Windows ask `WM_NCCALCSIZE` again.
        _ = win32.SetWindowPos(hwnd, null, 0, 0, 0, 0, unchanged | win32.SWP_NOSIZE | win32.SWP_FRAMECHANGED);
        var client: win32.RECT = .{};
        _ = win32.GetClientRect(hwnd, &client);
        const wanted: [2]i32 = .{ @intCast(size[0] * dpi / win32.USER_DEFAULT_SCREEN_DPI), @intCast(size[1] * dpi / win32.USER_DEFAULT_SCREEN_DPI) };
        _ = win32.SetWindowPos(hwnd, null, 0, 0, window_size[0] + wanted[0] - client.right, window_size[1] + wanted[1] - client.bottom, unchanged);
    }

    fn resizeBandThickness(dpi: u32) i32 {
        return win32.GetSystemMetricsForDpi(win32.SM_CYSIZEFRAME, dpi) + win32.GetSystemMetricsForDpi(win32.SM_CXPADDEDBORDER, dpi);
    }

    fn windowStyle(options: zui.WindowOptions) win32.DWORD {
        return if (options.resizable) win32.WS_OVERLAPPEDWINDOW else win32.WS_OVERLAPPEDWINDOW & ~(win32.WS_THICKFRAME | win32.WS_MAXIMIZEBOX);
    }

    fn windowProcedure(hwnd: win32.HWND, message: win32.UINT, wparam: win32.WPARAM, lparam: win32.LPARAM) callconv(.winapi) win32.LRESULT {
        const address: usize = @bitCast(win32.GetWindowLongPtrW(hwnd, win32.GWLP_USERDATA));
        if (address == 0) return win32.DefWindowProcW(hwnd, message, wparam, lparam);
        const window: *Window = @ptrFromInt(address);
        return window.handleMessage(hwnd, message, wparam, lparam);
    }

    fn mouse(wparam: win32.WPARAM, lparam: win32.LPARAM, at: zui.Instant) zui.Pointer {
        const point = win32.pointFromLparam(lparam);
        return .{
            .id = .mouse,
            .kind = .mouse,
            .position = .{ @floatFromInt(point[0]), @floatFromInt(point[1]) },
            .buttons = buttonsHeld(wparam & win32.MK_LBUTTON != 0, wparam & win32.MK_RBUTTON != 0, wparam & win32.MK_MBUTTON != 0),
            .modifiers = heldModifiers(),
            .at = at,
        };
    }

    fn nonClientMouse(hwnd: win32.HWND, lparam: win32.LPARAM, at: zui.Instant) zui.Pointer {
        const screen = win32.pointFromLparam(lparam);
        var point: win32.POINT = .{ .x = screen[0], .y = screen[1] };
        _ = win32.ScreenToClient(hwnd, &point);
        return .{
            .id = .mouse,
            .kind = .mouse,
            .position = .{ @floatFromInt(point.x), @floatFromInt(point.y) },
            .buttons = buttonsHeld(isHeld(0x01), isHeld(0x02), isHeld(0x04)),
            .modifiers = heldModifiers(),
            .at = at,
        };
    }

    fn buttonsHeld(primary: bool, secondary: bool, middle: bool) zui.Buttons {
        var held: zui.Buttons = .{};
        if (primary) held = held.with(.primary);
        if (secondary) held = held.with(.secondary);
        if (middle) held = held.with(.middle);
        return held;
    }

    /// Only the caption goes. The other sides keep the system's frame, so DWM
    /// keeps the border, the rounded corners and the shadow.
    fn calculateClientWithoutCaption(hwnd: win32.HWND, lparam: win32.LPARAM) win32.LRESULT {
        const params: *win32.NCCALCSIZE_PARAMS = @ptrFromInt(@as(usize, @bitCast(lparam)));
        const proposed_top = params.rgrc[0].top;
        const answered = win32.DefWindowProcW(hwnd, win32.WM_NCCALCSIZE, 1, lparam);
        if (answered != 0) return answered;
        params.rgrc[0].top = proposed_top;
        // A maximized window overhangs its monitor by the frame's thickness.
        if (win32.IsZoomed(hwnd) != 0) params.rgrc[0].top += resizeBandThickness(win32.GetDpiForWindow(hwnd));
        return 0;
    }

    /// `WM_SYSCOMMAND` gives Windows' animation, and a close arrives as `WM_CLOSE`.
    fn workCaptionButton(hwnd: win32.HWND, code: usize) void {
        const command: usize = switch (code) {
            win32.HTMINBUTTON => win32.SC_MINIMIZE,
            win32.HTMAXBUTTON => if (win32.IsZoomed(hwnd) != 0) win32.SC_RESTORE else win32.SC_MAXIMIZE,
            win32.HTCLOSE => win32.SC_CLOSE,
            else => return,
        };
        _ = win32.PostMessageW(hwnd, win32.WM_SYSCOMMAND, command, 0);
    }

    fn buttonOf(message: win32.UINT) zui.Button {
        return switch (message) {
            win32.WM_RBUTTONDOWN, win32.WM_RBUTTONUP => .secondary,
            win32.WM_MBUTTONDOWN, win32.WM_MBUTTONUP => .middle,
            else => .primary,
        };
    }

    fn virtualKeyOf(scancode: u9) win32.WPARAM {
        const extended: win32.UINT = if (scancode & 0x100 != 0) 0xE000 else 0;
        return win32.MapVirtualKeyW(extended | (scancode & 0xFF), win32.MAPVK_VSC_TO_VK_EX);
    }

    fn isHeld(virtual_key: c_int) bool {
        return win32.GetKeyState(virtual_key) < 0;
    }

    fn isLockOn(virtual_key: c_int) bool {
        return win32.GetKeyState(virtual_key) & 1 != 0;
    }

    /// Windows holds the left Control down with AltGr, which is the right Alt.
    fn heldModifiers() zui.Modifiers {
        const left_control = 0xA2;
        const right_control = 0xA3;
        const left_alt = 0xA4;
        const right_alt = 0xA5;
        const alt_graph = isHeld(left_control) and isHeld(right_alt);
        return .{
            .shift = isHeld(0x10),
            .control = if (alt_graph) isHeld(right_control) else isHeld(0x11),
            .alt = if (alt_graph) isHeld(left_alt) else isHeld(0x12),
            .super = isHeld(0x5B) or isHeld(0x5C),
            .alt_graph = alt_graph,
            .caps_lock = isLockOn(0x14),
            .num_lock = isLockOn(0x90),
        };
    }

    fn readTransparencyEnabled() bool {
        return readPersonalization(W("EnableTransparency"), 1) != 0;
    }

    /// The colorization's alpha is the frames' blend, not the accent's.
    fn readAccent() ?zui.Color {
        var colorization: win32.DWORD = 0;
        var opaque_blend: win32.BOOL = 0;
        if (win32.DwmGetColorizationColor(&colorization, &opaque_blend) < 0) return null;
        return .rgb(@truncate(colorization));
    }

    fn readTextScale(key: [:0]const u16) f32 {
        var percent: win32.DWORD = 100;
        var size: win32.DWORD = @sizeOf(win32.DWORD);
        if (win32.RegGetValueW(win32.HKEY_CURRENT_USER, key, W("TextScaleFactor"), win32.RRF_RT_REG_DWORD, null, &percent, &size) != 0) return 1;
        return regional.textScaleFromPercent(percent);
    }

    const LocaleSettings = struct { locale: zui.Locale, direction: zui.ReadingDirection };

    fn readLocale(forced: ?zui.Locale) LocaleSettings {
        var name_buffer: [win32.LOCALE_NAME_MAX_LENGTH]u16 = undefined;
        const name = localeName(forced, &name_buffer) orelse return .{ .locale = .default, .direction = .left_to_right };
        return .{ .locale = regional.localeFromName(name) orelse .default, .direction = regional.directionFromReadingLayout(localeNumber(name, win32.LOCALE_IREADINGLAYOUT) orelse 0) };
    }

    fn localeName(forced: ?zui.Locale, buffer: *[win32.LOCALE_NAME_MAX_LENGTH]u16) ?[:0]const u16 {
        if (forced) |locale| return regional.nameFromLocale(&locale, buffer[0 .. zui.Locale.capacity + 1]);
        const len_with_terminator = win32.GetUserDefaultLocaleName(buffer, buffer.len);
        if (len_with_terminator <= 0) return null;
        return buffer[0..@intCast(len_with_terminator - 1) :0];
    }

    fn localeNumber(name: [:0]const u16, kind: win32.DWORD) ?win32.DWORD {
        var number: win32.DWORD = 0;
        const units_in_a_number = @sizeOf(win32.DWORD) / @sizeOf(u16);
        if (win32.GetLocaleInfoEx(name.ptr, kind | win32.LOCALE_RETURN_NUMBER, @ptrCast(&number), units_in_a_number) == 0) return null;
        return number;
    }

    fn readInteraction(forced_locale: ?zui.Locale, forced_double_click_seconds: ?f32, text_scale: f32) InteractionSettings {
        // At this DPI a pixel is a layout unit.
        const unscaled_dpi = 96;
        var settings: InteractionSettings = .{
            .double_click_seconds = forced_double_click_seconds orelse windows_interaction.doubleClickSeconds(win32.GetDoubleClickTime()),
            .double_click_distance = windows_interaction.doubleClickDistance(win32.GetSystemMetricsForDpi(win32.SM_CXDOUBLECLK, unscaled_dpi)),
            .drag_threshold = windows_interaction.dragThreshold(win32.GetSystemMetricsForDpi(win32.SM_CXDRAG, unscaled_dpi)),
            .caret_blink_seconds = windows_interaction.caretBlinkSeconds(win32.GetCaretBlinkTime()),
            .scroll_bars = windows_interaction.scrollBars(readDynamicScrollbars()),
        };
        if (systemParameter(win32.SPI_GETKEYBOARDDELAY)) |step| settings.key_repeat_delay_seconds = windows_interaction.keyRepeatDelaySeconds(step);
        if (systemParameter(win32.SPI_GETKEYBOARDSPEED)) |step| settings.key_repeat_interval_seconds = windows_interaction.keyRepeatIntervalSeconds(step);
        if (systemParameter(win32.SPI_GETWHEELSCROLLLINES)) |lines| settings.wheel_scroll = windows_interaction.wheelScroll(lines);

        var metrics: win32.NONCLIENTMETRICSW = .{};
        if (win32.SystemParametersInfoForDpi(win32.SPI_GETNONCLIENTMETRICS, metrics.cbSize, &metrics, 0, unscaled_dpi) != 0) {
            settings.ui_font = windows_interaction.messageFont(&metrics.lfMessageFont.lfFaceName, metrics.lfMessageFont.lfHeight, text_scale);
        }

        var name_buffer: [win32.LOCALE_NAME_MAX_LENGTH]u16 = undefined;
        if (localeName(forced_locale, &name_buffer)) |name| {
            if (localeNumber(name, win32.LOCALE_IFIRSTDAYOFWEEK)) |day| settings.first_weekday = windows_interaction.firstWeekday(day);
            var time_format: [win32.longest_time_format]u16 = undefined;
            const len_with_terminator = win32.GetLocaleInfoEx(name.ptr, win32.LOCALE_STIMEFORMAT, &time_format, time_format.len);
            if (len_with_terminator > 0) settings.hour_cycle = windows_interaction.hourCycleFromTimeFormat(time_format[0..@intCast(len_with_terminator - 1)]);
        }
        return settings;
    }

    fn systemParameter(action: win32.UINT) ?win32.DWORD {
        var value: win32.DWORD = 0;
        return if (win32.SystemParametersInfoW(action, 0, &value, 0) == 0) null else value;
    }

    /// Settings > Accessibility > Visual effects > Always show scrollbars,
    /// which is off until the user turns it on.
    fn readDynamicScrollbars() win32.DWORD {
        var dynamic: win32.DWORD = 1;
        var size: win32.DWORD = @sizeOf(win32.DWORD);
        if (win32.RegGetValueW(win32.HKEY_CURRENT_USER, scroll_bars_registry_key, W("DynamicScrollbars"), win32.RRF_RT_REG_DWORD, null, &dynamic, &size) != 0) return 1;
        return dynamic;
    }

    fn readTheme() zui.Environment.Theme {
        return if (readPersonalization(W("AppsUseLightTheme"), 1) == 0) .dark else .light;
    }

    fn readPersonalization(value: [*:0]const u16, default: win32.DWORD) win32.DWORD {
        var data: win32.DWORD = default;
        var size: win32.DWORD = @sizeOf(win32.DWORD);
        if (win32.RegGetValueW(win32.HKEY_CURRENT_USER, W("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize"), value, win32.RRF_RT_REG_DWORD, null, &data, &size) != 0) return default;
        return data;
    }

    fn readContrast() zui.Environment.Contrast {
        var high_contrast: win32.HIGHCONTRASTW = .{};
        if (win32.SystemParametersInfoW(win32.SPI_GETHIGHCONTRAST, @sizeOf(win32.HIGHCONTRASTW), &high_contrast, 0) == 0) return .normal;
        return if (high_contrast.dwFlags & win32.HCF_HIGHCONTRASTON != 0) .high else .normal;
    }

    fn readReducedMotion() bool {
        var animates: win32.BOOL = 1;
        if (win32.SystemParametersInfoW(win32.SPI_GETCLIENTAREAANIMATION, 0, &animates, 0) == 0) return false;
        return animates == 0;
    }

    fn readPower() zui.Environment.Power {
        var status: win32.SYSTEM_POWER_STATUS = undefined;
        if (win32.GetSystemPowerStatus(&status) == 0) return .plugged;
        if (status.SystemStatusFlag & 1 != 0) return .saver;
        return if (status.ACLineStatus == 0) .battery else .plugged;
    }

    fn createCursor(self: *const Host, cursor: zui.Cursor) ?win32.HCURSOR {
        const system_size = win32.GetSystemMetricsForDpi(win32.SM_CXCURSOR, win32.GetDpiForWindow(self.message_window));
        const masked: cursor_shapes.MaskedCursor = .of(cursor_shapes.shapeOf(cursor), @intCast(@max(system_size, 0)));
        return win32.CreateCursor(win32.GetModuleHandleW(null), @intCast(masked.hotspot[0]), @intCast(masked.hotspot[1]), @intCast(masked.size), @intCast(masked.size), &masked.and_mask, &masked.xor_mask);
    }

    fn cursorHandle(self: *const Host, cursor: zui.Cursor) ?win32.HCURSOR {
        const drawn = switch (cursor) {
            .grab => self.open_hand,
            .grabbing => self.closed_hand,
            else => null,
        };
        return drawn orelse win32.LoadCursorW(null, cursorResource(cursor));
    }

    fn cursorResource(cursor: zui.Cursor) usize {
        return switch (cursor) {
            .default => win32.IDC_ARROW,
            .pointer, .grab => win32.IDC_HAND,
            .text => win32.IDC_IBEAM,
            .crosshair => win32.IDC_CROSS,
            .move, .grabbing => win32.IDC_SIZEALL,
            .not_allowed => win32.IDC_NO,
            .wait => win32.IDC_WAIT,
            .progress => win32.IDC_APPSTARTING,
            .help => win32.IDC_HELP,
            .resize_horizontal => win32.IDC_SIZEWE,
            .resize_vertical => win32.IDC_SIZENS,
            .resize_nwse => win32.IDC_SIZENWSE,
            .resize_nesw => win32.IDC_SIZENESW,
        };
    }
};

/// The console's control handler gets no context argument.
var console_host: std.atomic.Value(?*Host) = .init(null);

/// Runs on a thread Windows starts. Windows ends the process once a close,
/// logoff or shutdown event returns.
pub fn onConsoleControl(control: win32.DWORD) callconv(.winapi) win32.BOOL {
    const host = console_host.load(.acquire) orelse return 0;
    switch (control) {
        win32.CTRL_C_EVENT, win32.CTRL_BREAK_EVENT => {
            host.deliverToEveryWindow(.{ .lifecycle = .terminate_requested });
            return 1;
        },
        win32.CTRL_CLOSE_EVENT, win32.CTRL_LOGOFF_EVENT, win32.CTRL_SHUTDOWN_EVENT => {
            host.deliverToEveryWindow(.{ .lifecycle = .terminate_requested });
            host.awaitTerminatePolled();
            return 1;
        },
        else => return 0,
    }
}

test {
    _ = frame_clock;
    _ = regional;
    _ = @import("registry_watch.zig");
    _ = mica;
    _ = ime;
    _ = keys;
    _ = file_watch;
    _ = display;
    _ = accessibility;
    _ = services;
    _ = file_dialog;
    _ = menu;
    _ = chrome;
}
