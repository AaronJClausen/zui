const std = @import("std");
const zui = @import("zui");
const browser_input = @import("browser_input.zig");
const PageTextInput = @import("page_text_input.zig").PageTextInput;
const SteppedIo = @import("stepped_io.zig").SteppedIo;
const AnimationFrameClock = @import("animation_frame_clock.zig").AnimationFrameClock;

/// When the platform takes the next turn. Each schedule replaces the one before.
pub const Schedule = union(enum) {
    animation_frame,
    /// On the platform's clock.
    timer: zui.Instant,
    /// Not until input or a wake arrives.
    input,
    ended,
};

/// Each turn polls and steps the application, then schedules the next.
pub const Turns = struct {
    host: *anyopaque,
    takeFn: *const fn (*anyopaque) anyerror!void,

    pub fn take(self: Turns) anyerror!void {
        return self.takeFn(self.host);
    }
};

pub const BrowserPointer = browser_input.BrowserPointer;
pub const DroppedData = browser_input.DroppedData;

/// The page's change to the field of its text-input session, a `zui.TextEdit`
/// that always says where the selection goes.
pub const BrowserTextEdit = struct {
    field: u64,
    revision: u32,
    replace: [2]u32,
    selection: [2]u32,
    at_milliseconds: f64,
};

/// The page's settings, sent as text: a `bool` as `"true"` or `"false"`, an enum
/// by its tag name, an unset optional as `"none"`, a locale as its BCP 47 tag, a
/// color as `#rrggbb`, and a text scale as a finite decimal above 0.
///
/// ```zig
/// host.changeSetting("theme", "dark");
/// host.changeSetting("locale", "fr-CA");
/// host.changeSetting("accent", "#0075ff");
/// host.changeSetting("text_scale", "1.25");
/// host.changeSetting("power", "battery");
/// host.changeSetting("first_weekday", "monday");
/// ```
pub const PageEnvironment = struct {
    theme: zui.Environment.Theme = .light,
    contrast: zui.Environment.Contrast = .normal,
    reduced_motion: bool = false,
    reduced_transparency: bool = false,
    text_scale: f32 = 1,
    locale: zui.Locale = .default,
    direction: zui.ReadingDirection = .left_to_right,
    power: zui.Environment.Power = .plugged,
    window_focused: bool = true,
    accent: ?zui.Color = null,
    hour_cycle: ?zui.HourCycle = null,
    first_weekday: ?zui.Weekday = null,

    const Setting = std.meta.FieldEnum(PageEnvironment);

    /// False, with nothing changed, for an unknown name or value.
    pub fn set(self: *PageEnvironment, name: []const u8, text: []const u8) bool {
        const setting = std.meta.stringToEnum(Setting, name) orelse return false;
        switch (setting) {
            inline else => |field| {
                const Value = @FieldType(PageEnvironment, @tagName(field));
                @field(self, @tagName(field)) = parseSetting(Value, text) orelse return false;
            },
        }
        return true;
    }

    fn parseSetting(comptime Value: type, text: []const u8) ?Value {
        if (Value == bool) {
            if (std.mem.eql(u8, text, "true")) return true;
            if (std.mem.eql(u8, text, "false")) return false;
            return null;
        }
        if (Value == f32) return positiveScale(text);
        if (Value == zui.Locale) return localeKeepingWholeSubtags(text);
        if (Value == ?zui.Color) return colorOrNone(text);
        if (@typeInfo(Value) == .optional) return tagOrNone(@typeInfo(Value).optional.child, text);
        return std.meta.stringToEnum(Value, text);
    }

    fn positiveScale(text: []const u8) ?f32 {
        const scale = std.fmt.parseFloat(f32, text) catch return null;
        return if (std.math.isFinite(scale) and scale > 0) scale else null;
    }

    fn colorOrNone(text: []const u8) ??zui.Color {
        if (std.mem.eql(u8, text, "none")) return @as(?zui.Color, null);
        if (text.len != 7 or text[0] != '#') return null;
        for (text[1..]) |digit| if (!std.ascii.isHex(digit)) return null;
        const hex = std.fmt.parseInt(u24, text[1..], 16) catch unreachable;
        return zui.Color.rgb(hex);
    }

    fn tagOrNone(comptime Tag: type, text: []const u8) ??Tag {
        if (std.mem.eql(u8, text, "none")) return @as(?Tag, null);
        const tag = std.meta.stringToEnum(Tag, text) orelse return null;
        return tag;
    }

    /// `"en-US-x-twain-and-tom-sawyer" -> "en-US-x-twain-and-tom"`
    fn localeKeepingWholeSubtags(language_tag: []const u8) ?zui.Locale {
        if (language_tag.len == 0) return null;
        var kept = language_tag;
        while (kept.len > zui.Locale.capacity) {
            kept = kept[0 .. std.mem.lastIndexOfScalar(u8, kept, '-') orelse return null];
        }
        return zui.Locale.parse(kept) catch unreachable;
    }
};

/// Zones read at once; another is `Busy`.
const time_zone_read_capacity = 4;

