const win32 = @import("win32.zig");

/// Posts `message` to a window each time a value of a key under
/// `HKEY_CURRENT_USER` is set, from a wait on the thread pool. A key that
/// does not exist, or a watch Windows refuses, is never reported.
///
/// ```zig
/// watch.start(W("Software\\Microsoft\\Accessibility"), anchor, wm_text_scale_changed);
/// // On `wm_text_scale_changed`, on the window's thread:
/// watch.rearm();
/// reread();
/// ```
pub const RegistryWatch = struct {
    key: ?win32.HKEY = null,
    changed: ?win32.HANDLE = null,
    wait: ?win32.HANDLE = null,
    target: ?win32.HWND = null,
    message: win32.UINT = 0,

    pub fn start(self: *RegistryWatch, sub_key: [*:0]const u16, target: win32.HWND, message: win32.UINT) void {
        self.* = .{ .target = target, .message = message };
        if (win32.RegOpenKeyExW(win32.HKEY_CURRENT_USER, sub_key, 0, win32.KEY_NOTIFY | win32.KEY_QUERY_VALUE, &self.key) != 0) return self.stop();
        const auto_reset = 0;
        self.changed = win32.CreateEventW(null, auto_reset, 0, null) orelse return self.stop();
        if (!self.arm()) return self.stop();
        if (win32.RegisterWaitForSingleObject(&self.wait, self.changed.?, onChanged, self, win32.INFINITE, win32.WT_EXECUTEDEFAULT) == 0) {
            self.wait = null;
            return self.stop();
        }
    }

    /// Asks for the next change. A notification fires once, so this
    /// follows each message, before the key is read again.
    pub fn rearm(self: *RegistryWatch) void {
        if (self.wait == null) return;
        _ = self.arm();
    }

    fn arm(self: *RegistryWatch) bool {
        return win32.RegNotifyChangeKeyValue(self.key.?, 0, win32.REG_NOTIFY_CHANGE_LAST_SET | win32.REG_NOTIFY_THREAD_AGNOSTIC, self.changed.?, 1) == 0;
    }

    /// Returns once no message can be posted any more.
    pub fn stop(self: *RegistryWatch) void {
        if (self.wait) |wait| _ = win32.UnregisterWaitEx(wait, win32.INVALID_HANDLE_VALUE);
        if (self.key) |key| _ = win32.RegCloseKey(key);
        if (self.changed) |changed| _ = win32.CloseHandle(changed);
        self.* = .{};
    }

    fn onChanged(context: ?*anyopaque, _: u8) callconv(.winapi) void {
        const self: *RegistryWatch = @ptrCast(@alignCast(context.?));
        _ = win32.PostMessageW(self.target.?, self.message, 0, 0);
    }
};
