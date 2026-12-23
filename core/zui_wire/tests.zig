const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_async = @import("zui_async");
const zui_testing = @import("zui_testing");
const zui_wire = @import("zui_wire.zig");

const testing = std.testing;

const Text = zui_testing.FixedMetricsText(u16);
const small_limits: zui.Limits = .{ .max_elements = 64, .max_text_bytes = 1024, .max_render_commands = 64, .measure_cache_entries = 64, .string_cache_entries = 64, .max_events_per_frame = every_event.len };

const Stream = struct {
    out: std.Io.Writer.Allocating,

    fn init() Stream {
        return .{ .out = .init(testing.allocator) };
    }

    fn deinit(self: *Stream) void {
        self.out.deinit();
    }

    fn writer(self: *Stream) *std.Io.Writer {
        return &self.out.writer;
    }

    fn reader(self: *Stream) std.Io.Reader {
        return .fixed(self.out.written());
    }
};

fn at(milliseconds: u64) zui.Instant {
    return .fromNanoseconds(milliseconds * std.time.ns_per_ms);
}

const EventsUi = zui.Context(.{ .limits = small_limits, .Text = Text });

const pen: zui.Pointer = .{ .id = @enumFromInt(3), .kind = .pen, .position = .{ 12.5, -4 }, .at = at(7), .buttons = .of(&.{ .primary, .secondary }), .modifiers = .{ .alt = true }, .pressure = 0.25, .tilt = .{ 0.1, -0.2 }, .twist = 1.5, .contact = .{ 2, 3 } };
const every_event = [_]zui.Event{
    .{ .pointer_down = .{ .pointer = pen, .button = .secondary } },
    .{ .pointer_down = .{ .pointer = pen, .button = @enumFromInt(9) } },
    .{ .pointer_up = .{ .pointer = pen } },
    .{ .pointer_move = .{ .pointer = pen, .relative = .{ .delta = .{ -3, 0.5 }, .accelerated = true } } },
    .{ .pointer_cancel = pen.id },
    .{ .pointer_leave = .mouse },
    .{ .wheel = .{ .position = .{ 1, 2 }, .delta = .{ 0, -1.5 }, .unit = .steps, .phase = .momentum, .device = .touchpad, .modifiers = .{ .control = true }, .at = at(8) } },
    .{ .key_down = .{ .key = .z, .physical = .key_w, .modifiers = .{ .control = true, .shift = true }, .repeat = true, .scancode = 0x2c, .at = at(9) } },
    .{ .key_up = .{ .key = .unidentified, .scancode = 0xe05b, .at = at(10) } },
    .{ .key_down = .{ .key = .numpad_enter, .physical = .numpad_enter, .modifiers = .{ .alt_graph = true, .caps_lock = true, .num_lock = true }, .at = at(10) } },
    .{ .text = "héllo" },
    .{ .os_gesture = .{ .kind = .pinch, .phase = .changed, .position = .{ 5, 6 }, .fingers = 2, .scale = 1.5, .rotation = 0.25, .translation = .{ 1, -1 }, .modifiers = .{ .control = true }, .at = at(10) } },
    .{ .composition = .{ .field = 0xfeed, .text = "かな", .caret = 3, .target = .{ 0, 3 }, .replace = .{ 2, 4 }, .at = at(10) } },
    .{ .text_edit = .{ .field = 0xfeed, .revision = 7, .replace = .{ 1, 3 }, .text = "é", .selection = .{ 3, 3 }, .at = at(10) } },
    .{ .gamepad = .{ .pad = @enumFromInt(1), .change = .{ .connected = .{ .vendor = 0x45e, .product = 0x2ea, .standard = true, .rumble = true } }, .at = at(10) } },
    .{ .gamepad = .{ .pad = @enumFromInt(1), .change = .{ .axis = .{ .axis = .left_y, .value = -0.5 } }, .at = at(10) } },
    .{ .gamepad = .{ .pad = @enumFromInt(1), .change = .disconnected, .at = at(10) } },
    .{ .drag_over = .{ .phase = .moved, .position = .{ 3, 4 }, .kinds = .initMany(&.{ .path, .uri }), .at = at(10) } },
    .{ .data_dropped = .{ .position = .{ 30, 40 }, .items = "\x00/a.png\x00\x03https://example.com/\x00", .at = at(11) } },
    .{ .popup_placed = .{ .id = 0xabc, .origin = .{ 10, 20 }, .size = .{ 100, 50 } } },
    .{ .popup_closed = 0xabc },
    .{ .environment = .{ .theme = .dark } },
    .{ .environment = .{ .contrast = .high } },
    .{ .environment = .{ .reduced_motion = true } },
    .{ .environment = .{ .reduced_transparency = true } },
    .{ .environment = .{ .text_scale = 1.25 } },
    .{ .environment = .{ .locale = zui.Locale.parse("fr-CA") catch unreachable } },
    .{ .environment = .{ .direction = .right_to_left } },
    .{ .environment = .{ .hdr_headroom = 4 } },
    .{ .environment = .{ .power = .saver } },
    .{ .environment = .{ .window_focused = false } },
    .{ .environment = .{ .system_material = true } },
    .{ .environment = .{ .system_material_range = .{ .darkest = .rgb(0x101010), .lightest = .rgb(0x303050) } } },
    .{ .environment = .{ .custom_title_bar = true } },
    .{ .environment = .{ .window_state = .fullscreen } },
    .{ .environment = .{ .accent = .rgb(0x3366ff) } },
    .{ .environment = .{ .double_click_seconds = 0.5 } },
    .{ .environment = .{ .double_click_distance = 4 } },
    .{ .environment = .{ .wheel_scroll = .page } },
    .{ .environment = .{ .hour_cycle = .h23 } },
    .{ .environment = .{ .first_weekday = .sunday } },
    .{ .environment = .{ .ui_font = .{ .family = "Adwaita Sans", .size = 15 } } },
    .{ .environment = .{ .popup_surfaces = true } },
    .{ .environment = .{ .pointer_lock = .locked } },
    .{ .environment = .{ .safe_area = .{ .top = 44, .right = 1, .bottom = 34, .left = 2 } } },
    .{ .environment = .{ .keyboard_area = .{ .x = 0, .y = 400, .width = 800, .height = 200 } } },
    .{ .environment = .{ .pointing = .{ .fine = false, .hover = false, .any_coarse = true } } },
    .{ .environment = .{ .device = .handheld } },
    .{ .environment = .{ .device_mode = .console } },
    .{ .environment = .{ .idiom_choice = .controller } },
    .{ .environment = .{ .viewing_distance = .room } },
    .{ .environment = .{ .fold = .{ .area = .{ .x = 400, .width = 20, .height = 600 }, .half_open = true, .separates = true } } },
    .{ .environment = .{ .monitors = .{ .count = 3, .current = @enumFromInt(2) } } },
    .{ .environment = .{ .assistive_technology = true } },
    .{ .environment = .{ .drag_threshold = 4 } },
    .{ .environment = .{ .long_press_seconds = 0.6 } },
    .{ .environment = .{ .caret_blink_seconds = 0.53 } },
    .{ .environment = .{ .key_repeat_delay_seconds = 0.25 } },
    .{ .environment = .{ .key_repeat_interval_seconds = 0.02 } },
    .{ .environment = .{ .scroll_bars = .overlay } },
    .{ .environment = .{ .reduced_motion_choice = .most } },
    .{ .lifecycle = .terminate_requested },
    .{ .lifecycle = .background },
    .{ .action = .{ .target = 0x5a5a_0000_1234_abcd, .action = .{ .scroll = .{ 0, -40 } } } },
    .redraw,
};

