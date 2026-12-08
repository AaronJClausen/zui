const std = @import("std");
const zui = @import("zui");

pub const BrowserPointerKind = enum(u32) { mouse = 0, touch = 1, pen = 2, eraser = 3 };

/// A `PointerEvent`. `kind` is 0 for a mouse, 1 for touch, 2 for a pen and 3
/// for a pen's eraser. `position` is in CSS pixels from the canvas's top-left.
pub const BrowserPointer = struct {
    id: u32,
    kind: u32,
    position: [2]f32,
    /// `MouseEvent.buttons`.
    buttons: u32 = 0,
    modifier_bits: u32 = 0,
    pressure: f32 = 1,
    tilt_degrees: [2]f32 = .{ 0, 0 },
    twist_degrees: f32 = 0,
    contact_css_pixels: [2]f32 = .{ 0, 0 },
    at_milliseconds: f64,
};

pub fn pointer(browser_pointer: BrowserPointer) zui.Pointer {
    const kind = pointerKind(browser_pointer.kind);
    return .{
        .id = pointerId(kind, browser_pointer.id),
        .kind = kind,
        .position = browser_pointer.position,
        .at = instant(browser_pointer.at_milliseconds),
        .buttons = buttons(browser_pointer.buttons),
        .modifiers = modifiers(browser_pointer.modifier_bits),
        .pressure = if (kind == .mouse) 1 else browser_pointer.pressure,
        .tilt = .{ std.math.degreesToRadians(browser_pointer.tilt_degrees[0]), std.math.degreesToRadians(browser_pointer.tilt_degrees[1]) },
        .twist = std.math.degreesToRadians(browser_pointer.twist_degrees),
        // A browser gives a mouse a contact of one pixel.
        .contact = if (kind == .touch) browser_pointer.contact_css_pixels else .{ 0, 0 },
    };
}

/// Moves touch and pen ids past `.mouse`, which the browser's own ids may equal.
pub fn pointerId(kind: zui.PointerKind, browser_pointer_id: u32) zui.PointerId {
    return if (kind == .mouse) .mouse else @enumFromInt(browser_pointer_id +| 1);
}

pub fn pointerKind(browser_kind: u32) zui.PointerKind {
    return switch (std.enums.fromInt(BrowserPointerKind, browser_kind) orelse .mouse) {
        .mouse => .mouse,
        .touch => .touch,
        .pen => .pen,
        .eraser => .eraser,
    };
}

/// An eraser presses with a button of its own, 5.
pub fn button(browser_button: u32) ?zui.Button {
    return switch (browser_button) {
        0, 5 => .primary,
        1 => .middle,
        2 => .secondary,
        3 => .back,
        4 => .forward,
        else => null,
    };
}

pub fn buttons(browser_buttons: u32) zui.Buttons {
    const eraser = 0b10_0000;
    const primary_to_forward: zui.Buttons = .{ .mask = browser_buttons & 0b1_1111 };
    return if (browser_buttons & eraser != 0) primary_to_forward.with(.primary) else primary_to_forward;
}

pub fn instant(milliseconds: f64) zui.Instant {
    return .fromNanoseconds(std.math.lossyCast(u64, milliseconds * std.time.ns_per_ms));
}

pub const WheelDeltaMode = enum(u32) { pixel = 0, line = 1, page = 2 };

pub fn wheel(css_position: [2]f32, delta: [2]f32, browser_delta_mode: u32, modifier_bits: u32, at_milliseconds: f64) zui.Wheel {
    return .{
        .position = css_position,
        .delta = delta,
        .unit = switch (std.enums.fromInt(WheelDeltaMode, browser_delta_mode) orelse .pixel) {
            .pixel => .units,
            .line => .lines,
            .page => .pages,
        },
        .modifiers = modifiers(modifier_bits),
        .at = instant(at_milliseconds),
    };
}

