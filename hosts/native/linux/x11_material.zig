const std = @import("std");
const zui = @import("zui");
const x11 = @import("x11.zig");

pub const BlurOffers = struct {
    /// KWin announces blur on the root window. `_NET_SUPPORTED` may list it instead.
    blur_behind_region: bool = false,
    /// Without one, alpha is never blended.
    compositing_manager: bool = false,

    pub fn blurs(self: BlurOffers) bool {
        return self.blur_behind_region and self.compositing_manager;
    }

    pub fn read(connection: *x11.Connection, root: x11.Window, atoms: *const x11.Atoms, compositing_manager_selection: x11.Atom) BlurOffers {
        const region = atoms.kde_net_wm_blur_behind_region;
        var supported: [supported_capacity]x11.Atom = undefined;
        const listed = region != x11.atom_none and std.mem.indexOfScalar(x11.Atom, x11.readCardinals(connection, root, atoms.net_supported, &supported), region) != null;
        return .{
            .blur_behind_region = listed or x11.holdsProperty(connection, root, region),
            .compositing_manager = x11.selectionOwned(connection, compositing_manager_selection),
        };
    }

    const supported_capacity = 1024;
};

pub fn compositingManagerSelection(connection: *x11.Connection, number: c_int) x11.Atom {
    var name_buffer: ["_NET_WM_CM_S".len + 12]u8 = undefined;
    const name = std.fmt.bufPrint(&name_buffer, "_NET_WM_CM_S{d}", .{number}) catch unreachable;
    return x11.internAtom(connection, name);
}

pub const WindowMaterial = struct {
    alpha_visual: ?u32 = null,
    colormap: u32 = 0,
    blur_region_size: ?[2]u32 = null,
    blur_regions_sent: u32 = 0,

    /// The blur property has no strength, so `.window` and `.transient` blur alike.
    pub fn choose(asked: zui.SystemMaterial, offers: BlurOffers, screen: *const x11.Screen) WindowMaterial {
        if (asked == .none or !offers.blurs()) return .{};
        return .{ .alpha_visual = x11.alphaVisualOf(screen) };
    }

    pub fn holdsAlpha(self: *const WindowMaterial) bool {
        return self.alpha_visual != null;
    }

    pub fn creation(self: *WindowMaterial, connection: *x11.Connection, root: x11.Window, event_mask: u32) Creation {
        const visual = self.alpha_visual orelse return .{
            .depth = x11.copy_from_parent,
            .visual = x11.copy_from_parent,
            .value_mask = x11.window_attribute_event_mask,
            .values = .{ event_mask, 0, 0, 0 },
        };
        // An alpha visual without its own colormap gets `BadMatch`.
        self.colormap = x11.xcb_generate_id(connection);
        _ = x11.xcb_create_colormap(connection, x11.colormap_alloc_none, self.colormap, root, visual);
        const transparent_black = 0;
        return .{
            .depth = 32,
            .visual = visual,
            .value_mask = x11.window_attribute_back_pixel | x11.window_attribute_border_pixel | x11.window_attribute_event_mask | x11.window_attribute_colormap,
            .values = .{ transparent_black, transparent_black, event_mask, self.colormap },
        };
    }

    pub const Creation = struct {
        depth: u8,
        visual: u32,
        value_mask: u32,
        /// In the order of the value mask's bits.
        values: [4]u32,
    };

    pub fn cover(self: *WindowMaterial, connection: *x11.Connection, window: x11.Window, atoms: *const x11.Atoms, size: [2]u32) void {
        if (self.alpha_visual == null) return;
        if (std.meta.eql(self.blur_region_size, @as(?[2]u32, size))) return;
        self.blur_region_size = size;
        self.blur_regions_sent += 1;
        const region = [4]u32{ 0, 0, size[0], size[1] };
        _ = x11.xcb_change_property(connection, x11.property_mode_replace, window, atoms.kde_net_wm_blur_behind_region, x11.atom_cardinal, 32, region.len, &region);
    }

    /// Call after the window is destroyed.
    pub fn deinit(self: *WindowMaterial, connection: *x11.Connection) void {
        if (self.colormap != 0) _ = x11.xcb_free_colormap(connection, self.colormap);
        self.* = .{};
    }
};

test "blur needs both the blur-behind property and a compositing manager" {
    try std.testing.expect((BlurOffers{ .blur_behind_region = true, .compositing_manager = true }).blurs());
    try std.testing.expect(!(BlurOffers{ .blur_behind_region = true }).blurs());
    try std.testing.expect(!(BlurOffers{ .compositing_manager = true }).blurs());
}