/// A host whose loop is the page's event loop, which `Platform` runs.
///
/// `Platform` declares:
/// - `now`: the page's clock.
/// - `schedule`: when to take the next turn.
/// - `wake`, from any thread: take a turn, or call `answerWake`, on the thread
///   that takes the turns.
/// - `showCursor`: the canvas's cursor.
/// - `run`: the event loop, which takes each turn as scheduled until `.ended`.
/// - `showTextInput`: the text-input session, a `zui_web.PageTextInput` in
///   JSON, or null to hide the text field.
/// - `writeClipboard`: valid UTF-8 to copy.
/// - `readClipboard`: call `answerClipboardRead` or `failClipboardRead` with
///   the same id later.
/// - `readTimeZone`: a zone's name, or "" for the system's own zone: call
///   `answerTimeZone` or `failTimeZone` with the same id later.
/// - `openUrl`: a URL that `zui.isOpenableUrl` accepts.
/// - `watchAnimationFrame`: call `animationFrame` on the next animation frame,
///   without taking a turn.
///
/// ```zig
/// const Host = zui_web.HostOn(WorkerPlatform);
/// // From the page's messages, on the thread that takes the turns:
/// host.attachCanvas(canvas_id, .{ css_width, css_height }, device_pixel_ratio);
/// _ = host.animationFrame(animation_frame_timestamp);
/// host.pointerMove(.{ .id = 1, .kind = 0, .position = .{ x, y }, .at_milliseconds = event_time });
/// host.loseContext();
/// host.changeSetting("theme", "dark");
/// host.showPage(false);
/// ```
pub fn HostOn(comptime Platform: type) type {
    comptime checkPlatform(Platform);
    return struct {
        const Self = @This();

        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.web);

        pub const inbox_event_capacity = 256;
        pub const inbox_text_capacity = 1024;
        pub const dropped_data_capacity = DroppedData.bytes_most;
        pub const clipboard_text_capacity = 64 * 1024;
        pub const url_capacity = 8 * 1024;
        pub const time_zone_capacity = 4 * 1024;

        platform: Platform = .{},
        canvas: ?u32 = null,
        canvas_css_size: [2]f32 = .{ 0, 0 },
        device_pixel_ratio: f32 = 1,
        inbox: Inbox = .{},
        shown_cursor: ?zui.Cursor = null,
        text_input_json: [2][PageTextInput.json_bytes_most]u8 = undefined,
        shown_text_input: ?[]const u8 = null,
        css_pixels_per_unit: f32 = 1,
        pending_clipboard_read: ?PendingRead = null,
        clipboard_reads: u32 = 0,
        pending_time_zone_reads: [time_zone_read_capacity]?PendingRead = @splat(null),
        time_zone_reads: u32 = 0,
        context_lost: bool = false,
        page_shown: bool = true,
        frame_clock: AnimationFrameClock = .{},
        redraw_requested: bool = false,
        surfaces_suspended: bool = false,
        page_environment: PageEnvironment = .{},
        reported_environment: ?PageEnvironment = null,
        woken: std.atomic.Value(bool) = .init(false),
        scheduled: Schedule = .input,
        phase: Phase = .not_running,
        io: std.Io = undefined,
        driver: zui.Driver = undefined,

        const Phase = enum { not_running, awaiting_start, running, ended };

        const PendingRead = struct { id: u32, request: zui.ServiceRequest, sink: zui.ServiceSink };

        /// One read at a time: another while one waits is `Busy`.
        pub const zuiClipboard = struct {
            pub fn write(host: *Self, text: []const u8) zui.ServiceError!void {
                if (text.len > clipboard_text_capacity) return error.TooLarge;
                if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
                host.platform.writeClipboard(text);
            }

            pub fn read(host: *Self, request: zui.ServiceRequest, sink: zui.ServiceSink) zui.ServiceError!void {
                if (host.pending_clipboard_read != null) return error.Busy;
                host.clipboard_reads +%= 1;
                host.pending_clipboard_read = .{ .id = host.clipboard_reads, .request = request, .sink = sink };
                host.platform.readClipboard(host.clipboard_reads);
            }
        };

        pub const zuiOpenUrl = struct {
            pub fn open(host: *Self, url: []const u8) zui.ServiceError!void {
                if (url.len > url_capacity) return error.TooLarge;
                if (!std.unicode.utf8ValidateSlice(url)) return error.InvalidUtf8;
                if (!zui.isOpenableUrl(url)) return error.InvalidUrl;
                host.platform.openUrl(url);
            }
        };

        /// The page reads the offsets of `Intl.DateTimeFormat`, so the zone's file has
        /// the changes of the years around now, no yearly rule and no coordinates.
        pub const zuiTimeZones = struct {
            pub fn read(host: *Self, request: zui.ServiceRequest, name: []const u8, sink: zui.ServiceSink) zui.ServiceError!void {
                if (name.len > 0 and !zui.isTimeZoneName(name)) return error.InvalidTimeZone;
                const free = for (&host.pending_time_zone_reads) |*pending| {
                    if (pending.* == null) break pending;
                } else return error.Busy;
                host.time_zone_reads +%= 1;
                free.* = .{ .id = host.time_zone_reads, .request = request, .sink = sink };
                host.platform.readTimeZone(host.time_zone_reads, name);
            }
        };

        pub fn answerTimeZone(self: *Self, id: u32, name: []const u8, tzif: []const u8) void {
            const pending = self.takeTimeZoneRead(id) orelse return;
            self.publish(pending, .{ .time_zone = .{ .name = name, .tzif = tzif } }, 0);
        }

        pub fn failTimeZone(self: *Self, id: u32, failure: zui.ServiceFailure) void {
            const pending = self.takeTimeZoneRead(id) orelse return;
            self.publish(pending, .{ .failed = failure }, 0);
        }

        fn takeTimeZoneRead(self: *Self, id: u32) ?PendingRead {
            for (&self.pending_time_zone_reads) |*slot| if (slot.*) |pending| if (pending.id == id) {
                slot.* = null;
                return pending;
            };
            return null;
        }

        /// `text` is what was kept of the clipboard's `whole_bytes`.
        pub fn answerClipboardRead(self: *Self, id: u32, text: []const u8, whole_bytes: usize) void {
            const pending = self.takeClipboardRead(id) orelse return;
            self.publish(pending, .{ .clipboard_text = text }, std.math.lossyCast(u32, whole_bytes -| text.len));
        }

        pub fn failClipboardRead(self: *Self, id: u32, failure: zui.ServiceFailure) void {
            const pending = self.takeClipboardRead(id) orelse return;
            self.publish(pending, .{ .failed = failure }, 0);
        }

        fn takeClipboardRead(self: *Self, id: u32) ?PendingRead {
            const pending = self.pending_clipboard_read orelse return null;
            if (pending.id != id) return null;
            self.pending_clipboard_read = null;
            return pending;
        }

        fn publish(self: *Self, pending: PendingRead, outcome: zui.ServiceAnswer.Outcome, left_out_bytes: u32) void {
            const answer: zui.ServiceAnswer = .{ .request = pending.request, .outcome = outcome, .left_out_bytes = left_out_bytes };
            self.zuiWaker().wakeIf(pending.sink.publish(&answer));
        }

        const Run = @typeInfo(@TypeOf(Platform.run)).@"fn".return_type.?;
        const runs_forever = Run == noreturn;

        const Inbox = struct {
            events_in_css_pixels: [inbox_event_capacity]zui.Event = undefined,
            event_count: usize = 0,
            text: [inbox_text_capacity]u8 = undefined,
            text_len: usize = 0,
            dropped_items: [dropped_data_capacity]u8 = undefined,
            dropped_item_len: usize = 0,
            dropped_events: u32 = 0,
            dropped_text_bytes: u32 = 0,

            fn push(self: *Inbox, event: zui.Event) void {
                if (event == .pointer_move and self.event_count > 0) {
                    const last = &self.events_in_css_pixels[self.event_count - 1];
                    if (last.* == .pointer_move and last.pointer_move.pointer.id == event.pointer_move.pointer.id) {
                        last.* = event;
                        return;
                    }
                }
                if (event == .drag_over and event.drag_over.phase == .moved and self.event_count > 0) {
                    const last = &self.events_in_css_pixels[self.event_count - 1];
                    if (last.* == .drag_over and last.drag_over.phase == .moved) {
                        last.* = event;
                        return;
                    }
                }
                if (!self.makeRoom()) {
                    self.dropped_events +|= 1;
                    return;
                }
                self.events_in_css_pixels[self.event_count] = event;
                self.event_count += 1;
            }

            /// Drops the oldest move, so a flood of moves loses no press or release.
            fn makeRoom(self: *Inbox) bool {
                if (self.event_count < inbox_event_capacity) return true;
                const queued = self.events_in_css_pixels[0..self.event_count];
                const oldest_move = for (queued, 0..) |kept, index| {
                    if (kept == .pointer_move) break index;
                } else return false;
                std.mem.copyForwards(zui.Event, queued[oldest_move .. queued.len - 1], queued[oldest_move + 1 ..]);
                self.event_count -= 1;
                return true;
            }

            /// Copies the text `event` points to. A composition replaces the one just
            /// before it.
            fn pushWithText(self: *Inbox, event: zui.Event) void {
                if (event == .composition and self.event_count > 0) {
                    const last = self.events_in_css_pixels[self.event_count - 1];
                    if (last == .composition and last.composition.field == event.composition.field) {
                        self.event_count -= 1;
                        self.text_len -= last.composition.text.len;
                    }
                }
                const utf8 = zui.RecordBuilder.borrowedBytes(event);
                const fits = utf8.len <= inbox_text_capacity - self.text_len and self.makeRoom();
                if (!fits) {
                    self.dropped_text_bytes +|= std.math.lossyCast(u32, utf8.len);
                    return;
                }
                const start = self.text_len;
                @memcpy(self.text[start..][0..utf8.len], utf8);
                self.text_len += utf8.len;
                var kept = event;
                switch (kept) {
                    .text => |*text| text.* = self.text[start..self.text_len],
                    .composition => |*composition| composition.text = self.text[start..self.text_len],
                    .text_edit => |*edit| edit.text = self.text[start..self.text_len],
                    else => unreachable,
                }
                self.push(kept);
            }

            fn pushDropped(self: *Inbox, data: DroppedData, css_position: [2]f32, dropped_at: zui.Instant) void {
                const written = data.writeItems(self.dropped_items[self.dropped_item_len..]);
                self.dropped_text_bytes +|= std.math.lossyCast(u32, written.left_out_bytes);
                if (written.items.len == 0) return;
                self.dropped_item_len += written.items.len;
                self.push(.{ .data_dropped = .{ .position = css_position, .items = written.items, .at = dropped_at } });
            }

            fn clear(self: *Inbox) void {
                self.* = .{};
            }
        };

        pub fn zuiRun(self: *Self, io: std.Io, _: zui.WindowOptions, driver: zui.Driver) if (runs_forever) noreturn else anyerror!void {
            self.begin(io, driver);
            if (comptime runs_forever) {
                self.platform.run(self.turns());
            } else {
                defer self.end();
                return self.platform.run(self.turns());
            }
        }

        fn begin(self: *Self, io: std.Io, driver: zui.Driver) void {
            self.io = io;
            self.driver = driver;
            self.phase = .awaiting_start;
            self.scheduleTurn(if (self.canStart()) .animation_frame else .input);
        }

        fn canStart(self: *const Self) bool {
            return self.canvas != null and !self.context_lost;
        }

        pub fn turns(self: *Self) Turns {
            return .{ .host = self, .takeFn = takeTurn };
        }

        fn takeTurn(context: *anyopaque) anyerror!void {
            const self: *Self = @ptrCast(@alignCast(context));
            return self.turn();
        }

        fn turn(self: *Self) anyerror!void {
            switch (self.phase) {
                .not_running, .ended => return,
                .awaiting_start => {
                    _ = self.woken.swap(false, .acq_rel);
                    if (!self.canStart()) return self.scheduleTurn(.input);
                    try self.driver.start(self.io);
                    self.phase = .running;
                },
                .running => {},
            }
            const stepped = SteppedIo.behind(self.io);
            if (stepped) |stepped_io| stepped_io.step(self.platform.now().nanoseconds);
            // A wake before this turn's frame, the tasks' included, is drawn by it.
            _ = self.woken.swap(false, .acq_rel);
            if (!self.context_lost and self.page_shown) try self.resumeSurfaces();
            if (self.context_lost) self.suspendSurfaces();
            const next = try self.driver.step() orelse return self.end();
            // After the step, so the application polled the `background` first.
            if (!self.page_shown) self.suspendSurfaces();
            self.scheduleTurn(self.scheduleAfter(next, stepped));
        }

        /// Tasks run only inside a step, so the next turn comes by the first task's
        /// wake.
        fn scheduleAfter(self: *const Self, next: zui.NextFrame, stepped: ?*SteppedIo) Schedule {
            var sooner = next;
            if (stepped) |stepped_io| {
                if (stepped_io.nextWakeNanoseconds()) |wake_nanoseconds| {
                    sooner = sooner.sooner(.{ .at = .fromNanoseconds(std.math.lossyCast(u64, wake_nanoseconds)) });
                }
            }
            const inbox_waits_for_a_poll = self.inbox.event_count > 0 and !self.surfaces_suspended;
            if (self.woken.load(.acquire) or inbox_waits_for_a_poll) sooner = .immediately;
            return switch (sooner) {
                .immediately, .next_display_frame => .animation_frame,
                .at => |instant| .{ .timer = instant },
                .on_event => .input,
            };
        }

        fn suspendSurfaces(self: *Self) void {
            if (self.surfaces_suspended) return;
            self.driver.suspendSurfaces();
            self.surfaces_suspended = true;
        }

        fn resumeSurfaces(self: *Self) !void {
            if (!self.surfaces_suspended) return;
            try self.driver.resumeSurfaces();
            self.surfaces_suspended = false;
        }

        fn end(self: *Self) void {
            switch (self.phase) {
                .not_running, .ended => return,
                .awaiting_start, .running => {},
            }
            self.driver.stop();
            self.phase = .ended;
            self.scheduleTurn(.ended);
        }

        fn scheduleTurn(self: *Self, schedule: Schedule) void {
            self.scheduled = schedule;
            self.platform.schedule(schedule);
            const watches_for_unanswered_frame = switch (schedule) {
                .animation_frame, .ended => false,
                .timer, .input => self.page_shown and self.frame_clock.hasUnansweredFrame(),
            };
            if (watches_for_unanswered_frame) self.platform.watchAnimationFrame();
            if (watches_for_unanswered_frame or schedule == .animation_frame) self.frame_clock.requestingAnimationFrame(self.platform.now());
        }

        fn needTurn(self: *Self) void {
            switch (self.phase) {
                .not_running, .ended => return,
                .awaiting_start, .running => {},
            }
            const turn_comes_soon_enough = switch (self.scheduled) {
                .animation_frame => true,
                .timer => |due| self.isDueByNextAnimationFrame(due),
                .input, .ended => false,
            };
            if (!turn_comes_soon_enough) self.scheduleTurn(.animation_frame);
        }

        fn isDueByNextAnimationFrame(self: *Self, due: zui.Instant) bool {
            const now = self.platform.now();
            const next_animation_frame = self.frame_clock.nextAnimationFrameAfter(now) orelse now;
            return !next_animation_frame.isBefore(due);
        }

        /// The driver starts on the first turn after the canvas arrives.
        pub fn attachCanvas(self: *Self, id: u32, css_size: [2]f32, device_pixel_ratio: f32) void {
            self.canvas = id;
            self.canvas_css_size = css_size;
            self.device_pixel_ratio = device_pixel_ratio;
            self.needTurn();
        }

        pub fn resize(self: *Self, css_size: [2]f32, device_pixel_ratio: f32) void {
            const changed = !std.meta.eql(self.canvas_css_size, css_size) or self.device_pixel_ratio != device_pixel_ratio;
            self.canvas_css_size = css_size;
            self.device_pixel_ratio = device_pixel_ratio;
            if (changed) self.redraw_requested = true;
            self.needTurn();
        }

        /// Takes the timestamp the animation frame's callback was given, before the
        /// turn that frame takes. True asks for another animation frame.
        pub fn animationFrame(self: *Self, at_milliseconds: f64) bool {
            const awaits_another = self.frame_clock.animationFrame(browser_input.instant(at_milliseconds));
            return awaits_another and self.page_shown;
        }

        /// Call on `webglcontextlost`.
        pub fn loseContext(self: *Self) void {
            self.context_lost = true;
            self.needTurn();
        }

        /// Call on `webglcontextrestored`.
        pub fn restoreContext(self: *Self) void {
            self.context_lost = false;
            self.redraw_requested = true;
            self.needTurn();
        }

        pub fn changeSetting(self: *Self, name: []const u8, text: []const u8) void {
            const before = self.page_environment;
            if (!self.page_environment.set(name, text)) return;
            if (!std.meta.eql(before, self.page_environment)) self.needTurn();
        }

        /// Call when `document.visibilityState` changes.
        pub fn showPage(self: *Self, shown: bool) void {
            if (shown == self.page_shown) return;
            self.page_shown = shown;
            if (shown) self.redraw_requested = true else self.frame_clock.forgetUnansweredFrame();
            self.deliver(.{ .lifecycle = if (shown) .foreground else .background });
        }

        pub fn pointerDown(self: *Self, pointer: BrowserPointer, browser_button: u32) void {
            const pressed = browser_input.button(browser_button) orelse return;
            self.deliver(.{ .pointer_down = .{ .pointer = browser_input.pointer(pointer), .button = pressed } });
        }

        pub fn pointerUp(self: *Self, pointer: BrowserPointer, browser_button: u32) void {
            const released = browser_input.button(browser_button) orelse return;
            self.deliver(.{ .pointer_up = .{ .pointer = browser_input.pointer(pointer), .button = released } });
        }

        pub fn pointerMove(self: *Self, pointer: BrowserPointer) void {
            self.deliver(.{ .pointer_move = .{ .pointer = browser_input.pointer(pointer) } });
        }

        pub fn pointerCancel(self: *Self, browser_pointer_id: u32, browser_kind: u32) void {
            self.deliver(.{ .pointer_cancel = browser_input.pointerId(browser_input.pointerKind(browser_kind), browser_pointer_id) });
        }

        pub fn pointerLeave(self: *Self, browser_pointer_id: u32, browser_kind: u32) void {
            self.deliver(.{ .pointer_leave = browser_input.pointerId(browser_input.pointerKind(browser_kind), browser_pointer_id) });
        }

        pub fn wheel(self: *Self, css_position: [2]f32, delta: [2]f32, browser_delta_mode: u32, modifier_bits: u32, at_milliseconds: f64) void {
            self.deliver(.{ .wheel = browser_input.wheel(css_position, delta, browser_delta_mode, modifier_bits, at_milliseconds) });
        }

        /// `browser_phase` is 0 as data enters, 1 as it moves and 2 as it leaves,
        /// which a drop does first. `kind_bits` are what it offers: 4 for text,
        /// 8 for links.
        pub fn dragOver(self: *Self, browser_phase: u32, kind_bits: u32, css_position: [2]f32, modifier_bits: u32, at_milliseconds: f64) void {
            const drag = browser_input.dragOver(browser_phase, kind_bits, css_position, modifier_bits, at_milliseconds) orelse return;
            self.deliver(.{ .drag_over = drag });
        }

        pub fn dropData(self: *Self, data: DroppedData, css_position: [2]f32, at_milliseconds: f64) void {
            self.inbox.pushDropped(data, css_position, browser_input.instant(at_milliseconds));
            self.needTurn();
        }

        /// `modifier_bits` are Shift, Control, Alt, Meta, AltGraph, CapsLock and
        /// NumLock, from the lowest bit.
        pub fn key(self: *Self, down: bool, browser_key: []const u8, code: []const u8, modifier_bits: u32, repeat: bool, at_milliseconds: f64) void {
            const event = browser_input.keyEvent(browser_key, code, modifier_bits, repeat, at_milliseconds);
            self.deliver(if (down) .{ .key_down = event } else .{ .key_up = event });
        }

        pub fn typed(self: *Self, utf8: []const u8) void {
            self.inbox.pushWithText(.{ .text = utf8 });
            self.needTurn();
        }

        /// Offsets are UTF-8 bytes: `caret` in `utf8`, `replace` in the field's text.
        pub fn compose(self: *Self, field: u64, utf8: []const u8, caret: u32, replace: ?[2]u32, at_milliseconds: f64) void {
            self.inbox.pushWithText(.{ .composition = .{ .field = field, .text = utf8, .caret = caret, .replace = replace, .at = browser_input.instant(at_milliseconds) } });
            self.needTurn();
        }

        pub fn editText(self: *Self, edit: BrowserTextEdit, utf8: []const u8) void {
            self.inbox.pushWithText(.{ .text_edit = .{ .field = edit.field, .revision = edit.revision, .replace = edit.replace, .text = utf8, .selection = edit.selection, .at = browser_input.instant(edit.at_milliseconds) } });
            self.needTurn();
        }

        fn deliver(self: *Self, event: zui.Event) void {
            self.inbox.push(event);
            self.needTurn();
        }

        pub fn zuiPoll(self: *Self, window: zui.WindowId, record: *zui.RecordBuilder) bool {
            std.debug.assert(window == .main);
            const css_pixels_per_unit = record.params.zoom;
            self.css_pixels_per_unit = css_pixels_per_unit;
            const now = self.platform.now();
            record.begin(.{
                .now = now,
                .predicted = self.frame_clock.nextAnimationFrameAfter(now),
                .viewport = .{ self.canvas_css_size[0] / css_pixels_per_unit, self.canvas_css_size[1] / css_pixels_per_unit },
                .scale = @splat(self.device_pixel_ratio),
            });
            self.reportEnvironment(record);
            for (self.inbox.events_in_css_pixels[0..self.inbox.event_count]) |queued| {
                record.append(browser_input.inLayoutUnits(queued, css_pixels_per_unit));
            }
            record.dropped_events +|= self.inbox.dropped_events;
            record.dropped_text_bytes +|= self.inbox.dropped_text_bytes;
            self.inbox.clear();
            if (self.redraw_requested) {
                record.append(.redraw);
                self.redraw_requested = false;
            }
            return true;
        }

        pub fn zuiFrameClock(self: *Self, window: zui.WindowId) zui.FrameClock {
            std.debug.assert(window == .main);
            return self.frame_clock.read(self.platform.now(), self.inbox.event_count > 0);
        }

        /// Call on the thread that takes the turns: `performance.now()` has a
        /// different origin in each worker.
        pub fn zuiPresenting(self: *Self, window: zui.WindowId, frame: zui.PresentedFrame) void {
            std.debug.assert(window == .main);
            self.frame_clock.presenting(frame.frame, self.platform.now());
        }

        fn reportEnvironment(self: *Self, record: *zui.RecordBuilder) void {
            const reported = self.reported_environment;
            inline for (std.meta.fields(PageEnvironment)) |field| {
                const value = @field(self.page_environment, field.name);
                if (reported == null or !std.meta.eql(@field(reported.?, field.name), value)) {
                    record.append(.{ .environment = @unionInit(zui.EnvironmentChange, field.name, value) });
                }
            }
            self.reported_environment = self.page_environment;
        }

        pub fn zuiWaker(self: *Self) zui.Waker {
            return .{ .context = self, .wakeFn = wake };
        }

        fn wake(context: *anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context));
            self.woken.store(true, .release);
            self.platform.wake();
        }

        /// Call on the thread that takes the turns, after the platform's `wake`.
        pub fn answerWake(self: *Self) void {
            if (self.woken.load(.acquire)) self.needTurn();
        }

        pub fn zuiSurface(self: *Self, window: zui.WindowId) zui.Surface {
            std.debug.assert(window == .main);
            var pixel_size: [2]u32 = undefined;
            for (&pixel_size, self.canvas_css_size) |*pixels, css| pixels.* = std.math.lossyCast(u32, @round(css * self.device_pixel_ratio));
            return .{
                .window = window,
                .pixel_size = pixel_size,
                .scale = self.device_pixel_ratio,
                .path = .{ .native_window = .{ .web = .{ .canvas = self.canvas.? } } },
            };
        }

        pub fn zuiApply(self: *Self, window: zui.WindowId, requests: zui.HostRequests) void {
            std.debug.assert(window == .main);
            if (self.shown_cursor != requests.cursor) {
                self.shown_cursor = requests.cursor;
                self.platform.showCursor(requests.cursor);
            }
            self.showTextInput(requests.text_input);
        }

        fn showTextInput(self: *Self, requested: ?zui.TextInputSession) void {
            const session = requested orelse {
                if (self.shown_text_input != null) self.platform.showTextInput(null);
                self.shown_text_input = null;
                return;
            };
            const first_is_shown = if (self.shown_text_input) |shown| shown.ptr == &self.text_input_json[0] else false;
            const json = PageTextInput.writeJson(&self.text_input_json[@intFromBool(first_is_shown)], session, self.css_pixels_per_unit);
            if (self.shown_text_input) |shown| if (std.mem.eql(u8, shown, json)) return;
            self.shown_text_input = json;
            self.platform.showTextInput(json);
        }
    };
}

