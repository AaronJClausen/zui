const std = @import("std");

const Proxy = opaque {};
const EventQueue = opaque {};

const Interface = extern struct {
    name: [*:0]const u8,
    version: c_int,
    method_count: c_int,
    methods: ?[*]const Message,
    event_count: c_int,
    events: ?[*]const Message,
};

const Message = extern struct {
    name: [*:0]const u8,
    signature: [*:0]const u8,
    types: [*]const ?*const Interface,
};

const Client = struct {
    wl_display_create_queue: *const fn (display: *Proxy) callconv(.c) ?*EventQueue,
    wl_event_queue_destroy: *const fn (queue: *EventQueue) callconv(.c) void,
    wl_display_prepare_read_queue: *const fn (display: *Proxy, queue: *EventQueue) callconv(.c) c_int,
    wl_display_dispatch_queue_pending: *const fn (display: *Proxy, queue: *EventQueue) callconv(.c) c_int,
    wl_display_read_events: *const fn (display: *Proxy) callconv(.c) c_int,
    wl_display_cancel_read: *const fn (display: *Proxy) callconv(.c) void,
    wl_display_flush: *const fn (display: *Proxy) callconv(.c) c_int,
    wl_display_get_fd: *const fn (display: *Proxy) callconv(.c) c_int,
    wl_display_get_error: *const fn (display: *Proxy) callconv(.c) c_int,
    wl_proxy_create_wrapper: *const fn (proxy: *Proxy) callconv(.c) ?*Proxy,
    wl_proxy_wrapper_destroy: *const fn (wrapper: *Proxy) callconv(.c) void,
    wl_proxy_set_queue: *const fn (proxy: *Proxy, queue: ?*EventQueue) callconv(.c) void,
    wl_proxy_marshal_flags: *const fn (proxy: *Proxy, opcode: u32, interface: ?*const Interface, version: u32, flags: u32, ...) callconv(.c) ?*Proxy,
    wl_proxy_add_listener: *const fn (proxy: *Proxy, implementation: *const anyopaque, data: ?*anyopaque) callconv(.c) c_int,
    wl_proxy_destroy: *const fn (proxy: *Proxy) callconv(.c) void,
    wl_registry_interface: *const Interface,
    wl_callback_interface: *const Interface,
};

const display_sync = 0;
const display_get_registry = 1;
const registry_bind = 0;
const destroy_request = 0;
const color_manager_get_surface_feedback = 3;
const feedback_get_preferred = 1;
const image_description_get_information = 1;
const marshal_flag_destroy = 1;

const bound_version = 1;
const answer_timeout_milliseconds = 1000;
const poll_step_milliseconds = 50;

const no_types: [8]?*const Interface = @splat(null);

fn message(name: [*:0]const u8, signature: [*:0]const u8) Message {
    return .{ .name = name, .signature = signature, .types = &no_types };
}

fn interface(name: [*:0]const u8, methods: []const Message, events: []const Message) Interface {
    return .{ .name = name, .version = bound_version, .method_count = @intCast(methods.len), .methods = methods.ptr, .event_count = @intCast(events.len), .events = events.ptr };
}

const color_manager_methods = [_]Message{
    message("destroy", ""),
    message("get_output", "no"),
    message("get_surface", "no"),
    message("get_surface_feedback", "no"),
    message("create_icc_creator", "n"),
    message("create_parametric_creator", "n"),
    message("create_windows_scrgb", "n"),
};
const color_manager_events = [_]Message{
    message("supported_intent", "u"),
    message("supported_feature", "u"),
    message("supported_tf_named", "u"),
    message("supported_primaries_named", "u"),
    message("done", ""),
};
const feedback_methods = [_]Message{ message("destroy", ""), message("get_preferred", "n"), message("get_preferred_parametric", "n") };
const feedback_events = [_]Message{message("preferred_changed", "u")};
const image_description_methods = [_]Message{ message("destroy", ""), message("get_information", "n") };
const image_description_events = [_]Message{ message("failed", "us"), message("ready", "u") };
const information_events = [_]Message{
    message("done", ""),
    message("icc_file", "hu"),
    message("primaries", "iiiiiiii"),
    message("primaries_named", "u"),
    message("tf_power", "u"),
    message("tf_named", "u"),
    message("luminances", "uuu"),
    message("target_primaries", "iiiiiiii"),
    message("target_luminance", "uu"),
    message("target_max_cll", "u"),
    message("target_max_fall", "u"),
};

