const std = @import("std");
const zui_host = @import("zui_host");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_async = @import("zui_async");
const zui_widgets = @import("zui_widgets");
const zui_design = @import("zui_design");
const Host = zui_host.Host;
const win32 = zui_host.windows.win32;
const keys = zui_host.windows.keys;
const uia = zui_host.windows.uia;
const ime = zui_host.windows.ime;
const uia_client = @import("uia_client.zig");

const testing = std.testing;

const HiddenWindow = struct {
    window_host: Host = undefined,
    service_fake: zui_host.windows.services.ServiceFake = .{},
    ime_fake: ?*ime.ImeFake = null,
    forced_scale: ?f32 = null,
    forced_accent: ?zui.Color = null,
    forced_display_color: ?zui_host.windows.display.DisplayColor = null,
    system_material_unavailable: bool = false,
    forced_window_shows_frames: ?bool = null,
    forced_locale: ?zui.Locale = null,
    text_scale_registry_key: [:0]const u16 = Host.default_text_scale_registry_key,
    session_end_wait_ms: u32 = Host.default_session_end_wait_ms,

    fn open(self: *HiddenWindow, forced_scale: ?f32) !void {
        try self.openWithSemantics(forced_scale, .{});
    }

    fn openWithSemantics(self: *HiddenWindow, forced_scale: ?f32, semantics: zui.SemanticsCapacity) !void {
        try self.openWith(forced_scale, .{ .title = "zui host suite", .size = .{ 320, 240 }, .visible = false, .semantics = semantics });
    }

    fn openWith(self: *HiddenWindow, forced_scale: ?f32, options: zui.WindowOptions) !void {
        self.forced_scale = forced_scale;
        try self.start(options);
    }

    fn start(self: *HiddenWindow, options: zui.WindowOptions) !void {
        self.window_host.setFieldsToDefaults();
        self.window_host.forced_scale = self.forced_scale;
        self.window_host.forced_accent = self.forced_accent;
        self.window_host.service_fake = &self.service_fake;
        self.window_host.ime_fake = self.ime_fake;
        self.window_host.forced_display_color = self.forced_display_color;
        self.window_host.system_material_unavailable = self.system_material_unavailable;
        self.window_host.forced_window_shows_frames = self.forced_window_shows_frames;
        self.window_host.forced_locale = self.forced_locale;
        self.window_host.text_scale_registry_key = self.text_scale_registry_key;
        self.window_host.session_end_wait_ms = self.session_end_wait_ms;
        try self.window_host.init(testing.io, options);
    }

    fn openWithCustomTitleBar(self: *HiddenWindow, forced_scale: ?f32) !void {
        try self.openWith(forced_scale, .{ .title = "zui host suite", .size = .{ 320, 240 }, .visible = false, .title_bar = .custom });
    }

    fn screenLparam(self: *HiddenWindow, client_point: [2]i32) win32.LPARAM {
        var point: win32.POINT = .{ .x = client_point[0], .y = client_point[1] };
        _ = win32.ClientToScreen(self.window_host.main_hwnd, &point);
        return win32.lparamFromPoint(@intCast(point.x), @intCast(point.y));
    }

    fn hitTest(self: *HiddenWindow, client_point: [2]i32) win32.LRESULT {
        return win32.SendMessageW(self.window_host.main_hwnd, win32.WM_NCHITTEST, 0, self.screenLparam(client_point));
    }

    fn close(self: *HiddenWindow) void {
        self.window_host.deinit();
    }

    fn send(self: *HiddenWindow, message: win32.UINT, wparam: win32.WPARAM, lparam: win32.LPARAM) void {
        _ = win32.SendMessageW(self.window_host.main_hwnd, message, wparam, lparam);
    }

    fn main(self: *HiddenWindow) *Host.Window {
        return self.window_host.windowById(.main).?;
    }
};

/// Sends messages and does not post them, so each one reaches the window
/// before the test polls.
const MessageHarness = struct {
    window: HiddenWindow = .{},

    pub fn host(self: *MessageHarness) *Host {
        return &self.window.window_host;
    }

    pub fn post(self: *MessageHarness, event: zui.Event) bool {
        return self.postTo(.main, event);
    }

    pub fn postTo(self: *MessageHarness, id: zui.WindowId, event: zui.Event) bool {
        const target = self.window.window_host.windowById(id) orelse return false;
        const hwnd = target.hwnd;
        const pixels_per_unit = target.pixels_per_unit;
        switch (event) {
            .pointer_move => |move| sendTo(hwnd, win32.WM_MOUSEMOVE, 0, pixels(move.pointer.position, pixels_per_unit)),
            .pointer_down => |press| sendTo(hwnd, win32.WM_LBUTTONDOWN, win32.MK_LBUTTON, pixels(press.pointer.position, pixels_per_unit)),
            .pointer_up => |release| sendTo(hwnd, win32.WM_LBUTTONUP, 0, pixels(release.pointer.position, pixels_per_unit)),
            .key_down => |key| sendTo(hwnd, win32.WM_KEYDOWN, keys.virtualKeyFromKey(key.key).?, 1),
            .key_up => |key| sendTo(hwnd, win32.WM_KEYUP, keys.virtualKeyFromKey(key.key).?, @bitCast(@as(usize, 0xC0000001))),
            .text => |text| for (text) |byte| sendTo(hwnd, win32.WM_CHAR, byte, 1),
            .environment => |change| switch (change) {
                .accent => |accent| {
                    self.window.window_host.forced_accent = accent orelse return false;
                    sendTo(hwnd, win32.WM_DWMCOLORIZATIONCOLORCHANGED, 0, 0);
                },
                .double_click_seconds => |seconds| {
                    self.window.window_host.forced_double_click_seconds = seconds;
                    sendTo(hwnd, win32.WM_SETTINGCHANGE, 0, 0);
                },
                else => return false,
            },
            else => return false,
        }
        return true;
    }

    fn sendTo(hwnd: win32.HWND, message: win32.UINT, wparam: win32.WPARAM, lparam: win32.LPARAM) void {
        _ = win32.SendMessageW(hwnd, message, wparam, lparam);
    }

    /// UI Automation is called from this thread, which owns no window.
    pub fn invoke(self: *MessageHarness, label: []const u8) bool {
        invokeByName(self.window.window_host.main_hwnd, label) catch |err| std.debug.print("invoking \"{s}\" through UI Automation failed: {t}\n", .{ label, err });
        return true;
    }

    fn invokeByName(hwnd: win32.HWND, label: []const u8) !void {
        var client: uia_client.Client = try .init();
        defer client.deinit();
        const window = try client.elementFromHandle(hwnd);
        defer window.release();
        const element = try client.findByName(window, label) orelse return error.ElementNotFound;
        defer element.release();
        if (!try element.invoke()) return error.NotInvokable;
    }

    pub fn openedUrl(self: *MessageHarness) ?[]const u8 {
        return self.window.service_fake.openedUrl();
    }

    pub fn scriptServices(self: *MessageHarness, script: zui_testing.ServiceScript) void {
        self.window.service_fake.scriptFileDialog(script.chosen_paths);
        self.window.service_fake.scriptPopupMenu(script.chosen_menu_item);
        self.window.service_fake.scriptNotification(switch (script.notification) {
            .activated => .activated,
            .dismissed => .dismissed,
        });
    }

    pub fn close(self: *MessageHarness) void {
        self.window.window_host.close();
    }

    fn pixels(position: [2]f32, pixels_per_unit: f32) win32.LPARAM {
        return win32.lparamFromPoint(@intFromFloat(position[0] * pixels_per_unit), @intFromFloat(position[1] * pixels_per_unit));
    }
};

test "the host passes zui's host suite" {
    var harness: MessageHarness = .{};
    try harness.window.openWithSemantics(1, .{ .nodes = 8, .text_bytes = 64 });
    defer harness.window.close();
    try zui_testing.expectHostConforms(Host, &harness, .{ .io = testing.io });
}

test "the first poll reports the environment, and a viewport in layout units" {
    var window: HiddenWindow = .{};
    try window.open(2);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    polled.builder.params.zoom = 1.25;
    try testing.expect(polled.poll(&window.window_host));
    try testing.expectEqual(@as([2]f32, @splat(2)), polled.builder.params.scale);
    var client: win32.RECT = .{};
    _ = win32.GetClientRect(window.window_host.main_hwnd, &client);
    try testing.expectEqual([2]f32{ @as(f32, @floatFromInt(client.right)) / 2.5, @as(f32, @floatFromInt(client.bottom)) / 2.5 }, polled.builder.params.viewport);
    try testing.expect(polled.find(.environment) != null);
}

test "the accent is reported at the first poll, and again when the colorization changes" {
    var window: HiddenWindow = .{ .forced_accent = .rgb(0x0078d4) };
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(zui.Color.rgb(0x0078d4), polled.reportedEnvironment().accent.?);

    window.window_host.forced_accent = .rgb(0xc30052);
    _ = win32.SendMessageW(window.window_host.main_hwnd, win32.WM_DWMCOLORIZATIONCOLORCHANGED, 0, 0);
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(zui.EnvironmentChange{ .accent = .rgb(0xc30052) }, polled.find(.environment).?);

    _ = win32.SendMessageW(window.window_host.main_hwnd, win32.WM_DWMCOLORIZATIONCOLORCHANGED, 0, 0);
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(null, polled.find(.environment));
}

test "a DPI change moves the scale, and the window keeps its size in layout units" {
    var window: HiddenWindow = .{};
    try window.open(null);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    const viewport = polled.builder.params.viewport;

    var client: win32.RECT = .{};
    _ = win32.GetClientRect(window.window_host.main_hwnd, &client);
    const dpi = win32.GetDpiForWindow(window.window_host.main_hwnd);
    var suggested: win32.RECT = .{ .right = @intCast(@divTrunc(client.right * 2 * win32.USER_DEFAULT_SCREEN_DPI, @as(i32, @intCast(dpi)))), .bottom = @intCast(@divTrunc(client.bottom * 2 * win32.USER_DEFAULT_SCREEN_DPI, @as(i32, @intCast(dpi)))) };
    // Only the message is made up: the frame keeps the monitor's real DPI.
    _ = win32.AdjustWindowRectExForDpi(&suggested, win32.WS_OVERLAPPEDWINDOW, 0, 0, dpi);
    window.send(win32.WM_DPICHANGED, 2 * win32.USER_DEFAULT_SCREEN_DPI * 0x10001, @bitCast(@intFromPtr(&suggested)));

    _ = polled.poll(&window.window_host);
    try testing.expectEqual(@as([2]f32, @splat(2)), polled.builder.params.scale);
    try testing.expectApproxEqAbs(viewport[0], polled.builder.params.viewport[0], 1);
    try testing.expectApproxEqAbs(viewport[1], polled.builder.params.viewport[1], 1);
}

test "typed text arrives as UTF-8, with surrogate pairs joined and control characters left to keys" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    for ([_]u16{ 'h', 0xE9, 0x08, 0xD83D, 0xDE00 }) |unit| window.send(win32.WM_CHAR, unit, 1);
    _ = polled.poll(&window.window_host);
    var typed: [32]u8 = undefined;
    var typed_len: usize = 0;
    for (polled.builder.events()) |event| if (event == .text) {
        @memcpy(typed[typed_len..][0..event.text.len], event.text);
        typed_len += event.text.len;
    };
    try testing.expectEqualStrings("hé😀", typed[0..typed_len]);
}

const L = std.unicode.utf8ToUtf16LeStringLiteral;

/// A window with a text field focused, whose IME is the test's.
const ComposingWindow = struct {
    window: HiddenWindow = .{},
    ime_fake: ime.ImeFake = .{},
    polled: zui_testing.PolledRecord = .{},

    const name_field: zui.TextInputSession = .{ .field = 9, .revision = 4, .caret = .{ .x = 10, .y = 20, .width = 2, .height = 16 }, .bounds = .{ .x = 5, .y = 18, .width = 100, .height = 20 } };
    const composition_changed = win32.GCS_COMPSTR | win32.GCS_COMPATTR | win32.GCS_CURSORPOS;

    fn open(self: *ComposingWindow, scale: f32, session: zui.TextInputSession) !void {
        self.window.ime_fake = &self.ime_fake;
        try self.window.open(scale);
        errdefer self.window.close();
        self.polled.init();
        self.poll();
        try self.request(session);
    }

    fn close(self: *ComposingWindow) void {
        self.window.close();
    }

    fn poll(self: *ComposingWindow) void {
        _ = self.polled.poll(&self.window.window_host);
    }

    /// Returns once the window thread has applied it, for a session unlike the last
    /// in more than its text.
    fn request(self: *ComposingWindow, session: ?zui.TextInputSession) !void {
        self.window.window_host.zuiApply(.main, .{ .text_input = session });
        var kept: zui.HostRequests = .{ .text_input = session };
        if (kept.text_input) |*asked| asked.surrounding = "";
        try expectAppliedWithin(&self.window.window_host, kept);
        // The window thread takes a sent message only once it is done applying.
        self.window.send(win32.WM_NULL, 0, 0);
    }

    fn compose(self: *ComposingWindow, units: []const u16, attributes: []const u8, caret: usize) void {
        self.ime_fake.composing = units;
        self.ime_fake.attributes = attributes;
        self.ime_fake.caret = caret;
        self.window.send(win32.WM_IME_COMPOSITION, 0, composition_changed);
    }

    fn expectEndedOnce(self: *ComposingWindow) !void {
        var ends: usize = 0;
        for (self.polled.builder.events()) |event| if (event == .composition) {
            try testing.expectEqualStrings("", event.composition.text);
            ends += 1;
        };
        try testing.expectEqual(@as(usize, 1), ends);
    }

    fn imeRequest(self: *ComposingWindow, kind: win32.WPARAM, block: ?*anyopaque) win32.LRESULT {
        return win32.SendMessageW(self.window.window_host.main_hwnd, win32.WM_IME_REQUEST, kind, @bitCast(@intFromPtr(block)));
    }
};

test "an IME's composition is reported with its caret and target clause in bytes" {
    var composing: ComposingWindow = .{};
    try composing.open(1, ComposingWindow.name_field);
    defer composing.close();

    composing.window.send(win32.WM_IME_STARTCOMPOSITION, 0, 0);
    composing.compose(L("a\u{65e5}\u{1f600}b"), &.{ win32.ATTR_CONVERTED, win32.ATTR_TARGET_CONVERTED, win32.ATTR_TARGET_CONVERTED, win32.ATTR_TARGET_CONVERTED, win32.ATTR_CONVERTED }, 2);
    composing.poll();
    const shown = composing.polled.find(.composition).?;
    try testing.expectEqual(@as(u64, 9), shown.field);
    try testing.expectEqualStrings("a\u{65e5}\u{1f600}b", shown.text);
    try testing.expectEqual(@as(u32, 4), shown.caret);
    try testing.expectEqual([2]u32{ 1, 8 }, shown.target);
    try testing.expectEqual(null, shown.replace);
}