fn checkPlatform(comptime Platform: type) void {
    const name = @typeName(Platform);
    if (@typeInfo(Platform) != .@"struct") @compileError("zui_web: a web host's platform must be a struct type, got " ++ name);
    const calls = [_]struct { name: []const u8, Expected: type, expected_name: []const u8 }{
        .{ .name = "now", .Expected = fn (*Platform) zui.Instant, .expected_name = "fn (*" ++ name ++ ") zui.Instant" },
        .{ .name = "schedule", .Expected = fn (*Platform, Schedule) void, .expected_name = "fn (*" ++ name ++ ", zui_web.Schedule) void" },
        .{ .name = "wake", .Expected = fn (*Platform) void, .expected_name = "fn (*" ++ name ++ ") void" },
        .{ .name = "showCursor", .Expected = fn (*Platform, zui.Cursor) void, .expected_name = "fn (*" ++ name ++ ", zui.Cursor) void" },
    };
    for (calls) |call| {
        if (!@hasDecl(Platform, call.name)) @compileError("zui_web: " ++ name ++ " is not a web host's platform: missing `" ++ call.name ++ "`, which must be " ++ call.expected_name);
        if (@TypeOf(@field(Platform, call.name)) != call.Expected) @compileError("zui_web: " ++ name ++ "." ++ call.name ++ " must be " ++ call.expected_name ++ ", found " ++ @typeName(@TypeOf(@field(Platform, call.name))));
    }
    const run_name = "fn (*" ++ name ++ ", zui_web.Turns) !void, or noreturn";
    if (!@hasDecl(Platform, "run")) @compileError("zui_web: " ++ name ++ " is not a web host's platform: missing `run`, which must be " ++ run_name);
    const runs_turns = switch (@typeInfo(@TypeOf(Platform.run))) {
        .@"fn" => |function| function.params.len == 2 and function.params[0].type == *Platform and function.params[1].type == Turns and
            if (function.return_type) |Returned| Returned == noreturn or (@typeInfo(Returned) == .error_union and @typeInfo(Returned).error_union.payload == void) else false,
        else => false,
    };
    if (!runs_turns) @compileError("zui_web: " ++ name ++ ".run must be " ++ run_name ++ ", found " ++ @typeName(@TypeOf(Platform.run)));
    const page_calls = [_]struct { name: []const u8, Expected: type, expected_name: []const u8 }{
        .{ .name = "showTextInput", .Expected = fn (*Platform, ?[]const u8) void, .expected_name = "fn (*" ++ name ++ ", ?[]const u8) void" },
        .{ .name = "writeClipboard", .Expected = fn (*Platform, []const u8) void, .expected_name = "fn (*" ++ name ++ ", []const u8) void" },
        .{ .name = "readClipboard", .Expected = fn (*Platform, u32) void, .expected_name = "fn (*" ++ name ++ ", u32) void" },
        .{ .name = "readTimeZone", .Expected = fn (*Platform, u32, []const u8) void, .expected_name = "fn (*" ++ name ++ ", u32, []const u8) void" },
        .{ .name = "openUrl", .Expected = fn (*Platform, []const u8) void, .expected_name = "fn (*" ++ name ++ ", []const u8) void" },
        .{ .name = "watchAnimationFrame", .Expected = fn (*Platform) void, .expected_name = "fn (*" ++ name ++ ") void" },
    };
    for (page_calls) |call| {
        if (!@hasDecl(Platform, call.name)) @compileError("zui_web: " ++ name ++ " is not a web host's platform: missing `" ++ call.name ++ "`, which must be " ++ call.expected_name);
        if (@TypeOf(@field(Platform, call.name)) != call.Expected) @compileError("zui_web: " ++ name ++ "." ++ call.name ++ " must be " ++ call.expected_name ++ ", found " ++ @typeName(@TypeOf(@field(Platform, call.name))));
    }
}

