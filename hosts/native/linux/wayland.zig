pub const Proxy = opaque {};
pub const Display = opaque {};

/// 24.8 fixed point.
pub const Fixed = i32;

pub fn fixedToFloat(value: Fixed) f32 {
    return @as(f32, @floatFromInt(value)) / 256;
}

pub const Array = extern struct {
    size: usize,
    alloc: usize,
    data: ?*anyopaque,

    /// Valid until the event's listener returns.
    pub fn slice(array: ?*const Array, comptime T: type) []const T {
        const self = array orelse return &.{};
        const data = self.data orelse return &.{};
        const items: [*]const T = @ptrCast(@alignCast(data));
        return items[0 .. self.size / @sizeOf(T)];
    }
};

pub const Message = extern struct {
    name: [*:0]const u8,
    signature: [*:0]const u8,
    types: [*]const ?*const Interface,
};

pub const Interface = extern struct {
    name: [*:0]const u8,
    version: c_int,
    method_count: c_int,
    methods: ?[*]const Message,
    event_count: c_int,
    events: ?[*]const Message,
};

pub const marshal_flag_destroy: u32 = 1;

pub extern "wayland-client" fn wl_display_connect(name: ?[*:0]const u8) callconv(.c) ?*Display;
pub extern "wayland-client" fn wl_display_disconnect(display: *Display) callconv(.c) void;
pub extern "wayland-client" fn wl_display_get_fd(display: *Display) callconv(.c) c_int;
pub extern "wayland-client" fn wl_display_roundtrip(display: *Display) callconv(.c) c_int;
pub extern "wayland-client" fn wl_display_dispatch_pending(display: *Display) callconv(.c) c_int;
pub extern "wayland-client" fn wl_display_prepare_read(display: *Display) callconv(.c) c_int;
pub extern "wayland-client" fn wl_display_read_events(display: *Display) callconv(.c) c_int;
pub extern "wayland-client" fn wl_display_cancel_read(display: *Display) callconv(.c) void;
pub extern "wayland-client" fn wl_display_flush(display: *Display) callconv(.c) c_int;
pub extern "wayland-client" fn wl_display_get_error(display: *Display) callconv(.c) c_int;
pub extern "wayland-client" fn wl_proxy_marshal_flags(proxy: *Proxy, opcode: u32, interface: ?*const Interface, version: u32, flags: u32, ...) callconv(.c) ?*Proxy;
pub extern "wayland-client" fn wl_proxy_add_listener(proxy: *Proxy, implementation: *const anyopaque, data: ?*anyopaque) callconv(.c) c_int;
pub extern "wayland-client" fn wl_proxy_destroy(proxy: *Proxy) callconv(.c) void;
pub extern "wayland-client" fn wl_proxy_get_version(proxy: *Proxy) callconv(.c) u32;

pub extern "wayland-client" const wl_registry_interface: Interface;
pub extern "wayland-client" const wl_compositor_interface: Interface;
pub extern "wayland-client" const wl_surface_interface: Interface;
pub extern "wayland-client" const wl_callback_interface: Interface;
pub extern "wayland-client" const wl_seat_interface: Interface;
pub extern "wayland-client" const wl_pointer_interface: Interface;
pub extern "wayland-client" const wl_keyboard_interface: Interface;
pub extern "wayland-client" const wl_output_interface: Interface;
pub extern "wayland-client" const wl_data_device_manager_interface: Interface;
pub extern "wayland-client" const wl_data_device_interface: Interface;
pub extern "wayland-client" const wl_data_source_interface: Interface;
pub extern "wayland-client" const wl_data_offer_interface: Interface;
pub extern "wayland-client" const wl_region_interface: Interface;
pub extern "wayland-client" const wl_shm_interface: Interface;
pub extern "wayland-client" const wl_shm_pool_interface: Interface;
pub extern "wayland-client" const wl_buffer_interface: Interface;
pub extern "wayland-client" const wl_subcompositor_interface: Interface;
pub extern "wayland-client" const wl_subsurface_interface: Interface;

pub fn displayProxy(display: *Display) *Proxy {
    return @ptrCast(display);
}