test "an IME's committed text arrives once, before the composition that follows it" {
    var composing: ComposingWindow = .{};
    try composing.open(1, ComposingWindow.name_field);
    defer composing.close();

    composing.compose(L("ni"), &.{ 0, 0 }, 2);
    composing.poll();
    composing.ime_fake.result = &.{ 0x4F60, 0xD83D, 0xD83D, 0xDE00 };
    composing.ime_fake.composing = L("h");
    composing.window.send(win32.WM_IME_COMPOSITION, 0, win32.GCS_RESULTSTR | ComposingWindow.composition_changed);
    composing.poll();
    const events = composing.polled.builder.events();
    try testing.expectEqual(@as(usize, 2), events.len);
    try testing.expectEqualStrings("\u{4f60}\u{1f600}", events[0].text);
    try testing.expectEqualStrings("h", events[1].composition.text);

    composing.ime_fake.result = L("\u{597d}");
    composing.ime_fake.composing = &.{};
    composing.window.send(win32.WM_IME_COMPOSITION, 0, win32.GCS_RESULTSTR | ComposingWindow.composition_changed);
    composing.window.send(win32.WM_IME_ENDCOMPOSITION, 0, 0);
    composing.poll();
    try testing.expectEqual(@as(usize, 1), composing.polled.builder.events().len);
    try testing.expectEqualStrings("\u{597d}", composing.polled.find(.text).?);
}

test "an IME's composition ends once, by its end, its cancel, emptying, focus moving to another field and the window losing focus" {
    var composing: ComposingWindow = .{};
    try composing.open(1, ComposingWindow.name_field);
    defer composing.close();

    const Ending = enum { ended, canceled, emptied, unfocused, moved };
    for (std.enums.values(Ending)) |ending| {
        composing.compose(L("ni"), &.{ 0, 0 }, 2);
        composing.poll();
        try testing.expectEqualStrings("ni", composing.polled.find(.composition).?.text);
        const cancels = composing.ime_fake.cancels;
        switch (ending) {
            .ended => {},
            .canceled => composing.window.send(win32.WM_IME_COMPOSITION, 0, 0),
            .emptied => composing.compose(&.{}, &.{}, 0),
            .unfocused => composing.window.send(win32.WM_KILLFOCUS, 0, 0),
            .moved => {
                var other = ComposingWindow.name_field;
                other.field = 10;
                try composing.request(other);
            },
        }
        composing.window.send(win32.WM_IME_ENDCOMPOSITION, 0, 0);
        composing.poll();
        try composing.expectEndedOnce();
        try testing.expectEqual(cancels + @intFromBool(ending == .unfocused or ending == .moved), composing.ime_fake.cancels);
    }
}

test "a key an IME took is not reported, nor its release, and one pressed before it is released" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    const a_down = 0x1E << 16 | 1;
    const repeated = 1 << 30;
    const a_up: win32.LPARAM = @bitCast(@as(usize, 0xC01E0001));
    window.send(win32.WM_KEYDOWN, win32.VK_PROCESSKEY, a_down);
    window.send(win32.WM_KEYDOWN, win32.VK_PROCESSKEY, a_down | repeated);
    window.send(win32.WM_KEYUP, 'A', a_up);
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(@as(usize, 0), polled.builder.events().len);

    window.send(win32.WM_KEYDOWN, 'A', a_down);
    window.send(win32.WM_KEYDOWN, win32.VK_PROCESSKEY, a_down | repeated);
    window.send(win32.WM_KEYUP, win32.VK_PROCESSKEY, a_up);
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(@as(usize, 2), polled.builder.events().len);
    try testing.expectEqual(zui.Key.a, polled.find(.key_down).?.key);
    try testing.expectEqual(zui.PhysicalKey.key_a, polled.find(.key_up).?.physical);
    try testing.expect(polled.find(.key_up).?.key != .unidentified);
}

test "a password field has the IME off, gets no composition and gives an IME no text" {
    var composing: ComposingWindow = .{};
    try composing.open(1, ComposingWindow.name_field);
    defer composing.close();
    try testing.expect(composing.window.main().thread_state.ime_enabled);

    try composing.request(.{ .field = 11, .caret = .{}, .surrounding = "secret", .selection = .{ 6, 6 }, .purpose = .password });
    try testing.expect(!composing.window.main().thread_state.ime_enabled);
    composing.compose(L("ni"), &.{ 0, 0 }, 2);
    composing.poll();
    try testing.expectEqual(null, composing.polled.find(.composition));
    for ([_]win32.WPARAM{ win32.IMR_DOCUMENTFEED, win32.IMR_RECONVERTSTRING, win32.IMR_QUERYCHARPOSITION }) |kind| {
        try testing.expectEqual(@as(win32.LRESULT, 0), composing.imeRequest(kind, null));
    }
}

test "an IME's document feed is the text around the caret and its selection, its size asked first" {
    var composing: ComposingWindow = .{};
    var session = ComposingWindow.name_field;
    session.surrounding = "\u{65e5}\u{1f600}ab";
    session.surrounding_start = 50;
    session.selection = .{ 57, 58 };
    try composing.open(1, session);
    defer composing.close();

    const size = composing.imeRequest(win32.IMR_DOCUMENTFEED, null);
    var block: [64]u8 align(@alignOf(win32.RECONVERTSTRING)) = undefined;
    const feed: *win32.RECONVERTSTRING = @ptrCast(&block);
    feed.dwSize = @intCast(size);
    try testing.expectEqual(@as(win32.LRESULT, @bitCast(@intFromPtr(feed))), composing.imeRequest(win32.IMR_DOCUMENTFEED, feed));
    try testing.expectEqual(@as(win32.DWORD, 5), feed.dwStrLen);
    try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(L("\u{65e5}\u{1f600}ab")[0..5]), block[feed.dwStrOffset..][0..10]);
    try testing.expectEqual([2]win32.DWORD{ 1, 3 * 2 }, [2]win32.DWORD{ feed.dwCompStrLen, feed.dwCompStrOffset });

    feed.dwSize = @intCast(size - 1);
    try testing.expectEqual(@as(win32.LRESULT, 0), composing.imeRequest(win32.IMR_DOCUMENTFEED, feed));
}

test "text an IME converts again is shown over, then deleted before what it commits" {
    var composing: ComposingWindow = .{};
    var session = ComposingWindow.name_field;
    session.surrounding = "a\u{65e5}\u{672c}b";
    session.surrounding_start = 50;
    session.selection = .{ 58, 58 };
    try composing.open(1, session);
    defer composing.close();

    var block: [64]u8 align(@alignOf(win32.RECONVERTSTRING)) = undefined;
    const reconversion: *win32.RECONVERTSTRING = @ptrCast(&block);
    reconversion.dwSize = @intCast(composing.imeRequest(win32.IMR_RECONVERTSTRING, null));
    try testing.expect(composing.imeRequest(win32.IMR_RECONVERTSTRING, reconversion) != 0);
    reconversion.dwCompStrOffset = 2;
    reconversion.dwCompStrLen = 2;
    try testing.expectEqual(@as(win32.LRESULT, 1), composing.imeRequest(win32.IMR_CONFIRMRECONVERTSTRING, reconversion));

    composing.compose(L("\u{306b}"), &.{win32.ATTR_TARGET_CONVERTED}, 1);
    composing.poll();
    try testing.expectEqual([2]u32{ 51, 57 }, composing.polled.find(.composition).?.replace.?);

    composing.ime_fake.result = L("\u{4e8c}");
    composing.window.send(win32.WM_IME_COMPOSITION, 0, win32.GCS_RESULTSTR);
    composing.poll();
    const events = composing.polled.builder.events();
    try testing.expectEqual(@as(usize, 2), events.len);
    try testing.expectEqual([2]u32{ 51, 57 }, events[0].text_edit.replace);
    try testing.expectEqual(@as(u32, 4), events[0].text_edit.revision);
    try testing.expectEqual([2]u32{ 51, 51 }, events[0].text_edit.selection.?);
    try testing.expectEqualStrings("\u{4e8c}", events[1].text);

    composing.compose(L("x"), &.{0}, 1);
    composing.poll();
    try testing.expectEqual(null, composing.polled.find(.composition).?.replace);
}

test "an IME's composition or committed text past the buffer is cut at a character, and the rest counted" {
    var composing: ComposingWindow = .{};
    try composing.open(1, ComposingWindow.name_field);
    defer composing.close();

    const too_long: []const u16 = &@as([1200]u16, @splat(0x65E5));
    composing.compose(too_long, &.{}, 1200);
    composing.poll();
    const shown = composing.polled.find(.composition).?;
    try testing.expectEqualStrings("\u{65e5}" ** 341, shown.text);
    try testing.expectEqual(@as(u32, 1023), shown.caret);
    try testing.expect(composing.polled.builder.dropped_text_bytes > 0);

    composing.ime_fake.result = too_long;
    composing.window.send(win32.WM_IME_COMPOSITION, 0, win32.GCS_RESULTSTR);
    composing.poll();
    try testing.expectEqualStrings("\u{65e5}" ** 341, composing.polled.find(.text).?);
    try testing.expect(composing.polled.builder.dropped_text_bytes > 0);
}

test "an IME's candidate window keeps off the caret at the window's scale and zoom, and an unchanged frame places nothing" {
    var composing: ComposingWindow = .{};
    var session = ComposingWindow.name_field;
    session.surrounding = "ab";
    try composing.open(2, session);
    defer composing.close();
    try testing.expectEqual(win32.RECT{ .left = 20, .top = 40, .right = 24, .bottom = 72 }, composing.ime_fake.candidates.?.rcArea);

    var position: win32.IMECHARPOSITION = .{ .dwCharPos = 0 };
    try testing.expectEqual(@as(win32.LRESULT, 1), composing.imeRequest(win32.IMR_QUERYCHARPOSITION, &position));
    var origin: win32.POINT = .{};
    _ = win32.ClientToScreen(composing.window.window_host.main_hwnd, &origin);
    try testing.expectEqual(win32.POINT{ .x = origin.x + 20, .y = origin.y + 40 }, position.pt);
    try testing.expectEqual(@as(win32.UINT, 32), position.cLineHeight);

    const placements = composing.ime_fake.placements;
    var same_text = "ab".*;
    session.surrounding = &same_text;
    const calls = [_]zui.RecordedServiceCall{};
    for (0..3) |_| composing.window.window_host.zuiApply(.main, .{ .text_input = session, .services = &calls });
    composing.polled.builder.params.zoom = 1.5;
    composing.poll();
    session.caret.x = 11;
    try composing.request(session);
    try testing.expectEqual(placements + 1, composing.ime_fake.placements);
    try testing.expectEqual(win32.RECT{ .left = 33, .top = 60, .right = 39, .bottom = 108 }, composing.ime_fake.candidates.?.rcArea);

    composing.polled.builder.params.zoom = 1;
    composing.poll();
    composing.window.window_host.zuiApply(.main, .{ .text_input = session });
    session.caret.x = 12;
    try composing.request(session);
    try testing.expectEqual(placements + 3, composing.ime_fake.placements);
}

test "text that changes beside the same caret reaches an IME" {
    var composing: ComposingWindow = .{};
    var session = ComposingWindow.name_field;
    session.surrounding = "ab";
    try composing.open(1, session);
    defer composing.close();
    const size = composing.imeRequest(win32.IMR_DOCUMENTFEED, null);
    session.surrounding = "abc";
    composing.window.window_host.zuiApply(.main, .{ .text_input = session });
    const deadline = composing.window.window_host.now().addNanoseconds(2 * std.time.ns_per_s);
    while (composing.imeRequest(win32.IMR_DOCUMENTFEED, null) != size + 2) {
        try testing.expect(composing.window.window_host.now().isBefore(deadline));
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
}

test "a window whose IME composes nothing reports nothing for an IME's messages" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    const requests: zui.HostRequests = .{ .text_input = ComposingWindow.name_field };
    window.window_host.zuiApply(.main, requests);
    try expectAppliedWithin(&window.window_host, requests);
    window.send(win32.WM_IME_STARTCOMPOSITION, 0, 0);
    window.send(win32.WM_IME_COMPOSITION, 0, win32.GCS_RESULTSTR | ComposingWindow.composition_changed);
    window.send(win32.WM_IME_ENDCOMPOSITION, 0, 0);
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(null, polled.find(.composition));
    try testing.expectEqual(null, polled.find(.text));
}

test "the wheel scrolls toward the end when turned toward the user" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    const toward_user: i16 = -120;
    window.send(win32.WM_MOUSEWHEEL, @as(usize, @as(u16, @bitCast(toward_user))) << 16, 0);
    _ = polled.poll(&window.window_host);
    const wheel = polled.find(.wheel).?;
    try testing.expectEqual([2]f32{ 0, 1 }, wheel.delta);
    try testing.expectEqual(zui.WheelUnit.steps, wheel.unit);
}

test "a key message names the key, where it is and the keypad's Enter, and a mouse message the buttons held" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    window.send(win32.WM_KEYDOWN, 0x0D, 0x11C << 16 | 1);
    window.send(win32.WM_MOUSEMOVE, win32.MK_LBUTTON | win32.MK_MBUTTON, 0);
    _ = polled.poll(&window.window_host);
    const key = polled.find(.key_down).?;
    try testing.expectEqual(zui.Key.numpad_enter, key.key);
    try testing.expectEqual(zui.PhysicalKey.numpad_enter, key.physical);
    try testing.expectEqual(zui.Buttons.of(&.{ .primary, .middle }), polled.find(.pointer_move).?.pointer.buttons);
}

test "minimizing the only window reports its state and the background, and restoring it the foreground" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    for ([_]struct { win32.WPARAM, zui.Environment.WindowState, zui.Lifecycle }{
        .{ win32.SIZE_MINIMIZED, .minimized, .background },
        .{ win32.SIZE_MAXIMIZED, .maximized, .foreground },
    }) |case| {
        const size_kind, const window_state, const lifecycle = case;
        window.send(win32.WM_SIZE, size_kind, 0);
        _ = polled.poll(&window.window_host);
        try testing.expectEqual(zui.EnvironmentChange{ .window_state = window_state }, polled.find(.environment).?);
        try testing.expectEqual(lifecycle, polled.find(.lifecycle).?);
    }
}

test "dropped files arrive with their paths and where they were dropped" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    const paths = std.unicode.utf8ToUtf16LeStringLiteral("C:\\one.txt\x00C:\\twó.png\x00\x00");
    const DropFiles = extern struct { files_offset: u32, point: win32.POINT, non_client: win32.BOOL, wide: win32.BOOL };
    const memory = win32.GlobalAlloc(win32.GMEM_MOVEABLE, @sizeOf(DropFiles) + paths.len * 2).?;
    {
        const locked: [*]u8 = @ptrCast(win32.GlobalLock(memory).?);
        defer _ = win32.GlobalUnlock(memory);
        const header: DropFiles = .{ .files_offset = @sizeOf(DropFiles), .point = .{ .x = 12, .y = 34 }, .non_client = 0, .wide = 1 };
        @memcpy(locked[0..@sizeOf(DropFiles)], std.mem.asBytes(&header));
        @memcpy(locked[@sizeOf(DropFiles)..][0 .. paths.len * 2], std.mem.sliceAsBytes(paths[0..paths.len]));
    }
    window.send(win32.WM_DROPFILES, @intFromPtr(memory), 0);

    _ = polled.poll(&window.window_host);
    const drop = polled.find(.data_dropped).?;
    try testing.expectEqual([2]f32{ 12, 34 }, drop.position);
    try testing.expectEqualStrings("\x00C:\\one.txt\x00" ++ "\x00C:\\twó.png\x00", drop.items);
}

test "the session ending is a terminate request, after which the window reports closed" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    window.send(win32.WM_POWERBROADCAST, win32.PBT_APMSUSPEND, 0);
    window.send(win32.WM_QUERYENDSESSION, 0, 0);
    try testing.expect(polled.poll(&window.window_host));
    try testing.expectEqual(zui.Lifecycle.@"suspend", polled.builder.events()[0].lifecycle);
    try testing.expectEqual(zui.Lifecycle.terminate_requested, polled.builder.events()[1].lifecycle);
    try testing.expect(!polled.poll(&window.window_host));
}