const testing = std.testing;
const zui_testing = @import("zui_testing");

const ScriptedPlatform = struct {
    io: std.Io = undefined,
    still_clock: ?zui.Instant = null,
    scheduled: Schedule = .input,
    schedules: u32 = 0,
    cursors: [8]zui.Cursor = undefined,
    cursor_count: usize = 0,
    shown_text_input: ?[]const u8 = null,
    text_input_count: usize = 0,
    clipboard: [64 * 1024]u8 = undefined,
    clipboard_len: usize = 0,
    clipboard_denied: bool = false,
    clipboard_read: ?u32 = null,
    time_zone_reads: [time_zone_read_capacity]ScriptedZoneRead = undefined,
    time_zone_read_count: usize = 0,
    opened_url: [64]u8 = undefined,
    opened_url_len: usize = 0,
    woken: std.Io.Event = .unset,
    quitting: std.atomic.Value(bool) = .init(false),
    surface_change: ?SurfaceChange = null,
    display_refresh_ns: ?u64 = null,
    display_origin: zui.Instant = .zero,
    animation_frames_watched: u32 = 0,

    const SurfaceChange = enum { context_lost, context_restored, page_hidden, page_shown };

    const ScriptedZoneRead = struct { id: u32, name_buffer: [zui.longest_time_zone_name]u8 = undefined, name_len: usize };

    const longest_wait_ns = 10 * std.time.ns_per_s;

    pub fn now(self: *ScriptedPlatform) zui.Instant {
        return self.still_clock orelse .fromTimestamp(std.Io.Timestamp.now(self.io, .awake));
    }

    pub fn schedule(self: *ScriptedPlatform, next: Schedule) void {
        self.scheduled = next;
        self.schedules += 1;
    }

    pub fn wake(self: *ScriptedPlatform) void {
        self.woken.set(self.io);
    }

    pub fn showCursor(self: *ScriptedPlatform, cursor: zui.Cursor) void {
        self.cursors[self.cursor_count] = cursor;
        self.cursor_count += 1;
    }

    pub fn showTextInput(self: *ScriptedPlatform, json: ?[]const u8) void {
        self.shown_text_input = json;
        self.text_input_count += 1;
    }

    pub fn writeClipboard(self: *ScriptedPlatform, text: []const u8) void {
        @memcpy(self.clipboard[0..text.len], text);
        self.clipboard_len = text.len;
    }

    pub fn readClipboard(self: *ScriptedPlatform, id: u32) void {
        self.clipboard_read = id;
    }

    pub fn readTimeZone(self: *ScriptedPlatform, id: u32, name: []const u8) void {
        const zone_read = &self.time_zone_reads[self.time_zone_read_count];
        zone_read.* = .{ .id = id, .name_len = name.len };
        @memcpy(zone_read.name_buffer[0..name.len], name);
        self.time_zone_read_count += 1;
    }

    pub fn openUrl(self: *ScriptedPlatform, url: []const u8) void {
        @memcpy(self.opened_url[0..url.len], url);
        self.opened_url_len = url.len;
    }

    pub fn watchAnimationFrame(self: *ScriptedPlatform) void {
        self.animation_frames_watched += 1;
    }

    fn answerClipboardRead(self: *ScriptedPlatform, host: *ScriptedHost) void {
        const id = self.clipboard_read orelse return;
        self.clipboard_read = null;
        if (self.clipboard_denied) return host.failClipboardRead(id, .denied);
        host.answerClipboardRead(id, self.clipboard[0..self.clipboard_len], self.clipboard_len);
    }

    fn answerTimeZoneReads(self: *ScriptedPlatform, host: *ScriptedHost) void {
        const reads = self.time_zone_reads[0..self.time_zone_read_count];
        self.time_zone_read_count = 0;
        for (reads) |*zone_read| host.answerTimeZone(zone_read.id, zone_read.name_buffer[0..zone_read.name_len], "TZif");
    }

    fn quit(self: *ScriptedPlatform) void {
        self.quitting.store(true, .release);
        self.woken.set(self.io);
    }

    pub fn run(self: *ScriptedPlatform, host_turns: Turns) !void {
        const host: *ScriptedHost = @ptrCast(@alignCast(host_turns.host));
        while (!self.quitting.load(.acquire)) {
            if (self.surface_change) |change| {
                self.surface_change = null;
                switch (change) {
                    .context_lost => host.loseContext(),
                    .context_restored => host.restoreContext(),
                    .page_hidden => host.showPage(false),
                    .page_shown => host.showPage(true),
                }
            }
            if (self.scheduled == .ended) return;
            self.awaitSchedule(host, self.scheduled);
            if (self.quitting.load(.acquire)) return;
            self.answerClipboardRead(host);
            self.answerTimeZoneReads(host);
            self.woken.reset();
            try host_turns.take();
        }
    }

    fn awaitSchedule(self: *ScriptedPlatform, host: *ScriptedHost, next: Schedule) void {
        switch (next) {
            .ended => {},
            .animation_frame => self.awaitAnimationFrame(host),
            .timer => |instant| self.waitUntil(instant),
            .input => self.waitUntil(self.now().addNanoseconds(longest_wait_ns)),
        }
    }

    fn awaitAnimationFrame(self: *ScriptedPlatform, host: *ScriptedHost) void {
        const refresh_ns = self.display_refresh_ns orelse return;
        const since_origin = self.now().nanoseconds -| self.display_origin.nanoseconds;
        const frame_began = self.display_origin.addNanoseconds((since_origin / refresh_ns + 1) * refresh_ns);
        while (self.now().isBefore(frame_began)) self.io.sleep(.fromNanoseconds(frame_began.nanoseconds - self.now().nanoseconds), .awake) catch {};
        _ = host.animationFrame(@as(f64, @floatFromInt(frame_began.nanoseconds)) / std.time.ns_per_ms);
    }

    fn waitUntil(self: *ScriptedPlatform, instant: zui.Instant) void {
        const deadline: std.Io.Clock.Timestamp = .{ .raw = .{ .nanoseconds = instant.nanoseconds }, .clock = .awake };
        while (!self.woken.isSet() and self.now().isBefore(instant)) {
            self.woken.waitTimeout(self.io, .{ .deadline = deadline }) catch {};
        }
    }
};

const ScriptedHost = HostOn(ScriptedPlatform);

const ConformanceHarness = struct {
    web_host: ScriptedHost,
    surface_taken_by: enum { losing_the_context, hiding_the_page },

    pub fn host(self: *ConformanceHarness) *ScriptedHost {
        return &self.web_host;
    }

    pub fn takeSurfaceAway(self: *ConformanceHarness) void {
        self.web_host.platform.surface_change = switch (self.surface_taken_by) {
            .losing_the_context => .context_lost,
            .hiding_the_page => .page_hidden,
        };
    }

    pub fn giveSurfaceBack(self: *ConformanceHarness) void {
        self.web_host.platform.surface_change = switch (self.surface_taken_by) {
            .losing_the_context => .context_restored,
            .hiding_the_page => .page_shown,
        };
    }

    pub fn quit(self: *ConformanceHarness) void {
        self.web_host.platform.quit();
    }

    pub fn present(_: *ConformanceHarness, _: zui.WindowId, _: zui.PresentedFrame) void {}
};

test "the web host's logic, on a scripted page, keeps the pushed host's contract" {
    var harness: ConformanceHarness = .{ .web_host = .{ .platform = .{ .io = testing.io } }, .surface_taken_by = .losing_the_context };
    harness.web_host.attachCanvas(1, .{ 800, 600 }, 1);
    try zui_testing.expectPushedHostConforms(ScriptedHost, &harness, .{ .io = testing.io });
}

test "the web host's logic keeps the pushed host's contract when hiding the page takes its surface away" {
    var harness: ConformanceHarness = .{ .web_host = .{ .platform = .{ .io = testing.io } }, .surface_taken_by = .hiding_the_page };
    harness.web_host.attachCanvas(1, .{ 800, 600 }, 1);
    try zui_testing.expectPushedHostConforms(ScriptedHost, &harness, .{ .io = testing.io });
}

const ScriptedDriver = struct {
    host: *ScriptedHost,
    answers: []const ?zui.NextFrame = &.{.on_event},
    steps: usize = 0,
    starts: u32 = 0,
    stops: u32 = 0,
    suspends: u32 = 0,
    resumes: u32 = 0,
    suspended: bool = false,
    wake_while_stepping: bool = false,
    event_buffer: [ScriptedHost.inbox_event_capacity + 8]zui.Event = undefined,
    text_buffer: [ScriptedHost.inbox_text_capacity]u8 = undefined,
    builder: ?zui.RecordBuilder = null,
    zoom: f32 = 1,

    const calls: zui.Driver.Calls = .{
        .start = start,
        .step = step,
        .suspendSurfaces = suspendSurfaces,
        .resumeSurfaces = resumeSurfaces,
        .stop = stop,
    };

    fn driver(self: *ScriptedDriver) zui.Driver {
        return .{ .context = self, .calls = &calls };
    }

    fn of(context: *anyopaque) *ScriptedDriver {
        return @ptrCast(@alignCast(context));
    }

    fn start(context: *anyopaque, _: std.Io) anyerror!void {
        of(context).starts += 1;
    }

    fn step(context: *anyopaque) anyerror!?zui.NextFrame {
        const self = of(context);
        if (self.suspended) {
            self.steps += 1;
            return .on_event;
        }
        if (self.builder == null) self.builder = .init(&self.event_buffer, &self.text_buffer);
        self.builder.?.params.zoom = self.zoom;
        _ = self.host.zuiPoll(.main, &self.builder.?);
        if (self.wake_while_stepping) self.host.zuiWaker().wake();
        const answer = self.answers[@min(self.steps, self.answers.len - 1)];
        self.steps += 1;
        return answer;
    }

    fn suspendSurfaces(context: *anyopaque) void {
        of(context).suspends += 1;
        of(context).suspended = true;
    }

    fn resumeSurfaces(context: *anyopaque) anyerror!void {
        of(context).resumes += 1;
        of(context).suspended = false;
    }

    fn stop(context: *anyopaque) void {
        of(context).stops += 1;
    }

    fn events(self: *const ScriptedDriver) []const zui.Event {
        return self.builder.?.record().events;
    }
};