test "every kind of event round-trips, with each record's parameters written as changes" {
    for (std.meta.tags(std.meta.Tag(zui.Event))) |kind| {
        for (every_event) |event| {
            if (std.meta.activeTag(event) == kind) break;
        } else return error.EventKindNotCovered;
    }
    for (std.meta.tags(std.meta.Tag(zui.EnvironmentChange))) |kind| {
        for (every_event) |event| {
            if (event == .environment and std.meta.activeTag(event.environment) == kind) break;
        } else return error.EnvironmentChangeNotCovered;
    }

    const records = [_]EventsUi.FrameRecord{
        .{ .params = .{ .now = at(16), .viewport = .{ 800, 600 }, .scale = @splat(1.5), .zoom = 1.25, .predicted = at(24) }, .events = &every_event, .origin_starts = .{ .application = 3, .agent = 9 } },
        .{ .params = .{ .now = at(32), .viewport = .{ 800, 600 }, .scale = @splat(1.5), .zoom = 1.25 } },
        .{ .params = .{ .now = at(48), .viewport = .{ 640, 480 }, .scale = @splat(2), .zoom = 1 }, .events = every_event[10..11], .origin_starts = .{ .application = 0 } },
        .{ .params = .{ .now = at(1), .viewport = .{ 640, 480 }, .scale = @splat(2), .zoom = 1 } },
    };
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EventsUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try zui_wire.writeHeader(stream.writer(), null);
    var sizes: [records.len]usize = undefined;
    for (&records, &sizes) |*record, *size| {
        const before = stream.out.written().len;
        try encoder.writeRecord(stream.writer(), record);
        size.* = stream.out.written().len - before;
    }
    try testing.expect(sizes[1] <= 7);

    var reader = stream.reader();
    try zui_wire.readHeader(&reader, null);
    var decoder: zui_wire.Decoder(EventsUi) = try .init(testing.allocator, .of(EventsUi));
    defer decoder.deinit(testing.allocator);
    for (&records) |*record| {
        const message = (try decoder.next(&reader)).?;
        try testing.expectEqualDeep(record.*, message.record.*);
    }
    try testing.expectEqual(null, try decoder.next(&reader));
}

const Catalog = struct {
    number: u32,
    title: []const u8,

    var known = [_]Catalog{ .{ .number = 0, .title = "shoes" }, .{ .number = 1, .title = "hats" } };
};

const CatalogDelivery = struct {
    catalog: ?*const Catalog,

    pub fn zuiSerialize(self: *const CatalogDelivery, serializer: anytype) !void {
        try serializer.write(if (self.catalog) |catalog| catalog.number else null);
    }

    pub fn zuiDeserialize(deserializer: anytype) !CatalogDelivery {
        const number = try deserializer.read(?u32) orelse return .{ .catalog = null };
        if (number >= Catalog.known.len) return error.UnknownCatalog;
        return .{ .catalog = &Catalog.known[number] };
    }
};

const CatalogSource = struct {
    pub const Delivery = CatalogDelivery;
    pub const View = ?*const Catalog;

    received: Delivery = .{ .catalog = null },

    pub fn zuiSwap(_: *CatalogSource) void {}

    pub fn zuiView(self: *CatalogSource) View {
        return self.received.catalog;
    }

    pub fn zuiDelivery(self: *const CatalogSource, delivery: *Delivery) void {
        delivery.* = self.received;
    }

    pub fn zuiInject(self: *CatalogSource, delivery: *const Delivery) void {
        self.received = delivery.*;
    }
};

const LoadError = error{ NotFound, Canceled };

const DeliveringSources = struct {
    battery: zui_async.Latest(f32) = .{},
    log: zui_async.Stream(u32, .{ .capacity = 8 }) = .{},
    export_job: zui_async.Task(LoadError!u64, .{ .Progress = f32 }) = .{},
    thumbnails: zui_async.KeyedLoads(u64, LoadError!u32, .{ .capacity = 4 }) = .{},
    catalog: CatalogSource = .{},
    theme_files: zui_async.Stream(zui.FileChange, .{ .capacity = 2 }) = .{},
    service_replies: zui_async.Stream(zui.ServiceReply(16), .{ .capacity = 2 }) = .{},
};

const DeliveringUi = zui.Context(.{ .limits = small_limits, .Text = Text, .Sources = DeliveringSources });
const Thumbnails = @FieldType(DeliveringSources, "thumbnails");