fn endSession(hwnd: win32.HWND, returned: *std.atomic.Value(bool)) void {
    _ = win32.SendMessageW(hwnd, win32.WM_ENDSESSION, 1, 0);
    returned.store(true, .release);
}

fn terminateRequests(polled: *const zui_testing.PolledRecord) usize {
    var count: usize = 0;
    for (polled.builder.events()) |event| if (event == .lifecycle and event.lifecycle == .terminate_requested) {
        count += 1;
    };
    return count;
}

test "the session's end is held until the record reporting it is polled, and reported once" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    window.send(win32.WM_QUERYENDSESSION, 0, 0);
    var returned: std.atomic.Value(bool) = .init(false);
    const ender = try std.Thread.spawn(.{}, endSession, .{ window.window_host.main_hwnd, &returned });
    try testing.io.sleep(.fromMilliseconds(200), .awake);
    const held_before_the_poll = !returned.load(.acquire);
    const polled_open = polled.poll(&window.window_host);
    ender.join();
    try testing.expect(held_before_the_poll);
    try testing.expect(polled_open);
    try testing.expectEqual(@as(usize, 1), terminateRequests(&polled));
}

test "the session's end waits no longer than it is given, and is reported without being asked first" {
    var window: HiddenWindow = .{ .session_end_wait_ms = 100 };
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    const started = window.window_host.now();
    window.send(win32.WM_ENDSESSION, 1, 0);
    const waited_ns = window.window_host.now().nanoseconds - started.nanoseconds;
    try testing.expect(waited_ns >= 90 * std.time.ns_per_ms);
    try testing.expect(waited_ns < 2 * std.time.ns_per_s);
    try testing.expect(polled.poll(&window.window_host));
    try testing.expectEqual(@as(usize, 1), terminateRequests(&polled));
}

test "a session end cancelled before its terminate request is polled takes back that request alone, and the next is reported" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);

    window.send(win32.WM_POWERBROADCAST, win32.PBT_APMSUSPEND, 0);
    window.send(win32.WM_QUERYENDSESSION, 0, 0);
    window.send(win32.WM_POWERBROADCAST, win32.PBT_APMRESUMEAUTOMATIC, 0);
    window.send(win32.WM_ENDSESSION, 0, 0);
    try testing.expect(polled.poll(host));
    try testing.expectEqual(@as(usize, 0), terminateRequests(&polled));
    try testing.expectEqual(zui.Lifecycle.@"suspend", polled.builder.events()[0].lifecycle);
    try testing.expectEqual(zui.Lifecycle.@"resume", polled.builder.events()[1].lifecycle);
    try testing.expect(polled.poll(host));

    window.send(win32.WM_QUERYENDSESSION, 0, 0);
    try testing.expectEqual(@as(win32.BOOL, 1), zui_host.windows.onConsoleControl(win32.CTRL_C_EVENT));
    window.send(win32.WM_ENDSESSION, 0, 0);
    window.send(win32.WM_ENDSESSION, 0, 0);
    try testing.expect(polled.poll(host));
    try testing.expectEqual(@as(usize, 1), terminateRequests(&polled));
    try testing.expect(!polled.poll(host));
}

test "a session end cancelled after its terminate request was polled still closes the window" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    window.send(win32.WM_QUERYENDSESSION, 0, 0);
    try testing.expect(polled.poll(&window.window_host));
    try testing.expectEqual(@as(usize, 1), terminateRequests(&polled));
    window.send(win32.WM_ENDSESSION, 0, 0);
    try testing.expect(!polled.poll(&window.window_host));
}

test "after a session end cancelled once one window had polled it, the next is held for the window that had not, and not for the one that had" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const second = try host.zuiOpenWindow(second_window_options);
    const second_hwnd = host.windowById(second).?.hwnd;
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);
    _ = polled.pollWindow(host, second);

    const hwnds = [_]win32.HWND{ host.main_hwnd, second_hwnd };
    for (hwnds) |hwnd| _ = win32.SendMessageW(hwnd, win32.WM_QUERYENDSESSION, 0, 0);
    try testing.expect(polled.pollWindow(host, second));
    for (hwnds) |hwnd| _ = win32.SendMessageW(hwnd, win32.WM_ENDSESSION, 0, 0);
    try testing.expect(polled.poll(host));
    try testing.expectEqual(@as(usize, 0), terminateRequests(&polled));

    for (hwnds) |hwnd| _ = win32.SendMessageW(hwnd, win32.WM_QUERYENDSESSION, 0, 0);
    const started = host.now();
    _ = win32.SendMessageW(second_hwnd, win32.WM_ENDSESSION, 1, 0);
    try testing.expect(host.now().nanoseconds - started.nanoseconds < 2 * std.time.ns_per_s);

    var returned: std.atomic.Value(bool) = .init(false);
    const ender = try std.Thread.spawn(.{}, endSession, .{ host.main_hwnd, &returned });
    try testing.io.sleep(.fromMilliseconds(200), .awake);
    const held_before_the_poll = !returned.load(.acquire);
    const polled_open = polled.poll(host);
    ender.join();
    try testing.expect(held_before_the_poll);
    try testing.expect(polled_open);
    try testing.expectEqual(@as(usize, 1), terminateRequests(&polled));
}

test "Alt with a letter types nothing in a window without a menu bar" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    const alt_held = 1 << 29;
    window.send(win32.WM_SYSCHAR, 'f', alt_held | 1);
    _ = polled.poll(&window.window_host);
    try testing.expect(polled.find(.text) == null);
}

test "a press whose capture another window takes ends as a cancel, and the next press captures again" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    const at = win32.lparamFromPoint(10, 10);
    window.send(win32.WM_LBUTTONDOWN, win32.MK_LBUTTON, at);
    window.send(win32.WM_CAPTURECHANGED, 0, 0);
    _ = polled.poll(&window.window_host);
    try testing.expect(polled.find(.pointer_down) != null);
    try testing.expectEqual(zui.PointerId.mouse, polled.find(.pointer_cancel).?);
    try testing.expectEqual(@as(u8, 0), window.main().thread_state.buttons_down);

    window.send(win32.WM_CAPTURECHANGED, 0, 0);
    window.send(win32.WM_LBUTTONDOWN, win32.MK_LBUTTON, at);
    try testing.expectEqual(@as(u8, 1), window.main().thread_state.buttons_down);
    window.send(win32.WM_LBUTTONUP, 0, at);
    _ = polled.poll(&window.window_host);
    try testing.expect(polled.find(.pointer_down) != null);
    try testing.expect(polled.find(.pointer_up) != null);
    try testing.expectEqual(null, polled.find(.pointer_cancel));
}

const REG_DWORD = 4;
extern "advapi32" fn RegSetKeyValueW(key: win32.HKEY, sub_key: [*:0]const u16, value: [*:0]const u16, kind: win32.DWORD, data: *const anyopaque, size: win32.DWORD) callconv(.winapi) win32.LONG;
extern "advapi32" fn RegDeleteTreeW(key: win32.HKEY, sub_key: [*:0]const u16) callconv(.winapi) win32.LONG;

const scratch_key = W("Software\\zui host suite");
const scratch_accessibility_key = W("Software\\zui host suite\\Accessibility");

fn setTextScalePercent(percent: win32.DWORD) !void {
    if (RegSetKeyValueW(win32.HKEY_CURRENT_USER, scratch_accessibility_key, W("TextScaleFactor"), REG_DWORD, &percent, @sizeOf(win32.DWORD)) != 0) return error.RegistryNotWritten;
}

fn awaitEnvironmentChange(host: *Host, polled: *zui_testing.PolledRecord, expected: zui.EnvironmentChange) !void {
    const deadline = host.now().addNanoseconds(2 * std.time.ns_per_s);
    while (host.now().isBefore(deadline)) {
        host.zuiWait(.{ .at = deadline });
        _ = polled.poll(host);
        for (polled.builder.events()) |event| if (event == .environment and std.meta.eql(event.environment, expected)) return;
    }
    return error.EnvironmentNotReported;
}

test "the text size, locale and reading direction are reported at the first poll, and again when they change" {
    _ = RegDeleteTreeW(win32.HKEY_CURRENT_USER, scratch_key);
    defer _ = RegDeleteTreeW(win32.HKEY_CURRENT_USER, scratch_key);
    try setTextScalePercent(150);
    var window: HiddenWindow = .{ .text_scale_registry_key = scratch_accessibility_key, .forced_locale = try .parse("ar-EG") };
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    const first = polled.reportedEnvironment();
    try testing.expectEqual(@as(f32, 1.5), first.text_scale);
    try testing.expectEqualStrings("ar-EG", first.locale.tag());
    try testing.expectEqual(zui.ReadingDirection.right_to_left, first.direction);

    try setTextScalePercent(200);
    try awaitEnvironmentChange(&window.window_host, &polled, .{ .text_scale = 2 });

    window.window_host.forced_locale = try .parse("fr-CA");
    window.send(win32.WM_SETTINGCHANGE, 0, 0);
    _ = polled.poll(&window.window_host);
    var changed: zui.Environment = first;
    for (polled.builder.events()) |event| if (event == .environment) changed.apply(event.environment);
    try testing.expectEqualStrings("fr-CA", changed.locale.tag());
    try testing.expectEqual(zui.ReadingDirection.left_to_right, changed.direction);

    window.send(win32.WM_SETTINGCHANGE, 0, 0);
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(null, polled.find(.environment));
}

test "the interaction settings Windows gives are reported at the first poll, and a locale's clock and first weekday again when it changes" {
    var window: HiddenWindow = .{ .forced_locale = try .parse("en-US") };
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    var reported: std.EnumSet(std.meta.Tag(zui.EnvironmentChange)) = .initEmpty();
    for (polled.builder.events()) |event| if (event == .environment) reported.insert(event.environment);
    for ([_]std.meta.Tag(zui.EnvironmentChange){
        .hour_cycle,          .first_weekday, .ui_font,                  .double_click_seconds,        .double_click_distance, .drag_threshold,
        .caret_blink_seconds, .wheel_scroll,  .key_repeat_delay_seconds, .key_repeat_interval_seconds, .scroll_bars,
    }) |setting| if (!reported.contains(setting)) {
        std.debug.print("{t} was not reported\n", .{setting});
        return error.SettingNotReported;
    };
    const first = polled.reportedEnvironment();
    try testing.expectEqual(@as(f32, @floatFromInt(win32.GetDoubleClickTime())) / 1000, first.double_click_seconds);
    try testing.expect(first.ui_font.family().len > 0 and first.ui_font.size > 0);

    window.window_host.forced_locale = try .parse("de-DE");
    window.send(win32.WM_SETTINGCHANGE, 0, 0);
    _ = polled.poll(&window.window_host);
    var changed = first;
    for (polled.builder.events()) |event| if (event == .environment) changed.apply(event.environment);
    try testing.expectEqual(zui.HourCycle.h23, changed.hour_cycle.?);
    try testing.expectEqual(zui.Weekday.monday, changed.first_weekday.?);
}

test "without a text size set, the text scale is 1, and the user's locale is reported" {
    _ = RegDeleteTreeW(win32.HKEY_CURRENT_USER, scratch_key);
    var window: HiddenWindow = .{ .text_scale_registry_key = scratch_accessibility_key };
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    const reported = polled.reportedEnvironment();
    try testing.expectEqual(@as(f32, 1), reported.text_scale);
    try testing.expect(reported.locale.tag().len > 0);
}

const Replies = zui_async.Stream(zui.ServiceReply(64), .{ .capacity = 4 });

fn awaitReply(host: *Host, replies: *Replies) !zui.ServiceReply(64) {
    const deadline = host.now().addNanoseconds(2 * std.time.ns_per_s);
    while (host.now().isBefore(deadline)) {
        host.zuiWait(.{ .at = deadline });
        replies.zuiSwap();
        var items = replies.zuiView().items();
        if (items.next()) |reply| return reply.*;
    }
    return error.NotAnswered;
}

test "the clipboard round-trips text, answered from the window thread for its request" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    try Host.zuiClipboard.write(host, "zui → clipboard ✓");
    var replies: Replies = .{};
    const paste: zui.ServiceRequest = .of("paste");
    try Host.zuiClipboard.read(host, paste, .of(&replies));
    const reply = try awaitReply(host, &replies);
    try testing.expectEqual(paste, reply.request);
    try testing.expectEqual(.clipboard_text, reply.kind);
    try testing.expectEqualStrings("zui → clipboard ✓", reply.text());
    try testing.expectError(error.InvalidUtf8, Host.zuiClipboard.write(host, "\xff"));
}

test "a URL reaches the system from the window thread, and what is not one never does" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    for ([_][]const u8{ "C:\\Windows\\System32\\calc.exe", "file:///C:/Windows/System32/calc.exe", "\\\\server\\share\\run.bat", "calc" }) |not_a_url| {
        try testing.expectError(error.InvalidUrl, Host.zuiOpenUrl.open(host, not_a_url));
    }
    try testing.expectError(error.TooLarge, Host.zuiOpenUrl.open(host, "https://example.com/" ++ "a" ** zui_host.windows.services.Services.url_capacity));
    try testing.expectError(error.InvalidUtf8, Host.zuiOpenUrl.open(host, "https://example.com/\xff"));
    try testing.expectEqual(@as(?[]const u8, null), window.service_fake.openedUrl());

    const url = "https://ziglang.org/documentation/0.16.0/#✓";
    try Host.zuiOpenUrl.open(host, url);
    const deadline = host.now().addNanoseconds(2 * std.time.ns_per_s);
    while (window.service_fake.openedUrl() == null and host.now().isBefore(deadline)) try testing.io.sleep(.fromMilliseconds(5), .awake);
    try testing.expectEqualStrings(url, window.service_fake.openedUrl() orelse "");
}

fn awaitNotifyIconCalls(window: *HiddenWindow, message: win32.DWORD, count: u32) !void {
    const deadline = window.window_host.now().addNanoseconds(2 * std.time.ns_per_s);
    while (window.service_fake.notifyIconCalls(message) < count) {
        if (!window.window_host.now().isBefore(deadline)) return error.NotShown;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
}

fn sendNotifyIconEvent(window: *HiddenWindow, event: win32.UINT) void {
    _ = win32.SendMessageW(window.window_host.message_window, Host.wm_notify_icon, 0, zui_host.windows.services.notifyIconEventLparam(event));
}

test "a notification shows as a balloon of the window's icon, its title cut at a character, and answers activated when clicked" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var replies: Replies = .{};
    const saved: zui.ServiceRequest = .of("saved");
    try Host.zuiNotifications.show(host, saved, .{ .title = "Saved " ++ "é" ** 60, .body = "zui → notification ✓" }, .of(&replies));
    try awaitNotifyIconCalls(&window, win32.NIM_MODIFY, 1);
    try testing.expectEqual(@as(u32, 1), window.service_fake.notifyIconCalls(win32.NIM_ADD));
    try testing.expectEqual(@as(u32, 1), window.service_fake.notifyIconCalls(win32.NIM_SETVERSION));
    const title = std.mem.sliceTo(&window.service_fake.balloon_title, 0);
    try testing.expectEqual(@as(usize, 63), title.len);
    try testing.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("Saved " ++ "é" ** 57), title);
    try testing.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("zui → notification ✓"), std.mem.sliceTo(&window.service_fake.balloon_body, 0));

    sendNotifyIconEvent(&window, win32.NIN_BALLOONSHOW);
    sendNotifyIconEvent(&window, win32.NIN_BALLOONUSERCLICK);
    const reply = try awaitReply(host, &replies);
    try testing.expectEqual(saved, reply.request);
    try testing.expectEqual(.notification_activated, reply.kind);
    try testing.expectEqual(@as(u32, 1), window.service_fake.notifyIconCalls(win32.NIM_DELETE));
}

