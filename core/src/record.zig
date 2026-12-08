const std = @import("std");
const input = @import("input.zig");
const Rect = @import("style.zig").Rect;

/// A reading of the host's monotonic clock. Only differences between two
/// instants from the same host mean anything.
pub const Instant = struct {
    nanoseconds: u64,

    pub const zero: Instant = .{ .nanoseconds = 0 };

    pub fn fromNanoseconds(nanoseconds: u64) Instant {
        return .{ .nanoseconds = nanoseconds };
    }

    /// For hosts that read `std.Io.Clock.awake`.
    pub fn fromTimestamp(timestamp: std.Io.Timestamp) Instant {
        return .{ .nanoseconds = std.math.lossyCast(u64, timestamp.nanoseconds) };
    }

    pub fn addNanoseconds(self: Instant, nanoseconds: u64) Instant {
        return .{ .nanoseconds = self.nanoseconds +| nanoseconds };
    }

    pub fn addSeconds(self: Instant, seconds: f64) Instant {
        return self.addNanoseconds(std.math.lossyCast(u64, seconds * std.time.ns_per_s));
    }

    /// 0 when `earlier` is not earlier.
    pub fn secondsSince(self: Instant, earlier: Instant) f32 {
        const elapsed = self.nanoseconds -| earlier.nanoseconds;
        return @floatCast(@as(f64, @floatFromInt(elapsed)) / std.time.ns_per_s);
    }

    pub fn isBefore(self: Instant, other: Instant) bool {
        return self.nanoseconds < other.nanoseconds;
    }
};

pub const FrameParams = struct {
    /// The host's monotonic clock, read when the record was polled. Timers,
    /// gestures and deadlines run on it.
    now: Instant,
    /// Width and height, in layout units.
    viewport: [2]f32,
    /// Device steps per layout unit on each axis: physical pixels, the same
    /// on both axes, from a display, or cells from a terminal, whose cell of
    /// 8 × 16 units is a scale of `.{ 1.0 / 8.0, 1.0 / 16.0 }`. Emission
    /// snaps to these steps.
    scale: [2]f32 = .{ 1, 1 },
    /// The application's zoom, multiplied into layout.
    zoom: f32 = 1,
    /// When the host expects this frame on screen, from the surface's frame
    /// clock; null from a host that keeps none.
    predicted: ?Instant = null,

    /// The instant animation draws for: the predicted one, or `now` from a
    /// host that cannot predict.
    pub fn expectedOnScreen(self: FrameParams) Instant {
        return self.predicted orelse self.now;
    }
};

/// Where the application's and an agent's events begin in a record's
/// events: each origin's events are together, the host's first. A start
/// past the events' count means that origin made none.
pub const OriginStarts = struct {
    application: u32 = no_events,
    agent: u32 = no_events,

    pub const no_events = std.math.maxInt(u32);

    pub fn originOf(self: OriginStarts, index: usize) input.EventOrigin {
        if (index >= self.agent) return .agent;
        if (index >= self.application) return .application;
        return .host;
    }

    /// Where `origin`'s events begin.
    pub fn startOf(self: OriginStarts, origin: input.EventOrigin) u32 {
        return switch (origin) {
            .host => 0,
            .application => @min(self.application, self.agent),
            .agent => self.agent,
        };
    }
};

/// Everything inbound for one frame. It is borrowed: zui copies what it
/// keeps before `beginFrame` returns. A `Context` with sources takes
/// `FrameRecordWith(Ui.Deliveries)` instead, as `Ui.FrameRecord`.
pub const FrameRecord = struct {
    params: FrameParams,
    /// In arrival order.
    events: []const input.Event = &.{},
    /// All the host's by default, as a record made by hand.
    origin_starts: OriginStarts = .{},

    pub fn originOf(self: *const FrameRecord, index: usize) input.EventOrigin {
        return self.origin_starts.originOf(index);
    }
};

/// `FrameRecord` with recorded deliveries, for a `Context` with sources.
pub fn FrameRecordWith(comptime Deliveries: type) type {
    return struct {
        params: FrameParams,
        /// In arrival order.
        events: []const input.Event = &.{},
        /// All the host's by default, as a record made by hand.
        origin_starts: OriginStarts = .{},
        /// Set to replay: each source takes its recorded delivery instead
        /// of swapping.
        deliveries: ?*const Deliveries = null,

        pub fn originOf(self: *const @This(), index: usize) input.EventOrigin {
            return self.origin_starts.originOf(index);
        }
    };
}