const color_manager_interface = interface("wp_color_manager_v1", &color_manager_methods, &color_manager_events);
const feedback_interface = interface("wp_color_management_surface_feedback_v1", &feedback_methods, &feedback_events);
const image_description_interface = interface("wp_image_description_v1", &image_description_methods, &image_description_events);
const information_interface = interface("wp_image_description_info_v1", &.{}, &information_events);

const RegistryListener = extern struct {
    global: *const fn (data: ?*anyopaque, registry: *Proxy, name: u32, interface: [*:0]const u8, version: u32) callconv(.c) void,
    global_remove: *const fn (data: ?*anyopaque, registry: *Proxy, name: u32) callconv(.c) void,
};

const CallbackListener = extern struct {
    done: *const fn (data: ?*anyopaque, callback: *Proxy, serial: u32) callconv(.c) void,
};

const ImageDescriptionListener = extern struct {
    failed: *const fn (data: ?*anyopaque, description: *Proxy, cause: u32, explanation: [*:0]const u8) callconv(.c) void,
    ready: *const fn (data: ?*anyopaque, description: *Proxy, identity: u32) callconv(.c) void,
};

const InformationListener = extern struct {
    done: *const fn (data: ?*anyopaque, information: *Proxy) callconv(.c) void,
    icc_file: *const fn (data: ?*anyopaque, information: *Proxy, icc: i32, size: u32) callconv(.c) void,
    primaries: *const fn (data: ?*anyopaque, information: *Proxy, r_x: i32, r_y: i32, g_x: i32, g_y: i32, b_x: i32, b_y: i32, w_x: i32, w_y: i32) callconv(.c) void,
    primaries_named: *const fn (data: ?*anyopaque, information: *Proxy, value: u32) callconv(.c) void,
    tf_power: *const fn (data: ?*anyopaque, information: *Proxy, value: u32) callconv(.c) void,
    tf_named: *const fn (data: ?*anyopaque, information: *Proxy, value: u32) callconv(.c) void,
    luminances: *const fn (data: ?*anyopaque, information: *Proxy, min: u32, max: u32, reference: u32) callconv(.c) void,
    target_primaries: *const fn (data: ?*anyopaque, information: *Proxy, r_x: i32, r_y: i32, g_x: i32, g_y: i32, b_x: i32, b_y: i32, w_x: i32, w_y: i32) callconv(.c) void,
    target_luminance: *const fn (data: ?*anyopaque, information: *Proxy, min: u32, max: u32) callconv(.c) void,
    target_max_cll: *const fn (data: ?*anyopaque, information: *Proxy, value: u32) callconv(.c) void,
    target_max_fall: *const fn (data: ?*anyopaque, information: *Proxy, value: u32) callconv(.c) void,
};

const ColorManagerGlobal = struct { name: ?u32 = null };

fn onGlobal(data: ?*anyopaque, _: *Proxy, name: u32, interface_name: [*:0]const u8, _: u32) callconv(.c) void {
    const found: *ColorManagerGlobal = @ptrCast(@alignCast(data.?));
    if (std.mem.eql(u8, std.mem.span(interface_name), std.mem.span(color_manager_interface.name))) found.name = name;
}
fn onGlobalRemove(_: ?*anyopaque, _: *Proxy, _: u32) callconv(.c) void {}
fn onSyncDone(data: ?*anyopaque, _: *Proxy, _: u32) callconv(.c) void {
    const done: *bool = @ptrCast(@alignCast(data.?));
    done.* = true;
}

const DescriptionOutcome = enum { waiting, ready, failed };
fn onDescriptionFailed(data: ?*anyopaque, _: *Proxy, _: u32, _: [*:0]const u8) callconv(.c) void {
    const outcome: *DescriptionOutcome = @ptrCast(@alignCast(data.?));
    outcome.* = .failed;
}
fn onDescriptionReady(data: ?*anyopaque, _: *Proxy, _: u32) callconv(.c) void {
    const outcome: *DescriptionOutcome = @ptrCast(@alignCast(data.?));
    outcome.* = .ready;
}