pub fn send(proxy: *Proxy, opcode: u32, arguments: anytype) void {
    _ = @call(.auto, wl_proxy_marshal_flags, .{ proxy, opcode, null, wl_proxy_get_version(proxy), 0 } ++ arguments);
}

/// Pass `no_id` where the request takes the new id.
pub fn create(proxy: *Proxy, opcode: u32, interface: *const Interface, version: u32, arguments: anytype) ?*Proxy {
    return @call(.auto, wl_proxy_marshal_flags, .{ proxy, opcode, interface, version, 0 } ++ arguments);
}

/// Also frees the proxy.
pub fn destroy(proxy: *Proxy, opcode: u32) void {
    _ = wl_proxy_marshal_flags(proxy, opcode, null, wl_proxy_get_version(proxy), marshal_flag_destroy);
}

pub const no_id: ?*anyopaque = null;

pub const display_get_registry = 1;
pub const registry_bind = 0;
pub const compositor_create_surface = 0;
pub const compositor_create_region = 1;
pub const region_destroy = 0;
pub const region_add = 1;
pub const surface_destroy = 0;
pub const surface_attach = 1;
pub const surface_damage = 2;
pub const surface_frame = 3;
pub const surface_commit = 6;
pub const surface_set_buffer_scale = 8;
pub const seat_get_pointer = 0;
pub const seat_get_keyboard = 1;
pub const seat_release = 3;
pub const pointer_set_cursor = 0;
pub const pointer_release = 1;
pub const shm_create_pool = 0;
pub const shm_pool_create_buffer = 0;
pub const shm_pool_destroy = 1;
pub const buffer_destroy = 0;
pub const subcompositor_destroy = 0;
pub const subcompositor_get_subsurface = 1;
pub const subsurface_destroy = 0;
pub const subsurface_set_position = 1;
pub const subsurface_set_desync = 5;
pub const keyboard_release = 0;

pub const seat_capability_pointer = 1;
pub const seat_capability_keyboard = 2;
pub const pointer_button_pressed = 1;
pub const pointer_axis_vertical = 0;
pub const pointer_axis_horizontal = 1;
pub const PointerAxisSource = enum(u32) { wheel, finger, continuous, wheel_tilt, _ };
/// Before it, no `frame` groups a pointer's events.
pub const pointer_frame_since = 5;
pub const axis_units_per_notch = 120;
pub const keyboard_key_pressed = 1;
pub const keymap_format_xkb_v1 = 1;

pub const data_device_manager_create_data_source = 0;
pub const data_device_manager_get_data_device = 1;
pub const data_source_offer = 0;
pub const data_source_destroy = 1;
pub const data_device_set_selection = 1;
pub const data_device_release = 2;
pub const data_offer_accept = 0;
pub const data_offer_receive = 1;
pub const data_offer_destroy = 2;
pub const data_offer_finish = 3;
pub const data_offer_set_actions = 4;
pub const data_device_manager_dnd_action_copy = 1;

pub fn bind(registry: *Proxy, name: u32, interface: *const Interface, version: u32) ?*Proxy {
    return create(registry, registry_bind, interface, version, .{ name, interface.name, version, no_id });
}

/// For an argument whose object or new id needs no interface checked.
const untyped = [_]?*const Interface{ null, null, null, null };

fn message(name: [*:0]const u8, signature: [*:0]const u8, types: []const ?*const Interface) Message {
    return .{ .name = name, .signature = signature, .types = types.ptr };
}

pub const xdg_wm_base_destroy = 0;
pub const xdg_wm_base_get_xdg_surface = 2;
pub const xdg_wm_base_pong = 3;
pub const xdg_wm_base_interface: Interface = .{
    .name = "xdg_wm_base",
    .version = XdgToplevelListener.highest_version,
    .method_count = 4,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("create_positioner", "n", &untyped),
        message("get_xdg_surface", "no", &.{ &xdg_surface_interface, &wl_surface_interface }),
        message("pong", "u", &untyped),
    },
    .event_count = 1,
    .events = &[_]Message{message("ping", "u", &untyped)},
};

