const builtin = @import("builtin");

/// Win32 on Windows; Wayland or X11 on Linux, chosen when it starts.
pub const Host = switch (builtin.os.tag) {
    .windows => windows.Host,
    .linux => linux.Host,
    else => @compileError("zui_host has no host for " ++ @tagName(builtin.os.tag) ++ " yet; Windows and Linux are the first"),
};

pub const windows = if (builtin.os.tag == .windows) @import("windows/host.zig") else struct {};
pub const linux = if (builtin.os.tag == .linux) @import("linux/host.zig") else struct {};

test {
    _ = @import("shared/application_visibility.zig");
    _ = @import("shared/chrome_regions.zig");
    _ = @import("shared/cursor_shapes.zig");
    _ = @import("shared/environment_changes.zig");
    _ = @import("shared/field_defaults.zig");
    _ = @import("shared/inbox.zig");
    _ = @import("shared/interaction_settings.zig");
    _ = @import("shared/linux_interaction.zig");
    _ = @import("shared/outside_drag.zig");
    _ = @import("shared/received_text.zig");
    _ = @import("shared/refresh_timing.zig");
    _ = @import("shared/text_session.zig");
    _ = @import("shared/watched_name.zig");
    _ = @import("shared/windows_interaction.zig");
    if (builtin.os.tag == .windows) _ = @import("windows/host.zig");
    if (builtin.os.tag == .linux) _ = @import("linux/host.zig");
}