const Information = struct { done: bool = false, reference_luminance: ?u32 = null };
fn onInformationDone(data: ?*anyopaque, _: *Proxy) callconv(.c) void {
    const information: *Information = @ptrCast(@alignCast(data.?));
    information.done = true;
}
fn onIccFile(_: ?*anyopaque, _: *Proxy, icc: i32, _: u32) callconv(.c) void {
    _ = std.c.close(icc);
}
fn onLuminances(data: ?*anyopaque, _: *Proxy, _: u32, _: u32, reference: u32) callconv(.c) void {
    const information: *Information = @ptrCast(@alignCast(data.?));
    information.reference_luminance = reference;
}
fn ignoreChromaticities(_: ?*anyopaque, _: *Proxy, _: i32, _: i32, _: i32, _: i32, _: i32, _: i32, _: i32, _: i32) callconv(.c) void {}
fn ignoreValue(_: ?*anyopaque, _: *Proxy, _: u32) callconv(.c) void {}
fn ignoreRange(_: ?*anyopaque, _: *Proxy, _: u32, _: u32) callconv(.c) void {}

const registry_listener: RegistryListener = .{ .global = onGlobal, .global_remove = onGlobalRemove };
const callback_listener: CallbackListener = .{ .done = onSyncDone };
const image_description_listener: ImageDescriptionListener = .{ .failed = onDescriptionFailed, .ready = onDescriptionReady };
const information_listener: InformationListener = .{
    .done = onInformationDone,
    .icc_file = onIccFile,
    .primaries = ignoreChromaticities,
    .primaries_named = ignoreValue,
    .tf_power = ignoreValue,
    .tf_named = ignoreValue,
    .luminances = onLuminances,
    .target_primaries = ignoreChromaticities,
    .target_luminance = ignoreRange,
    .target_max_cll = ignoreValue,
    .target_max_fall = ignoreValue,
};

