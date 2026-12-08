const std = @import("std");
const Instant = @import("record.zig").Instant;
const ActionEvent = @import("semantics.zig").ActionEvent;
const Color = @import("style.zig").Color;
const Rect = @import("style.zig").Rect;
const Id = @import("id.zig").Id;

/// Identifies one contact across its events: the mouse, one finger, one pen.
pub const PointerId = enum(u32) {
    mouse = 0,
    _,
};

/// `eraser` is a pen's other end.
pub const PointerKind = enum { mouse, touch, pen, eraser };

/// What made a press: a key, or a pointer of one kind.
pub const PressDevice = enum {
    keyboard,
    mouse,
    touch,
    pen,
    eraser,

    pub fn ofPointer(kind: PointerKind) PressDevice {
        return switch (kind) {
            inline else => |pointer_kind| @field(PressDevice, @tagName(pointer_kind)),
        };
    }
};

pub const Pointer = struct {
    id: PointerId,
    kind: PointerKind,
    /// Layout units, from the surface's top-left.
    position: [2]f32,
    /// When the host received it, not when zui applied it.
    at: Instant,
    /// Every button held once this event has applied.
    buttons: Buttons = .{},
    /// As held at this event.
    modifiers: Modifiers = .{},
    /// 0 to 1; 1 for devices without pressure.
    pressure: f32 = 1,
    /// A pen's tilt from vertical, in radians, on x and y.
    tilt: [2]f32 = .{ 0, 0 },
    /// A pen's rotation about its own axis, in radians, clockwise.
    twist: f32 = 0,
    /// A touch's width and height, in layout units; 0 where unknown.
    contact: [2]f32 = .{ 0, 0 },
};

/// A pen's barrel button is `secondary`. Past `forward`, buttons are
/// numbered as the platform numbers them.
pub const Button = enum(u5) { primary, secondary, middle, back, forward, _ };

/// A set of buttons, each the bit of its `Button`'s value:
///
/// ```zig
/// const held: zui.Buttons = .of(&.{ .primary, .secondary });
/// if (pointer.buttons.contains(.secondary)) showMenu();
/// ```
pub const Buttons = packed struct(u32) {
    mask: u32 = 0,

    pub fn of(buttons: []const Button) Buttons {
        var set: Buttons = .{};
        for (buttons) |button| set = set.with(button);
        return set;
    }

    pub fn contains(self: Buttons, button: Button) bool {
        return self.mask & bitOf(button) != 0;
    }

    pub fn with(self: Buttons, button: Button) Buttons {
        return .{ .mask = self.mask | bitOf(button) };
    }

    pub fn without(self: Buttons, button: Button) Buttons {
        return .{ .mask = self.mask & ~bitOf(button) };
    }

    pub fn isEmpty(self: Buttons) bool {
        return self.mask == 0;
    }

    fn bitOf(button: Button) u32 {
        return @as(u32, 1) << @intFromEnum(button);
    }
};

pub const PointerButton = struct {
    pointer: Pointer,
    button: Button = .primary,
};

pub const PointerMove = struct {
    pointer: Pointer,
    relative: ?RelativeMotion = null,
};

/// The device's own motion since the last move, which keeps coming at a
/// screen's edge and while the pointer is locked.
pub const RelativeMotion = struct {
    /// Layout units.
    delta: [2]f32,
    /// The system's pointer acceleration is in `delta`.
    accelerated: bool,
};

/// Whose input an event is: the record builder sets it, and only forward,
/// from the host to the application to an agent.
pub const EventOrigin = enum(u2) { host, application, agent };

pub const EventOrigins = std.EnumSet(EventOrigin);

/// A click of any button, which `ui.click(id)` reports:
///
/// ```zig
/// if (ui.click(row)) |click| {
///     if (click.modifiers.shift) selectRange(anchor, index) else if (click.modifiers.control) toggle(index) else selectOnly(index);
/// }
/// ```
pub const Click = struct {
    button: Button = .primary,
    /// 1 for a single click, 2 for a second within the environment's
    /// double-click interval and distance, 3 for a third, and so on.
    count: u8 = 1,
    /// Held at the press, or at the key that clicked.
    modifiers: Modifiers = .{},
    /// What pressed it; a key or an assistive technology's `invoke`
    /// clicks as the mouse.
    kind: PointerKind = .mouse,
    origin: EventOrigin = .host,
};

/// A transformation the user applied to an element, summed over a frame.
pub const Manipulation = struct {
    /// Layout units.
    translation: [2]f32 = .{ 0, 0 },
    /// 1 leaves the size unchanged.
    scale: f32 = 1,
    /// Radians, clockwise.
    rotation: f32 = 0,
    /// The point the scale and rotation are about, after the translation:
    /// where the pointers' centroid ended, in layout units.
    pivot: [2]f32 = .{ 0, 0 },
};

/// A drag-and-drop in progress, as `dragging` reports it. The source stays
/// where it is laid out; the application draws what follows the pointer:
///
/// ```zig
/// if (ui.dragging(card)) |drag| {
///     ui.open(.{ .floating = .{ .attach_to = .{ .element = card }, .offset = drag.translation, .capture = false } });
///     drawCard(ui, app.cards[index]);
///     ui.close();
/// }
/// ```
pub const Drag = struct {
    pointer: PointerId,
    /// Layout units, from the surface's top-left.
    position: [2]f32,
    /// From where the pointer pressed to where it is now.
    translation: [2]f32,
};

/// Which way the arrow keys or a D-pad moved, on screen.
pub const NavigationDirection = enum { left, right, up, down };