fn at(milliseconds: u64) zui.Instant {
    return .fromNanoseconds(milliseconds * std.time.ns_per_ms);
}

fn scriptedHost() ScriptedHost {
    return .{ .platform = .{ .io = testing.io, .still_clock = at(1000) } };
}

test "the driver starts on the first turn after the canvas arrives, which its surface names" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    host.begin(testing.io, driver.driver());
    try testing.expectEqual(Schedule.input, host.platform.scheduled);
    try host.turns().take();
    try testing.expectEqual(0, driver.starts);

    host.attachCanvas(7, .{ 640.4, 480 }, 1.5);
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    try host.turns().take();
    try testing.expectEqual(1, driver.starts);
    try testing.expectEqual(1, driver.steps);
    try testing.expectEqual(zui.Surface{ .window = .main, .pixel_size = .{ 961, 720 }, .scale = 1.5, .path = .{ .native_window = .{ .web = .{ .canvas = 7 } } } }, host.zuiSurface(.main));
}

test "an input batch becomes the next record's events in layout units at the page's ratio" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host, .zoom = 1.5 };
    host.attachCanvas(1, .{ 600, 300 }, 2);
    host.begin(testing.io, driver.driver());
    try host.turns().take();
    host.pointerMove(.{ .id = 1, .kind = 0, .position = .{ 30, 60 }, .at_milliseconds = 10 });
    host.pointerDown(.{ .id = 4, .kind = 1, .position = .{ 15, 15 }, .buttons = 1, .modifier_bits = 0b10, .pressure = 0.5, .contact_css_pixels = .{ 30, 15 }, .at_milliseconds = 11 }, 0);
    host.pointerDown(.{ .id = 1, .kind = 0, .position = .{ 30, 60 }, .at_milliseconds = 11 }, 9);
    host.wheel(.{ 30, 60 }, .{ 0, 3 }, @intFromEnum(browser_input.WheelDeltaMode.line), 0b10, 12);
    host.key(true, "a", "KeyA", 0b0001, false, 13);
    host.typed("hé");
    try host.turns().take();

    const record = driver.builder.?.record();
    try testing.expectEqualDeep([2]f32{ 400, 200 }, record.params.viewport);
    try testing.expectEqual([2]f32{ 2, 2 }, record.params.scale);
    try testing.expectEqual(at(1000), record.params.now);
    const events = driver.events();
    try testing.expectEqual(5, events.len);
    try testing.expectEqualDeep([2]f32{ 20, 40 }, events[0].pointer_move.pointer.position);
    try testing.expectEqual(zui.PointerId.mouse, events[0].pointer_move.pointer.id);
    try testing.expectEqual(at(10), events[0].pointer_move.pointer.at);
    try testing.expectEqual(zui.PointerKind.touch, events[1].pointer_down.pointer.kind);
    try testing.expectEqualDeep([2]f32{ 10, 10 }, events[1].pointer_down.pointer.position);
    try testing.expectEqual(0.5, events[1].pointer_down.pointer.pressure);
    try testing.expectEqualDeep([2]f32{ 20, 10 }, events[1].pointer_down.pointer.contact);
    try testing.expectEqual(zui.Buttons.of(&.{.primary}), events[1].pointer_down.pointer.buttons);
    try testing.expectEqual(zui.Modifiers{ .control = true }, events[1].pointer_down.pointer.modifiers);
    try testing.expectEqualDeep(zui.Wheel{ .position = .{ 20, 40 }, .delta = .{ 0, 3 }, .unit = .lines, .modifiers = .{ .control = true }, .at = at(12) }, events[2].wheel);
    try testing.expectEqual(zui.Key.a, events[3].key_down.key);
    try testing.expectEqual(zui.PhysicalKey.key_a, events[3].key_down.physical);
    try testing.expect(events[3].key_down.modifiers.shift);
    try testing.expectEqualStrings("hé", events[4].text);
}

test "a wheel's pixels become layout units, and its lines and pages are the core's to scale" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host, .zoom = 2 };
    try startedHost(&driver);
    for ([_]browser_input.WheelDeltaMode{ .pixel, .line, .page }) |mode| host.wheel(.{ 4, 4 }, .{ 0, 8 }, @intFromEnum(mode), 0, 1);
    try host.turns().take();
    for (driver.events(), [_]zui.WheelUnit{ .units, .lines, .pages }, [_]f32{ 4, 8, 8 }) |event, unit, delta| {
        try testing.expectEqual(unit, event.wheel.unit);
        try testing.expectEqual(delta, event.wheel.delta[1]);
    }
}

test "a drag from outside and its drop arrive in layout units, its moves as the last of them" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host, .zoom = 2 };
    try startedHost(&driver);
    const links = 1 << @intFromEnum(zui.DataKind.uri);
    host.dragOver(0, links, .{ 2, 4 }, 0, 1);
    host.dragOver(1, links, .{ 4, 4 }, 0, 2);
    host.dragOver(1, links, .{ 8, 4 }, 0b10, 3);
    host.dragOver(2, links, .{ 8, 4 }, 0b10, 4);
    host.dragOver(3, links, .{ 8, 4 }, 0, 4);
    const uri_list = "# a page\r\nhttps://ziglang.org/\r\nmailto:a@b.c";
    host.dropData(.{ .format = .uri_list, .utf8 = uri_list, .whole_bytes = uri_list.len }, .{ 8, 4 }, 4);
    host.dropData(.{ .format = .text, .utf8 = "", .whole_bytes = 0 }, .{ 8, 4 }, 5);
    try host.turns().take();
    const uri: zui.DataKinds = .initOne(.uri);
    try testing.expectEqualDeep(@as([]const zui.Event, &.{
        .{ .drag_over = .{ .phase = .entered, .position = .{ 1, 2 }, .kinds = uri, .at = at(1) } },
        .{ .drag_over = .{ .phase = .moved, .position = .{ 4, 2 }, .kinds = uri, .modifiers = .{ .control = true }, .at = at(3) } },
        .{ .drag_over = .{ .phase = .left, .position = .{ 4, 2 }, .kinds = uri, .modifiers = .{ .control = true }, .at = at(4) } },
        .{ .data_dropped = .{ .position = .{ 4, 2 }, .items = "\x03https://ziglang.org/\x00\x03mailto:a@b.c\x00", .at = at(4) } },
    }), driver.events());
}

test "dropped data that does not fit leaves out its last link, or the whole text, and counts it" {
    var buffer: [16]u8 = undefined;
    const cut: DroppedData = .{ .format = .uri_list, .utf8 = "zui:a\nzui:lo", .whole_bytes = 20 };
    const links = cut.writeItems(&buffer);
    try testing.expectEqualStrings("\x03zui:a\x00", links.items);
    try testing.expectEqual(cut.whole_bytes - "zui:a\n".len, links.left_out_bytes);
    const text = (DroppedData{ .format = .text, .utf8 = "x" ** 15, .whole_bytes = 15 }).writeItems(&buffer);
    try testing.expectEqual(0, text.items.len);
    try testing.expectEqual(15, text.left_out_bytes);
}

test "compositions between two polls become the last of them, before the text they commit" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    for (0..ScriptedHost.inbox_text_capacity) |_| host.compose(7, "に", 3, null, 1);
    host.compose(7, "日本", 3, .{ 2, 5 }, 2);
    host.typed("日本語");
    host.compose(7, "", 0, null, 3);
    host.editText(.{ .field = 7, .revision = 4, .replace = .{ 2, 5 }, .selection = .{ 4, 4 }, .at_milliseconds = 4 }, "é");
    try host.turns().take();
    try testing.expectEqualDeep(@as([]const zui.Event, &.{
        .{ .composition = .{ .field = 7, .text = "日本", .caret = 3, .replace = .{ 2, 5 }, .at = at(2) } },
        .{ .text = "日本語" },
        .{ .composition = .{ .field = 7, .text = "", .caret = 0, .at = at(3) } },
        .{ .text_edit = .{ .field = 7, .revision = 4, .replace = .{ 2, 5 }, .text = "é", .selection = .{ 4, 4 }, .at = at(4) } },
    }), driver.events());
    try testing.expectEqual(0, driver.builder.?.dropped_text_bytes);
}

test "a resize changes the viewport and scale, and asks for a turn" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    host.attachCanvas(1, .{ 800, 600 }, 1);
    host.begin(testing.io, driver.driver());
    try host.turns().take();
    try testing.expectEqual(Schedule.input, host.platform.scheduled);

    host.resize(.{ 1000, 500 }, 1.25);
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    try host.turns().take();
    try testing.expectEqualDeep([2]f32{ 1000, 500 }, driver.builder.?.params.viewport);
    try testing.expectEqual([2]f32{ 1.25, 1.25 }, driver.builder.?.params.scale);
}

test "the cursor is shown once for each change" {
    var host = scriptedHost();
    for ([_]zui.Cursor{ .pointer, .pointer, .text, .text, .text, .default }) |cursor| host.zuiApply(.main, .{ .cursor = cursor });
    try testing.expectEqualSlices(zui.Cursor, &.{ .pointer, .text, .default }, host.platform.cursors[0..host.platform.cursor_count]);
}

test "a step's next frame schedules the next turn: an animation frame, a timer, or nothing until input" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host, .answers = &.{ .immediately, .{ .at = at(1030) }, .on_event, null } };
    host.attachCanvas(1, .{ 800, 600 }, 1);
    host.begin(testing.io, driver.driver());
    try host.turns().take();
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    try host.turns().take();
    try testing.expectEqual(Schedule{ .timer = at(1030) }, host.platform.scheduled);
    try host.turns().take();
    try testing.expectEqual(Schedule.input, host.platform.scheduled);

    const schedules = host.platform.schedules;
    host.pointerMove(.{ .id = 1, .kind = 0, .position = .{ 1, 1 }, .at_milliseconds = 1 });
    host.pointerMove(.{ .id = 1, .kind = 0, .position = .{ 2, 2 }, .at_milliseconds = 2 });
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    try testing.expectEqual(schedules + 1, host.platform.schedules);

    try host.turns().take();
    try testing.expectEqual(Schedule.ended, host.platform.scheduled);
    try testing.expectEqual(1, driver.stops);
    try host.turns().take();
    try testing.expectEqual(4, driver.steps);
}