test "every kind of delivery round-trips, and one holding a pointer sends what it declares" {
    const export_running: DeliveringUi.Deliveries = .{
        .battery = 0.75,
        .log = .init(&.{ 3, 1, 4 }),
        .export_job = .{ .running = 0.5 },
        .thumbnails = .init(&.{ .{ .key = 9, .result = 120 }, .{ .key = 10, .result = error.NotFound } }),
        .catalog = .{ .catalog = &Catalog.known[1] },
        .theme_files = .init(&.{ .of(.modified, "theme.zon"), .of(.rescan, "") }),
        .service_replies = .init(&.{ .of(&.{ .request = .of("paste"), .outcome = .{ .clipboard_text = "pasted text, cut" } }), .of(&.{ .request = .of("edit"), .window = @enumFromInt(1), .outcome = .{ .menu_item_chosen = @enumFromInt(4) } }) }),
    };
    const export_finished: DeliveringUi.Deliveries = .{
        .battery = null,
        .log = .empty,
        .export_job = .{ .failed = error.NotFound },
        .thumbnails = .empty,
        .catalog = .{ .catalog = null },
        .theme_files = .empty,
        .service_replies = .empty,
    };
    const records = [_]DeliveringUi.FrameRecord{
        .{ .params = .{ .now = at(0), .viewport = .{ 100, 100 } }, .deliveries = &export_running },
        .{ .params = .{ .now = at(16), .viewport = .{ 100, 100 } }, .deliveries = &export_finished },
        .{ .params = .{ .now = at(32), .viewport = .{ 100, 100 } } },
    };
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(DeliveringUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    for (&records) |*record| try encoder.writeRecord(stream.writer(), record);

    var reader = stream.reader();
    var decoder: zui_wire.Decoder(DeliveringUi) = try .init(testing.allocator, .of(DeliveringUi));
    defer decoder.deinit(testing.allocator);
    for (&records) |*record| {
        const decoded = (try decoder.next(&reader)).?.record;
        try testing.expectEqualDeep(record.params, decoded.params);
        const sent = record.deliveries orelse {
            try testing.expectEqual(null, decoded.deliveries);
            continue;
        };
        const received = decoded.deliveries.?;
        try testing.expectEqual(sent.battery, received.battery);
        try testing.expectEqualSlices(u32, sent.log.slice(), received.log.slice());
        try testing.expectEqualDeep(sent.export_job, received.export_job);
        try testing.expectEqualDeep(sent.thumbnails.slice(), received.thumbnails.slice());
        try testing.expectEqual(sent.catalog.catalog, received.catalog.catalog);
        try testing.expectEqualDeep(sent.theme_files.slice(), received.theme_files.slice());
        try testing.expectEqualDeep(sent.service_replies.slice(), received.service_replies.slice());
    }
}

const wide_snapshot_field_count = 300;

fn WideSnapshotField(comptime index: usize) type {
    return switch (index % 4) {
        0 => u32,
        1 => f32,
        2 => ?u16,
        else => [2]i8,
    };
}

const WideSnapshot = wide: {
    @setEvalBranchQuota(1000 * wide_snapshot_field_count);
    var names: [wide_snapshot_field_count][]const u8 = undefined;
    var types: [wide_snapshot_field_count]type = undefined;
    for (0..wide_snapshot_field_count) |index| {
        names[index] = std.fmt.comptimePrint("field_{d}", .{index});
        types[index] = WideSnapshotField(index);
    }
    break :wide @Struct(.auto, null, &names, &types, &@splat(.{}));
};

fn wideSnapshotNumbered(seed: u16) WideSnapshot {
    var snapshot: WideSnapshot = undefined;
    inline for (@typeInfo(WideSnapshot).@"struct".fields, 0..) |field, index| {
        const number: u16 = seed +% @as(u16, index);
        @field(snapshot, field.name) = switch (field.type) {
            u32 => number,
            f32 => @floatFromInt(number),
            ?u16 => if (number % 3 == 0) null else number,
            else => .{ @truncate(@as(i16, @bitCast(number))), -1 },
        };
    }
    return snapshot;
}

const WideSnapshotUi = zui.Context(.{ .limits = small_limits, .Text = Text, .Sources = struct { snapshot: zui_async.Latest(WideSnapshot) = .{} } });

test "a source of a struct of 300 fields round-trips" {
    const deliveries: WideSnapshotUi.Deliveries = .{ .snapshot = wideSnapshotNumbered(41) };
    const records = [_]WideSnapshotUi.FrameRecord{
        .{ .params = .{ .now = at(0), .viewport = .{ 100, 100 } }, .deliveries = &deliveries },
        .{ .params = .{ .now = at(16), .viewport = .{ 100, 100 } }, .deliveries = &.{ .snapshot = null } },
    };
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(WideSnapshotUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    for (&records) |*record| try encoder.writeRecord(stream.writer(), record);

    var reader = stream.reader();
    var decoder: zui_wire.Decoder(WideSnapshotUi) = try .init(testing.allocator, .of(WideSnapshotUi));
    defer decoder.deinit(testing.allocator);
    for (&records) |*record| {
        const decoded = (try decoder.next(&reader)).?.record;
        try testing.expectEqualDeep(record.deliveries.?.snapshot, decoded.deliveries.?.snapshot);
    }
}

test "a delivery's own decoding error means the stream is malformed" {
    const unknown_catalog: Catalog = .{ .number = 7, .title = "gloves" };
    const deliveries: DeliveringUi.Deliveries = .{ .battery = null, .log = .empty, .export_job = null, .thumbnails = .empty, .catalog = .{ .catalog = &unknown_catalog }, .theme_files = .empty, .service_replies = .empty };
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(DeliveringUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try encoder.writeRecord(stream.writer(), &.{ .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .deliveries = &deliveries });
    var reader = stream.reader();
    var decoder: zui_wire.Decoder(DeliveringUi) = try .init(testing.allocator, .of(DeliveringUi));
    defer decoder.deinit(testing.allocator);
    try testing.expectError(error.Malformed, decoder.next(&reader));
}

const CameraLayer = struct { camera: [3]f32, layer: u8 };
const GlassMaterial = enum(u8) { glass, frost };

fn EveryCommandUiIn(comptime Color: type) type {
    return zui.Context(.{
        .limits = small_limits,
        .Text = Text,
        .ImageHandle = u32,
        .CustomData = CameraLayer,
        .MaterialHandle = GlassMaterial,
        .commands = .initFull(),
        .Color = Color,
        .extended_color = Color == zui.ExtendedColor,
        .features = .{ .chrome_regions = true },
    });
}
const EveryCommandUi = EveryCommandUiIn(zui.Color);

/// A frame as `writeFrame` reads it.
fn ListedFrame(comptime ListedCommand: type) type {
    return struct {
        number: u64,
        params: zui.FrameParams,
        host_requests: zui.HostRequests = .{},
        chrome_region_list: []const zui.ChromeRegion = &.{},
        text_decoration_list: []const ListedCommand.TextDecoration = &.{},
        list: []const ListedCommand,

        pub fn commands(self: *const @This()) []const ListedCommand {
            return self.list;
        }

        pub fn textDecorations(self: *const @This()) []const ListedCommand.TextDecoration {
            return self.text_decoration_list;
        }

        pub fn requests(self: *const @This()) zui.HostRequests {
            return self.host_requests;
        }

        pub fn chromeRegions(self: *const @This()) []const zui.ChromeRegion {
            return self.chrome_region_list;
        }
    };
}

const typing_session: zui.TextInputSession = .{
    .field = 0xfeed_0000_1234_abcd,
    .caret = .{ .x = 4, .y = 8, .width = 1, .height = 14 },
    .bounds = .{ .x = 2, .y = 4, .width = 90, .height = 22 },
    .surrounding = "dear héloïse,",
    .surrounding_start = 40,
    .selection = .{ 45, 52 },
    .composing = .{ 45, 48 },
    .revision = 7,
    .purpose = .email,
    .hints = .{ .autocorrect = false, .capitalize = .words },
    .enter = .send,
};

const title_bar_regions = [_]zui.ChromeRegion{
    .{ .id = 5, .bounds = .{ .width = 100, .height = 20 }, .kind = .title_bar },
    .{ .id = 0xffff_0000_1234_abcd, .bounds = .{ .x = 80, .width = 20, .height = 20 }, .kind = .close_button },
};

const rounded: zui.CornerRadius = .all(4);

fn CommandsFor(comptime Ui: type) type {
    return struct {
        const RenderCommand = Ui.RenderCommand;
        const text_style: @FieldType(RenderCommand.Text, "style") = .{ .size = 14, .color = .white, .letter_spacing = 0.5 };
        const decorations = [_]RenderCommand.TextDecoration{ .strike, .{ .line = .underline, .color = .black, .thickness = 1.5, .skips_ink = false } };
        const brightest: Ui.CommandColor = if (Ui.CommandColor == zui.ExtendedColor) .linear(4, 2, -0.25, 1) else .white;

        const every = [_]RenderCommand{
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 1, .payload = .{ .rectangle = .{ .color = .rgb(0x202020), .corner_radius = rounded } } },
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 1, .payload = .{ .clip_begin = .{ .x = 0, .y = 0, .width = 100, .height = 50 } } },
            .{ .bounds = .{ .x = 4, .y = 4, .width = 60, .height = 14 }, .id = 2, .payload = .{ .text = .{ .content = "first line", .style = text_style, .line = 0 } } },
            .{ .bounds = .{ .x = 4, .y = 18, .width = 60, .height = 14 }, .id = 2, .payload = .{ .text = .{ .content = "second", .style = text_style, .line = 1, .decoration = 1 } } },
            .{ .bounds = .{ .x = 70, .y = 4, .width = 20, .height = 20 }, .id = 3, .payload = .{ .image = .{ .handle = 42 } } },
            .{ .bounds = .{ .x = 0, .y = 30, .width = 50, .height = 20 }, .id = 4, .payload = .{ .custom = .{ .camera = .{ 1, 2, 3 }, .layer = 2 } } },
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 5, .z = 3, .payload = .{ .gradient = .{ .from = .black, .to = brightest, .angle = 1.5, .corner_radius = rounded } } },
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 5, .z = 3, .payload = .{ .shadow = .{ .color = .rgba(0x00000080), .offset = .{ 0, 2 }, .blur = 8, .spread = 1 } } },
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 6, .z = -1, .payload = .{ .backdrop_blur = .{ .radius = 12, .tint = .rgba(0xffffff40) } } },
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 7, .payload = .{ .transform_begin = .{ .translation = .{ 5, 5 }, .scale = .{ 2, 2 }, .rotation = 0.3 } } },
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 7, .payload = .{ .material = .{ .handle = .frost, .fallback = .white } } },
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 7, .payload = .transform_end },
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 1, .payload = .clip_end },
            .{ .bounds = .{ .x = 0, .y = 0, .width = 100, .height = 50 }, .id = 1, .payload = .{ .border = .{ .color = .black, .widths = .all(1), .corner_radius = rounded } } },
        };

        const changed = changed: {
            var commands: [every.len]RenderCommand = every;
            commands[2].bounds.y -= 10;
            commands[2].payload.text.content = "first line, edited";
            commands[3].bounds.y -= 10;
            commands[6].z = 4;
            const added: RenderCommand = .{ .bounds = .{ .x = 0, .y = 0, .width = 10, .height = 10 }, .id = 99, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } } };
            break :changed [_]RenderCommand{added} ++ commands[0..4] ++ commands[5..];
        };
    };
}