pub const xdg_surface_destroy = 0;
pub const xdg_surface_get_toplevel = 1;
pub const xdg_surface_set_window_geometry = 3;
pub const xdg_surface_ack_configure = 4;
pub const xdg_surface_interface: Interface = .{
    .name = "xdg_surface",
    .version = XdgToplevelListener.highest_version,
    .method_count = 5,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("get_toplevel", "n", &.{&xdg_toplevel_interface}),
        message("get_popup", "n?oo", &untyped),
        message("set_window_geometry", "iiii", &untyped),
        message("ack_configure", "u", &untyped),
    },
    .event_count = 1,
    .events = &[_]Message{message("configure", "u", &untyped)},
};

pub const xdg_toplevel_destroy = 0;
pub const xdg_toplevel_set_title = 2;
pub const xdg_toplevel_set_app_id = 3;
pub const xdg_toplevel_show_window_menu = 4;
pub const xdg_toplevel_move = 5;
pub const xdg_toplevel_resize = 6;
pub const xdg_toplevel_set_max_size = 7;
pub const xdg_toplevel_set_min_size = 8;
pub const xdg_toplevel_set_maximized = 9;
pub const xdg_toplevel_unset_maximized = 10;
pub const xdg_toplevel_set_minimized = 13;
pub const xdg_toplevel_interface: Interface = .{
    .name = "xdg_toplevel",
    .version = XdgToplevelListener.highest_version,
    .method_count = 14,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("set_parent", "?o", &.{&xdg_toplevel_interface}),
        message("set_title", "s", &untyped),
        message("set_app_id", "s", &untyped),
        message("show_window_menu", "ouii", &.{ &wl_seat_interface, null, null, null }),
        message("move", "ou", &.{ &wl_seat_interface, null }),
        message("resize", "ouu", &.{ &wl_seat_interface, null, null }),
        message("set_max_size", "ii", &untyped),
        message("set_min_size", "ii", &untyped),
        message("set_maximized", "", &untyped),
        message("unset_maximized", "", &untyped),
        message("set_fullscreen", "?o", &.{&wl_output_interface}),
        message("unset_fullscreen", "", &untyped),
        message("set_minimized", "", &untyped),
    },
    .event_count = 4,
    .events = &[_]Message{
        message("configure", "iia", &untyped),
        message("close", "", &untyped),
        message("configure_bounds", "4ii", &untyped),
        message("wm_capabilities", "5a", &untyped),
    },
};

pub const decoration_manager_destroy = 0;
pub const decoration_manager_get_toplevel_decoration = 1;
pub const decoration_manager_interface: Interface = .{
    .name = "zxdg_decoration_manager_v1",
    .version = 1,
    .method_count = 2,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("get_toplevel_decoration", "no", &.{ &toplevel_decoration_interface, &xdg_toplevel_interface }),
    },
    .event_count = 0,
    .events = null,
};

pub const toplevel_decoration_destroy = 0;
pub const toplevel_decoration_set_mode = 1;
pub const toplevel_decoration_interface: Interface = .{
    .name = "zxdg_toplevel_decoration_v1",
    .version = 1,
    .method_count = 3,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("set_mode", "u", &untyped),
        message("unset_mode", "", &untyped),
    },
    .event_count = 1,
    .events = &[_]Message{message("configure", "u", &untyped)},
};

pub const cursor_shape_manager_destroy = 0;
pub const cursor_shape_manager_get_pointer = 1;
pub const cursor_shape_manager_interface: Interface = .{
    .name = "wp_cursor_shape_manager_v1",
    .version = 1,
    .method_count = 3,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("get_pointer", "no", &.{ &cursor_shape_device_interface, &wl_pointer_interface }),
        message("get_tablet_tool_v2", "no", &.{ &cursor_shape_device_interface, null }),
    },
    .event_count = 0,
    .events = null,
};

pub const cursor_shape_device_destroy = 0;
pub const cursor_shape_device_set_shape = 1;
pub const cursor_shape_device_interface: Interface = .{
    .name = "wp_cursor_shape_device_v1",
    .version = 1,
    .method_count = 2,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("set_shape", "uu", &untyped),
    },
    .event_count = 0,
    .events = null,
};

