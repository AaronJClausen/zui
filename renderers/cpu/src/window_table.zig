const std = @import("std");
const zui = @import("zui");
const library = @import("library.zig");
const wayland = @import("wayland.zig");
const x11 = @import("x11.zig");
const PresentedPixels = @import("pixel_layout.zig").PresentedPixels;

/// What the renderer keeps for each Wayland and X11 window it presents
/// into, up to `max_windows` at once, and the client libraries it opens for
/// them at run time, the first time a window of their kind is attached.
/// It keeps pointers into itself, so it is initialized where it stays.
pub fn WindowTable(comptime max_windows: usize) type {
    return struct {
        const Self = @This();

        wayland_client: ?wayland.ClientLibrary = null,
        x11_libraries: ?X11Libraries = null,
        slots: [max_windows]?Slot = @splat(null),

        const X11Libraries = struct {
            xlib_xcb: x11.XlibXcbLibrary,
            xcb: x11.XcbLibrary,
            shm: ?x11.XcbShmLibrary,
        };

        pub const Slot = struct {
            window: zui.WindowId,
            native: zui.Surface.NativeWindow,
            presenter: Presenter,

            /// Writes `texels`, `size` of them, into the window and commits
            /// them. `error.EveryBufferHeld` and `error.PreviousFrameUnread`
            /// say the frame was not presented, as the compositor or X server
            /// had not let go of the last one in time.
            pub fn present(slot: *Slot, texels: []const [4]u8, size: [2]u32) !void {
                switch (slot.presenter) {
                    inline else => |*presenter| try presenter.present(texels, size),
                }
            }
        };

        const Presenter = union(enum) {
            wayland: wayland.Window,
            x11: x11.Window,
        };

        pub fn deinit(table: *Self) void {
            for (&table.slots) |*slot| if (slot.*) |*held| {
                deinitPresenter(&held.presenter);
                slot.* = null;
            };
            if (table.x11_libraries) |*libraries| {
                if (libraries.shm) |*shm| shm.close();
                libraries.xcb.close();
                libraries.xlib_xcb.close();
            }
            if (table.wayland_client) |*client| client.close();
            table.* = .{};
        }

        /// Opens the libraries a window of `kind` is presented through,
        /// unless they are open: libwayland-client, or libX11-xcb and libxcb,
        /// and libxcb-shm where it loads.
        pub fn open(table: *Self, kind: zui.SurfaceKind, missing: *library.Missing) error{LibraryMissing}!void {
            switch (kind) {
                .wayland => if (table.wayland_client == null) {
                    table.wayland_client = wayland.ClientLibrary.open(wayland.client_library_name, missing) orelse return error.LibraryMissing;
                },
                .x11 => if (table.x11_libraries == null) {
                    var xlib_xcb = x11.XlibXcbLibrary.open(x11.xlib_xcb_library_name, missing) orelse return error.LibraryMissing;
                    errdefer xlib_xcb.close();
                    const xcb = x11.XcbLibrary.open(x11.xcb_library_name, missing) orelse return error.LibraryMissing;
                    var shm_missing: library.Missing = undefined;
                    table.x11_libraries = .{ .xlib_xcb = xlib_xcb, .xcb = xcb, .shm = x11.XcbShmLibrary.open(x11.xcb_shm_library_name, &shm_missing) };
                },
                else => unreachable,
            }
        }

        /// Prepares `surface`'s window to be presented into, unless it is: a
        /// window of the same id but another handle is prepared again. Past
        /// `max_windows` it returns `error.TooManySurfaces`.
        pub fn attach(table: *Self, surface: zui.Surface, largest_size: [2]u32, missing: *library.Missing, x11_shared_memory: bool) !*Slot {
            const native = surface.nativeWindow().?;
            if (table.slotOf(surface.window)) |held| {
                if (std.meta.eql(held.native, native)) return held;
                table.detach(surface.window);
            }
            const free = for (&table.slots) |*slot| {
                if (slot.* == null) break slot;
            } else return error.TooManySurfaces;
            try table.open(surface.kind(), missing);
            switch (native) {
                .wayland => |window| {
                    free.* = .{ .window = surface.window, .native = native, .presenter = .{ .wayland = undefined } };
                    errdefer free.* = null;
                    try free.*.?.presenter.wayland.init(&table.wayland_client.?.functions, @ptrCast(window.display), @ptrCast(window.surface), window.transparent, largest_size);
                },
                .x11 => |window| {
                    const libraries = &table.x11_libraries.?;
                    const presenter = try x11.Window.init(.{
                        .xlib_xcb = &libraries.xlib_xcb.functions,
                        .xcb = &libraries.xcb.functions,
                        .shm = if (libraries.shm) |*shm| &shm.functions else null,
                    }, window.display, window.window, largest_size, x11_shared_memory);
                    free.* = .{ .window = surface.window, .native = native, .presenter = .{ .x11 = presenter } };
                },
                else => unreachable,
            }
            return &free.*.?;
        }

        /// Frees what is kept for `window`, if anything.
        pub fn detach(table: *Self, window: zui.WindowId) void {
            const held = table.slotOf(window) orelse return;
            deinitPresenter(&held.presenter);
            for (&table.slots) |*slot| if (slot.*) |*kept| if (kept == held) {
                slot.* = null;
            };
        }

        pub fn presented(table: *Self, window: zui.WindowId) ?PresentedPixels {
            const held = table.slotOf(window) orelse return null;
            return switch (held.presenter) {
                inline else => |*presenter| presenter.presented(),
            };
        }

        pub fn holds(table: *Self, window: zui.WindowId) bool {
            return table.slotOf(window) != null;
        }

        pub fn attachedCount(table: *const Self) usize {
            var count: usize = 0;
            for (table.slots) |slot| count += @intFromBool(slot != null);
            return count;
        }

        fn slotOf(table: *Self, window: zui.WindowId) ?*Slot {
            for (&table.slots) |*slot| if (slot.*) |*held| if (held.window == window) return held;
            return null;
        }

        fn deinitPresenter(presenter: *Presenter) void {
            switch (presenter.*) {
                inline else => |*window| window.deinit(),
            }
        }
    };
}