/// A listener `Context.relayTo` hands each applied record to, during
/// `beginFrame`: its parameters, the events zui kept, and what each source
/// delivered. The record and everything it points to are valid only during
/// the call, so a listener copies what it keeps.
///
/// ```zig
/// ui.relayTo(.{ .context = &recorder, .relayFn = Recorder.keep });
/// ```
pub fn Relay(comptime Record: type) type {
    return struct {
        /// The listener's own pointer, passed back to `relayFn`.
        context: *anyopaque,
        relayFn: *const fn (context: *anyopaque, record: *const Record) void,

        pub fn relay(self: @This(), record: *const Record) void {
            self.relayFn(self.context, record);
        }
    };
}

/// What a host fills in `zuiPoll`: the parameters it measures and the
/// events since the last record, in memory the application reserved, so
/// polling allocates nothing. The application keeps `params.zoom`.
///
/// ```zig
/// var events: [256]zui.Event = undefined;
/// var text: [256]u8 = undefined;
/// var builder: zui.RecordBuilder = .init(&events, &text);
/// while (host.zuiPoll(.main, &builder)) {
///     ui.beginFrame(&builder.record()); // with sources: builder.recordWith(Ui.Deliveries)
///     // ...
/// }
/// ```
pub const RecordBuilder = struct {
    params: FrameParams = .{ .now = .zero, .viewport = .{ 0, 0 } },
    event_buffer: []input.Event,
    event_count: usize = 0,
    text_buffer: []u8,
    text_len: usize = 0,
    /// Events refused since `begin` because `event_buffer` was full.
    dropped_events: u32 = 0,
    /// Bytes of text and dropped paths refused since `begin`, with their
    /// events or because `text_buffer` was full.
    dropped_text_bytes: u32 = 0,
    /// Whose events `append` adds now; `handTo` moves it on.
    origin: input.EventOrigin = .host,
    origin_starts: OriginStarts = .{},

    /// The parameters a host measures; zoom is the application's.
    pub const HostParams = struct {
        now: Instant,
        viewport: [2]f32,
        /// Device steps per layout unit on each axis, as `FrameParams.scale`.
        scale: [2]f32 = .{ 1, 1 },
        /// When the frame is expected on screen, from a host that keeps a
        /// frame clock.
        predicted: ?Instant = null,
    };

    pub fn init(event_buffer: []input.Event, text_buffer: []u8) RecordBuilder {
        return .{ .event_buffer = event_buffer, .text_buffer = text_buffer };
    }

    /// Starts a record: forgets the last one's events and text, and sets
    /// what the host measures. The zoom is kept.
    pub fn begin(self: *RecordBuilder, host_params: HostParams) void {
        self.params = .{ .now = host_params.now, .viewport = host_params.viewport, .scale = host_params.scale, .zoom = self.params.zoom, .predicted = host_params.predicted };
        self.event_count = 0;
        self.text_len = 0;
        self.dropped_events = 0;
        self.dropped_text_bytes = 0;
        self.origin = .host;
        self.origin_starts = .{};
    }

    /// Makes the events appended from now on `origin`'s: `zui_app` hands
    /// the builder from the host's `zuiPoll` to the application's
    /// `zuiRecord`, and to an agent after it. Only forward; handing it back
    /// is a programmer error, which a safe build panics on.
    ///
    /// ```zig
    /// _ = host.zuiPoll(.main, &builder);
    /// builder.handTo(.application);
    /// app.zuiRecord(&builder);
    /// ```
    pub fn handTo(self: *RecordBuilder, origin: input.EventOrigin) void {
        if (@intFromEnum(origin) < @intFromEnum(self.origin)) {
            if (std.debug.runtime_safety) std.debug.panic("zui: a record builder is handed only forward, from the host to the application to an agent; it was handed from {t} back to {t}", .{ self.origin, origin });
            return;
        }
        const start: u32 = @intCast(self.event_count);
        if (self.origin == .host and origin != .host) self.origin_starts.application = start;
        if (origin == .agent and self.origin != .agent) self.origin_starts.agent = start;
        self.origin = origin;
    }

    /// Keeps `event` if there is room, copying the bytes it points to into
    /// `text_buffer`, so the host may reuse its own at once: text cut at a
    /// character, dropped paths whole. When there is no room for the event
    /// the newest is dropped, so what is kept stays in arrival order.
    pub fn append(self: *RecordBuilder, event: input.Event) void {
        if (self.event_count == self.event_buffer.len) {
            self.dropped_events +|= 1;
            self.dropped_text_bytes +|= saturatingCount(borrowedBytes(event).len);
            return;
        }
        switch (event) {
            .text => |text| self.appendText(text),
            .files_dropped => |drop| self.appendFilesDropped(drop),
            .data_dropped => |drop| self.appendDataDropped(drop),
            .composition => |composition| {
                var copy = composition;
                copy.text = self.copyText(composition.text);
                self.keep(.{ .composition = copy });
            },
            .text_edit => |edit| {
                var copy = edit;
                copy.text = self.copyText(edit.text);
                self.keep(.{ .text_edit = copy });
            },
            .environment => |change| switch (change) {
                .ui_font => |font| {
                    const family = font.keptFamily();
                    self.dropped_text_bytes +|= saturatingCount(font.family.len - family.len);
                    self.keep(.{ .environment = .{ .ui_font = .{ .family = self.copyText(family), .size = font.size } } });
                },
                else => self.keep(event),
            },
            else => self.keep(event),
        }
    }

    /// The bytes an event points to, which `append` copies.
    pub fn borrowedBytes(event: input.Event) []const u8 {
        return switch (event) {
            .text => |text| text,
            .files_dropped => |drop| drop.path_list,
            .data_dropped => |drop| drop.items,
            .composition => |composition| composition.text,
            .text_edit => |edit| edit.text,
            .environment => |change| switch (change) {
                .ui_font => |font| font.family,
                else => &.{},
            },
            else => &.{},
        };
    }

    /// As much of `text` as fits in `text_buffer`, cut at a character.
    fn copyText(self: *RecordBuilder, text: []const u8) []const u8 {
        const room = self.text_buffer.len - self.text_len;
        var kept = @min(text.len, room);
        if (kept < text.len) {
            while (kept > 0 and text[kept] & 0b1100_0000 == 0b1000_0000) kept -= 1;
            self.dropped_text_bytes +|= saturatingCount(text.len - kept);
        }
        const copy = self.text_buffer[self.text_len..][0..kept];
        @memcpy(copy, text[0..kept]);
        self.text_len += kept;
        return copy;
    }

    fn appendDataDropped(self: *RecordBuilder, drop: input.DataDropped) void {
        const start = self.text_len;
        var items = drop.iterator();
        while (items.next()) |item| {
            const item_len = item.bytes.len + 2;
            if (item_len > self.text_buffer.len - self.text_len) {
                self.dropped_text_bytes +|= saturatingCount(item_len);
                continue;
            }
            const kept_item = self.text_buffer[self.text_len..][0..item_len];
            kept_item[0] = @intFromEnum(item.kind);
            @memcpy(kept_item[1..][0..item.bytes.len], item.bytes);
            kept_item[item_len - 1] = 0;
            self.text_len += item_len;
        }
        if (self.text_len == start) return;
        var copy = drop;
        copy.items = self.text_buffer[start..self.text_len];
        self.keep(.{ .data_dropped = copy });
    }

    fn keep(self: *RecordBuilder, event: input.Event) void {
        self.event_buffer[self.event_count] = event;
        self.event_count += 1;
    }

    /// `append(.{ .text = text })`.
    pub fn appendText(self: *RecordBuilder, text: []const u8) void {
        if (self.event_count == self.event_buffer.len) return self.append(.{ .text = text });
        const copy = self.copyText(text);
        if (copy.len == 0) return;
        self.keep(.{ .text = copy });
    }

    /// `append(.{ .files_dropped = drop })`: paths that do not fit are
    /// dropped whole, and a drop with none left is not appended.
    pub fn appendFilesDropped(self: *RecordBuilder, drop: input.FilesDropped) void {
        if (self.event_count == self.event_buffer.len) return self.append(.{ .files_dropped = drop });
        const start = self.text_len;
        var paths = drop.paths();
        while (paths.next()) |path| {
            if (path.len + 1 > self.text_buffer.len - self.text_len) {
                self.dropped_text_bytes +|= saturatingCount(path.len + 1);
                continue;
            }
            @memcpy(self.text_buffer[self.text_len..][0..path.len], path);
            self.text_buffer[self.text_len + path.len] = 0;
            self.text_len += path.len + 1;
        }
        if (self.text_len == start) return;
        var copy = drop;
        copy.path_list = self.text_buffer[start..self.text_len];
        self.keep(.{ .files_dropped = copy });
    }

    /// Valid until the next `begin`.
    pub fn events(self: *const RecordBuilder) []const input.Event {
        return self.event_buffer[0..self.event_count];
    }

    /// The record for a `Context` without sources. It borrows the
    /// builder's memory until the next `begin`.
    pub fn record(self: *const RecordBuilder) FrameRecord {
        return .{ .params = self.params, .events = self.events(), .origin_starts = self.origin_starts };
    }

    /// The record for a `Context` with sources, which swap rather than
    /// replay: `builder.recordWith(Ui.Deliveries)`.
    pub fn recordWith(self: *const RecordBuilder, comptime Deliveries: type) FrameRecordWith(Deliveries) {
        return .{ .params = self.params, .events = self.events(), .origin_starts = self.origin_starts };
    }

    fn saturatingCount(count: usize) u32 {
        return std.math.lossyCast(u32, count);
    }
};