pub const viewporter_destroy = 0;
pub const viewporter_get_viewport = 1;
pub const viewporter_interface: Interface = .{
    .name = "wp_viewporter",
    .version = 1,
    .method_count = 2,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("get_viewport", "no", &.{ &viewport_interface, &wl_surface_interface }),
    },
    .event_count = 0,
    .events = null,
};

pub const viewport_destroy = 0;
pub const viewport_set_destination = 2;
pub const viewport_interface: Interface = .{
    .name = "wp_viewport",
    .version = 1,
    .method_count = 3,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("set_source", "ffff", &untyped),
        message("set_destination", "ii", &untyped),
    },
    .event_count = 0,
    .events = null,
};

pub const fractional_scale_manager_destroy = 0;
pub const fractional_scale_manager_get_fractional_scale = 1;
pub const fractional_scale_manager_interface: Interface = .{
    .name = "wp_fractional_scale_manager_v1",
    .version = 1,
    .method_count = 2,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("get_fractional_scale", "no", &.{ &fractional_scale_interface, &wl_surface_interface }),
    },
    .event_count = 0,
    .events = null,
};

pub const fractional_scale_destroy = 0;
pub const fractional_scale_interface: Interface = .{
    .name = "wp_fractional_scale_v1",
    .version = 1,
    .method_count = 1,
    .methods = &[_]Message{message("destroy", "", &untyped)},
    .event_count = 1,
    .events = &[_]Message{message("preferred_scale", "u", &untyped)},
};

pub const fractional_scale_denominator = 120;

pub const presentation_destroy = 0;
pub const presentation_feedback = 1;
pub const presentation_interface: Interface = .{
    .name = "wp_presentation",
    .version = 1,
    .method_count = 2,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("feedback", "on", &.{ &wl_surface_interface, &presentation_feedback_interface }),
    },
    .event_count = 1,
    .events = &[_]Message{message("clock_id", "u", &untyped)},
};

pub const presentation_feedback_interface: Interface = .{
    .name = "wp_presentation_feedback",
    .version = 1,
    .method_count = 0,
    .methods = null,
    .event_count = 3,
    .events = &[_]Message{
        message("sync_output", "o", &.{&wl_output_interface}),
        message("presented", "uuuuuuu", &untyped),
        message("discarded", "", &untyped),
    },
};

pub const text_input_manager_destroy = 0;
pub const text_input_manager_get_text_input = 1;
pub const text_input_manager_interface: Interface = .{
    .name = "zwp_text_input_manager_v3",
    .version = 1,
    .method_count = 2,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("get_text_input", "no", &.{ &text_input_interface, &wl_seat_interface }),
    },
    .event_count = 0,
    .events = null,
};

pub const text_input_destroy = 0;
pub const text_input_enable = 1;
pub const text_input_disable = 2;
pub const text_input_set_surrounding_text = 3;
pub const text_input_set_text_change_cause = 4;
pub const text_input_set_content_type = 5;
pub const text_input_set_cursor_rectangle = 6;
pub const text_input_commit = 7;
pub const text_input_interface: Interface = .{
    .name = "zwp_text_input_v3",
    .version = 1,
    .method_count = 8,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("enable", "", &untyped),
        message("disable", "", &untyped),
        message("set_surrounding_text", "sii", &untyped),
        message("set_text_change_cause", "u", &untyped),
        message("set_content_type", "uu", &untyped),
        message("set_cursor_rectangle", "iiii", &untyped),
        message("commit", "", &untyped),
    },
    .event_count = 6,
    .events = &[_]Message{
        message("enter", "o", &.{&wl_surface_interface}),
        message("leave", "o", &.{&wl_surface_interface}),
        message("preedit_string", "?sii", &untyped),
        message("commit_string", "?s", &untyped),
        message("delete_surrounding_text", "uu", &untyped),
        message("done", "u", &untyped),
    },
};

pub const background_effect_manager_destroy = 0;
pub const background_effect_manager_get_background_effect = 1;
pub const background_effect_capability_blur = 1;
pub const background_effect_manager_interface: Interface = .{
    .name = "ext_background_effect_manager_v1",
    .version = 1,
    .method_count = 2,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("get_background_effect", "no", &.{ &background_effect_interface, &wl_surface_interface }),
    },
    .event_count = 1,
    .events = &[_]Message{message("capabilities", "u", &untyped)},
};

