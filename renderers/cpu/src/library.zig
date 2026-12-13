const std = @import("std");

/// The library or entry point that did not load.
pub const Missing = union(enum) {
    library: []const u8,
    entry_point: []const u8,
};

/// `Functions` looked up by field name in a shared library opened at run time.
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