const Command = EveryCommandUi.RenderCommand;
const ListedCommands = ListedFrame(Command);
const every_command = CommandsFor(EveryCommandUi).every;
const changed_commands = CommandsFor(EveryCommandUi).changed;

test "every kind of command round-trips, whole and as changes from the frame before, in either color" {
    inline for (.{ zui.Color, zui.ExtendedColor }) |Color| try expectCommandsRoundTrip(EveryCommandUiIn(Color));
}

fn expectCommandsRoundTrip(comptime Ui: type) !void {
    const fixtures = CommandsFor(Ui);
    for (std.meta.tags(std.meta.Tag(fixtures.RenderCommand.Payload))) |kind| {
        for (fixtures.every) |command| {
            if (std.meta.activeTag(command.payload) == kind) break;
        } else return error.CommandKindNotCovered;
    }

    const params: zui.FrameParams = .{ .now = at(16), .viewport = .{ 100, 50 }, .scale = @splat(2) };
    const typing: zui.HostRequests = .{ .cursor = .text, .text_input = typing_session };
    const frames = [_]ListedFrame(fixtures.RenderCommand){
        .{ .number = 10, .params = params, .text_decoration_list = &fixtures.decorations, .list = &fixtures.every },
        .{ .number = 11, .params = params, .text_decoration_list = &fixtures.decorations, .list = fixtures.changed, .host_requests = typing, .chrome_region_list = &title_bar_regions },
        .{ .number = 12, .params = params, .text_decoration_list = &fixtures.decorations, .list = fixtures.changed, .host_requests = typing, .chrome_region_list = &title_bar_regions },
        .{ .number = 14, .params = .{ .now = at(48), .viewport = .{ 120, 50 }, .scale = @splat(2) }, .text_decoration_list = fixtures.decorations[0..1], .list = &fixtures.every },
        .{ .number = 15, .params = params, .list = &.{} },
        .{ .number = 3, .params = params, .list = fixtures.every[0..3] },
    };
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(Ui) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    var sizes: [frames.len]usize = undefined;
    for (&frames, &sizes) |*frame, *size| {
        const before = stream.out.written().len;
        try encoder.writeFrame(stream.writer(), frame);
        size.* = stream.out.written().len - before;
    }
    try testing.expect(sizes[1] < sizes[0]);
    try testing.expect(sizes[2] <= 7);
    try testing.expect(sizes[3] < sizes[0] / 2);

    var reader = stream.reader();
    var decoder: zui_wire.Decoder(Ui) = try .init(testing.allocator, .of(Ui));
    defer decoder.deinit(testing.allocator);
    for (&frames) |*frame| {
        const decoded = (try decoder.next(&reader)).?.frame;
        try testing.expectEqual(frame.number, decoded.number);
        try testing.expectEqualDeep(frame.params, decoded.params);
        try testing.expectEqualDeep(frame.requests(), decoded.requests());
        try testing.expectEqualDeep(frame.chromeRegions(), decoded.chromeRegions());
        try testing.expectEqualDeep(frame.textDecorations(), decoded.textDecorations());
        try testing.expectEqualDeep(frame.commands(), decoded.commands());
    }
}

test "every window operation round-trips, beside a text-input session and chrome regions that stay" {
    const operations = [_]?zui.WindowOperation{
        .minimize,
        .maximize,
        .restore,
        .{ .enter_fullscreen = .own_monitor },
        .{ .enter_fullscreen = .{ .monitor = @enumFromInt(2) } },
        .leave_fullscreen,
        .activate,
        .request_attention,
        .{ .resize = .{ 640, 480 } },
        null,
        null,
        null,
    };
    for (std.meta.tags(std.meta.Tag(zui.WindowOperation))) |kind| {
        for (operations) |operation| {
            if (operation != null and std.meta.activeTag(operation.?) == kind) break;
        } else return error.WindowOperationNotCovered;
    }
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EveryCommandUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    var decoder: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, .of(EveryCommandUi));
    defer decoder.deinit(testing.allocator);
    for (operations, 0..) |operation, index| {
        var frame_surrounding = typing_session.surrounding[0..typing_session.surrounding.len].*;
        var frame_regions = title_bar_regions;
        var session = typing_session;
        session.surrounding = &frame_surrounding;
        const written = stream.out.written().len;
        try encoder.writeFrame(stream.writer(), &ListedCommands{
            .number = index,
            .params = .{ .now = at(index), .viewport = .{ 100, 50 } },
            .host_requests = .{ .text_input = session, .window = .{ .operation = operation } },
            .chrome_region_list = &frame_regions,
            .list = if (index % 2 == 0) &every_command else changed_commands,
        });
        @memset(&frame_surrounding, 0xaa);
        @memset(&frame_regions, .{ .id = 0, .bounds = .{}, .kind = .client });
        var reader: std.Io.Reader = .fixed(stream.out.written()[written..]);
        const decoded = (try decoder.next(&reader)).?.frame;
        try testing.expectEqualDeep(zui.HostRequests{ .text_input = typing_session, .window = .{ .operation = operation } }, decoded.requests());
        try testing.expectEqualDeep(@as([]const zui.ChromeRegion, &title_bar_regions), decoded.chromeRegions());
    }
}

