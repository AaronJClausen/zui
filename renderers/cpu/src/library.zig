const std = @import("std");

/// What a library or an entry point that did not load was called.
pub const Missing = union(enum) {
    library: []const u8,
    entry_point: []const u8,
};

/// `Functions`, each field the entry point of its name in the shared
/// library `name`, opened at run time, or null with `missing` saying what
/// did not load.
///
/// ```zig
/// const Client = struct { wl_display_flush: *const fn (*anyopaque) callconv(.c) c_int };
/// var missing: Missing = undefined;
/// const opened = SharedLibrary(Client).open("libwayland-client.so.0", &missing) orelse return error.LibraryMissing;
/// _ = opened.functions.wl_display_flush(display);
/// ```
pub fn SharedLibrary(comptime Functions: type) type {
    return struct {
        const Self = @This();

        library: std.DynLib,
        functions: Functions,

        pub fn open(name: [:0]const u8, missing: *Missing) ?Self {
            var library = std.DynLib.openZ(name) catch {
                missing.* = .{ .library = name };
                return null;
            };
            var functions: Functions = undefined;
            inline for (@typeInfo(Functions).@"struct".fields) |field| {
                @field(functions, field.name) = library.lookup(field.type, field.name) orelse {
                    library.close();
                    missing.* = .{ .entry_point = field.name };
                    return null;
                };
            }
            return .{ .library = library, .functions = functions };
        }

        pub fn close(self: *Self) void {
            self.library.close();
        }
    };
}
