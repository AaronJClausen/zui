const std = @import("std");
const zui = @import("zui");
const xkb = @import("xkb.zig");
const keys = @import("keys.zig");

pub const Keyboard = struct {
    context: *xkb.Context,
    keymap: ?*xkb.Keymap = null,
    state: ?*xkb.State = null,
    compose: Compose,
    modifiers: zui.Modifiers = .{},

    pub fn open() error{NoKeyboardContext}!Keyboard {
        const context = xkb.xkb_context_new(0) orelse return error.NoKeyboardContext;
        return .{ .context = context, .compose = .fromLocale(context) };
    }

    pub fn close(self: *Keyboard) void {
        self.forgetKeymap();
        self.compose.deinit();
        xkb.xkb_context_unref(self.context);
    }

    /// Takes ownership of both. A null `state` fails and releases `keymap`.
    pub fn replaceKeymap(self: *Keyboard, keymap: *xkb.Keymap, state: ?*xkb.State) error{InvalidKeymap}!void {
        const new_state = state orelse {
            xkb.xkb_keymap_unref(keymap);
            return error.InvalidKeymap;
        };
        self.forgetKeymap();
        self.keymap = keymap;
        self.state = new_state;
    }

    pub fn forgetKeymap(self: *Keyboard) void {
        if (self.state) |state| xkb.xkb_state_unref(state);
        if (self.keymap) |keymap| xkb.xkb_keymap_unref(keymap);
        self.state = null;
        self.keymap = null;
    }

    pub fn updateModifiers(self: *Keyboard, depressed: u32, latched: u32, locked: u32, depressed_layout: u32, latched_layout: u32, locked_layout: u32) void {
        const state = self.state orelse return;
        _ = xkb.xkb_state_update_mask(state, depressed, latched, locked, depressed_layout, latched_layout, locked_layout);
        self.readModifiers();
    }

    pub fn readModifiers(self: *Keyboard) void {
        const state = self.state orelse return;
        self.modifiers = modifiersOf(state);
    }

    /// Leaves the locks, which stay on when keys are released.
    pub fn releaseModifierKeys(self: *Keyboard) void {
        self.modifiers = .{ .caps_lock = self.modifiers.caps_lock, .num_lock = self.modifiers.num_lock };
    }

    pub fn keyRepeats(self: *const Keyboard, evdev_code: u32) bool {
        const keymap = self.keymap orelse return false;
        return xkb.xkb_keymap_key_repeats(keymap, evdev_code + xkb.evdev_offset) != 0;
    }

    pub fn keyOf(self: *const Keyboard, evdev_code: u32) zui.Key {
        const loaded = self.keymap orelse return keys.keyFromEvdev(evdev_code);
        const keycode = evdev_code + xkb.evdev_offset;
        if (self.state) |key_state| {
            const keysym = xkb.xkb_state_key_get_one_sym(key_state, keycode);
            if (keys.isKeypadKeysymNumLockChooses(keysym)) return keys.keyFromKeysym(keysym);
        }
        var symbols: ?[*]const xkb.Keysym = null;
        const layout = if (self.state) |key_state| xkb.xkb_state_key_get_layout(key_state, keycode) else 0;
        const count = xkb.xkb_keymap_key_get_syms_by_level(loaded, keycode, layout, 0, &symbols);
        if (count > 0) {
            const key = keys.keyFromKeysym(symbols.?[0]);
            if (key != .unidentified) return key;
        }
        return keys.keyFromEvdev(evdev_code);
    }
};

fn modifiersOf(state: *xkb.State) zui.Modifiers {
    return .{
        .shift = isActive(state, "Shift", xkb.state_mods_effective),
        .control = isActive(state, "Control", xkb.state_mods_effective),
        .alt = isActive(state, "Mod1", xkb.state_mods_effective),
        .super = isActive(state, "Mod4", xkb.state_mods_effective),
        .alt_graph = isActive(state, "Mod5", xkb.state_mods_effective),
        .caps_lock = isActive(state, "Lock", xkb.state_mods_locked),
        .num_lock = isActive(state, "Mod2", xkb.state_mods_locked),
    };
}

fn isActive(state: *xkb.State, name: [*:0]const u8, component: c_int) bool {
    return xkb.xkb_state_mod_name_is_active(state, name, component) > 0;
}

pub fn composedText(state: *xkb.State, compose: *Compose, modifiers: zui.Modifiers, evdev_code: u32, repeat: bool, buffer: *[64]u8) ?[]const u8 {
    const press: PressedKey = .read(state, modifiers, evdev_code, repeat);
    return press.composedText(compose, buffer);
}