pub const background_effect_destroy = 0;
pub const background_effect_set_blur_region = 1;
pub const background_effect_interface: Interface = .{
    .name = "ext_background_effect_surface_v1",
    .version = 1,
    .method_count = 2,
    .methods = &[_]Message{
        message("destroy", "", &untyped),
        message("set_blur_region", "?o", &.{&wl_region_interface}),
    },
    .event_count = 0,
    .events = null,
};

pub const kde_blur_manager_create = 0;
pub const kde_blur_manager_unset = 1;
pub const kde_blur_manager_interface: Interface = .{
    .name = "org_kde_kwin_blur_manager",
    .version = 1,
    .method_count = 2,
    .methods = &[_]Message{
        message("create", "no", &.{ &kde_blur_interface, &wl_surface_interface }),
        message("unset", "o", &.{&wl_surface_interface}),
    },
    .event_count = 0,
    .events = null,
};

pub const kde_blur_commit = 0;
pub const kde_blur_set_region = 1;
pub const kde_blur_release = 2;
pub const kde_blur_interface: Interface = .{
    .name = "org_kde_kwin_blur",
    .version = 1,
    .method_count = 3,
    .methods = &[_]Message{
        message("commit", "", &untyped),
        message("set_region", "?o", &.{&wl_region_interface}),
        message("release", "", &untyped),
    },
    .event_count = 0,
    .events = null,
};