/// The events of the pointers one recognizer holds this frame, in order:
///
/// ```zig
/// var events = ui.pointerEvents(id);
/// while (events.next()) |event| switch (event) { ... };
/// ```
pub const PointerEvents = struct {
    events: []const Event,
    recognizers: []const u64,
    recognizer: u64,
    next_index: usize = 0,

    pub fn next(self: *PointerEvents) ?Event {
        while (self.next_index < self.events.len) {
            const index = self.next_index;
            self.next_index += 1;
            if (self.recognizers[index] == self.recognizer) return self.events[index];
        }
        return null;
    }
};

pub const Wheel = struct {
    /// Where the pointer was, in layout units.
    position: [2]f32,
    /// In `unit`s: positive moves the view down and to the right, toward
    /// the end of the content but the start of a mirrored row.
    delta: [2]f32,
    unit: WheelUnit = .units,
    /// A touchpad's, where the platform reports it; a wheel that reports
    /// phases sends its own momentum, so the core adds none.
    phase: WheelPhase = .none,
    device: WheelDevice = .unknown,
    modifiers: Modifiers = .{},
    at: Instant,

    /// The height of a line, in layout units, while the system reports no UI
    /// font: three lines a notch scroll 40.
    pub const line_units: f32 = 40.0 / 3.0;
    /// How much a step, three lines or a page zooms with Control held.
    pub const zoom_per_step: f32 = 1.2;
    /// A browser writes a touchpad's pinch as Control and this many units
    /// for each factor of e.
    pub const zoom_units: f32 = 100;

    /// What the wheel scales by with Control held. One event of `units` is
    /// at most a step unless a touchpad made it, since a mouse's notch may
    /// arrive as a hundred units or more.
    pub fn zoomScale(self: Wheel) f32 {
        const step_exponent = @log(zoom_per_step);
        const delta = self.delta[1];
        const exponent = switch (self.unit) {
            .units => if (self.device == .touchpad or self.phase != .none) delta / zoom_units else std.math.clamp(delta / zoom_units, -step_exponent, step_exponent),
            .lines => delta / 3 * step_exponent,
            .pages, .steps => delta * step_exponent,
        };
        return @exp(-exponent);
    }
};

pub const WheelUnit = enum(u8) {
    /// Layout units, precise, scrolled as given.
    units,
    /// Lines of the system's UI font.
    lines,
    /// The scroll container's viewport.
    pages,
    /// A wheel's notches, in fractions on a high-resolution wheel, each
    /// scrolling `Environment.wheel_scroll`.
    steps,
};

pub const WheelPhase = enum(u8) { none, began, moved, ended, momentum, momentum_ended };

pub const WheelDevice = enum(u8) { unknown, wheel, touchpad };

/// What one step of a wheel scrolls.
pub const WheelScroll = union(enum) {
    lines: f32,
    page,
};

/// A logical key: what the key means in the user's layout, not where it is.
pub const Key = enum {
    tab,
    enter,
    escape,
    space,
    backspace,
    delete,
    insert,
    left,
    right,
    up,
    down,
    home,
    end,
    page_up,
    page_down,
    menu,

    shift,
    control,
    alt,
    super,
    caps_lock,

    a,
    b,
    c,
    d,
    e,
    f,
    g,
    h,
    i,
    j,
    k,
    l,
    m,
    n,
    o,
    p,
    q,
    r,
    s,
    t,
    u,
    v,
    w,
    x,
    y,
    z,

    digit_0,
    digit_1,
    digit_2,
    digit_3,
    digit_4,
    digit_5,
    digit_6,
    digit_7,
    digit_8,
    digit_9,

    minus,
    equals,
    left_bracket,
    right_bracket,
    backslash,
    semicolon,
    apostrophe,
    grave,
    comma,
    period,
    slash,

    f1,
    f2,
    f3,
    f4,
    f5,
    f6,
    f7,
    f8,
    f9,
    f10,
    f11,
    f12,
    f13,
    f14,
    f15,
    f16,
    f17,
    f18,
    f19,
    f20,
    f21,
    f22,
    f23,
    f24,

    num_lock,
    scroll_lock,
    print_screen,
    pause,

    numpad_0,
    numpad_1,
    numpad_2,
    numpad_3,
    numpad_4,
    numpad_5,
    numpad_6,
    numpad_7,
    numpad_8,
    numpad_9,
    numpad_add,
    numpad_subtract,
    numpad_multiply,
    numpad_divide,
    numpad_decimal,
    numpad_enter,
    numpad_equals,

    media_play_pause,
    media_stop,
    media_next_track,
    media_previous_track,
    volume_up,
    volume_down,
    volume_mute,
    browser_back,
    browser_forward,

    /// A key the host could not map; its `physical` or `scancode` still
    /// identifies it.
    unidentified,
};

pub const Modifiers = packed struct(u8) {
    shift: bool = false,
    control: bool = false,
    alt: bool = false,
    super: bool = false,
    /// AltGr, which a Windows layout reports as Control and Alt together.
    alt_graph: bool = false,
    /// Locks that are on, not keys held.
    caps_lock: bool = false,
    num_lock: bool = false,
    _: u1 = 0,

    /// Shift, Control, Alt and the system key alone: what a chord compares.
    pub fn held(self: Modifiers) Modifiers {
        return .{ .shift = self.shift, .control = self.control, .alt = self.alt, .super = self.super };
    }
};