test "a title too long for the window and the notification's icon is cut at a character, and one that is not UTF-8 is left out" {
    const WM_GETTEXT = 0x000D;
    const Case = struct { title: [:0]const u8, window_text: []const u16, icon_tip: []const u16 };
    for ([_]Case{
        .{ .title = "\u{1F600}" ** 200, .window_text = &([_]u16{ 0xD83D, 0xDE00 } ** 127), .icon_tip = &([_]u16{ 0xD83D, 0xDE00 } ** 63) },
        .{ .title = "\u{E9}" ** 300, .window_text = &([_]u16{0xE9} ** 255), .icon_tip = &([_]u16{0xE9} ** 127) },
        .{ .title = "caf\xe9", .window_text = W(""), .icon_tip = W("") },
    }) |case| {
        var window: HiddenWindow = .{};
        try window.openWith(1, .{ .title = case.title, .size = .{ 320, 240 }, .visible = false });
        defer window.close();
        var text: [512]u16 = undefined;
        const text_len: usize = @intCast(win32.SendMessageW(window.window_host.main_hwnd, WM_GETTEXT, text.len, @bitCast(@intFromPtr(&text))));
        try testing.expectEqualSlices(u16, case.window_text, text[0..text_len]);

        var replies: Replies = .{};
        try Host.zuiNotifications.show(&window.window_host, .of("saved"), .{ .title = "Saved" }, .of(&replies));
        try awaitNotifyIconCalls(&window, win32.NIM_ADD, 1);
        try testing.expectEqualSlices(u16, case.icon_tip, std.mem.sliceTo(&window.service_fake.icon_tip, 0));
    }
}

test "a notification replaced by the next is dismissed, so is one that times out, and the icon goes with the last" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var replies: Replies = .{};
    const first: zui.ServiceRequest = .of("first");
    const second: zui.ServiceRequest = .of("second");
    try Host.zuiNotifications.show(host, first, .{ .title = "First" }, .of(&replies));
    try awaitNotifyIconCalls(&window, win32.NIM_MODIFY, 1);
    try Host.zuiNotifications.show(host, second, .{ .title = "Second" }, .of(&replies));
    try awaitNotifyIconCalls(&window, win32.NIM_MODIFY, 2);
    const replaced = try awaitReply(host, &replies);
    try testing.expectEqual(first, replaced.request);
    try testing.expectEqual(.notification_dismissed, replaced.kind);
    try testing.expectEqual(@as(u32, 1), window.service_fake.notifyIconCalls(win32.NIM_ADD));
    try testing.expectEqual(@as(u32, 0), window.service_fake.notifyIconCalls(win32.NIM_DELETE));

    sendNotifyIconEvent(&window, win32.NIN_BALLOONTIMEOUT);
    const timed_out = try awaitReply(host, &replies);
    try testing.expectEqual(second, timed_out.request);
    try testing.expectEqual(.notification_dismissed, timed_out.kind);
    try testing.expectEqual(@as(u32, 1), window.service_fake.notifyIconCalls(win32.NIM_DELETE));

    sendNotifyIconEvent(&window, win32.NIN_BALLOONHIDE);
    replies.zuiSwap();
    var unanswered = replies.zuiView().items();
    try testing.expectEqual(null, unanswered.next());
}

const file_dialog = zui_host.windows.file_dialog;
const W = std.unicode.utf8ToUtf16LeStringLiteral;

fn awaitFileDialogs(window: *HiddenWindow, count: u32) !void {
    const deadline = window.window_host.now().addNanoseconds(2 * std.time.ns_per_s);
    while (window.service_fake.fileDialogsShown() < count) {
        if (!window.window_host.now().isBefore(deadline)) return error.NotShown;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
}

test "an open dialog is made as asked, read back from the shell's dialog, and answers the paths chosen" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var replies: Replies = .{};
    const open: zui.ServiceRequest = .of("open themes");
    window.service_fake.scriptFileDialog("C:\\a.zon\x00C:\\b.zon\x00");
    try Host.zuiFileDialogs.show(host, .main, open, .{
        .kind = .open_files,
        .title = "Open themes",
        .directory = "C:\\Windows",
        .filters = &.{ .{ .name = "Themes", .extensions = &.{ "zon", "json" } }, .{ .name = "All files", .extensions = &.{} } },
    }, .of(&replies));
    const reply = try awaitReply(host, &replies);
    try testing.expectEqual(open, reply.request);
    try testing.expectEqual(zui.WindowId.main, reply.window);
    try testing.expectEqual(.files_chosen, reply.kind);
    var chosen = reply.paths();
    try testing.expectEqualStrings("C:\\a.zon", chosen.next().?);
    try testing.expectEqualStrings("C:\\b.zon", chosen.next().?);
    try testing.expectEqual(null, chosen.next());

    const seen = &window.service_fake.seen_dialog;
    const asked = file_dialog.FOS_ALLOWMULTISELECT | file_dialog.FOS_FILEMUSTEXIST | file_dialog.FOS_FORCEFILESYSTEM | file_dialog.FOS_NOCHANGEDIR;
    try testing.expectEqual(asked, seen.options & asked);
    try testing.expectEqual(@as(u32, 0), seen.options & file_dialog.FOS_PICKFOLDERS);
    try testing.expectEqualSlices(u16, W("C:\\Windows"), seen.folderPath());
    try testing.expectEqual(@as(usize, 2), seen.filter_count);
    try testing.expectEqualSlices(u16, W("Themes"), seen.firstFilterName());
    try testing.expectEqualSlices(u16, W("*.zon;*.json"), seen.firstFilterPattern());
}

test "a save dialog suggests its name and asks before overwriting, a folder dialog picks folders, and either canceled answers canceled" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var replies: Replies = .{};
    const save: zui.ServiceRequest = .of("save theme");
    window.service_fake.scriptFileDialog("");
    try Host.zuiFileDialogs.show(host, .main, save, .{ .kind = .save_file, .file_name = "dark.zon", .filters = &.{.{ .name = "Themes", .extensions = &.{"zon"} }} }, .of(&replies));
    const canceled = try awaitReply(host, &replies);
    try testing.expectEqual(save, canceled.request);
    try testing.expectEqual(.canceled, canceled.kind);
    const seen = &window.service_fake.seen_dialog;
    try testing.expect(seen.options & file_dialog.FOS_OVERWRITEPROMPT != 0);
    try testing.expectEqual(@as(u32, 0), seen.options & file_dialog.FOS_ALLOWMULTISELECT);
    try testing.expectEqualSlices(u16, W("dark.zon"), seen.fileName());

    const folder: zui.ServiceRequest = .of("choose folder");
    window.service_fake.scriptFileDialog("C:\\themes\x00");
    try Host.zuiFileDialogs.show(host, .main, folder, .{ .kind = .choose_folder }, .of(&replies));
    const chosen = try awaitReply(host, &replies);
    try testing.expectEqual(folder, chosen.request);
    var chosen_folders = chosen.paths();
    try testing.expectEqualStrings("C:\\themes", chosen_folders.next().?);
    try testing.expect(seen.options & file_dialog.FOS_PICKFOLDERS != 0);
}

test "a second file dialog while one is open is busy, and paths past the reply's room are counted" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var replies: Replies = .{};
    const first: zui.ServiceRequest = .of("first");
    window.service_fake.hold_file_dialog_open.store(true, .release);
    window.service_fake.scriptFileDialog("C:\\" ++ "a" ** 40 ++ ".zon\x00C:\\" ++ "b" ** 40 ++ ".zon\x00");
    try Host.zuiFileDialogs.show(host, .main, first, .{}, .of(&replies));
    try awaitFileDialogs(&window, 1);
    try testing.expectError(error.Busy, Host.zuiFileDialogs.show(host, .main, .of("second"), .{}, .of(&replies)));

    window.service_fake.releaseHeldFileDialog(host.main_hwnd);
    const reply = try awaitReply(host, &replies);
    try testing.expectEqual(first, reply.request);
    var chosen = reply.paths();
    try testing.expectEqualStrings("C:\\" ++ "a" ** 40 ++ ".zon", chosen.next().?);
    try testing.expectEqual(null, chosen.next());
    try testing.expectEqual(@as(u32, 3 + 40 + 4 + 1), reply.left_out_bytes);
    try Host.zuiFileDialogs.show(host, .main, .of("second"), .{}, .of(&replies));
}

test "a file dialog the host cannot hold, or whose text is not UTF-8, is refused and shown neither" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var replies: Replies = .{};
    const filter: zui.FileFilter = .{ .name = "Themes", .extensions = &.{"zon"} };
    try testing.expectError(error.TooLarge, Host.zuiFileDialogs.show(host, .main, .of("open"), .{ .filters = &([_]zui.FileFilter{filter} ** (file_dialog.CopiedDialog.filter_capacity + 1)) }, .of(&replies)));
    try testing.expectError(error.TooLarge, Host.zuiFileDialogs.show(host, .main, .of("open"), .{ .title = "t" ** file_dialog.CopiedDialog.unit_capacity }, .of(&replies)));
    try testing.expectError(error.InvalidUtf8, Host.zuiFileDialogs.show(host, .main, .of("open"), .{ .file_name = "\xff.zon" }, .of(&replies)));
    try testing.io.sleep(.fromMilliseconds(50), .awake);
    try testing.expectEqual(@as(u32, 0), window.service_fake.fileDialogsShown());
}

test "a file dialog still open when the host closes is closed first, and not answered" {
    var window: HiddenWindow = .{};
    try window.open(1);
    var replies: Replies = .{};
    window.service_fake.hold_file_dialog_open.store(true, .release);
    window.service_fake.scriptFileDialog("C:\\a.zon\x00");
    try Host.zuiFileDialogs.show(&window.window_host, .main, .of("open"), .{}, .of(&replies));
    try awaitFileDialogs(&window, 1);
    window.close();
    replies.zuiSwap();
    var unanswered = replies.zuiView().items();
    try testing.expectEqual(null, unanswered.next());
}

const SeenMenu = zui_host.windows.services.ServiceFake.SeenMenu;
const CopiedMenu = zui_host.windows.menu.CopiedMenu;

fn awaitPopupMenus(window: *HiddenWindow, count: u32) !void {
    const deadline = window.window_host.now().addNanoseconds(2 * std.time.ns_per_s);
    while (window.service_fake.popupMenusShown() < count) {
        if (!window.window_host.now().isBefore(deadline)) return error.NotShown;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
}

fn awaitMenuBarReplacing(window: *HiddenWindow, replaced: ?win32.HMENU) !?win32.HMENU {
    const deadline = window.window_host.now().addNanoseconds(2 * std.time.ns_per_s);
    while (win32.GetMenu(window.window_host.main_hwnd) == replaced) {
        if (!window.window_host.now().isBefore(deadline)) return error.MenuBarNotSet;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return win32.GetMenu(window.window_host.main_hwnd);
}

fn expectNoReply(replies: *Replies) !void {
    replies.zuiSwap();
    var unanswered = replies.zuiView().items();
    try testing.expectEqual(null, unanswered.next());
}

fn chooseFromMenuBar(window: *HiddenWindow, command: u32) void {
    window.send(win32.WM_COMMAND, command, 0);
}

test "a popup menu is built as asked, read back from Windows' menu, shown in screen pixels where it was asked, and answers the item chosen" {
    var window: HiddenWindow = .{};
    try window.open(2);
    defer window.close();
    const host = &window.window_host;
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);

    var replies: Replies = .{};
    const edit: zui.ServiceRequest = .of("edit menu");
    const dark: zui.MenuItemId = @enumFromInt(20);
    window.service_fake.scriptPopupMenu(dark);
    try Host.zuiMenus.popup(host, .main, edit, &.{
        .{ .id = @enumFromInt(10), .label = "Cut", .shortcut = .{ .key = .x, .modifiers = .{ .control = true } } },
        .separator,
        .{ .label = "Recent", .submenu = &.{ .{ .id = dark, .label = "dark.zon" }, .{ .id = @enumFromInt(21), .label = "light.zon", .enabled = false, .checked = true } } },
        .{ .id = @enumFromInt(30), .label = "Paste & go" },
    }, .{ 10, 20 }, .of(&replies));
    const reply = try awaitReply(host, &replies);
    try testing.expectEqual(edit, reply.request);
    try testing.expectEqual(zui.WindowId.main, reply.window);
    try testing.expectEqual(.menu_item_chosen, reply.kind);
    try testing.expectEqual(dark, reply.menu_item);

    const seen = &window.service_fake.seen_popup_menu;
    var expected_position: win32.POINT = .{ .x = 20, .y = 40 };
    _ = win32.ClientToScreen(host.main_hwnd, &expected_position);
    try testing.expectEqual(expected_position, seen.screen_position);
    try testing.expectEqual(@as(usize, 6), seen.item_count);
    try testing.expectEqualSlices(u16, W("Cut\tCtrl+X"), seen.items[0].labelUnits());
    try testing.expect(seen.items[1].state & win32.MF_SEPARATOR != 0);
    try testing.expectEqualSlices(u16, W("Recent"), seen.items[2].labelUnits());
    try testing.expect(seen.items[2].state & win32.MF_POPUP != 0);
    try testing.expectEqual(@as(usize, 1), seen.items[3].depth);
    try testing.expectEqualSlices(u16, W("light.zon"), seen.items[4].labelUnits());
    try testing.expectEqual(@as(u32, win32.MF_GRAYED | win32.MF_CHECKED), seen.items[4].state & (win32.MF_GRAYED | win32.MF_CHECKED));
    try testing.expectEqual(@as(u32, 0), seen.items[3].state & (win32.MF_GRAYED | win32.MF_CHECKED));
    try testing.expectEqualSlices(u16, W("Paste && go"), seen.items[5].labelUnits());
}

test "one dialog or menu shows at a time: a popup menu or a file dialog while a popup menu is open is busy, and a menu closed answers canceled" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var replies: Replies = .{};
    const items = [_]zui.MenuItem{.{ .id = @enumFromInt(1), .label = "Copy" }};
    const first: zui.ServiceRequest = .of("first");
    window.service_fake.scriptPopupMenu(null);
    window.service_fake.hold_popup_menu_open.store(true, .release);
    try Host.zuiMenus.popup(host, .main, first, &items, .{ 0, 0 }, .of(&replies));
    try awaitPopupMenus(&window, 1);
    try testing.expectError(error.Busy, Host.zuiMenus.popup(host, .main, .of("second"), &items, .{ 0, 0 }, .of(&replies)));
    try testing.expectError(error.Busy, Host.zuiFileDialogs.show(host, .main, .of("open"), .{}, .of(&replies)));

    window.service_fake.releaseHeldPopupMenu(host.main_hwnd);
    const closed = try awaitReply(host, &replies);
    try testing.expectEqual(first, closed.request);
    try testing.expectEqual(.canceled, closed.kind);

    window.service_fake.hold_file_dialog_open.store(true, .release);
    window.service_fake.scriptFileDialog("");
    try Host.zuiFileDialogs.show(host, .main, .of("open"), .{}, .of(&replies));
    try awaitFileDialogs(&window, 1);
    try testing.expectError(error.Busy, Host.zuiMenus.popup(host, .main, .of("second"), &items, .{ 0, 0 }, .of(&replies)));
    window.service_fake.releaseHeldFileDialog(host.main_hwnd);
    _ = try awaitReply(host, &replies);
    try Host.zuiMenus.popup(host, .main, .of("second"), &items, .{ 0, 0 }, .of(&replies));
    _ = try awaitReply(host, &replies);
}