/// `browser_phase` and `kind_bits` are the values of `zui.DragOver.Phase` and,
/// each a bit, of `zui.DataKind`.
pub fn dragOver(browser_phase: u32, kind_bits: u32, css_position: [2]f32, modifier_bits: u32, at_milliseconds: f64) ?zui.DragOver {
    var kinds: zui.DataKinds = .initEmpty();
    for (std.enums.values(zui.DataKind)) |kind| {
        if (kind_bits >> @intCast(@intFromEnum(kind)) & 1 != 0) kinds.insert(kind);
    }
    return .{
        .phase = std.enums.fromInt(zui.DragOver.Phase, browser_phase) orelse return null,
        .position = css_position,
        .kinds = kinds,
        .modifiers = modifiers(modifier_bits),
        .at = instant(at_milliseconds),
    };
}

/// What a drop's `text/uri-list` or `text/plain` holds. `utf8` is what was
/// kept of its `whole_bytes`.
pub const DroppedData = struct {
    format: Format,
    utf8: []const u8,
    whole_bytes: usize,

    pub const Format = enum(u32) { text, uri_list };
    pub const bytes_most = 4096;

    pub const Written = struct {
        items: []const u8,
        left_out_bytes: usize,

        fn append(self: *Written, buffer: []u8, kind: zui.DataKind, bytes: []const u8) void {
            if (bytes.len == 0) return;
            const start = self.items.len;
            const kind_and_end_len = 2;
            if (bytes.len + kind_and_end_len > buffer.len - start) {
                self.left_out_bytes += bytes.len;
                return;
            }
            buffer[start] = @intFromEnum(kind);
            @memcpy(buffer[start + 1 ..][0..bytes.len], bytes);
            buffer[start + 1 + bytes.len] = 0;
            self.items = buffer[0 .. start + bytes.len + kind_and_end_len];
        }
    };

    /// `"https://ziglang.org/" -> "\x03https://ziglang.org/\x00"`
    pub fn writeItems(self: DroppedData, buffer: []u8) Written {
        var written: Written = .{ .items = buffer[0..0], .left_out_bytes = self.whole_bytes -| self.utf8.len };
        switch (self.format) {
            .text => written.append(buffer, .text, std.mem.sliceTo(self.utf8, 0)),
            .uri_list => {
                const is_cut_short = written.left_out_bytes > 0;
                var lines = std.mem.splitScalar(u8, self.utf8, '\n');
                while (lines.next()) |line| {
                    if (is_cut_short and lines.peek() == null) {
                        written.left_out_bytes += line.len;
                        break;
                    }
                    const uri = std.mem.trim(u8, line, " \t\r");
                    if (uri.len == 0 or uri[0] == '#' or std.mem.indexOfScalar(u8, uri, 0) != null) continue;
                    written.append(buffer, .uri, uri);
                }
            },
        }
        return written;
    }
};

/// Converts the positions and distances of the events a page sends, its
/// pointers, wheel, drags and drops, from CSS pixels.
pub fn inLayoutUnits(in_css_pixels: zui.Event, css_pixels_per_unit: f32) zui.Event {
    var converted = in_css_pixels;
    switch (converted) {
        .pointer_down, .pointer_up => |*press| dividePointerByZoom(&press.pointer, css_pixels_per_unit),
        .pointer_move => |*move| dividePointerByZoom(&move.pointer, css_pixels_per_unit),
        .wheel => |*scroll| {
            divideByZoom(&scroll.position, css_pixels_per_unit);
            if (scroll.unit == .units) divideByZoom(&scroll.delta, css_pixels_per_unit);
        },
        .drag_over => |*drag| divideByZoom(&drag.position, css_pixels_per_unit),
        .data_dropped => |*drop| divideByZoom(&drop.position, css_pixels_per_unit),
        else => {},
    }
    return converted;
}

fn dividePointerByZoom(in_css_pixels: *zui.Pointer, css_pixels_per_unit: f32) void {
    divideByZoom(&in_css_pixels.position, css_pixels_per_unit);
    divideByZoom(&in_css_pixels.contact, css_pixels_per_unit);
}