test "a frame's service calls stay where the application runs, and change nothing else that is sent" {
    const calls = [_]zui.RecordedServiceCall{.{ .request = .of("copy"), .answer_source = null, .call = .{ .write_clipboard = "copied" } }};
    const params: zui.FrameParams = .{ .now = at(16), .viewport = .{ 100, 50 } };
    var written: [2]Stream = .{ .init(), .init() };
    defer for (&written) |*stream| stream.deinit();
    for (&written, [_][]const zui.RecordedServiceCall{ &.{}, &calls }) |*stream, services| {
        var encoder: zui_wire.Encoder(EveryCommandUi) = try .init(testing.allocator);
        defer encoder.deinit(testing.allocator);
        for (0..3) |number| try encoder.writeFrame(stream.writer(), &ListedCommands{
            .number = number,
            .params = params,
            .host_requests = .{ .cursor = .text, .services = if (number == 2) &.{} else services },
            .list = &every_command,
        });
    }
    try testing.expectEqualSlices(u8, written[0].out.written(), written[1].out.written());
}

test "a full surrounding text fits beside a frame's whole text" {
    const limits = EveryCommandUi.limits;
    const longest_text: [limits.max_text_bytes]u8 = @splat('t');
    const longest_surrounding: [zui.TextInputSession.surrounding_capacity]u8 = @splat('s');
    var command = every_command[2];
    command.payload.text.content = &longest_text;
    var session = typing_session;
    session.surrounding = &longest_surrounding;
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EveryCommandUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try encoder.writeFrame(stream.writer(), &ListedCommands{ .number = 0, .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .host_requests = .{ .text_input = session }, .list = &.{command} });
    var decoder: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, .of(EveryCommandUi));
    defer decoder.deinit(testing.allocator);
    var reader = stream.reader();
    const decoded = (try decoder.next(&reader)).?.frame;
    try testing.expectEqualStrings(&longest_surrounding, decoded.requests().text_input.?.surrounding);
    try testing.expectEqualStrings(&longest_text, decoded.commands()[0].payload.text.content);
}

test "the wire's renderer declares the colors its context's commands carry" {
    try testing.expect(!zui_wire.Renderer(EveryCommandUiIn(zui.Color)).zui_extended_color);
    try testing.expect(zui_wire.Renderer(EveryCommandUiIn(zui.ExtendedColor)).zui_extended_color);
}

test "the wire's renderer declares its context's payload types, so zui_app gives them back" {
    const WireRenderer = zui_wire.Renderer(EveryCommandUi);
    comptime zui.checkRenderer(WireRenderer);
    const config = zui_app.contextConfig(WireRenderer, .{ .limits = small_limits, .Text = Text, .features = .{ .chrome_regions = true } });
    try testing.expectEqual(u32, config.ImageHandle);
    try testing.expectEqual(CameraLayer, config.CustomData);
    try testing.expectEqual(GlassMaterial, config.MaterialHandle);
    try testing.expectEqual(EveryCommandUi.FontId, config.FontId);
    try testing.expectEqual(EveryCommandUi, zui.Context(config));
}

test "a key frame lets a reader join a stream, and a change before any frame is malformed" {
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EveryCommandUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    const params: zui.FrameParams = .{ .now = at(16), .viewport = .{ 100, 50 } };
    try encoder.writeFrame(stream.writer(), &ListedCommands{ .number = 0, .params = params, .list = &every_command });
    const joined_at = stream.out.written().len;
    try encoder.writeKeyFrame(stream.writer(), &ListedCommands{ .number = 1, .params = params, .list = changed_commands });
    try encoder.writeFrame(stream.writer(), &ListedCommands{ .number = 2, .params = params, .list = &every_command });

    var decoder: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, .of(EveryCommandUi));
    defer decoder.deinit(testing.allocator);
    var joining: std.Io.Reader = .fixed(stream.out.written()[joined_at..]);
    try testing.expectEqualDeep(@as([]const Command, changed_commands), (try decoder.next(&joining)).?.frame.commands());
    try testing.expectEqualDeep(@as([]const Command, &every_command), (try decoder.next(&joining)).?.frame.commands());

    var late: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, .of(EveryCommandUi));
    defer late.deinit(testing.allocator);
    var after_key: std.Io.Reader = .fixed(stream.out.written()[joined_at..]);
    _ = try late.next(&after_key);
    var change_only: std.Io.Reader = .fixed(after_key.buffered());
    var fresh: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, .of(EveryCommandUi));
    defer fresh.deinit(testing.allocator);
    try testing.expectError(error.Malformed, fresh.next(&change_only));
}

test "a message beyond the decoder's capacity fails instead of overrunning it" {
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EveryCommandUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try encoder.writeFrame(stream.writer(), &ListedCommands{ .number = 0, .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .list = &every_command });
    try encoder.writeRecord(stream.writer(), &.{ .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .events = &every_event });

    var capacity: zui_wire.Capacity = .of(EveryCommandUi);
    capacity.commands = every_command.len - 1;
    capacity.events = every_event.len - 1;
    var decoder: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, capacity);
    defer decoder.deinit(testing.allocator);
    var reader = stream.reader();
    try testing.expectError(error.CapacityExceeded, decoder.next(&reader));

    var text_capacity: zui_wire.Capacity = .of(EveryCommandUi);
    text_capacity.frame_bytes = 8;
    var short_of_text: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, text_capacity);
    defer short_of_text.deinit(testing.allocator);
    reader = stream.reader();
    try testing.expectError(error.CapacityExceeded, short_of_text.next(&reader));

    const too_long_surrounding: [zui.TextInputSession.surrounding_capacity + 1]u8 = @splat('s');
    var overlong_session: Stream = .init();
    defer overlong_session.deinit();
    try encoder.writeKeyFrame(overlong_session.writer(), &ListedCommands{ .number = 0, .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .host_requests = .{ .text_input = .{ .caret = .{}, .surrounding = &too_long_surrounding } }, .list = &.{} });
    var without_regions: zui_wire.Capacity = .of(EveryCommandUi);
    without_regions.chrome_regions = 0;
    var too_many_regions: Stream = .init();
    defer too_many_regions.deinit();
    try encoder.writeKeyFrame(too_many_regions.writer(), &ListedCommands{ .number = 0, .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .chrome_region_list = &title_bar_regions, .list = &.{} });
    without_regions.text_decorations = 1;
    var too_many_decorations: Stream = .init();
    defer too_many_decorations.deinit();
    try encoder.writeKeyFrame(too_many_decorations.writer(), &ListedCommands{ .number = 0, .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .text_decoration_list = &.{ .underline, .strike }, .list = &.{} });
    inline for (.{ &overlong_session, &too_many_regions, &too_many_decorations }) |overfull| {
        var short_of_room: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, without_regions);
        defer short_of_room.deinit(testing.allocator);
        reader = overfull.reader();
        try testing.expectError(error.CapacityExceeded, short_of_room.next(&reader));
    }

    var truncated: std.Io.Reader = .fixed(stream.out.written()[0 .. stream.out.written().len - 1]);
    var reading_truncated: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, .of(EveryCommandUi));
    defer reading_truncated.deinit(testing.allocator);
    _ = try reading_truncated.next(&truncated);
    try testing.expectError(error.EndOfStream, reading_truncated.next(&truncated));
}