/// The color manager's feedback on one surface of a host's display, on
/// event queues of its own so the host's queue is never dispatched. It
/// holds no pointer into itself, so it may be moved.
pub const SurfaceFeedback = struct {
    library: std.DynLib,
    client: Client,
    display: *Proxy,
    surface: *anyopaque,
    reading_queue: *EventQueue,
    display_on_reading_queue: *Proxy,
    color_manager: ?*Proxy = null,
    feedback_queue: ?*EventQueue = null,
    feedback: ?*Proxy = null,

    /// Null where libwayland-client does not load or a request fails.
    pub fn open(display: *anyopaque, surface: *anyopaque) ?SurfaceFeedback {
        var library = std.DynLib.openZ("libwayland-client.so.0") catch return null;
        var client: Client = undefined;
        inline for (@typeInfo(Client).@"struct".fields) |field| {
            @field(client, field.name) = library.lookup(field.type, field.name) orelse {
                library.close();
                return null;
            };
        }
        const host_display: *Proxy = @ptrCast(display);
        const reading_queue = client.wl_display_create_queue(host_display) orelse {
            library.close();
            return null;
        };
        const display_on_reading_queue = client.wl_proxy_create_wrapper(host_display) orelse {
            client.wl_event_queue_destroy(reading_queue);
            library.close();
            return null;
        };
        client.wl_proxy_set_queue(display_on_reading_queue, reading_queue);
        return .{ .library = library, .client = client, .display = host_display, .surface = surface, .reading_queue = reading_queue, .display_on_reading_queue = display_on_reading_queue };
    }

    pub fn close(self: *SurfaceFeedback) void {
        const client = &self.client;
        if (self.feedback) |feedback| destroy(client, feedback);
        if (self.color_manager) |color_manager| destroy(client, color_manager);
        client.wl_proxy_wrapper_destroy(self.display_on_reading_queue);
        _ = client.wl_display_flush(self.display);
        if (self.feedback_queue) |queue| client.wl_event_queue_destroy(queue);
        client.wl_event_queue_destroy(self.reading_queue);
        self.library.close();
    }

    /// Binds the color manager and asks for the surface's feedback, once.
    pub fn bind(self: *SurfaceFeedback) error{ NoColorManager, Unanswered }!void {
        const client = &self.client;
        const registry = client.wl_proxy_marshal_flags(self.display_on_reading_queue, display_get_registry, client.wl_registry_interface, 1, 0, @as(?*anyopaque, null)) orelse return error.Unanswered;
        defer client.wl_proxy_destroy(registry);
        var found: ColorManagerGlobal = .{};
        _ = client.wl_proxy_add_listener(registry, &registry_listener, &found);
        try self.roundtrip();
        const name = found.name orelse return error.NoColorManager;
        const color_manager = client.wl_proxy_marshal_flags(registry, registry_bind, &color_manager_interface, bound_version, 0, name, color_manager_interface.name, @as(u32, bound_version), @as(?*anyopaque, null)) orelse return error.Unanswered;
        self.color_manager = color_manager;
        const feedback_queue = client.wl_display_create_queue(self.display) orelse return error.Unanswered;
        self.feedback_queue = feedback_queue;
        const feedback = client.wl_proxy_marshal_flags(color_manager, color_manager_get_surface_feedback, &feedback_interface, bound_version, 0, @as(?*anyopaque, null), self.surface) orelse return error.Unanswered;
        client.wl_proxy_set_queue(feedback, feedback_queue);
        self.feedback = feedback;
    }

    /// Whether the compositor has said the surface's preferred image
    /// description changed since the last call; it reads nothing from the
    /// connection, as the host's reads queue the feedback's events.
    pub fn preferredChanged(self: *SurfaceFeedback) bool {
        const queue = self.feedback_queue orelse return false;
        return self.client.wl_display_dispatch_queue_pending(self.display, queue) > 0;
    }

    /// The reference white of the surface's preferred image description, in
    /// cd/m², or null where the description has none.
    pub fn readReferenceLuminance(self: *SurfaceFeedback) error{Unanswered}!?u32 {
        const client = &self.client;
        const feedback = self.feedback orelse return error.Unanswered;
        const description = client.wl_proxy_marshal_flags(feedback, feedback_get_preferred, &image_description_interface, bound_version, 0, @as(?*anyopaque, null)) orelse return error.Unanswered;
        defer destroy(client, description);
        client.wl_proxy_set_queue(description, self.reading_queue);
        var outcome: DescriptionOutcome = .waiting;
        _ = client.wl_proxy_add_listener(description, &image_description_listener, &outcome);
        try self.waitFor(&outcome, .waiting);
        if (outcome == .failed) return null;
        const information_proxy = client.wl_proxy_marshal_flags(description, image_description_get_information, &information_interface, bound_version, 0, @as(?*anyopaque, null)) orelse return error.Unanswered;
        defer client.wl_proxy_destroy(information_proxy);
        var information: Information = .{};
        _ = client.wl_proxy_add_listener(information_proxy, &information_listener, &information);
        try self.waitFor(&information.done, false);
        return information.reference_luminance;
    }

    fn destroy(client: *const Client, proxy: *Proxy) void {
        _ = client.wl_proxy_marshal_flags(proxy, destroy_request, null, bound_version, marshal_flag_destroy);
    }

    fn roundtrip(self: *SurfaceFeedback) error{Unanswered}!void {
        const client = &self.client;
        const callback = client.wl_proxy_marshal_flags(self.display_on_reading_queue, display_sync, client.wl_callback_interface, 1, 0, @as(?*anyopaque, null)) orelse return error.Unanswered;
        defer client.wl_proxy_destroy(callback);
        var done = false;
        _ = client.wl_proxy_add_listener(callback, &callback_listener, &done);
        try self.waitFor(&done, false);
    }

    /// Dispatches the reading queue until `answer` is no longer `unanswered`.
    fn waitFor(self: *SurfaceFeedback, answer: anytype, unanswered: @TypeOf(answer.*)) error{Unanswered}!void {
        const client = &self.client;
        var waited_milliseconds: u32 = 0;
        while (true) {
            if (client.wl_display_get_error(self.display) != 0) return error.Unanswered;
            if (client.wl_display_dispatch_queue_pending(self.display, self.reading_queue) < 0) return error.Unanswered;
            if (answer.* != unanswered) return;
            while (client.wl_display_prepare_read_queue(self.display, self.reading_queue) != 0) {
                if (client.wl_display_dispatch_queue_pending(self.display, self.reading_queue) < 0) return error.Unanswered;
            }
            _ = client.wl_display_flush(self.display);
            var descriptors = [_]std.posix.pollfd{.{ .fd = client.wl_display_get_fd(self.display), .events = std.posix.POLL.IN, .revents = 0 }};
            const ready = std.posix.poll(&descriptors, poll_step_milliseconds) catch 0;
            if (ready == 0) {
                client.wl_display_cancel_read(self.display);
                waited_milliseconds += poll_step_milliseconds;
                if (waited_milliseconds >= answer_timeout_milliseconds) return error.Unanswered;
                continue;
            }
            if (client.wl_display_read_events(self.display) < 0) return error.Unanswered;
        }
    }
};