/// Where a key is, by its position on a US keyboard, whatever the layout:
/// its value is the key's USB HID usage on the keyboard page, its name the
/// UI Events `code` in snake case, so a binding by position holds across
/// layouts and platforms.
///
/// ```zig
/// if (ui.physicalKeyPressed(.key_w)) player.walkForward(); // Z on a French keyboard
/// ```
pub const PhysicalKey = enum(u16) {
    unidentified = 0x00,
    key_a = 0x04,
    key_b = 0x05,
    key_c = 0x06,
    key_d = 0x07,
    key_e = 0x08,
    key_f = 0x09,
    key_g = 0x0a,
    key_h = 0x0b,
    key_i = 0x0c,
    key_j = 0x0d,
    key_k = 0x0e,
    key_l = 0x0f,
    key_m = 0x10,
    key_n = 0x11,
    key_o = 0x12,
    key_p = 0x13,
    key_q = 0x14,
    key_r = 0x15,
    key_s = 0x16,
    key_t = 0x17,
    key_u = 0x18,
    key_v = 0x19,
    key_w = 0x1a,
    key_x = 0x1b,
    key_y = 0x1c,
    key_z = 0x1d,
    digit_1 = 0x1e,
    digit_2 = 0x1f,
    digit_3 = 0x20,
    digit_4 = 0x21,
    digit_5 = 0x22,
    digit_6 = 0x23,
    digit_7 = 0x24,
    digit_8 = 0x25,
    digit_9 = 0x26,
    digit_0 = 0x27,
    enter = 0x28,
    escape = 0x29,
    backspace = 0x2a,
    tab = 0x2b,
    space = 0x2c,
    minus = 0x2d,
    equal = 0x2e,
    bracket_left = 0x2f,
    bracket_right = 0x30,
    backslash = 0x31,
    intl_hash = 0x32,
    semicolon = 0x33,
    quote = 0x34,
    backquote = 0x35,
    comma = 0x36,
    period = 0x37,
    slash = 0x38,
    caps_lock = 0x39,
    f1 = 0x3a,
    f2 = 0x3b,
    f3 = 0x3c,
    f4 = 0x3d,
    f5 = 0x3e,
    f6 = 0x3f,
    f7 = 0x40,
    f8 = 0x41,
    f9 = 0x42,
    f10 = 0x43,
    f11 = 0x44,
    f12 = 0x45,
    print_screen = 0x46,
    scroll_lock = 0x47,
    pause = 0x48,
    insert = 0x49,
    home = 0x4a,
    page_up = 0x4b,
    delete = 0x4c,
    end = 0x4d,
    page_down = 0x4e,
    arrow_right = 0x4f,
    arrow_left = 0x50,
    arrow_down = 0x51,
    arrow_up = 0x52,
    num_lock = 0x53,
    numpad_divide = 0x54,
    numpad_multiply = 0x55,
    numpad_subtract = 0x56,
    numpad_add = 0x57,
    numpad_enter = 0x58,
    numpad_1 = 0x59,
    numpad_2 = 0x5a,
    numpad_3 = 0x5b,
    numpad_4 = 0x5c,
    numpad_5 = 0x5d,
    numpad_6 = 0x5e,
    numpad_7 = 0x5f,
    numpad_8 = 0x60,
    numpad_9 = 0x61,
    numpad_0 = 0x62,
    numpad_decimal = 0x63,
    intl_backslash = 0x64,
    context_menu = 0x65,
    power = 0x66,
    numpad_equal = 0x67,
    f13 = 0x68,
    f14 = 0x69,
    f15 = 0x6a,
    f16 = 0x6b,
    f17 = 0x6c,
    f18 = 0x6d,
    f19 = 0x6e,
    f20 = 0x6f,
    f21 = 0x70,
    f22 = 0x71,
    f23 = 0x72,
    f24 = 0x73,
    open = 0x74,
    help = 0x75,
    select = 0x77,
    again = 0x79,
    undo = 0x7a,
    cut = 0x7b,
    copy = 0x7c,
    paste = 0x7d,
    find = 0x7e,
    audio_volume_mute = 0x7f,
    audio_volume_up = 0x80,
    audio_volume_down = 0x81,
    numpad_comma = 0x85,
    intl_ro = 0x87,
    kana_mode = 0x88,
    intl_yen = 0x89,
    convert = 0x8a,
    non_convert = 0x8b,
    lang1 = 0x90,
    lang2 = 0x91,
    lang3 = 0x92,
    lang4 = 0x93,
    lang5 = 0x94,
    numpad_paren_left = 0xb6,
    numpad_paren_right = 0xb7,
    control_left = 0xe0,
    shift_left = 0xe1,
    alt_left = 0xe2,
    meta_left = 0xe3,
    control_right = 0xe4,
    shift_right = 0xe5,
    alt_right = 0xe6,
    meta_right = 0xe7,
    _,
};

pub const KeyEvent = struct {
    /// What the keyboard's layout makes of it: for shortcuts and text
    /// navigation.
    key: Key,
    /// Where it is: for games and bindings by position.
    physical: PhysicalKey = .unidentified,
    /// As held at this event.
    modifiers: Modifiers = .{},
    /// Made by the platform's key repeat, or the host's where it repeats
    /// keys itself.
    repeat: bool = false,
    /// The platform's own code, opaque, for a key neither enum names.
    scancode: u32 = 0,
    /// When the host received it.
    at: Instant,
};

/// A key pressed with exactly these modifiers held.
///
/// ```zig
/// if (ui.chordPressed(.{ .key = .s, .modifiers = .{ .control = true } })) save();
/// ```
pub const Chord = struct {
    key: Key,
    modifiers: Modifiers = .{},
};

pub const Event = union(enum) {
    pointer_down: PointerButton,
    pointer_up: PointerButton,
    pointer_move: PointerMove,
    /// The OS took the pointer: its press ends without a click.
    pointer_cancel: PointerId,
    /// A hovering pointer left the surface.
    pointer_leave: PointerId,
    wheel: Wheel,
    /// A touchpad's pinch, swipe or hold that the OS recognized.
    os_gesture: OsGesture,
    key_down: KeyEvent,
    key_up: KeyEvent,
    /// Committed UTF-8, put at the caret over the selection.
    text: []const u8,
    /// The input method's text being composed in the focused field.
    composition: Composition,
    /// A change the host made to the text-input session's field.
    text_edit: TextEdit,
    gamepad: GamepadEvent,
    /// An assistive technology's request, through the host's
    /// accessibility bridge. Ignored without `Config.features.semantics`.
    action: ActionEvent,
    /// One setting of the environment changed; the others are kept.
    environment: EnvironmentChange,
    /// Data from outside the window entering, moving over or leaving it.
    drag_over: DragOver,
    /// Files, granted files, text or links dropped from outside.
    data_dropped: DataDropped,
    files_dropped: FilesDropped,
    /// Where the host put a popup surface.
    popup_placed: PopupPlaced,
    /// The host closed a popup surface, named by its element's id hash.
    popup_closed: u64,
    lifecycle: Lifecycle,
    /// The platform asks for the surface to be drawn again, as after it
    /// was uncovered or its contents were lost. It changes no state; the
    /// record that carries it is declared and drawn like any other.
    redraw,
};