test "a message cut short at any byte leaves the decoder as it was, to be read again whole" {
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EveryCommandUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    const params: zui.FrameParams = .{ .now = at(16), .viewport = .{ 100, 50 } };
    const frames = [_]ListedCommands{
        .{ .number = 1, .params = params, .list = &every_command },
        .{ .number = 2, .params = .{ .now = at(32), .viewport = .{ 100, 50 } }, .list = changed_commands, .host_requests = .{ .text_input = typing_session, .window = .{ .operation = .maximize } }, .chrome_region_list = &title_bar_regions },
        .{ .number = 3, .params = .{ .now = at(48), .viewport = .{ 100, 50 } }, .list = &every_command },
    };
    var message_ends: [frames.len]usize = undefined;
    for (&frames, &message_ends) |*frame, *end| {
        try encoder.writeFrame(stream.writer(), frame);
        end.* = stream.out.written().len;
    }
    const written = stream.out.written();

    var decoder: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, .of(EveryCommandUi));
    defer decoder.deinit(testing.allocator);
    var message_start: usize = 0;
    for (&frames, message_ends) |*frame, message_end| {
        for (message_start + 1..message_end) |cut| {
            var cut_short: std.Io.Reader = .fixed(written[message_start..cut]);
            try testing.expectError(error.EndOfStream, decoder.next(&cut_short));
        }
        var whole: std.Io.Reader = .fixed(written[message_start..message_end]);
        const decoded = (try decoder.next(&whole)).?.frame;
        try testing.expectEqual(frame.number, decoded.number);
        try testing.expectEqualDeep(frame.params, decoded.params);
        try testing.expectEqualDeep(frame.requests(), decoded.requests());
        try testing.expectEqualDeep(frame.chromeRegions(), decoded.chromeRegions());
        try testing.expectEqualDeep(frame.commands(), decoded.commands());
        message_start = message_end;
    }
}