test "a wake while a step runs makes the next turn due at once" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host, .answers = &.{.on_event}, .wake_while_stepping = true };
    host.attachCanvas(1, .{ 800, 600 }, 1);
    host.begin(testing.io, driver.driver());
    try host.turns().take();
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    driver.wake_while_stepping = false;
    try host.turns().take();
    try testing.expectEqual(Schedule.input, host.platform.scheduled);
}

test "a wake answered between turns asks for a turn, and one a turn already took asks for none" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    host.attachCanvas(1, .{ 800, 600 }, 1);
    host.begin(testing.io, driver.driver());
    try host.turns().take();
    host.answerWake();
    try testing.expectEqual(Schedule.input, host.platform.scheduled);

    host.zuiWaker().wake();
    host.answerWake();
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    try host.turns().take();
    host.answerWake();
    try testing.expectEqual(Schedule.input, host.platform.scheduled);
}

fn sleepFor(io: std.Io, nanoseconds: u64) std.Io.Cancelable!void {
    try io.sleep(.fromNanoseconds(nanoseconds), .awake);
}

test "a task's wake, when sooner than the step's, schedules the turn, on the clock the host steps it to" {
    var stepped: SteppedIo = try .init(testing.allocator, testing.io, .{ .thread_count = 1, .task_capacity = 4 });
    defer stepped.deinit(testing.allocator);
    const thread: std.Thread = try .spawn(.{}, SteppedIo.runThread, .{ &stepped, 0 });
    defer {
        stepped.stopThreads();
        thread.join();
    }
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host, .answers = &.{ .{ .at = at(1100) }, .on_event } };
    host.attachCanvas(1, .{ 800, 600 }, 1);
    host.begin(stepped.io(), driver.driver());

    var group: std.Io.Group = .init;
    defer group.cancel(stepped.io());
    try group.concurrent(stepped.io(), sleepFor, .{ stepped.io(), 1005 * std.time.ns_per_ms });
    try host.turns().take();
    try testing.expectEqual(1000 * std.time.ns_per_ms, stepped.clock_nanoseconds);
    try testing.expectEqual(Schedule{ .timer = at(1005) }, host.platform.scheduled);
    try host.turns().take();
    try testing.expectEqual(Schedule{ .timer = at(1005) }, host.platform.scheduled);

    host.platform.still_clock = at(1005);
    try host.turns().take();
    try testing.expectEqual(Schedule.input, host.platform.scheduled);
}

test "a lost context suspends the surfaces on the next turn, and its return resumes them" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    host.attachCanvas(1, .{ 800, 600 }, 1);
    host.begin(testing.io, driver.driver());
    try host.turns().take();

    host.loseContext();
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    try host.turns().take();
    try host.turns().take();
    try testing.expectEqual(1, driver.suspends);
    try testing.expectEqual(0, driver.resumes);

    host.restoreContext();
    try host.turns().take();
    try host.turns().take();
    try testing.expectEqual(1, driver.suspends);
    try testing.expectEqual(1, driver.resumes);
    try testing.expectEqual(5, driver.steps);
}

test "consecutive moves of one pointer become the last of them" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    host.attachCanvas(1, .{ 800, 600 }, 1);
    host.begin(testing.io, driver.driver());
    try host.turns().take();
    for (0..ScriptedHost.inbox_event_capacity * 4) |index| {
        host.pointerMove(.{ .id = 1, .kind = 0, .position = .{ @floatFromInt(index), 0 }, .at_milliseconds = 1 });
    }
    try host.turns().take();

    const events = driver.events();
    try testing.expectEqual(1, events.len);
    try testing.expectEqual(@as(f32, ScriptedHost.inbox_event_capacity * 4 - 1), events[0].pointer_move.pointer.position[0]);
    try testing.expectEqual(0, driver.builder.?.dropped_events);
}

test "a full inbox drops its oldest moves for a press and text, keeping what came first otherwise" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    host.attachCanvas(1, .{ 800, 600 }, 1);
    host.begin(testing.io, driver.driver());
    try host.turns().take();
    host.typed("first");
    for (0..ScriptedHost.inbox_event_capacity + 4) |index| {
        host.pointerMove(.{ .id = @intCast(1 + index % 2), .kind = 1, .position = .{ @floatFromInt(index), 0 }, .at_milliseconds = 1 });
    }
    host.pointerDown(.{ .id = 1, .kind = 0, .position = .{ 5, 5 }, .at_milliseconds = 2 }, 0);
    host.typed("late");
    try host.turns().take();

    const events = driver.events();
    try testing.expectEqual(ScriptedHost.inbox_event_capacity, events.len);
    try testing.expectEqualStrings("first", events[0].text);
    const moves = events[1 .. events.len - 2];
    for (moves, ScriptedHost.inbox_event_capacity + 4 - moves.len..) |event, index| try testing.expectEqual(@as(f32, @floatFromInt(index)), event.pointer_move.pointer.position[0]);
    try testing.expect(events[events.len - 2] == .pointer_down);
    try testing.expectEqualStrings("late", events[events.len - 1].text);
    try testing.expectEqual(0, driver.builder.?.dropped_events);
    try testing.expectEqual(0, driver.builder.?.dropped_text_bytes);

    host.typed("again");
    try host.turns().take();
    try testing.expectEqual(1, driver.events().len);
    try testing.expectEqualStrings("again", driver.events()[0].text);
    try testing.expectEqual(0, driver.builder.?.dropped_events);
}

fn startedHost(driver: *ScriptedDriver) !void {
    driver.host.attachCanvas(1, .{ 800, 600 }, 1);
    driver.host.begin(testing.io, driver.driver());
    try driver.host.turns().take();
}

test "the first record reports every setting, as the page measured it before the canvas arrived" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    host.changeSetting("theme", "dark");
    host.changeSetting("locale", "fr-CA");
    host.changeSetting("direction", "right_to_left");
    host.changeSetting("text_scale", "1.25");
    host.changeSetting("power", "battery");
    try startedHost(&driver);

    var reported: zui.Environment = .{};
    const events = driver.events();
    try testing.expectEqual(std.meta.fields(PageEnvironment).len, events.len);
    for (events) |event| reported.apply(event.environment);
    try testing.expectEqual(zui.Environment.Theme.dark, reported.theme);
    try testing.expectEqualStrings("fr-CA", reported.locale.tag());
    try testing.expectEqual(zui.ReadingDirection.right_to_left, reported.direction);
    try testing.expectEqual(@as(f32, 1.25), reported.text_scale);
    try testing.expectEqual(zui.Environment.Power.battery, reported.power);
    try testing.expectEqual(zui.Environment.Contrast.normal, reported.contrast);
    try testing.expect(reported.window_focused);
}

test "each setting the page changes reaches the next record once, and an unchanged one sends nothing" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);

    const changes = [_]struct { name: []const u8, text: []const u8, expected: zui.EnvironmentChange }{
        .{ .name = "theme", .text = "dark", .expected = .{ .theme = .dark } },
        .{ .name = "contrast", .text = "high", .expected = .{ .contrast = .high } },
        .{ .name = "reduced_motion", .text = "true", .expected = .{ .reduced_motion = true } },
        .{ .name = "reduced_transparency", .text = "true", .expected = .{ .reduced_transparency = true } },
        .{ .name = "text_scale", .text = "1.5", .expected = .{ .text_scale = 1.5 } },
        .{ .name = "locale", .text = "ar-EG", .expected = .{ .locale = try .parse("ar-EG") } },
        .{ .name = "direction", .text = "right_to_left", .expected = .{ .direction = .right_to_left } },
        .{ .name = "power", .text = "saver", .expected = .{ .power = .saver } },
        .{ .name = "window_focused", .text = "false", .expected = .{ .window_focused = false } },
        .{ .name = "accent", .text = "#0075ff", .expected = .{ .accent = .rgb(0x0075ff) } },
        .{ .name = "hour_cycle", .text = "h23", .expected = .{ .hour_cycle = .h23 } },
        .{ .name = "first_weekday", .text = "sunday", .expected = .{ .first_weekday = .sunday } },
    };
    comptime std.debug.assert(changes.len == std.meta.fields(PageEnvironment).len);
    for (changes) |change| {
        host.changeSetting(change.name, change.text);
        try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
        try host.turns().take();
        try testing.expectEqual(1, driver.events().len);
        try testing.expect(std.meta.eql(change.expected, driver.events()[0].environment));

        const schedules = host.platform.schedules;
        host.changeSetting(change.name, change.text);
        try testing.expectEqual(schedules, host.platform.schedules);
        try host.turns().take();
        try testing.expectEqual(0, driver.events().len);
    }
}

test "an accent the page no longer has is reported as null" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    host.changeSetting("accent", "#0075ff");
    try startedHost(&driver);
    host.changeSetting("accent", "none");
    try host.turns().take();
    try testing.expectEqual(1, driver.events().len);
    try testing.expectEqual(zui.EnvironmentChange{ .accent = null }, driver.events()[0].environment);
}

test "an hour cycle and a first weekday the browser no longer gives are reported as null" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    host.changeSetting("hour_cycle", "h12");
    host.changeSetting("first_weekday", "monday");
    try startedHost(&driver);
    host.changeSetting("hour_cycle", "none");
    host.changeSetting("first_weekday", "none");
    try host.turns().take();
    try testing.expectEqual(2, driver.events().len);
    try testing.expectEqual(zui.EnvironmentChange{ .hour_cycle = null }, driver.events()[0].environment);
    try testing.expectEqual(zui.EnvironmentChange{ .first_weekday = null }, driver.events()[1].environment);
}

test "a setting changed and changed back between two polls sends nothing" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    host.changeSetting("theme", "dark");
    host.changeSetting("theme", "light");
    try host.turns().take();
    try testing.expectEqual(0, driver.events().len);
}

test "a setting or a value the host does not know is left out" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    const schedules = host.platform.schedules;
    host.changeSetting("accent_color", "dark");
    host.changeSetting("theme", "sepia");
    host.changeSetting("reduced_motion", "yes");
    host.changeSetting("locale", "");
    host.changeSetting("power", "charging");
    host.changeSetting("hour_cycle", "h24");
    host.changeSetting("first_weekday", "7");
    for ([_][]const u8{ "", "0", "-1.25", "nan", "inf", "1e39", "1.25x", "large" }) |text| host.changeSetting("text_scale", text);
    for ([_][]const u8{ "blue", "#0075f", "#+075ff", "#00_5ff", "rgb(0, 117, 255)" }) |text| host.changeSetting("accent", text);
    try testing.expectEqual(schedules, host.platform.schedules);
    try testing.expectEqual(PageEnvironment{}, host.page_environment);
}

test "a language tag longer than a locale holds keeps the whole subtags that fit" {
    var environment: PageEnvironment = .{};
    try testing.expect(environment.set("locale", "en-US-x-twain-and-tom-sawyer"));
    try testing.expectEqualStrings("en-US-x-twain-and-tom", environment.locale.tag());
    try testing.expect(!environment.set("locale", "x" ** (zui.Locale.capacity + 1) ++ "-US"));
    try testing.expectEqualStrings("en-US-x-twain-and-tom", environment.locale.tag());
}