/// A touchpad's gesture that the OS recognized; touches it did not stay
/// pointer events.
pub const OsGesture = struct {
    kind: Kind,
    phase: Phase,
    /// The fingers' centroid, in layout units.
    position: [2]f32,
    fingers: u8,
    /// A pinch's, since it began.
    scale: f32 = 1,
    /// A pinch's, since it began, in radians, clockwise.
    rotation: f32 = 0,
    /// The centroid's motion since the last event, in layout units.
    translation: [2]f32 = .{ 0, 0 },
    modifiers: Modifiers = .{},
    at: Instant,

    pub const Kind = enum(u8) { pinch, swipe, hold };
    pub const Phase = enum(u8) { began, changed, ended, cancelled };
};

/// The input method's preedit in the focused field. Its offsets are UTF-8
/// byte offsets.
pub const Composition = struct {
    /// The field's id hash.
    field: u64,
    /// Empty ends the composition without committing.
    text: []const u8,
    /// A byte offset in `text`.
    caret: u32,
    /// The clause being converted, which the field highlights.
    target: [2]u32 = .{ 0, 0 },
    /// The field's range it is shown in place of, when it composes over
    /// text already there.
    replace: ?[2]u32 = null,
    at: Instant,
};

/// What a focused editable tells the host each frame through
/// `ui.requestTextInput`. Its offsets are UTF-8 byte offsets in `text`.
///
/// ```zig
/// ui.requestTextInput(.{
///     .editable = id,
///     .caret = id.child("caret"),
///     .text = draft.slice(),
///     .selection = .{ draft.anchor, draft.caret },
///     .revision = draft.revision,
///     .purpose = .email,
/// });
/// ```
pub const TextInputRequest = struct {
    editable: Id,
    /// The element drawn as its caret: where the input method's window
    /// goes.
    caret: Id,
    /// The field's whole text; the core sends the part around the
    /// selection.
    text: []const u8 = "",
    /// The anchor and the active end.
    selection: [2]u32 = .{ 0, 0 },
    /// The range shown as being composed.
    composing: ?[2]u32 = null,
    /// Advanced by the field whenever its text or selection changes, but
    /// not for the host's own edits.
    revision: u32 = 0,
    purpose: TextPurpose = .text,
    hints: TextHints = .{},
    enter: EnterKey = .default,
};

/// What a field is for, which chooses the on-screen keyboard and what it
/// offers.
pub const TextPurpose = enum(u8) { text, multiline, name, email, url, phone, number, decimal, pin, password, search, date, time, one_time_code, address };

pub const TextHints = packed struct(u8) {
    autocorrect: bool = true,
    spellcheck: bool = true,
    predict: bool = true,
    capitalize: Capitalize = .sentences,
    /// What is typed is not shown, learned or offered back; a `password`
    /// or `pin` field is concealed whatever this says.
    concealed: bool = false,
    _: u2 = 0,

    pub const Capitalize = enum(u2) { none, sentences, words, characters };
};

/// The action an on-screen keyboard's Enter key shows.
pub const EnterKey = enum(u8) { default, newline, done, go, next, previous, search, send };

/// A change the host made to the field of the text-input session: a
/// deletion around the caret, a correction, a selection moved by the
/// keyboard's own cursor control.
pub const TextEdit = struct {
    /// The field's id hash.
    field: u64,
    /// The session's revision it was made against.
    revision: u32,
    /// A byte range of the field's text.
    replace: [2]u32,
    /// What takes its place; empty deletes.
    text: []const u8,
    /// The selection after, in the new text; null puts the caret after
    /// `text`.
    selection: ?[2]u32 = null,
    at: Instant,
};

/// The host's number for a pad while it stays connected.
pub const GamepadId = enum(u8) { _ };

/// A pad connected or gone, or a button or an axis that changed.
pub const GamepadEvent = struct {
    pad: GamepadId,
    change: Change,
    at: Instant,

    pub const Change = union(enum) {
        connected: GamepadInfo,
        disconnected,
        /// 0 to 1; a digital button only 0 or 1.
        button: struct { button: GamepadButton, value: f32 },
        /// −1 to 1, positive right and down.
        axis: struct { axis: GamepadAxis, value: f32 },
    };
};

pub const GamepadInfo = struct {
    vendor: u16 = 0,
    product: u16 = 0,
    /// The buttons and axes are where the standard layout has them.
    standard: bool,
    rumble: bool,
};

/// Named by where the standard layout has them: `south` is A on one pad
/// and the cross on another.
pub const GamepadButton = enum(u8) { south, east, west, north, left_shoulder, right_shoulder, left_trigger, right_trigger, back, start, left_stick, right_stick, dpad_up, dpad_down, dpad_left, dpad_right, guide, misc, _ };

pub const GamepadAxis = enum(u8) { left_x, left_y, right_x, right_y, _ };

/// A path; a grant, the host's name for a file the platform lent the
/// application, opened through the host; text; a link.
pub const DataKind = enum(u8) { path, grant, text, uri };

pub const DataKinds = std.EnumSet(DataKind);

