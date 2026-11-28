const std = @import("std");
const zui_profile = @import("zui_profile");

export fn wrap(threaded: *std.Io.Threaded) void {
    _ = zui_profile.Io(threaded);
}