/// The pointer's shape. Hosts map each to the closest their OS has.
pub const Cursor = enum(u8) {
    default,
    /// A link or button: usually a hand.
    pointer,
    /// An I-beam, over editable text.
    text,
    crosshair,
    move,
    grab,
    grabbing,
    not_allowed,
    wait,
    /// Busy, but still accepting input.
    progress,
    help,
    resize_horizontal,
    resize_vertical,
    /// From the top-left corner to the bottom-right.
    resize_nwse,
    /// From the top-right corner to the bottom-left.
    resize_nesw,
};

/// Where the focused editable's caret is, so the host can place the IME
/// window beside it and show an on-screen keyboard.
/// The focused editable's text-input session, which a frame carries in
/// `HostRequests.text_input`: where its caret is, and what it holds, so an
/// input method composes at the caret and an on-screen keyboard predicts
/// from the text around it. Its offsets are UTF-8 byte offsets in the
/// field's text; `surrounding` lives as long as the frame.
pub const TextInputSession = struct {
    /// The editable's id hash.
    field: u64 = 0,
    /// In layout units, from the surface's top-left.
    caret: Rect,
    /// The editable's own, which an on-screen keyboard keeps in view.
    bounds: Rect = .{},
    /// Up to `surrounding_capacity` bytes of the text around the
    /// selection, cut at characters; empty for a concealed field.
    surrounding: []const u8 = "",
    /// Where `surrounding` starts in the field's text.
    surrounding_start: u32 = 0,
    selection: [2]u32 = .{ 0, 0 },
    composing: ?[2]u32 = null,
    revision: u32 = 0,
    purpose: input.TextPurpose = .text,
    hints: input.TextHints = .{},
    enter: input.EnterKey = .default,

    pub const surrounding_capacity = 1024;

    /// The part of `text` around `selection` that a session sends: all of
    /// it when it fits, else `surrounding_capacity` bytes centred on the
    /// selection, or from its start when the selection is longer, each end
    /// moved inward to a character's start.
    pub fn surroundingRange(text: []const u8, selection: [2]u32) [2]u32 {
        if (text.len <= surrounding_capacity) return .{ 0, @intCast(text.len) };
        const low = @min(@min(selection[0], selection[1]), text.len);
        const high = @min(@max(selection[0], selection[1]), text.len);
        const spare = surrounding_capacity -| (high - low);
        var start = low -| spare / 2;
        const end = @min(text.len, start + surrounding_capacity);
        start = end -| surrounding_capacity;
        var first = start;
        while (first < end and isContinuation(text[first])) first += 1;
        var last = end;
        while (last > first and last < text.len and isContinuation(text[last])) last -= 1;
        return .{ @intCast(first), @intCast(last) };
    }

    fn isContinuation(byte: u8) bool {
        return byte & 0b1100_0000 == 0b1000_0000;
    }
};