pub const DragOver = struct {
    phase: Phase,
    /// Layout units, from the surface's top-left.
    position: [2]f32,
    /// What the drag offers.
    kinds: DataKinds,
    /// Which the platform reads as copy, move or link.
    modifiers: Modifiers = .{},
    at: Instant,

    pub const Phase = enum(u8) { entered, moved, left };
};

/// Data dropped from outside. zui does not hit-test it: compare its
/// position with `rectOf`.
///
/// ```zig
/// for (ui.dataDropped()) |drop| {
///     var items = drop.iterator();
///     while (items.next()) |item| if (item.kind == .path) app.open(item.bytes);
/// }
/// ```
pub const DataDropped = struct {
    /// Layout units, from the surface's top-left.
    position: [2]f32,
    /// Each item: its `DataKind` as one byte, its UTF-8, then a 0 byte.
    items: []const u8,
    at: Instant,

    pub fn iterator(self: DataDropped) DataItems {
        return .{ .items = self.items };
    }
};

pub const DataItem = struct { kind: DataKind, bytes: []const u8 };

pub const DataItems = struct {
    items: []const u8,
    next_index: usize = 0,

    /// Null at the end, or at an item that is not whole.
    pub fn next(self: *DataItems) ?DataItem {
        if (self.next_index + 2 > self.items.len) return null;
        const kind = std.enums.fromInt(DataKind, self.items[self.next_index]) orelse return null;
        const start = self.next_index + 1;
        const end = std.mem.indexOfScalarPos(u8, self.items, start, 0) orelse return null;
        self.next_index = end + 1;
        return .{ .kind = kind, .bytes = self.items[start..end] };
    }
};

/// Where the host put a popup surface, in the window's layout units.
pub const PopupPlaced = struct { id: u64, origin: [2]f32, size: [2]f32 };

/// A monitor by its place in the host's order, the primary first where the
/// platform has one; it may change when one is plugged in.
pub const MonitorIndex = enum(u8) { first = 0, _ };

/// Files the user dropped onto the surface.
pub const FilesDropped = struct {
    /// Where they were dropped, in layout units from the surface's top-left.
    position: [2]f32,
    /// Each path in UTF-8, followed by a 0 byte; `paths()` reads them.
    path_list: []const u8,
    at: Instant,

    /// ```zig
    /// for (ui.filesDropped()) |drop| {
    ///     var paths = drop.paths();
    ///     while (paths.next()) |path| open(path);
    /// }
    /// ```
    pub fn paths(self: FilesDropped) std.mem.TokenIterator(u8, .scalar) {
        return std.mem.tokenizeScalar(u8, self.path_list, 0);
    }
};

/// What the OS tells an application about its life. A host reports each in
/// the next record; one it cannot catch is not a value here.
pub const Lifecycle = enum(u8) {
    /// The system is about to sleep.
    @"suspend",
    /// The system woke from sleep.
    @"resume",
    /// No window of the application can be seen. On a phone the process
    /// may then end without another event: the last moment to keep state.
    background,
    /// A window of the application can be seen again.
    foreground,
    /// The user or the system asked the application to end, as Ctrl+C, a
    /// console closing or the session ending do. The host closes the window
    /// after the record that carries it: `zuiPoll` returns false next.
    terminate_requested,
    /// The system is short of memory: release what can be rebuilt.
    low_memory,
};

pub const LifecycleSet = std.EnumSet(Lifecycle);

/// The language's reading direction.
pub const ReadingDirection = enum(u8) { left_to_right, right_to_left };

/// A BCP 47 language tag such as `"fr-CA"`. zui only reports it.
pub const Locale = struct {
    bytes: [capacity]u8 = @splat(0),
    len: u8 = 0,

    pub const capacity = 23;
    /// The host has not reported a locale.
    pub const default: Locale = .{};

    pub fn parse(language_tag: []const u8) error{TagTooLong}!Locale {
        if (language_tag.len > capacity) return error.TagTooLong;
        var locale: Locale = .{ .len = @intCast(language_tag.len) };
        @memcpy(locale.bytes[0..language_tag.len], language_tag);
        return locale;
    }

    pub fn tag(self: *const Locale) []const u8 {
        return self.bytes[0..self.len];
    }

    pub fn eql(self: Locale, other: Locale) bool {
        return std.mem.eql(u8, self.tag(), other.tag());
    }
};

pub const HourCycle = enum(u8) { h12, h23 };

pub const Weekday = enum(u8) { monday, tuesday, wednesday, thursday, friday, saturday, sunday };

/// The system's UI font, as the environment keeps it.
pub const UiFont = struct {
    family_bytes: [capacity]u8 = @splat(0),
    family_len: u8 = 0,
    /// Layout units; 0 while the system reports no UI font.
    size: f32 = 0,

    pub const capacity = 63;
    /// Of the faces systems use, since the system's own is not measured.
    const line_height_per_size = 4.0 / 3.0;

    /// Empty for the skin's.
    pub fn family(self: *const UiFont) []const u8 {
        return self.family_bytes[0..self.family_len];
    }

    /// What a wheel's line scrolls, in layout units.
    pub fn lineHeight(self: *const UiFont) f32 {
        return if (self.size > 0) self.size * line_height_per_size else Wheel.line_units;
    }
};

/// The system's UI font, as a host reports it:
///
/// ```zig
/// record.append(.{ .environment = .{ .ui_font = .{ .family = "Adwaita Sans", .size = 14.7 } } });
/// ```
pub const UiFontChange = struct {
    family: []const u8 = "",
    size: f32 = 0,

    /// As much of the family name as the environment keeps, cut at a
    /// character.
    pub fn keptFamily(self: UiFontChange) []const u8 {
        if (self.family.len <= UiFont.capacity) return self.family;
        var kept: usize = UiFont.capacity;
        while (kept > 0 and self.family[kept] & 0b1100_0000 == 0b1000_0000) kept -= 1;
        return self.family[0..kept];
    }

    fn keptFont(self: UiFontChange) UiFont {
        const family = self.keptFamily();
        var font: UiFont = .{ .family_len = @intCast(family.len), .size = self.size };
        @memcpy(font.family_bytes[0..family.len], family);
        return font;
    }

    pub fn zuiSerialize(self: *const UiFontChange, serializer: anytype) !void {
        try serializer.write(self.keptFamily());
        try serializer.write(self.size);
    }

    pub fn zuiDeserialize(deserializer: anytype) !UiFontChange {
        const family = try deserializer.readBytesUpTo(UiFont.capacity);
        return .{ .family = family, .size = try deserializer.read(f32) };
    }
};