test "a menu the host cannot hold, or whose labels are not UTF-8, is refused and shown neither as a popup nor as a bar" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var replies: Replies = .{};
    const item: zui.MenuItem = .{ .id = @enumFromInt(1), .label = "Item" };
    const too_many = [_]zui.MenuItem{item} ** (CopiedMenu.entry_capacity + 1);
    try testing.expectError(error.TooLarge, Host.zuiMenus.popup(host, .main, .of("menu"), &too_many, .{ 0, 0 }, .of(&replies)));
    try testing.expectError(error.TooLarge, Host.zuiMenus.setBar(host, .main, .of("bar"), &too_many, .of(&replies)));
    try testing.expectError(error.InvalidUtf8, Host.zuiMenus.popup(host, .main, .of("menu"), &.{.{ .label = "\xff" }}, .{ 0, 0 }, .of(&replies)));
    try testing.expectError(error.InvalidUtf8, Host.zuiMenus.setBar(host, .main, .of("bar"), &.{.{ .label = "File", .submenu = &.{.{ .label = "\xc3" }} }}, .of(&replies)));
    try testing.io.sleep(.fromMilliseconds(50), .awake);
    try testing.expectEqual(@as(u32, 0), window.service_fake.popupMenusShown());
    try testing.expectEqual(@as(?win32.HMENU, null), win32.GetMenu(host.main_hwnd));
    try expectNoReply(&replies);
}

test "a popup menu still open when the host closes is closed first, and not answered" {
    var window: HiddenWindow = .{};
    try window.open(1);
    var replies: Replies = .{};
    window.service_fake.hold_popup_menu_open.store(true, .release);
    window.service_fake.scriptPopupMenu(@enumFromInt(1));
    try Host.zuiMenus.popup(&window.window_host, .main, .of("menu"), &.{.{ .id = @enumFromInt(1), .label = "Copy" }}, .{ 0, 0 }, .of(&replies));
    try awaitPopupMenus(&window, 1);
    window.close();
    try expectNoReply(&replies);
}

test "a menu bar is set on the window, answers each item chosen from it, and is replaced or removed" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var replies: Replies = .{};
    const file_menu: zui.ServiceRequest = .of("file menu");
    const open_item: zui.MenuItemId = @enumFromInt(1);
    const quit_item: zui.MenuItemId = @enumFromInt(2);
    try Host.zuiMenus.setBar(host, .main, file_menu, &.{
        .{ .label = "File", .submenu = &.{ .{ .id = open_item, .label = "Open", .shortcut = .{ .key = .o, .modifiers = .{ .control = true } } }, .separator, .{ .id = quit_item, .label = "Quit" } } },
        .{ .id = @enumFromInt(3), .label = "Help" },
    }, .of(&replies));
    const first_bar = (try awaitMenuBarReplacing(&window, null)).?;
    var seen: SeenMenu = .{};
    seen.read(first_bar, 0);
    try testing.expectEqual(@as(usize, 5), seen.item_count);
    try testing.expectEqualSlices(u16, W("File"), seen.items[0].labelUnits());
    try testing.expectEqualSlices(u16, W("Open\tCtrl+O"), seen.items[1].labelUnits());
    try testing.expectEqualSlices(u16, W("Help"), seen.items[4].labelUnits());

    const quit_command = seen.items[3].command;
    for ([_]struct { command: u32, item: zui.MenuItemId }{ .{ .command = quit_command, .item = quit_item }, .{ .command = seen.items[1].command, .item = open_item } }) |choice| {
        chooseFromMenuBar(&window, choice.command);
        const reply = try awaitReply(host, &replies);
        try testing.expectEqual(file_menu, reply.request);
        try testing.expectEqual(.menu_item_chosen, reply.kind);
        try testing.expectEqual(choice.item, reply.menu_item);
    }

    // A new bar waits until the user closes the old bar's menus.
    const edit_menu: zui.ServiceRequest = .of("edit menu");
    window.send(win32.WM_ENTERMENULOOP, 0, 0);
    try Host.zuiMenus.setBar(host, .main, edit_menu, &.{.{ .id = @enumFromInt(4), .label = "Undo" }}, .of(&replies));
    try testing.io.sleep(.fromMilliseconds(50), .awake);
    try testing.expectEqual(@as(?win32.HMENU, first_bar), win32.GetMenu(host.main_hwnd));
    window.send(win32.WM_EXITMENULOOP, 0, 0);
    const second_bar = (try awaitMenuBarReplacing(&window, first_bar)).?;
    seen = .{};
    seen.read(second_bar, 0);
    try testing.expectEqualSlices(u16, W("Undo"), seen.items[0].labelUnits());

    chooseFromMenuBar(&window, seen.items[0].command);
    const undo = try awaitReply(host, &replies);
    try testing.expectEqual(edit_menu, undo.request);
    try testing.expectEqual(@as(zui.MenuItemId, @enumFromInt(4)), undo.menu_item);

    // Windows may report a choice from the old bar after it was replaced.
    chooseFromMenuBar(&window, quit_command);
    const late_quit = try awaitReply(host, &replies);
    try testing.expectEqual(file_menu, late_quit.request);
    try testing.expectEqual(quit_item, late_quit.menu_item);

    try Host.zuiMenus.setBar(host, .main, .of("no menu"), &.{}, .of(&replies));
    try testing.expectEqual(@as(?win32.HMENU, null), try awaitMenuBarReplacing(&window, second_bar));
    try expectNoReply(&replies);
}

test "requests reach the window: the cursor it shows, and an IME only while text input is asked for" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);

    const requests: zui.HostRequests = .{ .cursor = .text, .text_input = .{ .caret = .{ .x = 10, .y = 10, .width = 2, .height = 16 } } };
    host.zuiApply(.main, requests);
    try expectAppliedWithin(host, requests);
    try testing.expect(window.main().thread_state.ime_enabled);
    host.zuiApply(.main, .{});
    try expectAppliedWithin(host, .{});
    try testing.expect(!window.main().thread_state.ime_enabled);
}

test "the open and closed hands are cursors of their own" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const cursors = &window.main().thread_state.cursors;
    const open = cursors.get(.grab).?;
    const closed = cursors.get(.grabbing).?;
    try testing.expect(open != closed);
    for ([_]zui.Cursor{ .pointer, .move }) |system_cursor| {
        try testing.expect(cursors.get(system_cursor) != open);
        try testing.expect(cursors.get(system_cursor) != closed);
    }
}

fn expectAppliedWithin(host: *Host, requests: zui.HostRequests) !void {
    for (0..200) |_| {
        if (std.meta.eql(host.windowById(.main).?.thread_state.applied, requests)) return;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.RequestsNotApplied;
}

test "Ctrl+C is a terminate request, as the console's handler reports it" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    try testing.expectEqual(@as(win32.BOOL, 1), zui_host.windows.onConsoleControl(win32.CTRL_C_EVENT));
    try testing.expect(polled.poll(&window.window_host));
    try testing.expectEqual(zui.Lifecycle.terminate_requested, polled.find(.lifecycle).?);
    try testing.expect(!polled.poll(&window.window_host));
}

test "the system material is reported only where the window asked for it and the system has it" {
    for ([_]struct { material: zui.SystemMaterial, unavailable: bool }{
        .{ .material = .none, .unavailable = false },
        .{ .material = .window, .unavailable = true },
    }) |case| {
        var window: HiddenWindow = .{};
        window.system_material_unavailable = case.unavailable;
        window.forced_scale = 1;
        try window.start(.{ .title = "zui host suite", .size = .{ 320, 240 }, .visible = false, .material = case.material });
        defer window.close();
        var polled: zui_testing.PolledRecord = .{};
        polled.init();
        _ = polled.poll(&window.window_host);
        var environment: zui.Environment = .{ .system_material = true };
        for (polled.builder.events()) |event| if (event == .environment) environment.apply(event.environment);
        try testing.expect(!environment.system_material);
        try testing.expectEqual(null, environment.system_material_range);
    }
}

test "Mica reports a range on its theme's side, and Acrylic none" {
    for ([_]zui.SystemMaterial{ .window, .transient }) |material| {
        var window: HiddenWindow = .{ .forced_scale = 1 };
        try window.start(.{ .title = "zui host suite", .size = .{ 320, 240 }, .visible = false, .material = material });
        defer window.close();
        var polled: zui_testing.PolledRecord = .{};
        polled.init();
        _ = polled.poll(&window.window_host);
        const environment = polled.reportedEnvironment();
        if (!environment.system_material) return error.SkipZigTest;
        if (material == .transient) {
            try testing.expectEqual(null, environment.system_material_range);
            continue;
        }
        const range = environment.system_material_range.?;
        switch (environment.theme) {
            .dark => try testing.expect(range.lightest.g < 128),
            .light => try testing.expect(range.darkest.g > 128),
        }
    }
}

const hdr_display: zui_host.windows.display.DisplayColor = .{ .hdr = true, .peak_nits = 1000, .sdr_white_nits = 200 };

fn openOnDisplay(window: *HiddenWindow, color: zui_host.windows.display.DisplayColor, output_formats: zui.OutputFormats) !void {
    window.forced_display_color = color;
    window.forced_scale = 1;
    try window.start(.{ .title = "zui host suite", .size = .{ 320, 240 }, .visible = false, .output_formats = output_formats });
}

fn reportedHeadroom(polled: *const zui_testing.PolledRecord) ?f32 {
    var headroom: ?f32 = null;
    for (polled.builder.events()) |event| if (event == .environment and event.environment == .hdr_headroom) {
        headroom = event.environment.hdr_headroom;
    };
    return headroom;
}

test "on an HDR display a window opened with scRGB gets an scRGB surface and the display's headroom" {
    var window: HiddenWindow = .{};
    try openOnDisplay(&window, hdr_display, Host.zui_output_formats);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(zui.OutputFormat.scrgb_fp16, window.window_host.zuiSurface(.main).format);
    try testing.expectEqual(@as(?f32, 5), reportedHeadroom(&polled));
}

test "a window opened only in SDR stays SDR on an HDR display, with no headroom" {
    var window: HiddenWindow = .{};
    try openOnDisplay(&window, hdr_display, .initOne(.sdr));
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(zui.OutputFormat.sdr, window.window_host.zuiSurface(.main).format);
    try testing.expectEqual(@as(?f32, 1), reportedHeadroom(&polled));
}

test "turning HDR off returns the surface to SDR and the headroom to 1" {
    var window: HiddenWindow = .{};
    try openOnDisplay(&window, hdr_display, Host.zui_output_formats);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);

    window.window_host.forced_display_color = .sdr;
    window.send(win32.WM_DISPLAYCHANGE, 32, 0);
    _ = polled.poll(&window.window_host);
    try testing.expectEqual(zui.OutputFormat.sdr, window.window_host.zuiSurface(.main).format);
    try testing.expectEqual(@as(?f32, 1), reportedHeadroom(&polled));
}

test "the monitor a window is on reads as HDR with headroom, or as SDR" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const monitor = win32.MonitorFromWindow(window.window_host.main_hwnd, win32.MONITOR_DEFAULTTONEAREST) orelse return error.NoMonitor;
    const color: zui_host.windows.display.DisplayColor = .read(monitor);
    try testing.expect(color.headroom() >= 1);
    if (!color.hdr) try testing.expectEqual(@as(f32, 1), color.headroom());
    if (color.hdr) try testing.expect(color.sdr_white_nits >= 80);
}

const FileChanges = zui_async.Stream(zui.FileChange, .{ .capacity = 64, .producers = .many });

fn awaitChange(host: *Host, changes: *FileChanges, kind: zui.FileChange.Kind, path: []const u8) !usize {
    const deadline = host.now().addNanoseconds(2 * std.time.ns_per_s);
    var seen: usize = 0;
    while (host.now().isBefore(deadline)) {
        host.zuiWait(.{ .at = deadline });
        changes.zuiSwap();
        var items = changes.zuiView().items();
        while (items.next()) |change| {
            seen += 1;
            if (change.kind == kind and std.mem.eql(u8, change.pathBytes(), path)) return seen;
        }
    }
    return error.ChangeNotReported;
}

test "a watched directory reports files added, written, renamed and removed, in its subdirectories too" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    var directory_buffer: [128]u8 = undefined;
    const directory = try std.fmt.bufPrint(&directory_buffer, ".zig-cache/tmp/{s}", .{&tmp.sub_path});

    var changes: FileChanges = .{};
    try Host.zuiFileWatch.watch(host, directory, .of(&changes));

    try tmp.dir.writeFile(io, .{ .sub_path = "theme.zon", .data = ".{ .background = 0x202020 }" });
    _ = try awaitChange(host, &changes, .added, "theme.zon");
    try tmp.dir.writeFile(io, .{ .sub_path = "theme.zon", .data = ".{ .background = 0xf3f3f3 }" });
    _ = try awaitChange(host, &changes, .modified, "theme.zon");
    try tmp.dir.rename("theme.zon", tmp.dir, "light.zon", io);
    _ = try awaitChange(host, &changes, .renamed_to, "light.zon");
    try tmp.dir.createDir(io, "icons", .default_dir);
    try tmp.dir.writeFile(io, .{ .sub_path = "icons/save.svg", .data = "<svg/>" });
    _ = try awaitChange(host, &changes, .added, "icons/save.svg");
    try tmp.dir.deleteFile(io, "light.zon");
    _ = try awaitChange(host, &changes, .removed, "light.zon");
}

test "watching a directory that does not exist fails, and so does watching more than the host can" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var changes: FileChanges = .{};
    try testing.expectError(error.DirectoryUnavailable, Host.zuiFileWatch.watch(host, ".zig-cache/no such directory", .of(&changes)));
    for (0..zui_host.windows.file_watch.Watches.capacity) |_| try Host.zuiFileWatch.watch(host, ".", .of(&changes));
    try testing.expectError(error.TooManyWatches, Host.zuiFileWatch.watch(host, ".", .of(&changes)));
}

test "a watch whose first read fails is refused, reports nothing and takes no place" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "theme.zon", .data = ".{}" });
    var path_buffer: [128]u8 = undefined;
    const file_not_directory = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/theme.zon", .{&tmp.sub_path});
    var changes: FileChanges = .{};
    for (0..zui_host.windows.file_watch.Watches.capacity + 1) |_| {
        try testing.expectError(error.DirectoryUnavailable, Host.zuiFileWatch.watch(host, file_not_directory, .of(&changes)));
    }
    changes.zuiSwap();
    var items = changes.zuiView().items();
    try testing.expectEqual(null, items.next());
}

const toolbar_id = 0x1111_2222_3333_4444;
const save_id = 0x8000_0001_0000_0002;
const open_id = 0x0000_0005_0000_0006;

fn toolbar(open_state: zui.SemanticState, open_actions: zui.Actions) [3]zui.SemanticNode {
    const save_actions: zui.Actions = .initMany(&.{ .invoke, .focus });
    return .{
        .{ .id = toolbar_id, .parent = .none, .role = .group, .label = "Toolbar", .value = .none, .bounds = .{ .x = 10, .y = 20, .width = 200, .height = 40 }, .state = .{}, .actions = .initEmpty() },
        .{ .id = save_id, .parent = .at(0), .role = .button, .label = "Save", .value = .none, .bounds = .{ .x = 12, .y = 24, .width = 60, .height = 30 }, .state = .{}, .actions = save_actions },
        .{ .id = open_id, .parent = .at(0), .role = .button, .label = "Open", .value = .none, .bounds = .{ .x = 80, .y = 24, .width = 60, .height = 30 }, .state = open_state, .actions = open_actions },
    };
}

