const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const host = @import("host.zig");
const browser_input = @import("browser_input.zig");

/// The browser's host, for the dedicated worker that runs the application.
/// Its `zuiRun` never returns: it yields to the worker's event loop.
pub const Host = host.HostOn(BrowserPlatform);

pub const ScheduleKind = enum(u32) { animation_frame = 0, timer = 1, input = 2, ended = 3 };

pub const BrowserPlatform = struct {
    pub extern "zui_web_host" fn zuiWebHostNow() f64;
    extern "zui_web_host" fn zuiWebHostSchedule(kind: u32, at_milliseconds: f64) void;
    extern "zui_web_host" fn zuiWebHostWake() void;
    extern "zui_web_host" fn zuiWebHostShowCursor(name: [*]const u8, length: usize) void;
    extern "zui_web_host" fn zuiWebHostYield() noreturn;
    extern "zui_web_host" fn zuiWebHostShowTextInput(json: [*]const u8, length: usize) void;
    extern "zui_web_host" fn zuiWebHostWriteClipboard(text: [*]const u8, length: usize) void;
    extern "zui_web_host" fn zuiWebHostReadClipboard(id: u32) void;
    extern "zui_web_host" fn zuiWebHostReadTimeZone(id: u32, name: [*]const u8, length: usize) void;
    extern "zui_web_host" fn zuiWebHostOpenUrl(url: [*]const u8, length: usize) void;
    extern "zui_web_host" fn zuiWebHostWatchAnimationFrame() void;

    pub fn now(_: *BrowserPlatform) zui.Instant {
        return browser_input.instant(zuiWebHostNow());
    }

    pub fn schedule(_: *BrowserPlatform, next: host.Schedule) void {
        switch (next) {
            .animation_frame => zuiWebHostSchedule(@intFromEnum(ScheduleKind.animation_frame), 0),
            .timer => |instant| zuiWebHostSchedule(@intFromEnum(ScheduleKind.timer), @as(f64, @floatFromInt(instant.nanoseconds)) / std.time.ns_per_ms),
            .input => zuiWebHostSchedule(@intFromEnum(ScheduleKind.input), 0),
            .ended => zuiWebHostSchedule(@intFromEnum(ScheduleKind.ended), 0),
        }
    }

    /// A task's worker may call this. The worker that takes the turns calls
    /// `zuiWebHostAnswerWake` once the code it is running returns.
    pub fn wake(_: *BrowserPlatform) void {
        zuiWebHostWake();
    }

    pub fn showCursor(_: *BrowserPlatform, cursor: zui.Cursor) void {
        const name = browser_input.cursorName(cursor);
        zuiWebHostShowCursor(name.ptr, name.len);
    }

    pub fn showTextInput(_: *BrowserPlatform, session_json: ?[]const u8) void {
        const json = session_json orelse "";
        zuiWebHostShowTextInput(json.ptr, json.len);
    }

    pub fn writeClipboard(_: *BrowserPlatform, text: []const u8) void {
        zuiWebHostWriteClipboard(text.ptr, text.len);
    }

    pub fn readClipboard(_: *BrowserPlatform, id: u32) void {
        zuiWebHostReadClipboard(id);
    }

    pub fn readTimeZone(_: *BrowserPlatform, id: u32, name: []const u8) void {
        zuiWebHostReadTimeZone(id, name.ptr, name.len);
    }

    pub fn openUrl(_: *BrowserPlatform, url: []const u8) void {
        zuiWebHostOpenUrl(url.ptr, url.len);
    }

    pub fn watchAnimationFrame(_: *BrowserPlatform) void {
        zuiWebHostWatchAnimationFrame();
    }

    /// The yield throws through WebAssembly, which runs no epilogue, so the
    /// abandoned stack stays reserved.
    pub fn run(_: *BrowserPlatform, host_turns: host.Turns) noreturn {
        running_turns = host_turns;
        zuiWebHostYield();
    }
};

var running_turns: ?host.Turns = null;
var last_error: ?anyerror = null;
const key_name_bytes_most = 64;
var key_names: [2 * key_name_bytes_most]u8 = undefined;
var typed_text: [Host.inbox_text_capacity]u8 = undefined;
var dropped_data: [Host.dropped_data_capacity - browser_input.DroppedData.item_framing_bytes]u8 = undefined;
var clipboard_text: [Host.clipboard_text_capacity]u8 = undefined;
var time_zone: [zui.longest_time_zone_name + Host.time_zone_capacity]u8 = undefined;
const setting_word_bytes_most = 64;
var setting_words: [2 * setting_word_bytes_most]u8 = undefined;

pub fn fail(err: anyerror) void {
    last_error = err;
}

fn running() ?*Host {
    const turns = running_turns orelse return null;
    return @ptrCast(@alignCast(turns.host));
}

comptime {
    if (builtin.cpu.arch.isWasm()) _ = &exports;
}