/// `locked` holds the pointer where it is and hides it, so only relative
/// motion arrives; `confined` keeps it inside the window.
pub const PointerLock = enum(u8) { none, locked, confined };

/// From each edge, in layout units.
pub const Insets = struct { top: f32 = 0, right: f32 = 0, bottom: f32 = 0, left: f32 = 0 };

/// How the user points, as CSS's `pointer`, `hover`, `any-pointer` and
/// `any-hover` say it.
pub const Pointing = packed struct(u8) {
    /// The primary pointer is a mouse, a touchpad or a pen; false for a
    /// finger or none.
    fine: bool = true,
    /// The primary pointer can hover.
    hover: bool = true,
    any_fine: bool = true,
    any_coarse: bool = false,
    any_hover: bool = true,
    _: u3 = 0,
};

/// The host's guess, which sets defaults and chooses no layout.
pub const Device = enum(u8) { unknown = 0, computer = 1, phone = 2, tablet = 3, handheld = 4, television = 5 };

/// How its user has set the device up.
pub const DeviceMode = enum(u8) {
    unknown = 0,
    /// A keyboard attached, or docked.
    desk = 1,
    /// The keyboard detached or folded away.
    slate = 2,
    /// A mode driven by a controller or a remote.
    console = 3,
};

/// What the application is arranged for.
pub const Idiom = enum(u8) { desktop = 0, touch = 1, controller = 2 };

/// `hand` for a phone, a tablet or a handheld in use, `room` for a
/// television.
pub const ViewingDistance = enum(u8) { hand = 0, desk = 1, room = 2 };

/// The fold or hinge across the window.
pub const Fold = struct {
    /// What it covers, in the surface's layout units; zero across for a
    /// crease that hides nothing.
    area: Rect,
    /// Bent, as a book or a laptop; false while flat.
    half_open: bool = false,
    /// The two sides read as two screens: a hinge between panels, or a
    /// screen that is bent.
    separates: bool = false,

    pub const Parts = enum { side_by_side, above_and_below };

    /// Where the two sides of it are.
    pub fn parts(self: Fold) Parts {
        return if (self.area.width > self.area.height) .above_and_below else .side_by_side;
    }
};

/// How many monitors there are, and which the window is on.
pub const Monitors = struct { count: u8 = 1, current: MonitorIndex = .first };

/// `overlay` shows them while scrolling.
pub const ScrollBars = enum(u8) { always, overlay };

/// The user's and the system's settings, as last reported by the host.
/// Skins, motion and widgets read it through `ui.environment()`.
pub const Environment = struct {
    theme: Theme = .light,
    contrast: Contrast = .normal,
    reduced_motion: bool = false,
    reduced_transparency: bool = false,
    /// The user's text size preference, e.g. 1.25; applied by skins, not by layout.
    text_scale: f32 = 1,
    locale: Locale = .default,
    direction: ReadingDirection = .left_to_right,
    /// Where the user chose one over the locale's.
    hour_cycle: ?HourCycle = null,
    /// Where the user chose one over the locale's.
    first_weekday: ?Weekday = null,
    /// The display's peak over SDR white, e.g. 4; 1 is an SDR display.
    hdr_headroom: f32 = 1,
    power: Power = .plugged,
    /// The OS window has keyboard focus, not an element.
    window_focused: bool = true,
    /// The window shows the system's material (Mica, vibrancy) wherever
    /// nothing is drawn, so a root without a background lets the desktop
    /// show through. False where the OS has none, the user turned
    /// transparency off, or the window did not ask for one: the root then
    /// draws its own background.
    system_material: bool = false,
    /// The window was opened with `title_bar = .custom` and shows no title
    /// bar of its own, so the application draws one. False on a host
    /// without `custom_title_bar`, or where the system kept its own.
    custom_title_bar: bool = false,
    /// The window fills its monitor's work area: a custom title bar shows
    /// restore in place of maximize. Kept in step with `window_state`
    /// until every host reports that.
    window_maximized: bool = false,
    window_state: WindowState = .normal,
    /// The user's accent color, opaque, in sRGB. Null where the system has
    /// none, the user set none, or the host cannot read it.
    accent: ?Color = null,
    /// Its change is a `UiFontChange`.
    ui_font: UiFont = .{},
    /// The host makes a popup a surface of its own.
    popup_surfaces: bool = false,
    /// The lock the host holds now.
    pointer_lock: PointerLock = .none,
    /// What cutouts, rounded corners and the system's bars cover.
    safe_area: Insets = .{},
    /// What an on-screen keyboard covers, in the surface's layout units;
    /// null while none shows.
    keyboard_area: ?Rect = null,
    pointing: Pointing = .{},
    device: Device = .unknown,
    device_mode: DeviceMode = .unknown,
    /// The user's, sent by the application and never by a host.
    idiom_choice: ?Idiom = null,
    viewing_distance: ViewingDistance = .desk,
    fold: ?Fold = null,
    monitors: Monitors = .{},
    /// A screen reader or another client of the accessibility API listens.
    assistive_technology: bool = false,
    /// The longest wait between two clicks or taps of one double click,
    /// from the first's release to the second's.
    double_click_seconds: f32 = 0.3,
    /// Layout units the second click may land from the first.
    double_click_distance: f32 = 8,
    /// Layout units a press moves before it drags or pans: a shorter move
    /// is still a tap.
    drag_threshold: f32 = 8,
    /// How long a press is held still before it asks for the context menu.
    long_press_seconds: f32 = 0.5,
    /// Each half of a blink; 0 holds the caret steady.
    caret_blink_seconds: f32 = 0,
    /// What a wheel's step scrolls.
    wheel_scroll: WheelScroll = .{ .lines = 3 },
    /// For what the application repeats itself, as a held stepper.
    key_repeat_delay_seconds: f32 = 0.5,
    key_repeat_interval_seconds: f32 = 0.033,
    scroll_bars: ScrollBars = .always,

    pub const Theme = enum(u8) { light, dark };
    pub const Contrast = enum(u8) { normal, high };
    pub const Power = enum(u8) { plugged, battery, saver };
    /// A custom title bar shows restore while `maximized`; a fullscreen
    /// window shows none.
    pub const WindowState = enum(u8) { normal, maximized, fullscreen, minimized };

    pub fn apply(self: *Environment, change: EnvironmentChange) void {
        switch (change) {
            .window_maximized => |maximized| {
                self.window_maximized = maximized;
                if (maximized) self.window_state = .maximized else if (self.window_state == .maximized) self.window_state = .normal;
            },
            .window_state => |window_state| {
                self.window_state = window_state;
                self.window_maximized = window_state == .maximized;
            },
            .ui_font => |font| self.ui_font = font.keptFont(),
            inline else => |value, setting| @field(self, @tagName(setting)) = value,
        }
    }
};