fn openToolbarWindow(window: *HiddenWindow, polled: *zui_testing.PolledRecord, open_state: zui.SemanticState, open_actions: zui.Actions) !void {
    try window.openWithSemantics(2, .{ .nodes = 8, .text_bytes = 64 });
    polled.init();
    _ = polled.poll(&window.window_host);
    const nodes = toolbar(open_state, open_actions);
    try testing.expectEqual(zui.SemanticsDropped{}, window.window_host.zuiSemantics(.main, &nodes));
}

fn expectAction(host: *Host, polled: *zui_testing.PolledRecord, expected: zui.ActionEvent) !void {
    for (0..200) |_| {
        _ = polled.poll(host);
        for (polled.builder.events()) |event| if (event == .action and std.meta.eql(event.action, expected)) return;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.ActionNotReported;
}

test "the semantics read back through UI Automation: names, roles, ids, the tree and bounds in screen pixels" {
    var window: HiddenWindow = .{};
    var polled: zui_testing.PolledRecord = .{};
    try openToolbarWindow(&window, &polled, .{}, .initOne(.invoke));
    defer window.close();

    var client: uia_client.Client = try .init();
    defer client.deinit();
    const window_element = try client.elementFromHandle(window.window_host.main_hwnd);
    defer window_element.release();
    const save = (try client.findByName(window_element, "Save")).?;
    defer save.release();
    var buffer: [64]u8 = undefined;
    try testing.expectEqualStrings("Save", try save.name(&buffer));
    try testing.expectEqualStrings("8000000100000002", try save.automationId(&buffer));
    try testing.expectEqual(uia.UIA_ButtonControlTypeId, try save.controlType());

    var origin: win32.POINT = .{};
    _ = win32.ClientToScreen(window.window_host.main_hwnd, &origin);
    try testing.expectEqual(win32.RECT{ .left = origin.x + 24, .top = origin.y + 48, .right = origin.x + 24 + 120, .bottom = origin.y + 48 + 60 }, try save.boundingRectangle());

    const walker = try client.rawViewWalker();
    defer walker.release();
    const group = (try walker.parent(save)).?;
    defer group.release();
    try testing.expectEqualStrings("Toolbar", try group.name(&buffer));
    try testing.expectEqual(uia.UIA_GroupControlTypeId, try group.controlType());
    const first = (try walker.firstChild(group)).?;
    defer first.release();
    try testing.expectEqualStrings("Save", try first.name(&buffer));
    const second = (try walker.nextSibling(first)).?;
    defer second.release();
    try testing.expectEqualStrings("Open", try second.name(&buffer));
    try testing.expectEqual(@as(?uia_client.Element, null), try walker.nextSibling(second));
    const window_again = (try walker.parent(group)).?;
    defer window_again.release();
    try testing.expectEqualStrings("zui host suite", try window_again.name(&buffer));
}

test "an assistive technology's focus arrives as a focus action, and a disabled element offers no invoke" {
    var window: HiddenWindow = .{};
    var polled: zui_testing.PolledRecord = .{};
    try openToolbarWindow(&window, &polled, .{ .disabled = true }, .initEmpty());
    defer window.close();

    var client: uia_client.Client = try .init();
    defer client.deinit();
    const window_element = try client.elementFromHandle(window.window_host.main_hwnd);
    defer window_element.release();
    const save = (try client.findByName(window_element, "Save")).?;
    defer save.release();
    try save.setFocus();
    try expectAction(&window.window_host, &polled, .{ .target = save_id, .action = .focus });

    const open = (try client.findByName(window_element, "Open")).?;
    defer open.release();
    try testing.expect(!try open.invoke());
}

test "a list may have nothing selected, and a selected option cannot be taken out of the selection" {
    var window: HiddenWindow = .{};
    try window.openWithSemantics(1, .{ .nodes = 8, .text_bytes = 64 });
    defer window.close();
    const host = &window.window_host;
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);
    var nodes = [_]zui.SemanticNode{
        .{ .id = toolbar_id, .parent = .none, .role = .list_box, .label = "Seats", .value = .none, .bounds = .{ .x = 10, .y = 20, .width = 200, .height = 80 }, .state = .{}, .actions = .initEmpty() },
        .{ .id = save_id, .parent = .at(0), .role = .option, .label = "Aisle", .value = .none, .bounds = .{ .x = 10, .y = 20, .width = 200, .height = 40 }, .state = .{}, .actions = .initOne(.invoke) },
        .{ .id = open_id, .parent = .at(0), .role = .option, .label = "Window", .value = .none, .bounds = .{ .x = 10, .y = 60, .width = 200, .height = 40 }, .state = .{}, .actions = .initOne(.invoke) },
    };
    try testing.expectEqual(zui.SemanticsDropped{}, host.zuiSemantics(.main, &nodes));

    var client: uia_client.Client = try .init();
    defer client.deinit();
    const window_element = try client.elementFromHandle(host.main_hwnd);
    defer window_element.release();
    const list = try findNamed(&client, window_element, "Seats");
    defer list.release();
    const aisle = try findNamed(&client, window_element, "Aisle");
    defer aisle.release();
    try testing.expectEqual(@as(i32, 0), (try list.firstSelected()).?.count);
    try testing.expectEqual(@as(?bool, false), try list.selectionIsRequired());
    try testing.expect(try aisle.removeFromSelection());

    nodes[1].state.selected = true;
    try testing.expectEqual(zui.SemanticsDropped{}, host.zuiSemantics(.main, &nodes));
    try testing.expectEqual(@as(?bool, true), try aisle.isSelected());
    try testing.expectEqual(@as(?bool, false), try list.selectionIsRequired());
    try testing.expectError(error.AutomationFailed, aisle.removeFromSelection());
}

test "a window opened without room for semantics leaves UI Automation to Windows, and keeps none" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    try testing.expectEqual(@as(win32.LRESULT, 0), win32.SendMessageW(window.window_host.main_hwnd, win32.WM_GETOBJECT, 0, uia.UiaRootObjectId));
    const nodes = toolbar(.{}, .initEmpty());
    try testing.expectEqual(zui.SemanticsDropped{ .nodes = 3, .text_bytes = 15 }, window.window_host.zuiSemantics(.main, &nodes));
}

test "semantics past the window's room are cut from the end and reported" {
    var window: HiddenWindow = .{};
    try window.openWithSemantics(1, .{ .nodes = 2, .text_bytes = 9 });
    defer window.close();
    const nodes = toolbar(.{}, .initEmpty());
    try testing.expectEqual(zui.SemanticsDropped{ .nodes = 1, .text_bytes = 2 + 4 }, window.window_host.zuiSemantics(.main, &nodes));

    var client: uia_client.Client = try .init();
    defer client.deinit();
    const window_element = try client.elementFromHandle(window.window_host.main_hwnd);
    defer window_element.release();
    const cut = (try client.findByName(window_element, "Sa")).?;
    defer cut.release();
    try testing.expectEqual(@as(?uia_client.Element, null), try client.findByName(window_element, "Open"));
}

const HalfWidthText = struct {
    pub fn zuiMeasure(_: *HalfWidthText, run: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        return .{ @as(f32, @floatFromInt(run.len)) * key.size / 2, key.size };
    }
};

const ControlsUi = zui.Context(.{ .Text = HalfWidthText, .features = .{ .semantics = true }, .limits = .{ .max_elements = 256 } });
const qualities = [_][]const u8{ "Low", "Medium", "High" };

const ControlsWindow = struct {
    window: HiddenWindow = .{},
    text: HalfWidthText = .{},
    ui: ControlsUi = undefined,
    events: [64]zui.Event = undefined,
    text_buffer: [ControlsUi.limits.max_text_input_bytes + ControlsUi.limits.max_dropped_path_bytes]u8 = undefined,
    builder: zui.RecordBuilder = undefined,
    widgets: zui_widgets.Widgets(ControlsUi, zui_widgets.DesignSkin(ControlsUi)) = .{ .skin = .{ .tokens = &dark_widget_tokens } },
    saves: u32 = 0,
    autosave: bool = true,
    volume: f32 = 0.5,
    quality: usize = 0,
    details_open: bool = false,
    name_bytes: [32]u8 = undefined,
    name: zui_widgets.EditableText = undefined,
    options_shown: bool = false,
    log_offset: f32 = 0,

    fn open(self: *ControlsWindow) !void {
        try self.window.openWithSemantics(1, .{ .nodes = 256, .text_bytes = 4096 });
        errdefer self.window.close();
        self.ui = try .init(testing.allocator, testing.io, &self.text);
        self.builder = .init(&self.events, &self.text_buffer);
        self.name = .init(&self.name_bytes, "Ada");
        self.frame();
    }

    fn close(self: *ControlsWindow) void {
        self.ui.deinit(testing.allocator);
        self.window.close();
    }

    fn frame(self: *ControlsWindow) void {
        _ = self.window.window_host.zuiPoll(.main, &self.builder);
        self.ui.beginFrame(&self.builder.record());
        self.declare();
        const drawn = self.ui.endFrame();
        _ = self.window.window_host.zuiSemantics(.main, drawn.semantics());
        self.options_shown = false;
        for (drawn.semantics()) |node| {
            self.options_shown = self.options_shown or node.role == .option;
            if (node.role == .scroll_area) self.log_offset = node.scroll.?.offset[1];
        }
        self.ui.release(drawn);
    }

    fn declare(self: *ControlsWindow) void {
        const ui = &self.ui;
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 4 } });
        defer ui.close();
        if (self.widgets.button(ui, .of("save"), "Save", .{})) self.saves += 1;
        _ = self.widgets.checkbox(ui, .of("autosave"), "Autosave", &self.autosave, .{});
        _ = self.widgets.slider(ui, .of("volume"), &self.volume, .{ .step = 0.1, .label = "Volume" });
        _ = self.widgets.textField(ui, .of("name"), &self.name, .{ .label = "Name" });
        _ = self.widgets.dropdown(ui, .of("quality"), &self.quality, &qualities, .{ .label = "Quality" });
        _ = self.widgets.disclosure(ui, .of("details"), "Details", &self.details_open);
        ui.open(.{ .id = .of("log"), .scroll = .{ .vertical = true }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(100), .height = .fixed(40) } }, .semantics = .{ .role = .scroll_area, .label = "Log" } });
        for (0..5) |_| ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(20) } } });
        ui.close();
    }

    fn frameUntil(self: *ControlsWindow, comptime reached: fn (*const ControlsWindow) bool) !void {
        for (0..200) |_| {
            self.frame();
            if (reached(self)) return;
            try testing.io.sleep(.fromMilliseconds(10), .awake);
        }
        return error.FrameNeverCame;
    }
};

fn findNamed(client: *uia_client.Client, window_element: uia_client.Element, name: []const u8) !uia_client.Element {
    return try client.findByName(window_element, name) orelse error.ElementNotFound;
}

test "each zui_widgets control offers UI Automation the pattern that stands for it, with its state" {
    var controls: ControlsWindow = .{};
    try controls.open();
    defer controls.close();
    var client: uia_client.Client = try .init();
    defer client.deinit();
    const window_element = try client.elementFromHandle(controls.window.window_host.main_hwnd);
    defer window_element.release();
    var buffer: [64]u8 = undefined;

    const save = try findNamed(&client, window_element, "Save");
    defer save.release();
    try testing.expect(try save.hasPattern(uia.UIA_InvokePatternId));
    try testing.expect(!try save.hasPattern(uia.UIA_TogglePatternId));

    const autosave = try findNamed(&client, window_element, "Autosave");
    defer autosave.release();
    try testing.expectEqual(@as(?uia.ToggleState, .on), try autosave.toggleState());
    try testing.expect(!try autosave.hasPattern(uia.UIA_InvokePatternId));

    const volume = try findNamed(&client, window_element, "Volume");
    defer volume.release();
    const range = (try volume.range()).?;
    try testing.expectApproxEqAbs(@as(f64, 0.5), range.value, 1e-6);
    try testing.expectEqual(@as(f64, 0), range.min);
    try testing.expectEqual(@as(f64, 1), range.max);
    try testing.expect(!range.read_only);

    const name = try findNamed(&client, window_element, "Name");
    defer name.release();
    try testing.expectEqualStrings("Ada", (try name.valueText(&buffer)).?);
    try testing.expectEqual(@as(?bool, false), try name.valueIsReadOnly());
    try testing.expectError(error.AutomationFailed, name.setValueText(std.unicode.utf8ToUtf16LeStringLiteral("Grace")));

    const quality = try findNamed(&client, window_element, "Quality");
    defer quality.release();
    try testing.expectEqual(@as(?uia.ExpandCollapseState, .collapsed), try quality.expandCollapseState());
    try testing.expectEqualStrings("Low", (try quality.valueText(&buffer)).?);
    try testing.expectEqual(@as(?bool, true), try quality.valueIsReadOnly());
    try testing.expect(!try quality.hasPattern(uia.UIA_InvokePatternId));

    const details = try findNamed(&client, window_element, "Details");
    defer details.release();
    try testing.expectEqual(@as(?uia.ExpandCollapseState, .collapsed), try details.expandCollapseState());
    try testing.expect(try details.hasPattern(uia.UIA_InvokePatternId));
}

test "toggling, setting a range, expanding and selecting through UI Automation each arrive as the action that answers them" {
    var controls: ControlsWindow = .{};
    try controls.open();
    defer controls.close();
    var client: uia_client.Client = try .init();
    defer client.deinit();
    const window_element = try client.elementFromHandle(controls.window.window_host.main_hwnd);
    defer window_element.release();
    var buffer: [64]u8 = undefined;

    const autosave = try findNamed(&client, window_element, "Autosave");
    defer autosave.release();
    try testing.expect(try autosave.toggle());
    try controls.frameUntil(struct {
        fn reached(window: *const ControlsWindow) bool {
            return !window.autosave;
        }
    }.reached);
    try testing.expectEqual(@as(?uia.ToggleState, .off), try autosave.toggleState());

    const volume = try findNamed(&client, window_element, "Volume");
    defer volume.release();
    try testing.expect(try volume.setRangeValue(0.8));
    try controls.frameUntil(struct {
        fn reached(window: *const ControlsWindow) bool {
            return window.volume > 0.75;
        }
    }.reached);
    try testing.expectApproxEqAbs(@as(f32, 0.8), controls.volume, 1e-5);
    try testing.expectError(error.AutomationFailed, volume.setRangeValue(2));

    const quality = try findNamed(&client, window_element, "Quality");
    defer quality.release();
    try testing.expect(try quality.expand());
    try controls.frameUntil(struct {
        fn reached(window: *const ControlsWindow) bool {
            return window.options_shown;
        }
    }.reached);
    try testing.expectEqual(@as(?uia.ExpandCollapseState, .expanded), try quality.expandCollapseState());

    const high = try findNamed(&client, window_element, "High");
    defer high.release();
    try testing.expectEqual(@as(?bool, false), try high.isSelected());
    const list = (try high.selectionContainer()).?;
    defer list.release();
    const selected = (try list.firstSelected()).?;
    try testing.expectEqual(@as(i32, 1), selected.count);
    defer selected.first.?.release();
    try testing.expectEqualStrings("Low", try selected.first.?.name(&buffer));

    try testing.expect(try high.select());
    try controls.frameUntil(struct {
        fn reached(window: *const ControlsWindow) bool {
            return window.quality == 2;
        }
    }.reached);
    try testing.expectEqualStrings("High", (try quality.valueText(&buffer)).?);
    try testing.expectEqual(@as(?uia.ExpandCollapseState, .collapsed), try quality.expandCollapseState());
}