test "a hidden page is background in the next record, then draws nothing, and shown again is foreground" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);

    host.showPage(false);
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    try host.turns().take();
    try testing.expectEqual(1, driver.events().len);
    try testing.expectEqual(zui.Lifecycle.background, driver.events()[0].lifecycle);
    try testing.expectEqual(1, driver.suspends);
    try testing.expectEqual(Schedule.input, host.platform.scheduled);

    host.showPage(false);
    host.pointerMove(.{ .id = 1, .kind = 0, .position = .{ 5, 5 }, .at_milliseconds = 1 });
    try host.turns().take();
    try testing.expectEqual(Schedule.input, host.platform.scheduled);
    try testing.expectEqual(1, driver.suspends);

    host.showPage(true);
    try host.turns().take();
    try testing.expectEqual(1, driver.resumes);
    const events = driver.events();
    try testing.expectEqual(3, events.len);
    try testing.expectEqual(zui.PointerId.mouse, events[0].pointer_move.pointer.id);
    try testing.expectEqual(zui.Lifecycle.foreground, events[1].lifecycle);
    try testing.expectEqual(zui.Event.redraw, events[2]);
}

test "a page shown while its context is lost resumes its surfaces only once the context returns" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    host.showPage(false);
    host.loseContext();
    try host.turns().take();
    host.showPage(true);
    try host.turns().take();
    try testing.expectEqual(1, driver.suspends);
    try testing.expectEqual(0, driver.resumes);
    host.restoreContext();
    try host.turns().take();
    try testing.expectEqual(1, driver.resumes);
}

const SuiteReply = zui.ServiceReply(64);

const Replies = struct {
    replies: [4]SuiteReply = undefined,
    count: usize = 0,

    pub fn publish(self: *Replies, reply: SuiteReply) zui.Wake {
        self.replies[self.count] = reply;
        self.count += 1;
        return .needed;
    }
};

test "a clipboard read is answered into its sink on a later turn, with what the page copied" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    const copied = "zui \u{2713} clipboard";
    try ScriptedHost.zuiClipboard.write(&host, copied);
    var replies: Replies = .{};
    const paste: zui.ServiceRequest = .of("paste");
    try ScriptedHost.zuiClipboard.read(&host, paste, .of(&replies));
    try testing.expectError(error.Busy, ScriptedHost.zuiClipboard.read(&host, paste, .of(&replies)));
    try testing.expectEqual(0, replies.count);

    host.platform.answerClipboardRead(&host);
    try testing.expectEqual(1, replies.count);
    try testing.expectEqual(paste, replies.replies[0].request);
    try testing.expectEqual(.clipboard_text, replies.replies[0].kind);
    try testing.expectEqualStrings(copied, replies.replies[0].text());
    host.answerWake();
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    try ScriptedHost.zuiClipboard.read(&host, paste, .of(&replies));
}

test "a clipboard read the page is refused fails as denied, and an answer to no read is left out" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    var replies: Replies = .{};
    host.platform.clipboard_denied = true;
    try ScriptedHost.zuiClipboard.read(&host, .of("paste"), .of(&replies));
    host.answerClipboardRead(host.clipboard_reads +% 1, "stale", 5);
    try testing.expectEqual(0, replies.count);
    host.platform.answerClipboardRead(&host);
    try testing.expectEqual(1, replies.count);
    try testing.expectEqual(.failed, replies.replies[0].kind);
    try testing.expectEqual(zui.ServiceFailure.denied, replies.replies[0].failure);
}

test "clipboard text that does not fit the read's buffer is counted as left out" {
    var host = scriptedHost();
    var replies: Replies = .{};
    try ScriptedHost.zuiClipboard.read(&host, .of("paste"), .of(&replies));
    host.answerClipboardRead(host.clipboard_reads, "kept", 4 + 10);
    try testing.expectEqual(10, replies.replies[0].left_out_bytes);
}

test "zones are answered each to its own request, up to those read at once, and a name that is no zone's is refused" {
    var host = scriptedHost();
    var replies: Replies = .{};
    for ([_][]const u8{ "../etc/passwd", "/etc/localtime" }) |name| try testing.expectError(error.InvalidTimeZone, ScriptedHost.zuiTimeZones.read(&host, .of("zone"), name, .of(&replies)));
    try ScriptedHost.zuiTimeZones.read(&host, .of("here"), "", .of(&replies));
    try ScriptedHost.zuiTimeZones.read(&host, .of("there"), "Asia/Tokyo", .of(&replies));
    for (2..time_zone_read_capacity) |_| try ScriptedHost.zuiTimeZones.read(&host, .of("more"), "UTC", .of(&replies));
    try testing.expectError(error.Busy, ScriptedHost.zuiTimeZones.read(&host, .of("more"), "UTC", .of(&replies)));

    host.answerTimeZone(host.time_zone_reads +% 1, "stale", "TZif");
    try testing.expectEqual(0, replies.count);
    const reads = host.platform.time_zone_reads;
    host.platform.time_zone_read_count = 0;
    host.answerTimeZone(reads[1].id, reads[1].name_buffer[0..reads[1].name_len], "TZif tokyo");
    host.failTimeZone(reads[0].id, .unavailable);
    try testing.expectEqual(zui.ServiceRequest.of("there"), replies.replies[0].request);
    try testing.expectEqualDeep(zui.TimeZoneAnswer{ .name = "Asia/Tokyo", .tzif = "TZif tokyo" }, replies.replies[0].timeZone().?);
    try testing.expectEqual(zui.ServiceRequest.of("here"), replies.replies[1].request);
    try testing.expectEqual(zui.ServiceFailure.unavailable, replies.replies[1].failure);
    try ScriptedHost.zuiTimeZones.read(&host, .of("more"), "UTC", .of(&replies));
}

test "copying text past the clipboard's room, or not UTF-8, is refused" {
    var host = scriptedHost();
    const too_long: [ScriptedHost.clipboard_text_capacity + 1]u8 = @splat('a');
    try testing.expectError(error.TooLarge, ScriptedHost.zuiClipboard.write(&host, &too_long));
    try testing.expectError(error.InvalidUtf8, ScriptedHost.zuiClipboard.write(&host, "\xff"));
    try testing.expectEqual(0, host.platform.clipboard_len);
}

test "a URL is handed to the page, and one zui.isOpenableUrl refuses is not" {
    var host = scriptedHost();
    for ([_][]const u8{ "C:\\Windows\\notepad.exe", "file:///C:/Windows/notepad.exe", "notepad" }) |not_a_url| {
        try testing.expectError(error.InvalidUrl, ScriptedHost.zuiOpenUrl.open(&host, not_a_url));
    }
    try testing.expectEqual(0, host.platform.opened_url_len);
    try ScriptedHost.zuiOpenUrl.open(&host, "https://ziglang.org/");
    try testing.expectEqualStrings("https://ziglang.org/", host.platform.opened_url[0..host.platform.opened_url_len]);
}

test "a frame's text-input session reaches the page once for each change, its caret in CSS pixels, and one without takes it away" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host, .zoom = 1.5 };
    try startedHost(&driver);
    var session: zui.TextInputSession = .{
        .field = std.math.maxInt(u64),
        .caret = .{ .x = 10, .y = 20, .width = 2, .height = 16 },
        .surrounding = "caf\"é",
        .surrounding_start = 100,
        .selection = .{ 103, 106 },
        .revision = 3,
        .purpose = .email,
    };
    host.zuiApply(.main, .{ .text_input = session });
    host.zuiApply(.main, .{ .text_input = session });
    try testing.expectEqual(1, host.platform.text_input_count);
    const shown = try std.json.parseFromSlice(PageTextInput, testing.allocator, host.platform.shown_text_input.?, .{});
    defer shown.deinit();
    try testing.expectEqualDeep(PageTextInput{
        .field = "18446744073709551615",
        .revision = 3,
        .caret = .{ 15, 30, 3, 24 },
        .text = "caf\"é",
        .text_start = 100,
        .selection = .{ 103, 106 },
        .concealed = false,
        .attributes = .of(.email, .{}, .default),
    }, shown.value);

    for (4..7) |revision| {
        session.revision = @intCast(revision);
        host.zuiApply(.main, .{ .text_input = session });
        host.zuiApply(.main, .{ .text_input = session });
    }
    try testing.expectEqual(4, host.platform.text_input_count);
    host.zuiApply(.main, .{});
    host.zuiApply(.main, .{});
    try testing.expectEqual(5, host.platform.text_input_count);
    try testing.expectEqual(null, host.platform.shown_text_input);
}

fn presentFrame(host: *ScriptedHost, number: u64) void {
    host.zuiPresenting(.main, .{ .frame = number, .pixel_size = .{ 800, 600 } });
}

test "a record predicts the page's next animation frame once the refresh is measured" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    try testing.expectEqual(@as(?zui.Instant, null), driver.builder.?.params.predicted);

    _ = host.animationFrame(1000);
    _ = host.animationFrame(1016);
    host.platform.still_clock = at(1017);
    try host.turns().take();
    try testing.expectEqual(@as(?zui.Instant, at(1032)), driver.builder.?.params.predicted);
    const clock = host.zuiFrameClock(.main);
    try testing.expectEqual(@as(u64, 16 * std.time.ns_per_ms), clock.refresh_ns);
    try testing.expectEqual(@as(?zui.Instant, at(1032)), clock.predicted);
}

fn drawFrames(host: *ScriptedHost, after_ms: f64, interval_ms: f64, turn_ms: f64, count: u32) !f64 {
    var began_ms = after_ms;
    for (0..count) |_| {
        began_ms += interval_ms;
        host.platform.still_clock = browser_input.instant(began_ms + turn_ms);
        _ = host.animationFrame(began_ms);
        try host.turns().take();
    }
    return began_ms;
}

fn expectRefresh(host: *ScriptedHost, hertz: f64) !void {
    const refresh_ns: f64 = @floatFromInt(host.zuiFrameClock(.main).refresh_ns);
    try testing.expectApproxEqRel(std.time.ns_per_s / hertz, refresh_ns, 0.01);
}

test "a move to a slower display replaces the refresh, also when it is a whole number of the old one" {
    for ([_][2]f64{ .{ 120, 60 }, .{ 144, 60 }, .{ 165, 60 }, .{ 180, 60 }, .{ 240, 120 }, .{ 60, 30 } }) |move| {
        const before_hertz, const after_hertz = move;
        var host = scriptedHost();
        var driver: ScriptedDriver = .{ .host = &host, .answers = &.{.immediately} };
        try startedHost(&driver);
        const moved_ms = try drawFrames(&host, 1000, 1000 / before_hertz, 1, 60);
        try expectRefresh(&host, before_hertz);
        const moved_back_ms = try drawFrames(&host, moved_ms, 1000 / after_hertz, 1, 60);
        try expectRefresh(&host, after_hertz);
        _ = try drawFrames(&host, moved_back_ms, 1000 / before_hertz, 1, 60);
        try expectRefresh(&host, before_hertz);
    }
}