fn divideByZoom(css_pixels: *[2]f32, css_pixels_per_unit: f32) void {
    css_pixels.* = .{ css_pixels[0] / css_pixels_per_unit, css_pixels[1] / css_pixels_per_unit };
}

/// From the lowest bit: Shift, Control, Alt, Meta, AltGraph, CapsLock and
/// NumLock, as in `zui.Modifiers`. Control and Alt together with AltGraph are
/// the AltGr key alone, as a Windows layout has it.
pub fn modifiers(modifier_bits: u32) zui.Modifiers {
    var held: zui.Modifiers = @bitCast(@as(u8, @as(u7, @truncate(modifier_bits))));
    if (held.alt_graph and held.control and held.alt) {
        held.control = false;
        held.alt = false;
    }
    return held;
}

pub fn keyEvent(key: []const u8, code: []const u8, modifier_bits: u32, repeat: bool, at_milliseconds: f64) zui.KeyEvent {
    return .{
        .key = logicalKey(key, code),
        .physical = physicalKey(code),
        .modifiers = modifiers(modifier_bits),
        .repeat = repeat,
        .scancode = scancode(code),
        .at = instant(at_milliseconds),
    };
}

/// Falls back to `code`, so Shift or another layout leaves a digit or a mark
/// on its own key: `("!", "Digit1") -> .digit_1`.
pub fn logicalKey(key: []const u8, code: []const u8) zui.Key {
    if (named_keys.get(key)) |named| return if (named == .enter and std.mem.eql(u8, code, "NumpadEnter")) .numpad_enter else named;
    if (key.len == 1 and std.ascii.isAlphabetic(key[0])) {
        return @enumFromInt(@intFromEnum(zui.Key.a) + (std.ascii.toLower(key[0]) - 'a'));
    }
    return keys_by_code.get(code) orelse .unidentified;
}

pub fn physicalKey(code: []const u8) zui.PhysicalKey {
    return physical_keys_by_code.get(code) orelse .unidentified;
}

const physical_keys_by_code: std.StaticStringMap(zui.PhysicalKey) = by_code: {
    @setEvalBranchQuota(100_000);
    const names = std.meta.fieldNames(zui.PhysicalKey);
    var pairs: [names.len]struct { []const u8, zui.PhysicalKey } = undefined;
    for (&pairs, names) |*pair, name| pair.* = .{ pascalCase(name), @field(zui.PhysicalKey, name) };
    break :by_code .initComptime(pairs);
};

/// `"audio_volume_up" -> "AudioVolumeUp"`
fn pascalCase(comptime snake_case: []const u8) []const u8 {
    comptime {
        var pascal: []const u8 = "";
        var words = std.mem.splitScalar(u8, snake_case, '_');
        while (words.next()) |word| pascal = pascal ++ .{std.ascii.toUpper(word[0])} ++ word[1..];
        return pascal;
    }
}

pub fn scancode(code: []const u8) u32 {
    return if (code.len == 0) 0 else std.hash.Crc32.hash(code);
}