test "a client listening for a property hears it change when a frame changes it" {
    var controls: ControlsWindow = .{};
    try controls.open();
    defer controls.close();
    var client: uia_client.Client = try .init();
    defer client.deinit();
    const window_element = try client.elementFromHandle(controls.window.window_host.main_hwnd);
    defer window_element.release();
    var changes: uia_client.PropertyChanges = .{};
    try changes.listen(&client, window_element, uia.UIA_ToggleToggleStatePropertyId);
    defer client.stopListening();

    controls.frame();
    const autosave = try findNamed(&client, window_element, "Autosave");
    defer autosave.release();
    try testing.expect(try autosave.toggle());
    for (0..200) |_| {
        controls.frame();
        if (changes.seen.load(.acquire) != 0) break;
        try testing.io.sleep(.fromMilliseconds(10), .awake);
    }
    try testing.expect(changes.seen.load(.acquire) != 0);
    try testing.expectEqual(@as(i32, @intFromEnum(uia.ToggleState.off)), changes.last_integer.load(.acquire));
}

test "a scroll container scrolls through UI Automation by a notch, and to a place in its content" {
    var controls: ControlsWindow = .{};
    try controls.open();
    defer controls.close();
    var client: uia_client.Client = try .init();
    defer client.deinit();
    const window_element = try client.elementFromHandle(controls.window.window_host.main_hwnd);
    defer window_element.release();

    const log = try findNamed(&client, window_element, "Log");
    defer log.release();
    var scrolled = (try log.scrolled()).?;
    try testing.expectEqual([2]f64{ uia.UIA_ScrollPatternNoScroll, 0 }, scrolled.percent);
    try testing.expectEqual(@as(f64, 40), scrolled.view_size[1]);

    try testing.expect(try log.scrollBy(.no_amount, .small_increment));
    try controls.frameUntil(struct {
        fn reached(window: *const ControlsWindow) bool {
            return window.log_offset == Host.layout_units_per_wheel_notch;
        }
    }.reached);
    scrolled = (try log.scrolled()).?;
    try testing.expectApproxEqAbs(@as(f64, 100.0 * 40.0 / 60.0), scrolled.percent[1], 1e-4);

    try testing.expect(try log.setScrollPercent(uia.UIA_ScrollPatternNoScroll, 100));
    try controls.frameUntil(struct {
        fn reached(window: *const ControlsWindow) bool {
            return window.log_offset == 60;
        }
    }.reached);
    try testing.expectError(error.AutomationFailed, log.scrollBy(.small_increment, .no_amount));
}

test "through UI Automation a dialog closes, an element shows its menu, and a heading tells its level" {
    var window: HiddenWindow = .{};
    try window.openWithSemantics(1, .{ .nodes = 8, .text_bytes = 64 });
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    const dialog_id = 0x0102_0304_0506_0708;
    const reset_id = 0x1112_1314_1516_1718;
    const nodes = [_]zui.SemanticNode{
        .{ .id = dialog_id, .parent = .none, .role = .dialog, .label = "Settings", .value = .none, .bounds = .{ .x = 0, .y = 0, .width = 300, .height = 200 }, .state = .{}, .actions = .initOne(.dismiss) },
        .{ .id = 0x2122_2324_2526_2728, .parent = .at(0), .role = .heading, .label = "General", .value = .none, .bounds = .{ .x = 10, .y = 10, .width = 100, .height = 20 }, .state = .{}, .actions = .initEmpty(), .level = 2 },
        .{ .id = reset_id, .parent = .at(0), .role = .button, .label = "Reset", .value = .none, .bounds = .{ .x = 10, .y = 40, .width = 60, .height = 30 }, .state = .{}, .actions = .initMany(&.{ .invoke, .show_menu }) },
    };
    try testing.expectEqual(zui.SemanticsDropped{}, window.window_host.zuiSemantics(.main, &nodes));

    var client: uia_client.Client = try .init();
    defer client.deinit();
    const window_element = try client.elementFromHandle(window.window_host.main_hwnd);
    defer window_element.release();

    const heading = try findNamed(&client, window_element, "General");
    defer heading.release();
    try testing.expectEqual(@as(?i32, uia.HeadingLevel1 + 1), try heading.integerProperty(uia.UIA_HeadingLevelPropertyId));

    const reset = try findNamed(&client, window_element, "Reset");
    defer reset.release();
    try reset.showContextMenu();
    try expectAction(&window.window_host, &polled, .{ .target = reset_id, .action = .show_menu });

    const dialog = try findNamed(&client, window_element, "Settings");
    defer dialog.release();
    try testing.expect(try dialog.closeWindow());
    try expectAction(&window.window_host, &polled, .{ .target = dialog_id, .action = .dismiss });
    try testing.expect(!try reset.closeWindow());
}

test "the host passes zui's host suite on a window with a custom title bar" {
    var harness: MessageHarness = .{};
    try harness.window.openWith(1, .{ .title = "zui host suite", .size = .{ 320, 240 }, .visible = false, .semantics = .{ .nodes = 8, .text_bytes = 64 }, .title_bar = .custom });
    defer harness.window.close();
    try zui_testing.expectHostConforms(Host, &harness, .{ .io = testing.io });
}

test "a custom title bar leaves out the caption, keeps the client size asked for, and is reported" {
    var window: HiddenWindow = .{};
    try window.openWithCustomTitleBar(1);
    defer window.close();
    const hwnd = window.window_host.main_hwnd;
    var window_rect: win32.RECT = .{};
    _ = win32.GetWindowRect(hwnd, &window_rect);
    var client_origin: win32.POINT = .{};
    _ = win32.ClientToScreen(hwnd, &client_origin);
    try testing.expectEqual(window_rect.top, client_origin.y);

    var client: win32.RECT = .{};
    _ = win32.GetClientRect(hwnd, &client);
    const dpi = win32.GetDpiForWindow(hwnd);
    try testing.expectEqual(@as(i32, @intCast(320 * dpi / win32.USER_DEFAULT_SCREEN_DPI)), client.right);
    try testing.expectEqual(@as(i32, @intCast(240 * dpi / win32.USER_DEFAULT_SCREEN_DPI)), client.bottom);

    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    const environment = polled.reportedEnvironment();
    try testing.expect(environment.custom_title_bar);
    try testing.expectEqual(zui.Environment.WindowState.normal, environment.window_state);
}

test "a native title bar is reported as the system's, keeps no chrome, and its hit test is the system's" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(&window.window_host);
    try testing.expect(!polled.reportedEnvironment().custom_title_bar);

    var regions = [_]zui.ChromeRegion{.{ .id = 1, .bounds = .{ .width = 320, .height = 240 }, .kind = .close_button }};
    window.window_host.zuiChromeRegions(.main, &regions);
    try testing.expectEqual(@as(usize, 0), window.main().chrome_snapshot.count);
    try testing.expectEqual(@as(win32.LRESULT, win32.HTCAPTION), window.hitTest(.{ 100, -10 }));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTCLIENT), window.hitTest(.{ 100, 100 }));
}

fn clientPixelBelowTopResizeBand(region: zui.ChromeRegion, scale: f32) [2]i32 {
    const bounds = region.bounds;
    return .{ @intFromFloat((bounds.x + bounds.width / 2) * scale), @intFromFloat((bounds.y + bounds.height * 0.75) * scale) };
}

const TitleBarWindow = struct {
    window: HiddenWindow = .{},
    polled: zui_testing.PolledRecord = .{},
    regions: [6]zui.ChromeRegion = undefined,

    fn open(self: *TitleBarWindow, scale: f32) !void {
        try self.window.openWithCustomTitleBar(scale);
        self.polled.init();
        _ = self.polled.poll(&self.window.window_host);
        const viewport = self.polled.builder.params.viewport;
        self.regions = zui_testing.titleBarRegions(viewport[0], viewport[1]);
        var handed = self.regions;
        self.window.window_host.zuiChromeRegions(.main, &handed);
        @memset(std.mem.sliceAsBytes(&handed), 0xaa);
    }

    fn close(self: *TitleBarWindow) void {
        self.window.close();
    }
};

test "the window manager is answered from a copy of the chrome regions at the window's scale, after the system's borders and the top band" {
    const scale = 2;
    var titled: TitleBarWindow = .{};
    try titled.open(scale);
    defer titled.close();
    const window = &titled.window;
    const regions = &titled.regions;

    try testing.expectEqual(@as(win32.LRESULT, win32.HTCAPTION), window.hitTest(.{ 70 * scale, 15 * scale }));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTCLIENT), window.hitTest(clientPixelBelowTopResizeBand(regions[1], scale)));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTMINBUTTON), window.hitTest(clientPixelBelowTopResizeBand(regions[2], scale)));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTMAXBUTTON), window.hitTest(clientPixelBelowTopResizeBand(regions[3], scale)));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTCLOSE), window.hitTest(clientPixelBelowTopResizeBand(regions[4], scale)));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTBOTTOMRIGHT), window.hitTest(clientPixelBelowTopResizeBand(regions[5], scale)));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTCLIENT), window.hitTest(.{ 100 * scale, 60 * scale }));

    var client: win32.RECT = .{};
    _ = win32.GetClientRect(window.window_host.main_hwnd, &client);
    try testing.expectEqual(@as(win32.LRESULT, win32.HTTOP), window.hitTest(.{ @divTrunc(client.right, 2), 1 }));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTLEFT), window.hitTest(.{ -2, @divTrunc(client.bottom, 2) }));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTRIGHT), window.hitTest(.{ client.right + 1, @divTrunc(client.bottom, 2) }));
    try testing.expectEqual(@as(win32.LRESULT, win32.HTBOTTOM), window.hitTest(.{ @divTrunc(client.right, 2), client.bottom + 1 }));
}

test "the pointer over a caption button reaches zui at its client point, and leaving the window ends its hover" {
    const scale = 2;
    var titled: TitleBarWindow = .{};
    try titled.open(scale);
    defer titled.close();
    const window = &titled.window;

    const maximize = clientPixelBelowTopResizeBand(titled.regions[3], scale);
    window.send(win32.WM_NCMOUSEMOVE, win32.HTMAXBUTTON, window.screenLparam(maximize));
    _ = titled.polled.poll(&window.window_host);
    const moved = titled.polled.find(.pointer_move) orelse return error.MoveNotDelivered;
    try testing.expectApproxEqAbs(@as(f32, @floatFromInt(maximize[0])) / scale, moved.pointer.position[0], 0.01);
    try testing.expectApproxEqAbs(@as(f32, @floatFromInt(maximize[1])) / scale, moved.pointer.position[1], 0.01);

    window.send(win32.WM_NCMOUSELEAVE, 0, 0);
    _ = titled.polled.poll(&window.window_host);
    try testing.expect(titled.polled.find(.pointer_leave) != null);
}

test "a press on the drawn close button reaches zui and its release cancels it, so zui sees no click, then the host closes the window as the system's button does" {
    var titled: TitleBarWindow = .{};
    try titled.open(1);
    defer titled.close();
    const window = &titled.window;
    const polled = &titled.polled;

    const close_point = window.screenLparam(clientPixelBelowTopResizeBand(titled.regions[4], 1));
    window.send(win32.WM_NCLBUTTONDOWN, win32.HTCLOSE, close_point);
    window.send(win32.WM_NCLBUTTONUP, win32.HTCLOSE, close_point);
    // Reads the inbox, because the window thread may handle the close before
    // the next poll, which then reports no events.
    const host = &window.window_host;
    try testing.expect(queuedEvent(host, .pointer_down));
    try testing.expect(queuedEvent(host, .pointer_cancel));
    try testing.expect(!queuedEvent(host, .pointer_up));
    for (0..200) |_| {
        if (!polled.poll(host)) return;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.WindowNotClosed;
}

fn queuedEvent(host: *Host, comptime tag: std.meta.Tag(zui.Event)) bool {
    const inbox = &host.windowById(.main).?.inbox;
    win32.AcquireSRWLockExclusive(&host.lock);
    defer win32.ReleaseSRWLockExclusive(&host.lock);
    for (inbox.events[0..inbox.event_count]) |event| if (event == tag) return true;
    return false;
}

test "a release on another caption button than the press works neither" {
    var titled: TitleBarWindow = .{};
    try titled.open(1);
    defer titled.close();
    const window = &titled.window;

    window.send(win32.WM_NCLBUTTONDOWN, win32.HTCLOSE, window.screenLparam(clientPixelBelowTopResizeBand(titled.regions[4], 1)));
    window.send(win32.WM_NCLBUTTONUP, win32.HTMINBUTTON, window.screenLparam(clientPixelBelowTopResizeBand(titled.regions[2], 1)));
    try testing.io.sleep(.fromMilliseconds(50), .awake);
    try testing.expect(titled.polled.poll(&window.window_host));
    try testing.expect(win32.IsZoomed(window.window_host.main_hwnd) == 0);
}

test "under a custom title bar a native menu bar is unavailable, since the drawn bar would hide it" {
    var window: HiddenWindow = .{};
    try window.openWithCustomTitleBar(1);
    defer window.close();
    var replies: Replies = .{};
    try testing.expectError(error.Unavailable, Host.zuiMenus.setBar(&window.window_host, .main, .of("file menu"), &.{.{ .id = @enumFromInt(1), .label = "File" }}, .of(&replies)));
}

const second_window_options: zui.WindowOptions = .{ .title = "zui host suite, second window", .size = .{ 320, 240 }, .visible = false };

test "closing one window by its close button closes it alone" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const second = try host.zuiOpenWindow(second_window_options);
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    try testing.expect(polled.pollWindow(host, second));

    _ = win32.SendMessageW(host.windowById(second).?.hwnd, win32.WM_CLOSE, 0, 0);
    try testing.expect(!polled.pollWindow(host, second));
    try testing.expect(polled.poll(host));
    host.zuiCloseWindow(second);
    try testing.expectEqual(null, host.windowById(second));
    try testing.expect(polled.poll(host));
}

fn nanosecondsWaited(host: *Host) u64 {
    const started = host.now();
    host.zuiWait(.{ .at = started.addNanoseconds(500 * std.time.ns_per_ms) });
    return host.now().nanoseconds - started.nanoseconds;
}

fn pollBothUntilQuiet(host: *Host, polled: *zui_testing.PolledRecord, second: zui.WindowId) void {
    for (0..8) |_| {
        _ = polled.poll(host);
        const main_events = polled.builder.events().len;
        _ = polled.pollWindow(host, second);
        if (main_events == 0 and polled.builder.events().len == 0) return;
    }
}

test "a key for one window that arrives after its poll and before another's ends the next wait, and once both are polled a wait waits" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const second = try host.zuiOpenWindow(second_window_options);
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    pollBothUntilQuiet(host, &polled, second);

    _ = polled.poll(host);
    window.send(win32.WM_KEYDOWN, keys.virtualKeyFromKey(.k).?, 1);
    _ = polled.pollWindow(host, second);
    try testing.expect(nanosecondsWaited(host) < 250 * std.time.ns_per_ms);
    _ = polled.poll(host);
    try testing.expectEqual(zui.Key.k, polled.find(.key_down).?.key);

    _ = polled.pollWindow(host, second);
    try testing.expect(nanosecondsWaited(host) >= 400 * std.time.ns_per_ms);
}