test "a record cut short at any byte, its deliveries included, leaves the decoder as it was" {
    const deliveries: SessionUi.Deliveries = .{ .battery = 0.5 };
    const records = [_]SessionUi.FrameRecord{
        .{ .params = .{ .now = at(16), .viewport = .{ 100, 50 } }, .events = &every_event, .origin_starts = .{ .application = 2, .agent = 4 }, .deliveries = &deliveries },
        .{ .params = .{ .now = at(32), .viewport = .{ 100, 50 } }, .events = every_event[10..14], .origin_starts = .{ .application = 1, .agent = 1 }, .deliveries = &deliveries },
    };
    var encoder: zui_wire.Encoder(SessionUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    var decoder: zui_wire.Decoder(SessionUi) = try .init(testing.allocator, .of(SessionUi));
    defer decoder.deinit(testing.allocator);
    for (&records) |*record| {
        var stream: Stream = .init();
        defer stream.deinit();
        try encoder.writeRecord(stream.writer(), record);
        for (1..stream.out.written().len) |cut| {
            var cut_short: std.Io.Reader = .fixed(stream.out.written()[0..cut]);
            try testing.expectError(error.EndOfStream, decoder.next(&cut_short));
        }
        var whole = stream.reader();
        try testing.expectEqualDeep(record.*, (try decoder.next(&whole)).?.record.*);
    }
}

test "an origin that made no events decodes as none, whatever start it was given" {
    const none = zui.OriginStarts.no_events;
    const cases = [_]struct { given: zui.OriginStarts, decoded: zui.OriginStarts }{
        .{ .given = .{}, .decoded = .{} },
        .{ .given = .{ .application = 3, .agent = 3 }, .decoded = .{} },
        .{ .given = .{ .application = 1, .agent = 3 }, .decoded = .{ .application = 1, .agent = none } },
        .{ .given = .{ .agent = 2 }, .decoded = .{ .application = 2, .agent = 2 } },
        .{ .given = .{ .application = 0, .agent = 0 }, .decoded = .{ .application = 0, .agent = 0 } },
    };
    for (cases) |case| {
        const record: EventsUi.FrameRecord = .{ .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .events = every_event[0..3], .origin_starts = case.given };
        var stream: Stream = .init();
        defer stream.deinit();
        var encoder: zui_wire.Encoder(EventsUi) = try .init(testing.allocator);
        defer encoder.deinit(testing.allocator);
        try encoder.writeRecord(stream.writer(), &record);
        var decoder: zui_wire.Decoder(EventsUi) = try .init(testing.allocator, .of(EventsUi));
        defer decoder.deinit(testing.allocator);
        var reader = stream.reader();
        const decoded = (try decoder.next(&reader)).?.record;
        try testing.expectEqual(case.decoded, decoded.origin_starts);
        for (0..record.events.len) |index| try testing.expectEqual(record.originOf(index), decoded.originOf(index));
    }
}

test "a composition whose text was cut is sent with its offsets inside what is left" {
    var events: [1]zui.Event = undefined;
    var text: [3]u8 = undefined;
    var builder: zui.RecordBuilder = .init(&events, &text);
    builder.append(.{ .composition = .{ .field = 1, .text = "かな", .caret = 6, .target = .{ 3, 6 }, .at = at(0) } });
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EventsUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try encoder.writeRecord(stream.writer(), &builder.record());
    var decoder: zui_wire.Decoder(EventsUi) = try .init(testing.allocator, .of(EventsUi));
    defer decoder.deinit(testing.allocator);
    var reader = stream.reader();
    const composition = (try decoder.next(&reader)).?.record.events[0].composition;
    try testing.expectEqualStrings("か", composition.text);
    try testing.expectEqual(@as(u32, 3), composition.caret);
    try testing.expectEqual([2]u32{ 3, 3 }, composition.target);
}

fn expectCorruptEventRefused(event: zui.Event, original: u8, corrupt: u8) !void {
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EventsUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try encoder.writeRecord(stream.writer(), &.{ .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .events = &.{event} });
    const written = stream.out.written();
    written[std.mem.lastIndexOfScalar(u8, written, original).?] = corrupt;
    var decoder: zui_wire.Decoder(EventsUi) = try .init(testing.allocator, .of(EventsUi));
    defer decoder.deinit(testing.allocator);
    var reader = stream.reader();
    try testing.expectError(error.Malformed, decoder.next(&reader));
}

test "an event's value, length or offset out of range is malformed" {
    try expectCorruptEventRefused(.{ .lifecycle = .low_memory }, @intFromEnum(zui.Lifecycle.low_memory), 0xee);
    try expectCorruptEventRefused(.{ .environment = .{ .theme = .dark } }, @intFromEnum(zui.Environment.Theme.dark), 2);
    try expectCorruptEventRefused(.{ .environment = .{ .theme = .dark } }, 'm', 'n');
    try expectCorruptEventRefused(.{ .environment = .{ .theme = .dark } }, "theme".len, 0x7f);
    try expectCorruptEventRefused(.{ .environment = .{ .locale = zui.Locale.parse("fr-CA") catch unreachable } }, "fr-CA".len, zui.Locale.capacity + 1);
    try expectCorruptEventRefused(.{ .environment = .{ .ui_font = .{ .family = "Inter" } } }, "Inter".len, zui.UiFont.capacity + 1);
    try expectCorruptEventRefused(.{ .composition = .{ .field = 1, .text = "abc", .caret = 2, .at = at(0) } }, 2, 4);
    try expectCorruptEventRefused(.{ .gamepad = .{ .pad = @enumFromInt(0), .change = .disconnected, .at = .fromNanoseconds(0x55) } }, 1, 0xee);
}

test "origins past a record's events are malformed" {
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EventsUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try encoder.writeRecord(stream.writer(), &.{ .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .events = &.{ .redraw, .redraw }, .origin_starts = .{ .application = 0, .agent = 1 } });
    const written = stream.out.written();
    const redraw_bytes = 2;
    const application_start = written.len - redraw_bytes - 2;
    for ([_][2]u8{ .{ 2, 0 }, .{ 0, 3 }, .{ 1, 2 } }) |corrupt| {
        written[application_start..][0..2].* = corrupt;
        var decoder: zui_wire.Decoder(EventsUi) = try .init(testing.allocator, .of(EventsUi));
        defer decoder.deinit(testing.allocator);
        var reader = stream.reader();
        try testing.expectError(error.Malformed, decoder.next(&reader));
    }
}

test "a packed payload's enum out of range is malformed" {
    const Filter = packed struct(u8) { amount: u6, kind: enum(u2) { blur, sharpen } };
    const FilterUi = zui.Context(.{ .limits = small_limits, .CustomData = Filter });
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(FilterUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    const command: FilterUi.RenderCommand = .{ .bounds = .{}, .id = 1, .payload = .{ .custom = .{ .amount = 9, .kind = .sharpen } } };
    try encoder.writeFrame(stream.writer(), &ListedFrame(FilterUi.RenderCommand){ .number = 0, .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .list = &.{command} });
    var decoder: zui_wire.Decoder(FilterUi) = try .init(testing.allocator, .of(FilterUi));
    defer decoder.deinit(testing.allocator);
    var reader = stream.reader();
    try testing.expectEqualDeep(command, (try decoder.next(&reader)).?.frame.commands()[0]);
    const written = stream.out.written();
    written[written.len - 1] = 0b11 << 6;
    reader = stream.reader();
    try testing.expectError(error.Malformed, decoder.next(&reader));
}

test "no corrupt byte makes the decoder read or give out anything past what arrived" {
    const requests: zui.HostRequests = .{ .cursor = .text, .text_input = typing_session, .window = .{ .operation = .{ .enter_fullscreen = .{ .monitor = .first } } } };
    const frames = [_]ListedCommands{
        .{ .number = 1, .params = .{ .now = at(16), .viewport = .{ 100, 50 } }, .list = &every_command, .host_requests = requests, .chrome_region_list = &title_bar_regions },
        .{ .number = 2, .params = .{ .now = at(32), .viewport = .{ 100, 50 } }, .list = changed_commands, .chrome_region_list = title_bar_regions[0..1] },
    };
    var stream: Stream = .init();
    defer stream.deinit();
    var encoder: zui_wire.Encoder(EveryCommandUi) = try .init(testing.allocator);
    defer encoder.deinit(testing.allocator);
    try encoder.writeRecord(stream.writer(), &.{ .params = .{ .now = at(0), .viewport = .{ 1, 1 } }, .events = &every_event, .origin_starts = .{ .application = 2, .agent = 5 } });
    for (&frames) |*frame| try encoder.writeFrame(stream.writer(), frame);

    var decoder: zui_wire.Decoder(EveryCommandUi) = try .init(testing.allocator, .of(EveryCommandUi));
    defer decoder.deinit(testing.allocator);
    var rewriting: zui_wire.Encoder(EveryCommandUi) = try .init(testing.allocator);
    defer rewriting.deinit(testing.allocator);
    var discarded_buffer: [256]u8 = undefined;
    for (stream.out.written()) |*byte| {
        const original = byte.*;
        defer byte.* = original;
        for ([_]u8{ 0, original +% 1, original ^ 0x80, 0x7f, 0xff }) |corrupt| {
            byte.* = corrupt;
            var discarding: std.Io.Writer.Discarding = .init(&discarded_buffer);
            var reader = stream.reader();
            while (decoder.next(&reader) catch null) |message| switch (message) {
                .record => |record| try rewriting.writeRecord(&discarding.writer, record),
                .frame => |frame| try rewriting.writeKeyFrame(&discarding.writer, frame),
            };
        }
    }
}

const FingerprintedText = struct {
    fonts: u64,

    pub fn zuiMeasure(_: *FingerprintedText, run: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        return .{ @as(f32, @floatFromInt(run.len)) * key.size / 2, key.size };
    }

    pub fn zuiFingerprint(self: *const FingerprintedText) u64 {
        return self.fonts;
    }
};

test "a stream carries the fingerprint of its fonts, and a reader with other fonts rejects it" {
    const sender: FingerprintedText = .{ .fonts = 0xf0f0 };
    var stream: Stream = .init();
    defer stream.deinit();
    try zui_wire.writeHeader(stream.writer(), zui_wire.fingerprintOf(&sender));

    var same = stream.reader();
    try zui_wire.readHeader(&same, zui_wire.fingerprintOf(&FingerprintedText{ .fonts = 0xf0f0 }));
    var other = stream.reader();
    try testing.expectError(error.FontsDiffer, zui_wire.readHeader(&other, zui_wire.fingerprintOf(&FingerprintedText{ .fonts = 0xbeef })));
    var unknown = stream.reader();
    try zui_wire.readHeader(&unknown, zui_wire.fingerprintOf(&Text{}));
    try testing.expectEqual(null, zui_wire.fingerprintOf(&Text{}));

    var bytes: [32]u8 = undefined;
    @memcpy(bytes[0..stream.out.written().len], stream.out.written());
    for ([_]u8{ 1, 2, 3, 4, 5, 6, zui_wire.version + 1 }) |other_version| {
        bytes[4] = other_version;
        var unsupported: std.Io.Reader = .fixed(bytes[0..stream.out.written().len]);
        try testing.expectError(error.UnsupportedVersion, zui_wire.readHeader(&unsupported, null));
    }
    var not_wire: std.Io.Reader = .fixed("GIF89a....");
    try testing.expectError(error.NotAWireStream, zui_wire.readHeader(&not_wire, null));
}

const SessionUi = zui.Context(.{ .limits = small_limits, .Text = Text, .Sources = struct { battery: zui_async.Latest(f32) = .{} } });
const SessionSources = SessionUi.Sources;

const Recorder = struct {
    encoder: *zui_wire.Encoder(SessionUi),
    writer: *std.Io.Writer,
    failed: bool = false,

    fn keep(context: *anyopaque, record: *const SessionUi.FrameRecord) void {
        const self: *Recorder = @ptrCast(@alignCast(context));
        self.encoder.writeRecord(self.writer, record) catch {
            self.failed = true;
        };
    }
};

const list_id: zui.Id = .of("list");
const field_id: zui.Id = .of("field");

fn declareSession(ui: *SessionUi) void {
    ui.open(.{ .id = .of("root"), .layout = .{ .sizing = .grow_both, .direction = .top_to_bottom, .padding = .all(4), .child_gap = 2 }, .decoration = .{ .background = .white } });
    if (ui.source(.battery).get()) |level| {
        var buffer: [32]u8 = undefined;
        ui.text(std.fmt.bufPrint(&buffer, "battery {d:.0}%", .{level * 100}) catch unreachable, .{});
    }
    ui.text(ui.typedText(), .{});
    var origins = ui.inputOrigins(field_id).iterator();
    while (origins.next()) |origin| ui.text(@tagName(origin), .{});
    ui.box(.{ .id = field_id, .focusable = true, .interactive = true, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(8) } } });
    ui.open(.{ .id = list_id, .scroll = .{}, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(60) }, .direction = .top_to_bottom } });
    for (0..12) |row| {
        const row_id: zui.Id = .indexed("row", @intCast(row));
        ui.open(.{ .id = row_id, .interactive = true, .decoration = .{ .background = if (ui.hovered(row_id)) .black else .rgb(0xdddddd) }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(12) } } });
        ui.text("a row of the list", .{ .color = if (ui.hovered(row_id)) .white else .black });
        ui.close();
    }
    ui.close();
    ui.close();
}