/// One `Environment` field's new value, so a record carries only what
/// changed:
///
/// ```zig
/// events.append(.{ .environment = .{ .theme = .dark } });
/// ```
pub const EnvironmentChange = union(enum) {
    theme: Environment.Theme,
    contrast: Environment.Contrast,
    reduced_motion: bool,
    reduced_transparency: bool,
    text_scale: f32,
    locale: Locale,
    direction: ReadingDirection,
    hour_cycle: ?HourCycle,
    first_weekday: ?Weekday,
    hdr_headroom: f32,
    power: Environment.Power,
    window_focused: bool,
    system_material: bool,
    custom_title_bar: bool,
    window_maximized: bool,
    window_state: Environment.WindowState,
    accent: ?Color,
    ui_font: UiFontChange,
    popup_surfaces: bool,
    pointer_lock: PointerLock,
    safe_area: Insets,
    keyboard_area: ?Rect,
    pointing: Pointing,
    device: Device,
    device_mode: DeviceMode,
    idiom_choice: ?Idiom,
    viewing_distance: ViewingDistance,
    fold: ?Fold,
    monitors: Monitors,
    assistive_technology: bool,
    double_click_seconds: f32,
    double_click_distance: f32,
    drag_threshold: f32,
    long_press_seconds: f32,
    caret_blink_seconds: f32,
    wheel_scroll: WheelScroll,
    key_repeat_delay_seconds: f32,
    key_repeat_interval_seconds: f32,
    scroll_bars: ScrollBars,
};

/// Turns the state a library reports once per frame (where the mouse is,
/// which buttons are down) into the events a frame record carries. Changes
/// between two samples are lost, so a host that sees events should send
/// those instead.
///
/// ```zig
/// var events: [64]zui.Event = undefined;
/// const record: zui.FrameRecord = .{
///     .params = .{ .now = now, .viewport = viewport },
///     .events = sampler.sample(now, .{ .pointer = mouse_position, .buttons = buttons }, &events),
/// };
/// ```
pub const InputSampler = struct {
    previous_pointer: ?[2]f32 = null,
    previous_buttons: std.EnumSet(Button) = .initEmpty(),

    pub const Sample = struct {
        /// Null when the mouse is outside the surface.
        pointer: ?[2]f32 = null,
        buttons: std.EnumSet(Button) = .initEmpty(),
        wheel: [2]f32 = .{ 0, 0 },
        /// Keys that went down since the last sample, in order.
        keys_pressed: []const Key = &.{},
        modifiers: Modifiers = .{},
        /// UTF-8 typed since the last sample.
        text: []const u8 = "",
    };

    /// Writes the events between the previous sample and `current` into
    /// `buffer`, and returns those that fit.
    pub fn sample(self: *InputSampler, now: Instant, current: Sample, buffer: []Event) []const Event {
        var writer: EventWriter = .{ .buffer = buffer };
        if (current.pointer) |position| {
            var pointer: Pointer = .{ .id = .mouse, .kind = .mouse, .position = position, .at = now, .buttons = buttonsOf(self.previous_buttons), .modifiers = current.modifiers };
            const moved = if (self.previous_pointer) |previous| previous[0] != position[0] or previous[1] != position[1] else true;
            if (moved) writer.append(.{ .pointer_move = .{ .pointer = pointer } });
            for (std.enums.values(Button)) |button| {
                const was_down = self.previous_buttons.contains(button);
                const is_down = current.buttons.contains(button);
                if (is_down == was_down) continue;
                pointer.buttons = if (is_down) pointer.buttons.with(button) else pointer.buttons.without(button);
                writer.append(if (is_down) .{ .pointer_down = .{ .pointer = pointer, .button = button } } else .{ .pointer_up = .{ .pointer = pointer, .button = button } });
            }
            if (current.wheel[0] != 0 or current.wheel[1] != 0) writer.append(.{ .wheel = .{ .position = position, .delta = current.wheel, .modifiers = current.modifiers, .at = now } });
            self.previous_buttons = current.buttons;
        } else if (self.previous_pointer != null) {
            writer.append(if (self.previous_buttons.count() != 0) .{ .pointer_cancel = .mouse } else .{ .pointer_leave = .mouse });
            self.previous_buttons = .initEmpty();
        }
        self.previous_pointer = current.pointer;

        for (current.keys_pressed) |key| writer.append(.{ .key_down = .{ .key = key, .modifiers = current.modifiers, .at = now } });
        if (current.text.len != 0) writer.append(.{ .text = current.text });
        return writer.buffer[0..writer.count];
    }

    fn buttonsOf(held: std.EnumSet(Button)) Buttons {
        var buttons: Buttons = .{};
        var iterator = held.iterator();
        while (iterator.next()) |button| buttons = buttons.with(button);
        return buttons;
    }

    const EventWriter = struct {
        buffer: []Event,
        count: usize = 0,

        fn append(self: *EventWriter, event: Event) void {
            if (self.count == self.buffer.len) return;
            self.buffer[self.count] = event;
            self.count += 1;
        }
    };
};