test "a window closed by its close button between the polls of two ends the next wait, and then waits no more" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const second = try host.zuiOpenWindow(second_window_options);
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    pollBothUntilQuiet(host, &polled, second);

    _ = polled.pollWindow(host, second);
    _ = win32.SendMessageW(host.windowById(second).?.hwnd, win32.WM_CLOSE, 0, 0);
    _ = polled.poll(host);
    try testing.expect(nanosecondsWaited(host) < 250 * std.time.ns_per_ms);
    try testing.expect(!polled.pollWindow(host, second));

    _ = polled.poll(host);
    try testing.expect(nanosecondsWaited(host) >= 400 * std.time.ns_per_ms);
    host.zuiCloseWindow(second);
}

test "a DPI change in one window moves that window's scale alone" {
    var window: HiddenWindow = .{};
    try window.open(null);
    defer window.close();
    const host = &window.window_host;
    const second = try host.zuiOpenWindow(second_window_options);
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);
    const main_scale = polled.builder.params.scale;
    _ = polled.pollWindow(host, second);

    const hwnd = host.windowById(second).?.hwnd;
    var frame: win32.RECT = .{};
    _ = win32.GetWindowRect(hwnd, &frame);
    const doubled_dpi = 2 * win32.GetDpiForWindow(hwnd);
    _ = win32.SendMessageW(hwnd, win32.WM_DPICHANGED, doubled_dpi * 0x10001, @bitCast(@intFromPtr(&frame)));

    try testing.expect(polled.pollWindow(host, second));
    try testing.expectEqual(@as([2]f32, @splat(@as(f32, @floatFromInt(doubled_dpi)) / win32.USER_DEFAULT_SCREEN_DPI)), polled.builder.params.scale);
    try testing.expect(polled.poll(host));
    try testing.expectEqual(main_scale, polled.builder.params.scale);
}

test "Ctrl+C reaches every window, and each then reports itself closed" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const second = try host.zuiOpenWindow(second_window_options);
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);
    _ = polled.pollWindow(host, second);

    try testing.expectEqual(@as(win32.BOOL, 1), zui_host.windows.onConsoleControl(win32.CTRL_C_EVENT));
    for ([_]zui.WindowId{ .main, second }) |id| {
        try testing.expect(polled.pollWindow(host, id));
        try testing.expectEqual(zui.Lifecycle.terminate_requested, polled.find(.lifecycle).?);
        try testing.expect(!polled.pollWindow(host, id));
    }
}

test "with the main window closed, closing, minimizing and maximizing it leave a window that took its handle alone" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const second = try host.zuiOpenWindow(second_window_options);
    const second_hwnd = host.windowById(second).?.hwnd;
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    host.zuiCloseWindow(.main);
    host.main_hwnd = second_hwnd;

    host.close();
    try testing.expect(polled.pollWindow(host, second));
    host.toggleMaximized();
    try handlePostedMessages(host, second);
    try testing.expect(win32.IsZoomed(second_hwnd) == 0);
    host.minimize();
    try handlePostedMessages(host, second);
    try testing.expect(win32.IsIconic(second_hwnd) == 0);
}

/// Posted messages arrive in order, so once the requests posted last are
/// applied, everything posted before them is handled.
fn handlePostedMessages(host: *Host, id: zui.WindowId) !void {
    const window = host.windowById(id).?;
    const other_cursor: zui.Cursor = if (window.thread_state.applied.cursor == .text) .default else .text;
    host.zuiApply(id, .{ .cursor = other_cursor });
    for (0..200) |_| {
        if (window.thread_state.applied.cursor == other_cursor) return;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.RequestsNotApplied;
}

test "past the windows the host holds, one more is refused, and after one closes a new one opens with a new id" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    var opened: [Host.max_windows - 1]zui.WindowId = undefined;
    for (&opened) |*id| id.* = try host.zuiOpenWindow(second_window_options);
    try testing.expectError(error.TooManyWindows, host.zuiOpenWindow(second_window_options));

    host.zuiCloseWindow(opened[1]);
    const reopened = try host.zuiOpenWindow(second_window_options);
    for (opened) |id| try testing.expect(reopened != id);
    try testing.expect(reopened != .main);
}

test "with the main window closed, the clipboard still round-trips, and a dialog over another window answers naming it" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const second = try host.zuiOpenWindow(second_window_options);
    host.zuiCloseWindow(.main);
    try testing.expectEqual(null, host.windowById(.main));

    try Host.zuiClipboard.write(host, "still here");
    var replies: Replies = .{};
    try Host.zuiClipboard.read(host, .of("paste"), .of(&replies));
    const pasted = try awaitReply(host, &replies);
    try testing.expectEqualStrings("still here", pasted.text());

    try testing.expectError(error.Unavailable, Host.zuiFileDialogs.show(host, .main, .of("open"), .{}, .of(&replies)));
    window.service_fake.scriptFileDialog("C:\\theme.zon\x00");
    try Host.zuiFileDialogs.show(host, second, .of("open"), .{}, .of(&replies));
    const chosen = try awaitReply(host, &replies);
    try testing.expectEqual(second, chosen.window);
    try testing.expectEqual(.files_chosen, chosen.kind);
}

const dark_widget_tokens: zui.design.Tokens(ControlsUi, void) = resolved: {
    @setEvalBranchQuota(10_000_000);
    var dark: zui.design.Tokens(ControlsUi, void) = .{};
    _ = zui_design.resolve(zui_design.default, .{ .theme = .dark }, &dark);
    break :resolved dark;
};

fn redrawsIn(polled: *const zui_testing.PolledRecord) usize {
    var count: usize = 0;
    for (polled.builder.events()) |event| {
        if (event == .redraw) count += 1;
    }
    return count;
}

fn skipWithoutCompositorTiming(host: *Host) !u64 {
    const refresh_ns = host.zuiFrameClock(.main).refresh_ns;
    if (refresh_ns == 0) {
        std.debug.print("skipped: the compositor reports no timing\n", .{});
        return error.SkipZigTest;
    }
    return refresh_ns;
}

fn presentFrame(host: *Host, frame: u64) void {
    host.zuiPresenting(.main, .{ .frame = frame, .pixel_size = .{ 320, 240 } });
}

fn awaitShown(host: *Host, frame: u64) !void {
    const deadline = host.now().addSeconds(1);
    while (host.now().isBefore(deadline)) {
        if (host.zuiFrameClock(.main).shown) |shown| if (shown.frame >= frame) return;
        host.zuiWait(.next_display_frame);
    }
    return error.FrameNotShown;
}

test "the frame clock reads the compositor's refresh and predicts the refresh after the poll, ready before any frame" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const refresh_ns = try skipWithoutCompositorTiming(host);
    try testing.expect(refresh_ns >= 2 * std.time.ns_per_ms and refresh_ns <= 100 * std.time.ns_per_ms);

    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);
    const polled_at = polled.builder.params.now;
    const predicted = polled.builder.params.predicted.?;
    try testing.expect(polled_at.isBefore(predicted));
    try testing.expect(predicted.nanoseconds - polled_at.nanoseconds <= refresh_ns);

    const clock = host.zuiFrameClock(.main);
    try testing.expect(clock.ready);
    try testing.expectEqual(@as(?zui.FrameShown, null), clock.shown);
    try testing.expectEqual(@as(?[2]u32, null), clock.unacknowledged_size);
}

test "a hidden window's frames are never shown and hold nothing" {
    var window: HiddenWindow = .{};
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    _ = try skipWithoutCompositorTiming(host);
    for (1..zui_host.windows.frame_clock.WindowFrameClock.capacity + 3) |frame| presentFrame(host, frame);
    try testing.expect(host.zuiFrameClock(.main).ready);
    try testing.expectEqual(@as(u32, 2), window.main().frame_clock.frames_untracked);
    host.zuiWait(.next_display_frame);
    try testing.expectEqual(@as(?zui.FrameShown, null), host.zuiFrameClock(.main).shown);
}

test "a shown window is not ready until the refresh that shows its last frame, and once it shows none for longer than an answer takes, ready only for input" {
    var window: HiddenWindow = .{};
    window.forced_window_shows_frames = true;
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const refresh_ns = try skipWithoutCompositorTiming(host);
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);

    presentFrame(host, 1);
    try awaitShown(host, 1);

    presentFrame(host, 2);
    const started = host.now();
    try awaitShown(host, 2);
    try testing.expect(host.now().nanoseconds - started.nanoseconds <= 2 * refresh_ns + 5 * std.time.ns_per_ms);
    try testing.expect(host.zuiFrameClock(.main).ready);

    host.forced_window_shows_frames = false;
    presentFrame(host, 3);
    try testing.expect(!host.zuiFrameClock(.main).ready);
    try testing.io.sleep(.fromNanoseconds(120 * std.time.ns_per_ms), .awake);
    try testing.expect(!host.zuiFrameClock(.main).ready);
    window.send(win32.WM_MOUSEMOVE, 0, win32.lparamFromPoint(4, 4));
    try testing.expect(host.zuiFrameClock(.main).ready);
    try testing.expectEqual(@as(u64, 2), host.zuiFrameClock(.main).shown.?.frame);

    host.forced_window_shows_frames = true;
    _ = polled.poll(host);
    try testing.expect(host.zuiFrameClock(.main).ready);
}

test "a wait for the next display frame ends by the next refresh, and a hidden window's held past its answer only for input" {
    var window: HiddenWindow = .{};
    window.forced_window_shows_frames = true;
    try window.open(1);
    defer window.close();
    const host = &window.window_host;
    const refresh_ns = try skipWithoutCompositorTiming(host);
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);
    for (0..8) |_| {
        const started = host.now();
        host.zuiWait(.next_display_frame);
        try testing.expect(host.now().nanoseconds - started.nanoseconds <= refresh_ns + 5 * std.time.ns_per_ms);
    }

    presentFrame(host, 1);
    try awaitShown(host, 1);
    host.forced_window_shows_frames = false;
    presentFrame(host, 2);
    try testing.io.sleep(.fromNanoseconds(120 * std.time.ns_per_ms), .awake);
    _ = polled.poll(host);
    const sender = try std.Thread.spawn(.{}, sendKeyAfter, .{ host.main_hwnd, 150 * std.time.ns_per_ms });
    defer sender.join();
    const started = host.now();
    host.zuiWait(.next_display_frame);
    const waited = host.now().nanoseconds - started.nanoseconds;
    try testing.expect(waited >= 100 * std.time.ns_per_ms and waited < 2 * std.time.ns_per_s);
}

fn sendKeyAfter(hwnd: win32.HWND, nanoseconds: u64) void {
    testing.io.sleep(.fromNanoseconds(nanoseconds), .awake) catch {};
    _ = win32.SendMessageW(hwnd, win32.WM_KEYDOWN, keys.virtualKeyFromKey(.k).?, 1);
}

test "a new size, a DPI change and a paint each append one redraw to the next record, however many come before it, and a move none" {
    var window: HiddenWindow = .{};
    try window.open(null);
    defer window.close();
    const host = &window.window_host;
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    _ = polled.poll(host);
    _ = polled.poll(host);
    try testing.expectEqual(@as(usize, 0), redrawsIn(&polled));

    const unchanged = win32.SWP_NOZORDER | win32.SWP_NOACTIVATE;
    _ = win32.SetWindowPos(host.main_hwnd, null, 0, 0, 400, 300, unchanged | win32.SWP_NOMOVE);
    _ = win32.SetWindowPos(host.main_hwnd, null, 0, 0, 420, 310, unchanged | win32.SWP_NOMOVE);
    window.send(win32.WM_PAINT, 0, 0);
    _ = polled.poll(host);
    try testing.expectEqual(@as(usize, 1), redrawsIn(&polled));

    _ = win32.SetWindowPos(host.main_hwnd, null, 30, 40, 0, 0, unchanged | win32.SWP_NOSIZE);
    _ = polled.poll(host);
    try testing.expectEqual(@as(usize, 0), redrawsIn(&polled));

    window.send(win32.WM_PAINT, 0, 0);
    _ = polled.poll(host);
    try testing.expectEqual(@as(usize, 1), redrawsIn(&polled));

    var client: win32.RECT = .{};
    _ = win32.GetClientRect(host.main_hwnd, &client);
    const dpi = win32.GetDpiForWindow(host.main_hwnd);
    var suggested: win32.RECT = .{ .right = client.right * 2, .bottom = client.bottom * 2 };
    _ = win32.AdjustWindowRectExForDpi(&suggested, win32.WS_OVERLAPPEDWINDOW, 0, 0, dpi);
    window.send(win32.WM_DPICHANGED, 2 * win32.USER_DEFAULT_SCREEN_DPI * 0x10001, @bitCast(@intFromPtr(&suggested)));
    _ = polled.poll(host);
    try testing.expectEqual(@as(usize, 1), redrawsIn(&polled));
}

extern "kernel32" fn GetEnvironmentVariableW(name: [*:0]const u16, buffer: [*]u16, size: u32) callconv(.winapi) u32;
extern "user32" fn GetDC(hwnd: ?win32.HWND) callconv(.winapi) ?win32.HDC;
extern "user32" fn ReleaseDC(hwnd: ?win32.HWND, hdc: win32.HDC) callconv(.winapi) c_int;

/// The compositor needs new content to show with each frame.
const PacedWindow = struct {
    window_host: *Host,

    pub fn host(self: *PacedWindow) *Host {
        return self.window_host;
    }

    pub fn present(self: *PacedWindow, _: zui.WindowId, frame: zui.PresentedFrame) void {
        const hwnd = self.window_host.main_hwnd;
        const hdc = GetDC(hwnd) orelse return;
        defer _ = ReleaseDC(hwnd, hdc);
        const brush = win32.GetStockObject(if (frame.frame % 2 == 0) win32.BLACK_BRUSH else 0) orelse return;
        var client: win32.RECT = .{};
        _ = win32.GetClientRect(hwnd, &client);
        _ = win32.FillRect(hdc, &client, brush);
    }
};

test "with ZUI_HOST_TEST_SHOWN_WINDOW set, the host passes the pacing checks" {
    var value: [1]u16 = undefined;
    if (GetEnvironmentVariableW(std.unicode.utf8ToUtf16LeStringLiteral("ZUI_HOST_TEST_SHOWN_WINDOW"), &value, value.len) == 0) return error.SkipZigTest;
    var window: HiddenWindow = .{};
    try window.openWith(1, .{ .title = "zui host suite: pacing", .size = .{ 320, 240 } });
    defer window.close();
    const host = &window.window_host;
    const refresh_ns = try skipWithoutCompositorTiming(host);
    var harness: PacedWindow = .{ .window_host = host };
    if (try zui_testing.findPacingViolation(Host, &harness, .{ .io = testing.io })) |violation| {
        std.debug.print("{s}\n", .{violation.description()});
        return violation.kind;
    }

    const frames = 240;
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    const started = host.now();
    for (0..frames) |index| {
        _ = polled.poll(host);
        const drawn: zui.PresentedFrame = .{ .frame = 1000 + index, .pixel_size = .{ 320, 240 } };
        host.zuiPresenting(.main, drawn);
        harness.present(.main, drawn);
        host.zuiWait(.next_display_frame);
    }
    const seconds = host.now().secondsSince(started);
    std.debug.print("refresh {d:.3} Hz; {d} frames paced by .next_display_frame in {d:.3} s, {d:.2} frames a second; last shown {d}\n", .{
        @as(f64, std.time.ns_per_s) / @as(f64, @floatFromInt(refresh_ns)),
        frames,
        seconds,
        @as(f32, frames) / seconds,
        host.zuiFrameClock(.main).shown.?.frame,
    });
}