test "a live session's records, with an application's and an agent's events, and its frames decode to what was applied and drawn, and the records replay to the same commands" {
    var text: Text = .{};
    var ui: SessionUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    var sources: SessionSources = .{};

    var records: Stream = .init();
    defer records.deinit();
    var frames: Stream = .init();
    defer frames.deinit();
    var record_encoder: zui_wire.Encoder(SessionUi) = try .init(testing.allocator);
    defer record_encoder.deinit(testing.allocator);
    var frame_encoder: zui_wire.Encoder(SessionUi) = try .init(testing.allocator);
    defer frame_encoder.deinit(testing.allocator);
    var recorder: Recorder = .{ .encoder = &record_encoder, .writer = records.writer() };
    ui.relayTo(.{ .context = &recorder, .relayFn = Recorder.keep });

    const mouse = struct {
        fn moveTo(position: [2]f32, frame: u64) zui.Event {
            return .{ .pointer_move = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = position, .at = at(frame * 16) } } };
        }
    };
    const Step = struct { events: []const zui.Event = &.{}, origin_starts: zui.OriginStarts = .{}, acting_on_field: zui.EventOrigins = .initEmpty() };
    const session = [_]Step{
        .{},
        .{ .events = &.{mouse.moveTo(.{ 20, 40 }, 1)} },
        .{ .events = &.{ .{ .key_down = .{ .key = .tab, .at = at(32) } }, mouse.moveTo(.{ 20, 52 }, 2) } },
        .{ .events = &.{.{ .wheel = .{ .position = .{ 20, 52 }, .delta = .{ 0, 9 }, .at = at(48) } }} },
        .{ .events = &.{ .{ .text = "person, " }, .{ .text = "app, " }, .{ .text = "agent" } }, .origin_starts = .{ .application = 1, .agent = 2 }, .acting_on_field = .initFull() },
        .{ .events = &.{.{ .text = "agent alone" }}, .origin_starts = .{ .application = 0, .agent = 0 }, .acting_on_field = .initOne(.agent) },
        .{ .events = &.{.{ .environment = .{ .theme = .dark } }} },
    };
    var frame_decoder: zui_wire.Decoder(SessionUi) = try .init(testing.allocator, .of(SessionUi));
    defer frame_decoder.deinit(testing.allocator);
    for (session, 0..) |step, index| {
        if (index == 3) _ = sources.battery.publish(0.5);
        ui.beginFrame(&.{ .params = .{ .now = at(index * 16), .viewport = .{ 200, 120 } }, .events = step.events, .origin_starts = step.origin_starts }, &sources);
        if (step.acting_on_field.count() != 0) try testing.expectEqual(step.acting_on_field, ui.inputOrigins(field_id));
        declareSession(&ui);
        const frame = ui.endFrame();
        defer ui.release(frame);
        try testing.expect(frame.diagnostics.ok());
        const written = frames.out.written().len;
        try frame_encoder.writeFrame(frames.writer(), frame);
        var reader: std.Io.Reader = .fixed(frames.out.written()[written..]);
        const decoded = (try frame_decoder.next(&reader)).?.frame;
        try testing.expectEqualDeep(frame.commands(), decoded.commands());
        try testing.expectEqualDeep(frame.requests(), decoded.requests());
    }
    ui.relayTo(null);
    try testing.expect(!recorder.failed);

    var replayed: SessionUi = try .init(testing.allocator, testing.io, &text);
    defer replayed.deinit(testing.allocator);
    var replayed_sources: SessionSources = .{};
    var record_decoder: zui_wire.Decoder(SessionUi) = try .init(testing.allocator, .of(SessionUi));
    defer record_decoder.deinit(testing.allocator);
    var replayed_frame_decoder: zui_wire.Decoder(SessionUi) = try .init(testing.allocator, .of(SessionUi));
    defer replayed_frame_decoder.deinit(testing.allocator);
    var record_reader = records.reader();
    var frame_reader = frames.reader();
    for (session) |step| {
        const record = (try record_decoder.next(&record_reader)).?.record;
        try testing.expect(record.deliveries != null);
        for (0..step.events.len) |index| try testing.expectEqual(step.origin_starts.originOf(index), record.originOf(index));
        replayed.beginFrame(record, &replayed_sources);
        declareSession(&replayed);
        const frame = replayed.endFrame();
        defer replayed.release(frame);
        try testing.expectEqualDeep((try replayed_frame_decoder.next(&frame_reader)).?.frame.commands(), frame.commands());
    }
    try testing.expectEqual(null, try record_decoder.next(&record_reader));
}