const exports = struct {
    export fn zuiWebHostTurn() bool {
        const turns = running_turns orelse return true;
        turns.take() catch |err| {
            fail(err);
            return false;
        };
        return true;
    }

    export fn zuiWebHostAnimationFrame(at_milliseconds: f64) bool {
        const web_host = running() orelse return false;
        return web_host.animationFrame(at_milliseconds);
    }

    export fn zuiWebHostAnswerWake() void {
        if (running()) |web_host| web_host.answerWake();
    }

    export fn zuiWebHostAttachCanvas(canvas: u32, css_width: f32, css_height: f32, device_pixel_ratio: f32) void {
        if (running()) |web_host| web_host.attachCanvas(canvas, .{ css_width, css_height }, device_pixel_ratio);
    }

    export fn zuiWebHostResize(css_width: f32, css_height: f32, device_pixel_ratio: f32) void {
        if (running()) |web_host| web_host.resize(.{ css_width, css_height }, device_pixel_ratio);
    }

    export fn zuiWebHostLoseContext() void {
        if (running()) |web_host| web_host.loseContext();
    }

    export fn zuiWebHostRestoreContext() void {
        if (running()) |web_host| web_host.restoreContext();
    }

    export fn zuiWebErrorName() [*:0]const u8 {
        return if (last_error) |err| @errorName(err) else "";
    }

    export fn zuiWebPointerDown(browser_pointer_id: u32, browser_kind: u32, browser_button: u32, x: f32, y: f32, browser_buttons: u32, modifier_bits: u32, pressure: f32, tilt_x: f32, tilt_y: f32, twist: f32, contact_width: f32, contact_height: f32, at_milliseconds: f64) void {
        if (running()) |web_host| web_host.pointerDown(pointer(browser_pointer_id, browser_kind, x, y, browser_buttons, modifier_bits, pressure, tilt_x, tilt_y, twist, contact_width, contact_height, at_milliseconds), browser_button);
    }

    export fn zuiWebPointerUp(browser_pointer_id: u32, browser_kind: u32, browser_button: u32, x: f32, y: f32, browser_buttons: u32, modifier_bits: u32, pressure: f32, tilt_x: f32, tilt_y: f32, twist: f32, contact_width: f32, contact_height: f32, at_milliseconds: f64) void {
        if (running()) |web_host| web_host.pointerUp(pointer(browser_pointer_id, browser_kind, x, y, browser_buttons, modifier_bits, pressure, tilt_x, tilt_y, twist, contact_width, contact_height, at_milliseconds), browser_button);
    }

    export fn zuiWebPointerMove(browser_pointer_id: u32, browser_kind: u32, x: f32, y: f32, browser_buttons: u32, modifier_bits: u32, pressure: f32, tilt_x: f32, tilt_y: f32, twist: f32, contact_width: f32, contact_height: f32, at_milliseconds: f64) void {
        if (running()) |web_host| web_host.pointerMove(pointer(browser_pointer_id, browser_kind, x, y, browser_buttons, modifier_bits, pressure, tilt_x, tilt_y, twist, contact_width, contact_height, at_milliseconds));
    }

    export fn zuiWebPointerCancel(browser_pointer_id: u32, browser_kind: u32) void {
        if (running()) |web_host| web_host.pointerCancel(browser_pointer_id, browser_kind);
    }

    export fn zuiWebPointerLeave(browser_pointer_id: u32, browser_kind: u32) void {
        if (running()) |web_host| web_host.pointerLeave(browser_pointer_id, browser_kind);
    }

    export fn zuiWebWheel(x: f32, y: f32, delta_x: f32, delta_y: f32, browser_delta_mode: u32, modifier_bits: u32, at_milliseconds: f64) void {
        if (running()) |web_host| web_host.wheel(.{ x, y }, .{ delta_x, delta_y }, browser_delta_mode, modifier_bits, at_milliseconds);
    }

    /// `key`, then `code` at `zuiWebKeyNameBytesMost`.
    export fn zuiWebKeyNames() usize {
        return @intFromPtr(&key_names);
    }

    export fn zuiWebKeyNameBytesMost() usize {
        return key_name_bytes_most;
    }

    export fn zuiWebKey(down: bool, key_bytes: usize, code_bytes: usize, modifier_bits: u32, repeat: bool, at_milliseconds: f64) void {
        const key = key_names[0..@min(key_bytes, key_name_bytes_most)];
        const code = key_names[key_name_bytes_most..][0..@min(code_bytes, key_name_bytes_most)];
        if (running()) |web_host| web_host.key(down, key, code, modifier_bits, repeat, at_milliseconds);
    }

    export fn zuiWebTypedText() usize {
        return @intFromPtr(&typed_text);
    }

    export fn zuiWebTypedTextBytesMost() usize {
        return typed_text.len;
    }

    export fn zuiWebTyped(count: usize) void {
        if (running()) |web_host| web_host.typed(typed_text[0..@min(count, typed_text.len)]);
    }

    export fn zuiWebCompose(field: u64, typed_text_bytes: usize, caret: u32, replaces: bool, replace_start: u32, replace_end: u32, at_milliseconds: f64) void {
        const replace: ?[2]u32 = if (replaces) .{ replace_start, replace_end } else null;
        if (running()) |web_host| web_host.compose(field, typed_text[0..@min(typed_text_bytes, typed_text.len)], caret, replace, at_milliseconds);
    }

    export fn zuiWebEditText(field: u64, revision: u32, typed_text_bytes: usize, replace_start: u32, replace_end: u32, selection_anchor: u32, selection_active: u32, at_milliseconds: f64) void {
        if (running()) |web_host| web_host.editText(.{ .field = field, .revision = revision, .replace = .{ replace_start, replace_end }, .selection = .{ selection_anchor, selection_active }, .at_milliseconds = at_milliseconds }, typed_text[0..@min(typed_text_bytes, typed_text.len)]);
    }

    export fn zuiWebDragOver(browser_phase: u32, kind_bits: u32, x: f32, y: f32, modifier_bits: u32, at_milliseconds: f64) void {
        if (running()) |web_host| web_host.dragOver(browser_phase, kind_bits, .{ x, y }, modifier_bits, at_milliseconds);
    }

    export fn zuiWebDroppedData() usize {
        return @intFromPtr(&dropped_data);
    }

    export fn zuiWebDroppedDataBytesMost() usize {
        return dropped_data.len;
    }

    export fn zuiWebDropData(is_uri_list: bool, dropped_data_kept_bytes: usize, whole_bytes: usize, x: f32, y: f32, at_milliseconds: f64) void {
        const data: host.DroppedData = .{ .format = if (is_uri_list) .uri_list else .text, .utf8 = dropped_data[0..@min(dropped_data_kept_bytes, dropped_data.len)], .whole_bytes = whole_bytes };
        if (running()) |web_host| web_host.dropData(data, .{ x, y }, at_milliseconds);
    }

    /// The name, then the value at `zuiWebSettingWordBytesMost`.
    export fn zuiWebSettingWords() usize {
        return @intFromPtr(&setting_words);
    }

    export fn zuiWebSettingWordBytesMost() usize {
        return setting_word_bytes_most;
    }

    export fn zuiWebSetting(name_bytes: usize, value_bytes: usize) void {
        const name = setting_words[0..@min(name_bytes, setting_word_bytes_most)];
        const value = setting_words[setting_word_bytes_most..][0..@min(value_bytes, setting_word_bytes_most)];
        if (running()) |web_host| web_host.changeSetting(name, value);
    }

    export fn zuiWebClipboardTextBuffer() usize {
        return @intFromPtr(&clipboard_text);
    }

    export fn zuiWebClipboardTextBytesMost() usize {
        return clipboard_text.len;
    }

    export fn zuiWebClipboardText(id: u32, kept_bytes: usize, whole_bytes: usize) void {
        const kept = clipboard_text[0..@min(kept_bytes, clipboard_text.len)];
        if (running()) |web_host| web_host.answerClipboardRead(id, kept, whole_bytes);
    }

    /// The page hard-codes the numbers of `zui.ServiceFailure`.
    export fn zuiWebClipboardFailed(id: u32, failure: u32) void {
        const why = std.enums.fromInt(zui.ServiceFailure, failure) orelse .unavailable;
        if (running()) |web_host| web_host.failClipboardRead(id, why);
    }

    /// The name, then the file at `zuiWebTimeZoneNameBytesMost`.
    export fn zuiWebTimeZoneBuffer() usize {
        return @intFromPtr(&time_zone);
    }

    export fn zuiWebTimeZoneNameBytesMost() usize {
        return zui.longest_time_zone_name;
    }

    export fn zuiWebTimeZoneFileBytesMost() usize {
        return Host.time_zone_capacity;
    }

    export fn zuiWebTimeZone(id: u32, name_bytes: usize, file_bytes: usize) void {
        const name = time_zone[0..@min(name_bytes, zui.longest_time_zone_name)];
        const tzif = time_zone[zui.longest_time_zone_name..][0..@min(file_bytes, Host.time_zone_capacity)];
        if (running()) |web_host| web_host.answerTimeZone(id, name, tzif);
    }

    /// The page hard-codes the numbers of `zui.ServiceFailure`.
    export fn zuiWebTimeZoneFailed(id: u32, failure: u32) void {
        const why = std.enums.fromInt(zui.ServiceFailure, failure) orelse .unavailable;
        if (running()) |web_host| web_host.failTimeZone(id, why);
    }

    export fn zuiWebPageShown(shown: bool) void {
        if (running()) |web_host| web_host.showPage(shown);
    }

    fn pointer(browser_pointer_id: u32, browser_kind: u32, x: f32, y: f32, browser_buttons: u32, modifier_bits: u32, pressure: f32, tilt_x: f32, tilt_y: f32, twist: f32, contact_width: f32, contact_height: f32, at_milliseconds: f64) host.BrowserPointer {
        return .{ .id = browser_pointer_id, .kind = browser_kind, .position = .{ x, y }, .buttons = browser_buttons, .modifier_bits = modifier_bits, .pressure = pressure, .tilt_degrees = .{ tilt_x, tilt_y }, .twist_degrees = twist, .contact_css_pixels = .{ contact_width, contact_height }, .at_milliseconds = at_milliseconds };
    }
};

comptime {
    zui.checkHost(Host);
}