test "the sampler reports what changed between samples" {
    var sampler: InputSampler = .{};
    var buffer: [8]Event = undefined;
    const now: Instant = .zero;

    var events = sampler.sample(now, .{ .pointer = .{ 10, 10 }, .buttons = .initOne(.primary) }, &buffer);
    try std.testing.expectEqual(@as(usize, 2), events.len);
    try std.testing.expectEqual(std.meta.Tag(Event).pointer_move, std.meta.activeTag(events[0]));
    try std.testing.expectEqual(std.meta.Tag(Event).pointer_down, std.meta.activeTag(events[1]));
    try std.testing.expect(events[1].pointer_down.pointer.buttons.contains(.primary));
    try std.testing.expect(events[0].pointer_move.pointer.buttons.isEmpty());

    events = sampler.sample(now, .{ .pointer = .{ 10, 10 }, .buttons = .initOne(.primary) }, &buffer);
    try std.testing.expectEqual(@as(usize, 0), events.len);

    events = sampler.sample(now, .{ .pointer = .{ 10, 10 }, .keys_pressed = &.{.tab}, .text = "a" }, &buffer);
    try std.testing.expectEqual(@as(usize, 3), events.len);
    try std.testing.expectEqual(std.meta.Tag(Event).pointer_up, std.meta.activeTag(events[0]));
    try std.testing.expect(events[0].pointer_up.pointer.buttons.isEmpty());
    try std.testing.expectEqual(Key.tab, events[1].key_down.key);
    try std.testing.expectEqualStrings("a", events[2].text);

    events = sampler.sample(now, .{}, &buffer);
    try std.testing.expectEqual(@as(usize, 1), events.len);
    try std.testing.expectEqual(PointerId.mouse, events[0].pointer_leave);
}

test "an environment change sets one setting and keeps the others" {
    var environment: Environment = .{ .reduced_motion = true };
    environment.apply(.{ .theme = .dark });
    environment.apply(.{ .locale = try .parse("fr-CA") });
    environment.apply(.{ .accent = .rgb(0x3366ff) });
    try std.testing.expectEqual(Environment.Theme.dark, environment.theme);
    try std.testing.expectEqualStrings("fr-CA", environment.locale.tag());
    try std.testing.expect(environment.reduced_motion);
    try std.testing.expectEqual(Color.rgb(0x3366ff), environment.accent.?);
    environment.apply(.{ .accent = null });
    try std.testing.expectEqual(null, environment.accent);
    try std.testing.expectError(error.TagTooLong, Locale.parse("x" ** (Locale.capacity + 1)));
}

test "every environment setting has a change" {
    const settings = @typeInfo(Environment).@"struct".fields;
    const changes = @typeInfo(EnvironmentChange).@"union".fields;
    try std.testing.expectEqual(settings.len, changes.len);
    inline for (settings, changes) |setting, change| {
        try std.testing.expectEqualStrings(setting.name, change.name);
        const ChangeOf = if (setting.type == UiFont) UiFontChange else setting.type;
        try std.testing.expectEqual(ChangeOf, change.type);
    }
}

test "the environment keeps 63 bytes of a UI font's family, cut at a character" {
    var environment: Environment = .{};
    environment.apply(.{ .ui_font = .{ .family = "a" ** 62 ++ "é", .size = 12 } });
    try std.testing.expectEqualStrings("a" ** 62, environment.ui_font.family());
    try std.testing.expectEqual(@as(f32, 16), environment.ui_font.lineHeight());
    environment.apply(.{ .ui_font = .{} });
    try std.testing.expectEqualStrings("", environment.ui_font.family());
    try std.testing.expectEqual(Wheel.line_units, environment.ui_font.lineHeight());
}

test "a fold's parts are on either side of its longer edge" {
    try std.testing.expectEqual(Fold.Parts.side_by_side, (Fold{ .area = .{ .x = 400, .width = 0, .height = 600 } }).parts());
    try std.testing.expectEqual(Fold.Parts.above_and_below, (Fold{ .area = .{ .y = 300, .width = 800, .height = 20 } }).parts());
}

test "Control and the wheel zoom by a step a notch, and by a pinch's own scale" {
    const pinch: Wheel = .{ .position = .{ 0, 0 }, .delta = .{ 0, -100 }, .device = .touchpad, .modifiers = .{ .control = true }, .at = .zero };
    try std.testing.expectApproxEqAbs(@as(f32, std.math.e), pinch.zoomScale(), 1e-5);
    var notch = pinch;
    notch.device = .unknown;
    try std.testing.expectApproxEqAbs(Wheel.zoom_per_step, notch.zoomScale(), 1e-5);
    notch.unit = .steps;
    notch.delta[1] = 1;
    try std.testing.expectApproxEqAbs(1 / Wheel.zoom_per_step, notch.zoomScale(), 1e-5);
    notch.unit = .lines;
    notch.delta[1] = 3;
    try std.testing.expectApproxEqAbs(1 / Wheel.zoom_per_step, notch.zoomScale(), 1e-5);
}