pub const RegistryListener = extern struct {
    global: *const fn (?*anyopaque, ?*Proxy, u32, [*:0]const u8, u32) callconv(.c) void,
    global_remove: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const XdgWmBaseListener = extern struct {
    ping: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const XdgSurfaceListener = extern struct {
    configure: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const XdgToplevelListener = extern struct {
    /// The first to report a suspended window.
    pub const highest_version = 6;

    configure: *const fn (?*anyopaque, ?*Proxy, i32, i32, ?*Array) callconv(.c) void,
    close: *const fn (?*anyopaque, ?*Proxy) callconv(.c) void,
    configure_bounds: *const fn (?*anyopaque, ?*Proxy, i32, i32) callconv(.c) void,
    wm_capabilities: *const fn (?*anyopaque, ?*Proxy, ?*Array) callconv(.c) void,
};

pub const CallbackListener = extern struct {
    done: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const BufferListener = extern struct {
    release: *const fn (?*anyopaque, ?*Proxy) callconv(.c) void,
};

pub const SurfaceListener = extern struct {
    pub const highest_version = 6;

    enter: *const fn (?*anyopaque, ?*Proxy, ?*Proxy) callconv(.c) void,
    leave: *const fn (?*anyopaque, ?*Proxy, ?*Proxy) callconv(.c) void,
    preferred_buffer_scale: *const fn (?*anyopaque, ?*Proxy, i32) callconv(.c) void,
    preferred_buffer_transform: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const SeatListener = extern struct {
    /// The first to report a wheel's fractions of a notch.
    pub const highest_version = 8;

    capabilities: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
    name: *const fn (?*anyopaque, ?*Proxy, [*:0]const u8) callconv(.c) void,
};

pub const PointerListener = extern struct {
    pub const highest_version = SeatListener.highest_version;

    enter: *const fn (?*anyopaque, ?*Proxy, u32, ?*Proxy, Fixed, Fixed) callconv(.c) void,
    leave: *const fn (?*anyopaque, ?*Proxy, u32, ?*Proxy) callconv(.c) void,
    motion: *const fn (?*anyopaque, ?*Proxy, u32, Fixed, Fixed) callconv(.c) void,
    button: *const fn (?*anyopaque, ?*Proxy, u32, u32, u32, u32) callconv(.c) void,
    axis: *const fn (?*anyopaque, ?*Proxy, u32, u32, Fixed) callconv(.c) void,
    frame: *const fn (?*anyopaque, ?*Proxy) callconv(.c) void,
    axis_source: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
    axis_stop: *const fn (?*anyopaque, ?*Proxy, u32, u32) callconv(.c) void,
    axis_discrete: *const fn (?*anyopaque, ?*Proxy, u32, i32) callconv(.c) void,
    axis_value120: *const fn (?*anyopaque, ?*Proxy, u32, i32) callconv(.c) void,
};

pub const KeyboardListener = extern struct {
    pub const highest_version = SeatListener.highest_version;

    keymap: *const fn (?*anyopaque, ?*Proxy, u32, i32, u32) callconv(.c) void,
    enter: *const fn (?*anyopaque, ?*Proxy, u32, ?*Proxy, ?*Array) callconv(.c) void,
    leave: *const fn (?*anyopaque, ?*Proxy, u32, ?*Proxy) callconv(.c) void,
    key: *const fn (?*anyopaque, ?*Proxy, u32, u32, u32, u32) callconv(.c) void,
    modifiers: *const fn (?*anyopaque, ?*Proxy, u32, u32, u32, u32, u32) callconv(.c) void,
    repeat_info: *const fn (?*anyopaque, ?*Proxy, i32, i32) callconv(.c) void,
};

pub const ToplevelDecorationListener = extern struct {
    configure: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const FractionalScaleListener = extern struct {
    preferred_scale: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const PresentationListener = extern struct {
    clock_id: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const PresentationFeedbackListener = extern struct {
    sync_output: *const fn (?*anyopaque, ?*Proxy, ?*Proxy) callconv(.c) void,
    presented: *const fn (?*anyopaque, ?*Proxy, seconds_high: u32, seconds_low: u32, nanoseconds: u32, refresh_nanoseconds_or_zero: u32, sequence_high: u32, sequence_low: u32, flags: u32) callconv(.c) void,
    discarded: *const fn (?*anyopaque, ?*Proxy) callconv(.c) void,
};

pub const BackgroundEffectManagerListener = extern struct {
    capabilities: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const DataDeviceListener = extern struct {
    data_offer: *const fn (?*anyopaque, ?*Proxy, ?*Proxy) callconv(.c) void,
    enter: *const fn (?*anyopaque, ?*Proxy, u32, ?*Proxy, Fixed, Fixed, ?*Proxy) callconv(.c) void,
    leave: *const fn (?*anyopaque, ?*Proxy) callconv(.c) void,
    motion: *const fn (?*anyopaque, ?*Proxy, u32, Fixed, Fixed) callconv(.c) void,
    drop: *const fn (?*anyopaque, ?*Proxy) callconv(.c) void,
    selection: *const fn (?*anyopaque, ?*Proxy, ?*Proxy) callconv(.c) void,
};

pub const DataOfferListener = extern struct {
    pub const highest_version = 3;

    offer: *const fn (?*anyopaque, ?*Proxy, [*:0]const u8) callconv(.c) void,
    source_actions: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
    action: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const DataSourceListener = extern struct {
    pub const highest_version = 3;

    target: *const fn (?*anyopaque, ?*Proxy, ?[*:0]const u8) callconv(.c) void,
    send: *const fn (?*anyopaque, ?*Proxy, [*:0]const u8, i32) callconv(.c) void,
    cancelled: *const fn (?*anyopaque, ?*Proxy) callconv(.c) void,
    dnd_drop_performed: *const fn (?*anyopaque, ?*Proxy) callconv(.c) void,
    dnd_finished: *const fn (?*anyopaque, ?*Proxy) callconv(.c) void,
    action: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub const TextInputListener = extern struct {
    pub const highest_version = 1;

    enter: *const fn (?*anyopaque, ?*Proxy, ?*Proxy) callconv(.c) void,
    leave: *const fn (?*anyopaque, ?*Proxy, ?*Proxy) callconv(.c) void,
    preedit_string: *const fn (?*anyopaque, ?*Proxy, ?[*:0]const u8, i32, i32) callconv(.c) void,
    commit_string: *const fn (?*anyopaque, ?*Proxy, ?[*:0]const u8) callconv(.c) void,
    delete_surrounding_text: *const fn (?*anyopaque, ?*Proxy, u32, u32) callconv(.c) void,
    done: *const fn (?*anyopaque, ?*Proxy, u32) callconv(.c) void,
};

pub fn addListener(proxy: *Proxy, listener: anytype, data: *anyopaque) void {
    _ = wl_proxy_add_listener(proxy, listener, data);
}