/// Hosts that construct a request from a caret alone still name it so.
pub const TextInputArea = TextInputSession;

/// The monitor a window fills in fullscreen: the one it is on, or one by its
/// index.
pub const FullscreenOn = union(enum) { own_monitor, monitor: input.MonitorIndex };

/// What a frame asks the host to do to its window, once. What the window
/// becomes is reported back in `Environment.window_state` and the viewport.
pub const WindowOperation = union(enum) {
    minimize,
    maximize,
    restore,
    enter_fullscreen: FullscreenOn,
    leave_fullscreen,
    activate,
    request_attention,
    /// Width and height, in layout units.
    resize: [2]f32,
};

/// What a frame asks of its window.
pub const WindowRequests = struct {
    operation: ?WindowOperation = null,
};

/// What a frame asks of the host rather than the renderer.
pub const HostRequests = struct {
    /// The shape for the hot element under the hovering pointer.
    cursor: Cursor = .default,
    /// Null when no editable is focused: the host hides its text input.
    text_input: ?TextInputSession = null,
    window: WindowRequests = .{},
};

/// When the loop next turns. Declared soonest first, which `sooner` relies
/// on.
pub const NextFrame = union(enum) {
    immediately,
    /// When the surface's frame clock next takes a frame, which a host
    /// without one treats as `.immediately`.
    next_display_frame,
    at: Instant,
    /// Sleep until input arrives or something wakes the host.
    on_event,

    /// The one that comes first, for a loop that waits on more than one:
    /// a host that owns the `Io` folds in when its tasks next wake. The next
    /// display frame counts as sooner than any instant, since a frame drawn
    /// before it would not be seen before it, so a wake folded in as `.at`
    /// may be late by up to one refresh.
    ///
    /// ```zig
    /// const next = (try driver.step()) orelse return;
    /// schedule(if (stepped.nextWake()) |instant| next.sooner(.{ .at = instant }) else next);
    /// ```
    pub fn sooner(self: NextFrame, other: NextFrame) NextFrame {
        if (@intFromEnum(std.meta.activeTag(other)) < @intFromEnum(std.meta.activeTag(self))) return other;
        if (self != .at or other != .at) return self;
        return .{ .at = if (other.at.isBefore(self.at)) other.at else self.at };
    }
};

