const std = @import("std");

/// Whether the system opens its Vulkan loader through libc's `dlopen`.
pub fn opensWithDlopen(os_tag: std.Target.Os.Tag) bool {
    return switch (os_tag) {
        .linux, .freebsd, .netbsd, .openbsd, .dragonfly => true,
        else => false,
    };
}