/// Read as the key goes down, because an input method may answer for it later.
pub const PressedKey = struct {
    keysym: xkb.Keysym,
    repeat: bool,
    is_shortcut: bool,
    plain_text: [64]u8 = undefined,
    plain_text_len: u8 = 0,

    pub fn read(state: *xkb.State, modifiers: zui.Modifiers, evdev_code: u32, repeat: bool) PressedKey {
        var press: PressedKey = .{
            .keysym = xkb.xkb_state_key_get_one_sym(state, evdev_code + xkb.evdev_offset),
            .repeat = repeat,
            .is_shortcut = modifiers.control or modifiers.alt or modifiers.super,
        };
        if (plainText(state, evdev_code, &press.plain_text)) |typed| press.plain_text_len = @intCast(typed.len);
        return press;
    }

    fn plain(self: *const PressedKey, buffer: *[64]u8) ?[]const u8 {
        if (self.plain_text_len == 0) return null;
        @memcpy(buffer[0..self.plain_text_len], self.plain_text[0..self.plain_text_len]);
        return buffer[0..self.plain_text_len];
    }

    pub fn composedText(self: *const PressedKey, compose: *Compose, buffer: *[64]u8) ?[]const u8 {
        if (self.is_shortcut) return null;
        const sequences = compose.state orelse return self.plain(buffer);
        if (self.repeat) return self.plain(buffer);
        if (xkb.xkb_compose_state_feed(sequences, self.keysym) != .accepted) return self.plain(buffer);
        switch (xkb.xkb_compose_state_get_status(sequences)) {
            .composing => return null,
            .composed => {
                defer xkb.xkb_compose_state_reset(sequences);
                const len = xkb.xkb_compose_state_get_utf8(sequences, buffer, buffer.len);
                if (len <= 0 or len >= buffer.len) return null;
                return buffer[0..@intCast(len)];
            },
            .cancelled => {
                xkb.xkb_compose_state_reset(sequences);
                return null;
            },
            else => return self.plain(buffer),
        }
    }
};

pub fn textOfKeysym(keysym: xkb.Keysym, buffer: *[64]u8) ?[]const u8 {
    const len = xkb.xkb_keysym_to_utf8(keysym, buffer, buffer.len);
    // The length counts the 0 byte it writes after the text.
    if (len <= 1) return null;
    const typed = buffer[0..@intCast(len - 1)];
    if (typed.len == 1 and (typed[0] < 0x20 or typed[0] == 0x7F)) return null;
    return typed;
}

fn plainText(state: *xkb.State, evdev_code: u32, buffer: *[64]u8) ?[]const u8 {
    const len = xkb.xkb_state_key_get_utf8(state, evdev_code + xkb.evdev_offset, buffer, buffer.len);
    if (len <= 0 or len >= buffer.len) return null;
    const typed = buffer[0..@intCast(len)];
    if (typed.len == 1 and (typed[0] < 0x20 or typed[0] == 0x7F)) return null;
    return typed;
}

pub const Compose = struct {
    table: ?*xkb.ComposeTable = null,
    state: ?*xkb.ComposeState = null,

    pub fn fromLocale(context: *xkb.Context) Compose {
        const locale = std.c.getenv("LC_ALL") orelse std.c.getenv("LC_CTYPE") orelse std.c.getenv("LANG") orelse "C";
        return .of(xkb.xkb_compose_table_new_from_locale(context, locale, 0));
    }

    /// For tests that must not depend on the machine's locale.
    ///
    /// ```zig
    /// host.keyboard.compose.deinit();
    /// host.keyboard.compose = .fromText(host.keyboard.context, "<dead_acute> <e> : \"\u{e9}\"\n");
    /// ```
    pub fn fromText(context: *xkb.Context, text: []const u8) Compose {
        return .of(xkb.xkb_compose_table_new_from_buffer(context, text.ptr, text.len, "C", xkb.compose_format_text_v1, 0));
    }

    fn of(table: ?*xkb.ComposeTable) Compose {
        const compiled = table orelse return .{};
        const state = xkb.xkb_compose_state_new(compiled, 0) orelse {
            xkb.xkb_compose_table_unref(compiled);
            return .{};
        };
        return .{ .table = compiled, .state = state };
    }

    pub fn deinit(self: *Compose) void {
        if (self.state) |state| xkb.xkb_compose_state_unref(state);
        if (self.table) |table| xkb.xkb_compose_table_unref(table);
        self.* = .{};
    }

    pub fn reset(self: *Compose) void {
        if (self.state) |state| xkb.xkb_compose_state_reset(state);
    }
};