/// What a surface's frame clock says, read from the host with
/// `zuiFrameClock` after each wait.
pub const FrameClock = struct {
    /// False while the surface cannot take a frame: the last one committed
    /// is not yet shown, or the window is hidden.
    ready: bool = true,
    /// When a frame committed now is expected on screen; null when the
    /// host cannot tell.
    predicted: ?Instant = null,
    /// The display's refresh interval; 0 when unknown or variable.
    refresh_ns: u64 = 0,
    /// The last frame the platform showed.
    shown: ?FrameShown = null,
    /// The pixel size the platform asked the surface to take, which no
    /// frame has been presented at yet: a resize the host has not
    /// acknowledged.
    unacknowledged_size: ?[2]u32 = null,
};

/// A frame the platform showed, by the number `zuiPresenting` gave it.
pub const FrameShown = struct {
    frame: u64,
    at: Instant,
};

/// The frame a renderer is about to present to a surface, which a host
/// that keeps a frame clock is told of in `zuiPresenting`.
pub const PresentedFrame = struct {
    /// `Frame.number`.
    frame: u64,
    /// The size it was drawn at, which acknowledges a resize to that size.
    pixel_size: [2]u32,
};

test "the sooner of two next frames is the one that comes first" {
    const early: NextFrame = .{ .at = .fromNanoseconds(10) };
    const late: NextFrame = .{ .at = .fromNanoseconds(20) };
    const idle: NextFrame = .on_event;
    try std.testing.expectEqual(early, early.sooner(late));
    try std.testing.expectEqual(early, late.sooner(early));
    try std.testing.expectEqual(early, idle.sooner(early));
    try std.testing.expectEqual(early, early.sooner(idle));
    try std.testing.expectEqual(NextFrame.immediately, early.sooner(.immediately));
    try std.testing.expectEqual(idle, idle.sooner(idle));
    const display: NextFrame = .next_display_frame;
    try std.testing.expectEqual(display, early.sooner(display));
    try std.testing.expectEqual(display, display.sooner(idle));
    try std.testing.expectEqual(NextFrame.immediately, display.sooner(.immediately));
}

test "a record expects its frame on screen when predicted, else now" {
    const polled: FrameParams = .{ .now = .fromNanoseconds(5), .viewport = .{ 1, 1 } };
    try std.testing.expectEqual(Instant.fromNanoseconds(5), polled.expectedOnScreen());
    var predicted = polled;
    predicted.predicted = .fromNanoseconds(21);
    try std.testing.expectEqual(Instant.fromNanoseconds(21), predicted.expectedOnScreen());
}

test "instants measure the seconds between them" {
    const start: Instant = .fromNanoseconds(1_000_000_000);
    try std.testing.expectEqual(@as(f32, 0.5), start.addSeconds(0.5).secondsSince(start));
    try std.testing.expectEqual(@as(f32, 0), start.secondsSince(start.addSeconds(1)));
    try std.testing.expect(start.isBefore(start.addNanoseconds(1)));
}