test "a page that misses frames, now and then or by turns longer than a refresh, keeps the refresh" {
    const refresh_ms = 1000.0 / 120.0;
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host, .answers = &.{.immediately} };
    try startedHost(&driver);
    var drawn_ms = try drawFrames(&host, 1000, refresh_ms, 1, 60);
    for (0..100) |_| {
        drawn_ms = try drawFrames(&host, drawn_ms, 2 * refresh_ms, 1, 3);
        drawn_ms = try drawFrames(&host, drawn_ms, refresh_ms, 1, 1);
    }
    try expectRefresh(&host, 120);
    drawn_ms = try drawFrames(&host, drawn_ms, refresh_ms, 10, 1);
    _ = try drawFrames(&host, drawn_ms, 2 * refresh_ms, 10, 300);
    try expectRefresh(&host, 120);
}

test "input before the next animation frame keeps a timer due sooner, and replaces a later one" {
    for ([_]struct { due: zui.Instant, expected: Schedule }{
        .{ .due = at(1025), .expected = .{ .timer = at(1025) } },
        .{ .due = at(1040), .expected = .animation_frame },
    }) |case| {
        var host = scriptedHost();
        var driver: ScriptedDriver = .{ .host = &host, .answers = &.{ .on_event, .{ .at = case.due } } };
        try startedHost(&driver);
        _ = host.animationFrame(1000);
        _ = host.animationFrame(1016);
        host.platform.still_clock = at(1020);
        try host.turns().take();
        host.pointerMove(.{ .id = 1, .kind = 0, .position = .{ 1, 1 }, .at_milliseconds = 1020 });
        try testing.expectEqual(case.expected, host.platform.scheduled);
    }
}

test "the last frame is not ready until the animation frame after it begins, which shows it then" {
    var host = scriptedHost();
    _ = host.animationFrame(1000);
    _ = host.animationFrame(1016);
    host.platform.still_clock = at(1020);
    try testing.expect(host.zuiFrameClock(.main).ready);

    presentFrame(&host, 1);
    try testing.expect(!host.zuiFrameClock(.main).ready);
    try testing.expectEqual(@as(?zui.FrameShown, null), host.zuiFrameClock(.main).shown);
    try testing.expect(!host.animationFrame(1032));
    try testing.expect(host.zuiFrameClock(.main).ready);
    try testing.expectEqual(@as(?zui.FrameShown, .{ .frame = 1, .at = at(1032) }), host.zuiFrameClock(.main).shown);
}

test "a frame unanswered past a hundred milliseconds is ready only for input" {
    var host = scriptedHost();
    presentFrame(&host, 1);
    host.platform.still_clock = at(1099);
    host.pointerMove(.{ .id = 1, .kind = 0, .position = .{ 1, 1 }, .at_milliseconds = 1 });
    try testing.expect(!host.zuiFrameClock(.main).ready);
    host.platform.still_clock = at(1100);
    try testing.expect(host.zuiFrameClock(.main).ready);

    var quiet_host = scriptedHost();
    presentFrame(&quiet_host, 1);
    quiet_host.platform.still_clock = at(5000);
    try testing.expect(!quiet_host.zuiFrameClock(.main).ready);
}

test "a frame left unanswered by a turn that takes no animation frame is watched for" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host, .answers = &.{ .on_event, .{ .at = at(1500) }, .immediately } };
    try startedHost(&driver);
    try testing.expectEqual(0, host.platform.animation_frames_watched);

    presentFrame(&host, 1);
    try host.turns().take();
    try testing.expectEqual(Schedule{ .timer = at(1500) }, host.platform.scheduled);
    try testing.expectEqual(1, host.platform.animation_frames_watched);
    try testing.expect(!host.animationFrame(1016));
    try testing.expect(!host.frame_clock.hasUnansweredFrame());

    presentFrame(&host, 2);
    try host.turns().take();
    try testing.expectEqual(Schedule.animation_frame, host.platform.scheduled);
    try testing.expectEqual(1, host.platform.animation_frames_watched);
}

test "a frame left unanswered while the next turn waits for input is watched for" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    presentFrame(&host, 1);
    try host.turns().take();
    try testing.expectEqual(Schedule.input, host.platform.scheduled);
    try testing.expectEqual(1, host.platform.animation_frames_watched);
}

test "a hidden page forgets its unanswered frame, and watches for none" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    presentFrame(&host, 1);
    host.showPage(false);
    try testing.expect(!host.frame_clock.hasUnansweredFrame());
    try host.turns().take();
    try testing.expect(host.zuiFrameClock(.main).ready);
    try testing.expectEqual(0, host.platform.animation_frames_watched);
}

test "an animation frame that finds a frame still unanswered is one the platform watches for again" {
    var host = scriptedHost();
    _ = host.animationFrame(1000);
    host.platform.still_clock = at(1020);
    presentFrame(&host, 1);
    try testing.expect(host.animationFrame(1010));
    try testing.expect(!host.animationFrame(1030));
    presentFrame(&host, 2);
    host.showPage(false);
    try testing.expect(!host.animationFrame(1040));
}

fn redrawsIn(driver: *const ScriptedDriver) usize {
    var redraws: usize = 0;
    for (driver.events()) |event| {
        if (event == .redraw) redraws += 1;
    }
    return redraws;
}

test "each request of the platform to redraw is one .redraw in the next record" {
    var host = scriptedHost();
    var driver: ScriptedDriver = .{ .host = &host };
    try startedHost(&driver);
    try testing.expectEqual(0, redrawsIn(&driver));

    host.resize(.{ 800, 600 }, 1);
    try host.turns().take();
    try testing.expectEqual(0, redrawsIn(&driver));

    host.resize(.{ 1000, 600 }, 1);
    try host.turns().take();
    try testing.expectEqual(1, redrawsIn(&driver));
    try host.turns().take();
    try testing.expectEqual(0, redrawsIn(&driver));

    host.resize(.{ 1000, 600 }, 2);
    host.resize(.{ 1000, 500 }, 2);
    try host.turns().take();
    try testing.expectEqual(1, redrawsIn(&driver));
    try testing.expectEqual(1, driver.events().len);

    host.showPage(false);
    try host.turns().take();
    try testing.expectEqual(zui.Event{ .lifecycle = .background }, driver.events()[0]);
    try testing.expectEqual(0, redrawsIn(&driver));
    host.showPage(true);
    try host.turns().take();
    try testing.expectEqual(2, driver.events().len);
    try testing.expectEqual(zui.Event{ .lifecycle = .foreground }, driver.events()[0]);
    try testing.expectEqual(zui.Event.redraw, driver.events()[1]);

    host.loseContext();
    try host.turns().take();
    host.restoreContext();
    try host.turns().take();
    try testing.expectEqual(1, driver.events().len);
    try testing.expectEqual(zui.Event.redraw, driver.events()[0]);
}

const FramesDriver = struct {
    host: *ScriptedHost,
    frames_wanted: u32,
    frames_presented: u32 = 0,
    turns_not_ready: u32 = 0,
    event_buffer: [8]zui.Event = undefined,
    text_buffer: [8]u8 = undefined,
    builder: ?zui.RecordBuilder = null,

    const calls: zui.Driver.Calls = .{
        .start = start,
        .step = step,
        .suspendSurfaces = suspendSurfaces,
        .resumeSurfaces = resumeSurfaces,
        .stop = stop,
    };

    fn driver(self: *FramesDriver) zui.Driver {
        return .{ .context = self, .calls = &calls };
    }

    fn of(context: *anyopaque) *FramesDriver {
        return @ptrCast(@alignCast(context));
    }

    fn start(_: *anyopaque, _: std.Io) anyerror!void {}

    fn step(context: *anyopaque) anyerror!?zui.NextFrame {
        const self = of(context);
        if (self.frames_presented == self.frames_wanted) return null;
        if (!self.host.zuiFrameClock(.main).ready) {
            self.turns_not_ready += 1;
            return .next_display_frame;
        }
        if (self.builder == null) self.builder = .init(&self.event_buffer, &self.text_buffer);
        _ = self.host.zuiPoll(.main, &self.builder.?);
        self.frames_presented += 1;
        presentFrame(self.host, self.frames_presented);
        return .next_display_frame;
    }

    fn suspendSurfaces(_: *anyopaque) void {}

    fn resumeSurfaces(_: *anyopaque) anyerror!void {}

    fn stop(_: *anyopaque) void {}
};

test "an animation draws one frame for each animation frame of the display, and no more" {
    const refresh_ns = 10 * std.time.ns_per_ms;
    var host: ScriptedHost = .{ .platform = .{ .io = testing.io, .display_refresh_ns = refresh_ns } };
    host.platform.display_origin = host.platform.now();
    host.attachCanvas(1, .{ 800, 600 }, 1);
    var driver: FramesDriver = .{ .host = &host, .frames_wanted = 30 };
    host.begin(testing.io, driver.driver());

    const started = host.platform.now();
    try host.platform.run(host.turns());
    const elapsed_ns = host.platform.now().nanoseconds - started.nanoseconds;
    try testing.expectEqual(30, driver.frames_presented);
    try testing.expectEqual(0, driver.turns_not_ready);
    try testing.expect(elapsed_ns >= 30 * refresh_ns);
    try testing.expectEqual(0, host.platform.animation_frames_watched);
    const clock = host.zuiFrameClock(.main);
    try testing.expect(@abs(@as(i64, @intCast(clock.refresh_ns)) - refresh_ns) < refresh_ns / 100);
    try testing.expectEqual(30, clock.shown.?.frame);
}

fn conformanceHarnessOnADisplay(refresh_ns: ?u64) ConformanceHarness {
    var harness: ConformanceHarness = .{ .web_host = .{ .platform = .{ .io = testing.io, .display_refresh_ns = refresh_ns } }, .surface_taken_by = .losing_the_context };
    harness.web_host.platform.display_origin = harness.web_host.platform.now();
    harness.web_host.attachCanvas(1, .{ 800, 600 }, 1);
    return harness;
}

test "the web host's frame clock passes the pacing checks on a display of 60 Hz" {
    var harness = conformanceHarnessOnADisplay(16_666_667);
    try zui_testing.expectPushedHostConforms(ScriptedHost, &harness, .{ .io = testing.io, .pacing = true, .paced_frames = 12 });
}

test "the web host's frame clock passes the pacing checks on a display of 144 Hz" {
    var harness = conformanceHarnessOnADisplay(6_944_444);
    try zui_testing.expectPushedHostConforms(ScriptedHost, &harness, .{ .io = testing.io, .pacing = true, .paced_frames = 24 });
}

test "a web host that has seen no animation frame predicts nothing, and fails the pacing checks for it" {
    var harness = conformanceHarnessOnADisplay(null);
    const violation = (try zui_testing.findPushedHostViolation(ScriptedHost, &harness, .{ .io = testing.io, .pacing = true, .event_arrival_ns = 200 * std.time.ns_per_ms })).?;
    try testing.expectEqual(error.NoPrediction, violation.kind);
}