const named_keys: std.StaticStringMap(zui.Key) = .initComptime(.{
    .{ "Tab", .tab },
    .{ "Enter", .enter },
    .{ "Escape", .escape },
    .{ " ", .space },
    .{ "Backspace", .backspace },
    .{ "Delete", .delete },
    .{ "Insert", .insert },
    .{ "ArrowLeft", .left },
    .{ "ArrowRight", .right },
    .{ "ArrowUp", .up },
    .{ "ArrowDown", .down },
    .{ "Home", .home },
    .{ "End", .end },
    .{ "PageUp", .page_up },
    .{ "PageDown", .page_down },
    .{ "ContextMenu", .menu },
    .{ "Shift", .shift },
    .{ "Control", .control },
    .{ "Alt", .alt },
    .{ "Meta", .super },
    .{ "OS", .super },
    .{ "CapsLock", .caps_lock },
    .{ "F1", .f1 },
    .{ "F2", .f2 },
    .{ "F3", .f3 },
    .{ "F4", .f4 },
    .{ "F5", .f5 },
    .{ "F6", .f6 },
    .{ "F7", .f7 },
    .{ "F8", .f8 },
    .{ "F9", .f9 },
    .{ "F10", .f10 },
    .{ "F11", .f11 },
    .{ "F12", .f12 },
    .{ "F13", .f13 },
    .{ "F14", .f14 },
    .{ "F15", .f15 },
    .{ "F16", .f16 },
    .{ "F17", .f17 },
    .{ "F18", .f18 },
    .{ "F19", .f19 },
    .{ "F20", .f20 },
    .{ "F21", .f21 },
    .{ "F22", .f22 },
    .{ "F23", .f23 },
    .{ "F24", .f24 },
    .{ "NumLock", .num_lock },
    .{ "ScrollLock", .scroll_lock },
    .{ "PrintScreen", .print_screen },
    .{ "Pause", .pause },
    .{ "MediaPlayPause", .media_play_pause },
    .{ "MediaStop", .media_stop },
    .{ "MediaTrackNext", .media_next_track },
    .{ "MediaTrackPrevious", .media_previous_track },
    .{ "AudioVolumeUp", .volume_up },
    .{ "AudioVolumeDown", .volume_down },
    .{ "AudioVolumeMute", .volume_mute },
    .{ "BrowserBack", .browser_back },
    .{ "BrowserForward", .browser_forward },
});

const keys_by_code: std.StaticStringMap(zui.Key) = .initComptime(.{
    .{ "Digit0", .digit_0 },
    .{ "Digit1", .digit_1 },
    .{ "Digit2", .digit_2 },
    .{ "Digit3", .digit_3 },
    .{ "Digit4", .digit_4 },
    .{ "Digit5", .digit_5 },
    .{ "Digit6", .digit_6 },
    .{ "Digit7", .digit_7 },
    .{ "Digit8", .digit_8 },
    .{ "Digit9", .digit_9 },
    .{ "Numpad0", .numpad_0 },
    .{ "Numpad1", .numpad_1 },
    .{ "Numpad2", .numpad_2 },
    .{ "Numpad3", .numpad_3 },
    .{ "Numpad4", .numpad_4 },
    .{ "Numpad5", .numpad_5 },
    .{ "Numpad6", .numpad_6 },
    .{ "Numpad7", .numpad_7 },
    .{ "Numpad8", .numpad_8 },
    .{ "Numpad9", .numpad_9 },
    .{ "NumpadAdd", .numpad_add },
    .{ "NumpadSubtract", .numpad_subtract },
    .{ "NumpadMultiply", .numpad_multiply },
    .{ "NumpadDivide", .numpad_divide },
    .{ "NumpadDecimal", .numpad_decimal },
    .{ "NumpadEqual", .numpad_equals },
    .{ "Minus", .minus },
    .{ "Equal", .equals },
    .{ "BracketLeft", .left_bracket },
    .{ "BracketRight", .right_bracket },
    .{ "Backslash", .backslash },
    .{ "Semicolon", .semicolon },
    .{ "Quote", .apostrophe },
    .{ "Backquote", .grave },
    .{ "Comma", .comma },
    .{ "Period", .period },
    .{ "Slash", .slash },
});

pub fn cursorName(cursor: zui.Cursor) [:0]const u8 {
    return switch (cursor) {
        .default => "default",
        .pointer => "pointer",
        .text => "text",
        .crosshair => "crosshair",
        .move => "move",
        .grab => "grab",
        .grabbing => "grabbing",
        .not_allowed => "not-allowed",
        .wait => "wait",
        .progress => "progress",
        .help => "help",
        .resize_horizontal => "ew-resize",
        .resize_vertical => "ns-resize",
        .resize_nwse => "nwse-resize",
        .resize_nesw => "nesw-resize",
    };
}
