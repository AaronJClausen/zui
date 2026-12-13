const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const zui_glyphs = @import("zui_glyphs");
const shared = @import("../shared.zig");
const port_feed = @import("../port_feed.zig");
const messages_module = @import("../messages.zig");
const Clock = @import("dashboard.zig").Clock;
const port = port_feed.port;
const DemandedProducer = shared.DemandedProducer;
const telemetry_file = @This();

/// A feed of the port's systems: one of the model's telemetry sources,
/// each published by a producer of its own.
pub const Feed = port.TelemetrySource;
const feeds = std.enums.values(Feed);

pub fn feedName(messages: *messages_module.Messages, feed: Feed) []const u8 {
    return switch (feed) {
        .ais => messages.text(.telemetry_feed_ais, .{}),
        .weather => messages.text(.telemetry_feed_weather, .{}),
        .crane => messages.text(.telemetry_feed_crane, .{}),
        .reefer => messages.text(.telemetry_feed_reefer, .{}),
        .grid => messages.text(.telemetry_feed_grid, .{}),
        .tide => messages.text(.telemetry_feed_tide, .{}),
        .market => messages.text(.telemetry_feed_market, .{}),
    };
}

/// The lines a second each feed's producer published, over the last
/// second, as the rate sampler last measured them.
pub const Rates = struct {
    per_second: std.EnumArray(Feed, f32) = .initFill(0),
    sample: u64 = 0,
};

/// Published 30 times a second while the page reads it.
pub const RateSource = zui_async.Latest(Rates);

pub const Level = enum(u8) {
    info,
    warn,

    fn tag(level: Level) []const u8 {
        return switch (level) {
            .info => "INFO",
            .warn => "WARN",
        };
    }
};

pub const Line = struct {
    bytes: [96]u8 = undefined,
    len: u8 = 0,
    level: Level = .info,
    feed: Feed,
    /// In the port's time.
    at: u32,
    /// The page numbers the lines it keeps in the order it keeps them.
    sequence: u32 = 0,

    pub fn text(line: *const Line) []const u8 {
        return line.bytes[0..line.len];
    }

    fn init(level: Level, feed: Feed, at: u32, comptime format: []const u8, arguments: anytype) Line {
        var line: Line = .{ .level = level, .feed = feed, .at = at };
        const written: []const u8 = std.fmt.bufPrint(&line.bytes, format, arguments) catch line.bytes[0..];
        line.len = @intCast(written.len);
        return line;
    }

    fn earlier(_: void, first: Line, second: Line) bool {
        return first.at < second.at;
    }
};

pub const kept_capacity = 4096;
/// A frame's new lines at most: a full stream of readings, and a full
/// stream of events the grid's controller and the cranes report.
const most_lines_per_frame = port_feed.telemetry_stream_capacity + port_feed.event_stream_capacity;
const rate_history_length = 90;
const rate_period_milliseconds = 33;
const grid_history_length = 60;
const unread_frames_before_stopping = 2;
/// Drops less than this far apart in the port's time are one burst.
const burst_gap_seconds = 600;
pub const grid_cap_step_kilowatts = 250;
pub const lowest_grid_cap_kilowatts = 2_500;
pub const highest_grid_cap_kilowatts = 6_500;
const side_width = 320;

const commodity_names = [_][]const u8{ "bunker fuel", "freight index", "grain", "iron ore" };

const ids = zui.ids(.{
    "telemetry.list",
    "telemetry.filter",
    "telemetry.follow",
    "telemetry.jump",
    "telemetry.clear",
    "telemetry.side",
    "telemetry.pause_cranes",
    "telemetry.reefers_first",
    "telemetry.grid_cap",
    "telemetry.grid_load",
    "telemetry.grid_chart",
    "telemetry.drops",
});

pub const list_id = ids.@"telemetry.list";
pub const follow_id = ids.@"telemetry.follow";
pub const jump_id = ids.@"telemetry.jump";
pub const pause_cranes_id = ids.@"telemetry.pause_cranes";
pub const reefers_first_id = ids.@"telemetry.reefers_first";
pub const grid_cap_id = ids.@"telemetry.grid_cap";
pub const grid_load_id = ids.@"telemetry.grid_load";
pub const grid_chart_id = ids.@"telemetry.grid_chart";
/// The status line's notice of what the stream refused.
pub const drops_id = ids.@"telemetry.drops";

/// The chip that shows or hides a feed.
pub fn feedChipId(feed: Feed) zui.Id {
    return .indexed("telemetry.feed", @intFromEnum(feed));
}

pub fn rateSparklineId(feed: Feed) zui.Id {
    return .indexed("telemetry.rate", @intFromEnum(feed));
}

fn rateReadoutId(feed: Feed) zui.Id {
    return .indexed("telemetry.rate_readout", @intFromEnum(feed));
}

fn kilometres(decimetres: i32) f32 {
    return @as(f32, @floatFromInt(decimetres)) / 10_000;
}

fn tenths(value: i32) f32 {
    return @as(f32, @floatFromInt(value)) / 10;
}

/// A reading as a line of the feed, in the words of the system that sent it.
pub fn lineOf(reading: port.Telemetry, snapshot: *const port_feed.Snapshot) Line {
    const at = reading.at;
    return switch (reading.source) {
        .ais => if (snapshot.vesselBySerial(reading.subject)) |vessel|
            .init(.info, .ais, at, "ais         MV {f} at {d:.2}, {d:.2} km", .{ vessel.name, kilometres(reading.value), kilometres(reading.detail) })
        else
            .init(.info, .ais, at, "ais         vessel {d} at {d:.2}, {d:.2} km", .{ reading.subject, kilometres(reading.value), kilometres(reading.detail) }),
        .weather => .init(if (reading.detail > snapshot.rules.berthing_wind_limit_deciknots) .warn else .info, .weather, at, "weather     wind {d:.1} kn, gusts {d:.1} kn", .{ tenths(reading.value), tenths(reading.detail) }),
        .crane => if (snapshot.vesselBySerial(@intCast(@max(0, reading.detail)))) |vessel|
            .init(.info, .crane, at, "crane.Q{d}    move {d} for MV {f}", .{ reading.subject + 1, reading.value, vessel.name })
        else
            .init(.info, .crane, at, "crane.Q{d}    move {d}", .{ reading.subject + 1, reading.value }),
        .reefer => reeferLine(reading, snapshot),
        .grid => .init(if (reading.value > reading.detail) .warn else .info, .grid, at, "grid        load {d} kW of a {d} kW soft cap", .{ reading.value, reading.detail }),
        .tide => .init(.info, .tide, at, "tide.gauge  {d:.2} m, {s}", .{ @as(f32, @floatFromInt(reading.value)) / 1000, if (reading.detail != 0) "rising" else "falling" }),
        .market => .init(.info, .market, at, "market      {s} at {d}.{d:0>2}", .{ commodity_names[@min(reading.subject, commodity_names.len - 1)], @divTrunc(reading.value, 100), @abs(@rem(reading.value, 100)) }),
    };
}

fn reeferLine(reading: port.Telemetry, snapshot: *const port_feed.Snapshot) Line {
    const stack_index = @min(reading.subject, port.reefer_stack_names.len - 1);
    const stack = snapshot.reefers[stack_index];
    const warm = reading.value > stack.set_point_decidegrees + snapshot.rules.deferral_warming_limit_decidegrees;
    return .init(if (warm) .warn else .info, .reefer, reading.at, "reefer.{s}    {d:.1} °C, set point {d:.1} °C, cooling {s}", .{ port.reefer_stack_names[stack_index], tenths(reading.value), tenths(stack.set_point_decidegrees), if (reading.detail != 0) "on" else "off" });
}

fn reeferSetPointLine(at: u32, change: port.SetPointChange) Line {
    const stack_name = port.reefer_stack_names[@min(change.stack, port.reefer_stack_names.len - 1)];
    return .init(.info, .reefer, at, "reefer.{s}    set point now {d:.1} °C", .{ stack_name, tenths(change.set_point_decidegrees) });
}

/// What the grid's controller, the crane shift and the weather say of an
/// event, as a line of the feed it belongs to; null for the rest.
pub fn eventLine(event: port.Event, snapshot: *const port_feed.Snapshot) ?Line {
    const at = event.at;
    return switch (event.kind) {
        .reefers_deferred => .init(.warn, .grid, at, "grid        over the soft cap: reefer stack {s} deferred", .{port.reefer_stack_names[@intCast(std.math.clamp(event.value, 0, port.reefer_stack_names.len - 1))]}),
        .reefers_restored => .init(.info, .grid, at, "grid        back under the soft cap at {d} kW", .{event.value}),
        .cranes_throttled => .init(.warn, .grid, at, "grid        {d} kW, over the cap: cranes slowed to half speed", .{event.value}),
        .cranes_restored => .init(.info, .grid, at, "grid        cranes back to full speed at {d} kW", .{event.value}),
        .cranes_shed => if (event.value == 0)
            .init(.info, .grid, at, "grid        every crane back on the grid", .{})
        else
            .init(.warn, .grid, at, "grid        {d} cranes shed to keep the reefers cold", .{event.value}),
        .breaker_tripped => .init(.warn, .grid, at, "grid        breaker tripped at {d} kW, over its {d} kW rating", .{ event.value, snapshot.rules.grid_rating_kilowatts }),
        .rules_changed => .init(if (event.value > 0) .warn else .info, .grid, at, "rules       UKC {d:.1} m and a {d} kW soft cap applied, {d} tide {s} withdrawn", .{ tenths(snapshot.rules.under_keel_clearance_decimetres), snapshot.rules.grid_soft_cap_kilowatts, event.value, if (event.value == 1) "window" else "windows" }),
        .reefer_priority_changed => if (event.value != 0)
            .init(.info, .reefer, at, "reefers     restored, and put before the cranes", .{})
        else
            .init(.info, .reefer, at, "reefers     deferred again when the grid is full", .{}),
        .reefer_set_point_changed => reeferSetPointLine(at, .fromValue(event.value)),
        .crane_shift_changed => .init(.info, .crane, at, "cranes      shift {s}", .{if (event.value != 0) "paused" else "resumed"}),
        .weather_warning => .init(.warn, .weather, at, "weather     a front is on the way", .{}),
        .weather_cleared => .init(.info, .weather, at, "weather     the front has passed", .{}),
        else => null,
    };
}

/// What the stream refused, in bursts: drops less than `burst_gap_seconds`
/// apart in the port's time are one.
pub const Drops = struct {
    seen: std.EnumArray(Feed, u32) = .initFill(0),
    burst: std.EnumArray(Feed, u32) = .initFill(0),
    burst_started_at: u32 = 0,
    burst_last_at: u32 = 0,

    fn follow(drops: *Drops, counts: *const port_feed.SourceCountsBySource, now: u32) void {
        for (feeds) |feed| {
            const dropped = counts.getPtrConst(feed).dropped.load(.monotonic);
            const new = dropped -| drops.seen.get(feed);
            drops.seen.set(feed, dropped);
            if (new == 0) continue;
            if (drops.total() == 0 or now > drops.burst_last_at + burst_gap_seconds) {
                drops.burst = .initFill(0);
                drops.burst_started_at = now;
            }
            drops.burst.getPtr(feed).* += new;
            drops.burst_last_at = now;
        }
    }

    /// The lines dropped in the latest burst.
    pub fn total(drops: *const Drops) u32 {
        var sum: u32 = 0;
        for (drops.burst.values) |dropped| sum += dropped;
        return sum;
    }

    /// The feed that lost the most lines in the latest burst.
    pub fn loudest(drops: *const Drops) Feed {
        var most: Feed = .ais;
        for (feeds) |feed| {
            if (drops.burst.get(feed) > drops.burst.get(most)) most = feed;
        }
        return most;
    }
};

fn sampleRates(io: std.Io, producer: *DemandedProducer, counts: *const port_feed.SourceCountsBySource, source: *RateSource, waker: zui.Waker) std.Io.Cancelable!void {
    const window = 1000 / rate_period_milliseconds;
    var published_at: [window]std.EnumArray(Feed, u32) = @splat(publishedNow(counts));
    var sample: u64 = 0;
    var slot: usize = 0;
    while (producer.keepGoing()) {
        sample += 1;
        slot = (slot + 1) % window;
        const published = publishedNow(counts);
        const oldest = published_at[slot];
        published_at[slot] = published;
        const covered_seconds = @as(f32, @floatFromInt(@min(sample, window))) * rate_period_milliseconds / 1000;
        var rates: Rates = .{ .sample = sample };
        for (feeds) |feed| rates.per_second.set(feed, @as(f32, @floatFromInt(published.get(feed) -| oldest.get(feed))) / covered_seconds);
        waker.wakeIf(source.publish(rates));
        try io.sleep(.fromMilliseconds(rate_period_milliseconds), .awake);
    }
}

fn publishedNow(counts: *const port_feed.SourceCountsBySource) std.EnumArray(Feed, u32) {
    var published: std.EnumArray(Feed, u32) = .initFill(0);
    for (feeds) |feed| published.set(feed, counts.getPtrConst(feed).published.load(.monotonic));
    return published;
}

/// Groups a count's thousands as the status line prints them: "1,212".
pub fn groupedThousands(buffer: []u8, value: u32) []const u8 {
    if (value < 1000) return std.fmt.bufPrint(buffer, "{d}", .{value}) catch "";
    if (value < 1_000_000) return std.fmt.bufPrint(buffer, "{d},{d:0>3}", .{ value / 1000, value % 1000 }) catch "";
    return std.fmt.bufPrint(buffer, "{d},{d:0>3},{d:0>3}", .{ value / 1_000_000, value / 1000 % 1000, value % 1000 }) catch "";
}

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const views_of = kit.zui_widgets_views.of;
    return struct {
        /// The port's raw feeds, as an engineer or the duty officer reads
        /// them: a 4,096-line ring of the model's readings, one producer
        /// per feed, with a chip to show or stop each and a filter;
        /// follow-tail that holds while scrolled up; each feed's rate and
        /// the grid's load; and the controls that change what they report.
        pub const Telemetry = struct {
            /// The page's ids, its lines and its limits, for a test that
            /// reaches into Telemetry.
            pub const parts = telemetry_file;

            tasks: std.Io.Group = .init,
            rate_sampler: DemandedProducer = .{},
            run: u32 = 0,

            kept: [kept_capacity]Line = undefined,
            /// The slot the oldest kept line is in.
            oldest: usize = 0,
            kept_count: usize = 0,
            per_feed: std.EnumArray(Feed, u32) = .initFill(0),
            next_sequence: u32 = 1,
            received: u64 = 0,
            received_this_frame: u32 = 0,
            declared_this_frame: bool = false,
            arriving: [most_lines_per_frame]Line = undefined,

            /// Slots of the kept lines the chips and the filter let through, oldest first.
            matches: [kept_capacity]u16 = undefined,
            match_count: usize = 0,
            matches_stale: bool = true,
            shown_feeds: std.EnumArray(Feed, bool) = .initFill(true),
            filter_bytes: [64]u8 = undefined,
            filter_len: usize = 0,

            following: bool = true,
            arrived_while_held: u32 = 0,
            rate_history: std.EnumArray(Feed, [rate_history_length]f32) = .initFill(@splat(0)),
            grid_load: [grid_history_length]f32 = undefined,
            grid_cap: [grid_history_length]f32 = undefined,
            grid_samples: usize = 0,
            drops: Drops = .{},
            /// The soft cap sent to the port that its snapshot does not show yet.
            requested_grid_cap: ?u32 = null,

            /// The toggles the page header's View options offers while this page is open.
            pub fn declareMenuToggles(self: *Telemetry, ui: *Ui, shell: *const Shell) void {
                var following = self.following;
                if (shell.widgets.checkbox(ui, .of("menu.telemetry.follow"), shell.message(.telemetry_follow_newest, .{}), &following, .{})) {
                    if (following) self.follow() else self.hold();
                }
            }

            pub fn declare(self: *Telemetry, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != self.run) self.startRun(snapshot.run);
                self.receive(ui, shell);
                self.declared_this_frame = true;
                self.drops.follow(shell.port.source_counts, snapshot.now);
                const rates = ui.source(.telemetry_rates);
                if (rates.changed()) if (rates.get()) |reading| self.pushRates(reading);

                self.toolbar(ui, shell);
                self.ratesStrip(ui, shell);
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                self.logView(ui, shell);
                self.sidePanel(ui, shell, snapshot);
            }

            /// The feeds whose chips are on, whose producers publish.
            pub fn shownFeeds(self: *const Telemetry) port_feed.TelemetrySources {
                var shown: port_feed.TelemetrySources = .initEmpty();
                for (feeds) |feed| shown.setPresent(feed, self.shown_feeds.get(feed));
                return shown;
            }

            /// The lines kept, oldest first, that the chips and the filter let through.
            pub fn matchCount(self: *const Telemetry) usize {
                return self.match_count;
            }

            pub fn matchAt(self: *const Telemetry, index: usize) *const Line {
                return &self.kept[self.matches[index]];
            }

            fn startRun(self: *Telemetry, run: u32) void {
                self.run = run;
                self.clear();
                self.drops = .{};
                self.grid_samples = 0;
            }

            fn receive(self: *Telemetry, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                var arriving_count: usize = 0;
                var readings = shell.port.readingsOf(ui, self.shownFeeds());
                while (readings.next()) |reading| {
                    if (reading.source == .grid) self.sampleGrid(reading);
                    if (arriving_count == most_lines_per_frame) continue;
                    self.arriving[arriving_count] = lineOf(reading, snapshot);
                    arriving_count += 1;
                }
                for (shell.port.events) |event| {
                    if (arriving_count == most_lines_per_frame) break;
                    self.arriving[arriving_count] = eventLine(event, snapshot) orelse continue;
                    arriving_count += 1;
                }
                const arrived = self.arriving[0..arriving_count];
                std.sort.insertion(Line, arrived, {}, Line.earlier);
                for (arrived) |line| self.keep(line);
                self.received_this_frame = @intCast(arriving_count);
                if (arriving_count == 0) return;
                self.received += arriving_count;
                self.matches_stale = true;
                if (!self.following) self.arrived_while_held +|= self.received_this_frame;
            }

            /// A change of the port's rules made on another page, which the
            /// log shows when it is next opened.
            fn keepRulesChanged(self: *Telemetry, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != self.run) self.startRun(snapshot.run);
                for (shell.port.events) |event| {
                    if (event.kind != .rules_changed) continue;
                    self.keep(eventLine(event, snapshot) orelse continue);
                    self.received += 1;
                    self.matches_stale = true;
                }
            }

            fn keep(self: *Telemetry, arrived: Line) void {
                var line = arrived;
                line.sequence = self.next_sequence;
                self.next_sequence +%= 1;
                if (self.kept_count == kept_capacity) {
                    self.per_feed.getPtr(self.kept[self.oldest].feed).* -= 1;
                    self.kept[self.oldest] = line;
                    self.oldest = (self.oldest + 1) % kept_capacity;
                } else {
                    self.kept[(self.oldest + self.kept_count) % kept_capacity] = line;
                    self.kept_count += 1;
                }
                self.per_feed.getPtr(line.feed).* += 1;
            }

            fn sampleGrid(self: *Telemetry, reading: port.Telemetry) void {
                if (self.grid_samples == grid_history_length) {
                    std.mem.copyForwards(f32, self.grid_load[0 .. grid_history_length - 1], self.grid_load[1..]);
                    std.mem.copyForwards(f32, self.grid_cap[0 .. grid_history_length - 1], self.grid_cap[1..]);
                    self.grid_samples -= 1;
                }
                self.grid_load[self.grid_samples] = @as(f32, @floatFromInt(reading.value)) / 1000;
                self.grid_cap[self.grid_samples] = @as(f32, @floatFromInt(reading.detail)) / 1000;
                self.grid_samples += 1;
            }

            fn pushRates(self: *Telemetry, rates: Rates) void {
                for (feeds) |feed| {
                    const history = self.rate_history.getPtr(feed);
                    std.mem.copyForwards(f32, history[0 .. rate_history_length - 1], history[1..]);
                    history[rate_history_length - 1] = rates.per_second.get(feed);
                }
            }

            fn filter(self: *const Telemetry) []const u8 {
                return self.filter_bytes[0..self.filter_len];
            }

            fn refreshMatches(self: *Telemetry) void {
                self.match_count = 0;
                const needle = self.filter();
                for (0..self.kept_count) |age| {
                    const slot = (self.oldest + age) % kept_capacity;
                    const line = &self.kept[slot];
                    if (!self.shown_feeds.get(line.feed)) continue;
                    if (needle.len != 0 and std.ascii.findIgnoreCase(line.text(), needle) == null) continue;
                    self.matches[self.match_count] = @intCast(slot);
                    self.match_count += 1;
                }
                self.matches_stale = false;
            }

            /// The first match at or after `sequence`, so a held view stays
            /// on the line it showed while older lines leave the ring.
            fn matchIndexOf(self: *const Telemetry, sequence: u32) usize {
                var low: usize = 0;
                var high = self.match_count;
                while (low < high) {
                    const middle = (low + high) / 2;
                    if (self.kept[self.matches[middle]].sequence < sequence) low = middle + 1 else high = middle;
                }
                return low;
            }

            fn toolbar(self: *Telemetry, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                ui.wrapChildren();
                for (feeds) |feed| {
                    if (widgets.chip(ui, feedChipId(feed), feedName(shell.messages, feed), .{ .selected = self.shown_feeds.getPtr(feed) }).toggled) self.matches_stale = true;
                }
                var filter_text: kit.zui_widgets.EditableText = .{ .buffer = &self.filter_bytes, .len = self.filter_len };
                if (widgets.textField(ui, ids.@"telemetry.filter", &filter_text, .{ .placeholder = shell.message(.telemetry_filter_placeholder, .{}), .label = shell.message(.telemetry_filter_label, .{}), .width = .fixed(200) }).changed) self.matches_stale = true;
                self.filter_len = filter_text.len;
                shell.spacer(ui);
                if (widgets.button(ui, ids.@"telemetry.clear", shell.message(.telemetry_clear, .{}), .{ .variant = .secondary })) self.clear();
            }

            fn hold(self: *Telemetry) void {
                self.following = false;
                self.arrived_while_held = 0;
            }

            fn follow(self: *Telemetry) void {
                self.following = true;
                self.arrived_while_held = 0;
            }

            fn clear(self: *Telemetry) void {
                self.kept_count = 0;
                self.oldest = 0;
                self.per_feed = .initFill(0);
                self.matches_stale = true;
            }

            /// A terminal's rows are whole cells, so a row there is one cell tall.
            fn rowHeight(ui: *Ui, shell: *const Shell) f32 {
                return switch (comptime zui_glyphs.placementOf(kit.Renderer)) {
                    .cells => |cell| cell[1],
                    .pixel_grid => @round(ui.measureText("M", monoStyle(shell, shell.colors.get(.on_surface)))[1] + 6),
                };
            }

            fn logView(self: *Telemetry, ui: *Ui, shell: *const Shell) void {
                const colors = shell.colors;
                const row_height = rowHeight(ui, shell);
                const viewport = ui.rectOf(list_id) orelse zui.Rect{ .width = 800, .height = 560 };
                const previous_offset = ui.scrollOffset(list_id)[1];
                const anchor_index: usize = @intFromFloat(@max(0, @floor(previous_offset / row_height)));
                const anchor_sequence: ?u32 = if (anchor_index < self.match_count) self.kept[self.matches[anchor_index]].sequence else null;
                const previous_bottom = @max(0, @as(f32, @floatFromInt(self.match_count)) * row_height - viewport.height);

                if (ui.manipulation(list_id) != null) {
                    if (previous_offset >= previous_bottom - 1) self.follow() else if (self.following) self.hold();
                }
                if (self.matches_stale) self.refreshMatches();

                const content_height = @as(f32, @floatFromInt(self.match_count)) * row_height;
                const bottom = @max(0, content_height - viewport.height);
                var offset = previous_offset;
                if (self.following) {
                    offset = bottom;
                } else if (anchor_sequence) |sequence| {
                    offset = @as(f32, @floatFromInt(self.matchIndexOf(sequence))) * row_height + (previous_offset - @as(f32, @floatFromInt(anchor_index)) * row_height);
                }
                offset = std.math.clamp(offset, 0, bottom);
                ui.setScrollOffset(list_id, .{ 0, offset });

                const first: usize = @intFromFloat(@floor(offset / row_height));
                const last: usize = @min(self.match_count, @as(usize, @intFromFloat(@ceil((offset + viewport.height) / row_height))) + 1);

                ui.open(.{
                    .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both },
                    .decoration = .{ .background = colors.get(.surface_sunken), .corner_radius = .all(8) },
                });
                defer ui.close();
                {
                    ui.open(.{
                        .id = list_id,
                        .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both },
                        .scroll = .{},
                        .semantics = .{ .role = .scroll_area, .label = shell.message(.telemetry_title, .{}) },
                    });
                    defer ui.close();
                    ui.box(.{ .layout = .{ .sizing = .{ .height = .fixed(@as(f32, @floatFromInt(first)) * row_height) } } });
                    for (first..last) |index| self.row(ui, shell, &self.kept[self.matches[index]], row_height);
                    ui.box(.{ .layout = .{ .sizing = .{ .height = .fixed(@as(f32, @floatFromInt(self.match_count - last)) * row_height) } } });
                    if (self.match_count == 0) {
                        ui.open(.{ .layout = .{ .sizing = .grow_both, .padding = .all(16) } });
                        shell.labelColored(ui, .body, colors.get(.on_surface_muted), if (self.kept_count == 0) shell.message(.telemetry_waiting, .{}) else shell.message(.telemetry_no_match, .{}));
                        ui.close();
                    }
                }
                self.statusLine(ui, shell, first, last);
            }

            fn row(self: *Telemetry, ui: *Ui, shell: *const Shell, line: *const Line, row_height: f32) void {
                const colors = shell.colors;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(row_height) }, .padding = .symmetric(12, 0), .child_gap = 12, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                const clock: Clock = .of(line.at, shell.units);
                var time_buffer: [16]u8 = undefined;
                const time = std.fmt.bufPrint(&time_buffer, "{d:0>2}:{d:0>2}:{d:0>2}{s}", .{ clock.hour, clock.minute, line.at % 60, clock.suffix }) catch "";
                ui.text(time, monoStyle(shell, colors.get(.on_surface_muted)));
                ui.text(line.level.tag(), monoStyle(shell, levelEmphasis(line.level).text(colors)));
                const message_color = colors.get(.on_surface);
                const needle = self.filter();
                const message = line.text();
                const found = if (needle.len == 0) null else std.ascii.findIgnoreCase(message, needle);
                if (found) |start| {
                    ui.open(.{ .layout = .{ .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    if (start != 0) ui.text(message[0..start], monoStyle(shell, message_color));
                    ui.open(.{ .decoration = .{ .background = colors.get(.warning_container), .corner_radius = .all(2) } });
                    ui.text(message[start..][0..needle.len], monoStyle(shell, colors.get(.on_surface)));
                    ui.close();
                    if (start + needle.len < message.len) ui.text(message[start + needle.len ..], monoStyle(shell, message_color));
                } else ui.text(message, monoStyle(shell, message_color));
            }

            fn statusLine(self: *Telemetry, ui: *Ui, shell: *const Shell, first: usize, last: usize) void {
                const colors = shell.colors;
                ui.open(.{
                    .layout = .{ .sizing = .{ .width = .grow }, .padding = .symmetric(12, 6), .child_gap = 12, .child_alignment = .{ .y = .center } },
                    .decoration = .{ .background = colors.get(.surface_raised), .corner_radius = .{ .bottom_left = 8, .bottom_right = 8 } },
                });
                defer ui.close();
                if (self.following) {
                    shell.labelColored(ui, .caption, colors.get(.on_success_container), shell.message(.telemetry_following_newest, .{}));
                } else {
                    shell.labelColored(ui, .caption, colors.get(.on_warning_container), shell.message(.telemetry_held, .{ .count = self.arrived_while_held }));
                }
                self.dropNotice(ui, shell);
                shell.spacer(ui);
                shell.labelColored(ui, .caption, colors.get(.on_surface_muted), shell.message(.telemetry_range, .{ .first = @as(u32, @intCast(@min(first + 1, last))), .last = @as(u32, @intCast(last)), .total = @as(u32, @intCast(self.match_count)) }));
                if (!self.following and shell.widgets.button(ui, jump_id, shell.message(.telemetry_jump_to_latest, .{}), .{ .size = .small })) self.follow();
                if (shell.widgets.button(ui, follow_id, if (self.following) shell.message(.telemetry_pause, .{}) else shell.message(.telemetry_resume, .{}), .{ .variant = .secondary, .size = .small })) {
                    if (self.following) self.hold() else self.follow();
                }
            }

            /// Names what the stream refused, rather than pretending.
            fn dropNotice(self: *const Telemetry, ui: *Ui, shell: *const Shell) void {
                const dropped = self.drops.total();
                if (dropped == 0) return;
                var time_buffer: [16]u8 = undefined;
                const clock: Clock = .of(self.drops.burst_started_at, shell.units);
                ui.open(.{ .id = drops_id, .semantics = .{ .role = .status } });
                defer ui.close();
                shell.labelColored(ui, .caption, shell.colors.get(.on_danger_container), shell.message(.telemetry_dropped, .{ .count = dropped, .feed = feedName(shell.messages, self.drops.loudest()), .time = messages_module.textOf(clock, &time_buffer) }));
            }

            fn sidePanel(self: *Telemetry, ui: *Ui, shell: *const Shell, snapshot: *const port_feed.Snapshot) void {
                ui.open(.{
                    .id = ids.@"telemetry.side",
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(side_width), .height = .grow }, .child_gap = 12 },
                    .scroll = .{},
                });
                defer ui.close();
                self.gridCard(ui, shell, snapshot);
                self.controls(ui, shell, snapshot);
            }

            fn controls(self: *Telemetry, ui: *Ui, shell: *const Shell, snapshot: *const port_feed.Snapshot) void {
                const widgets = shell.widgets;
                shell.openCard(ui, shell.message(.telemetry_controls, .{}), .{ .width = .grow });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = 8 } });
                    defer ui.close();
                    const paused = snapshot.crane_shift_paused;
                    if (widgets.button(ui, pause_cranes_id, if (paused) shell.message(.telemetry_resume_crane_shift, .{}) else shell.message(.telemetry_pause_crane_shift, .{}), .{ .variant = .secondary, .size = .small })) {
                        _ = shell.port.submit(.{ .pause_crane_shift = .{ .paused = !paused } });
                    }
                    const reefers_first = snapshot.grid.reefers_first;
                    if (widgets.button(ui, reefers_first_id, if (reefers_first) shell.message(.telemetry_defer_reefers_again, .{}) else shell.message(.telemetry_restore_reefers, .{}), .{ .variant = .secondary, .size = .small })) {
                        _ = shell.port.submit(.{ .put_reefers_first = .{ .first = !reefers_first } });
                    }
                }
                const cap = snapshot.rules.grid_soft_cap_kilowatts;
                if (self.requested_grid_cap) |requested| {
                    if (requested == cap) self.requested_grid_cap = null;
                }
                var shown_cap = self.requested_grid_cap orelse cap;
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    shell.label(ui, .caption, shell.message(.telemetry_grid_soft_cap, .{}));
                    shell.spacer(ui);
                    if (widgets.numberStepper(ui, grid_cap_id, &shown_cap, .{ .min = lowest_grid_cap_kilowatts, .max = highest_grid_cap_kilowatts, .step = grid_cap_step_kilowatts, .unit = "kW", .label = shell.message(.telemetry_grid_soft_cap, .{}) })) {
                        var rules = snapshot.rules;
                        rules.grid_soft_cap_kilowatts = shown_cap;
                        if (shell.port.submit(.{ .set_rules = rules })) self.requested_grid_cap = shown_cap;
                    }
                }
                const rating = snapshot.rules.grid_rating_kilowatts;
                if (shown_cap > rating) {
                    shell.labelColored(ui, .caption, shell.colors.get(.on_danger_container), shell.message(.telemetry_over_breaker, .{ .rating = rating }));
                } else {
                    shell.label(ui, .caption, shell.message(.telemetry_breaker_rated, .{ .rating = rating }));
                }
            }

            fn gridState(shell: *const Shell, snapshot: *const port_feed.Snapshot) struct { []const u8, kit.Emphasis } {
                const grid = snapshot.grid;
                if (grid.breaker_open_until > snapshot.now) return .{ shell.message(.telemetry_grid_breaker_open, .{}), .danger };
                if (grid.shed_crane_bits != 0) return .{ shell.message(.telemetry_grid_shedding_cranes, .{}), .warning };
                if (grid.cranes_throttled) return .{ shell.message(.telemetry_grid_cranes_slowed, .{}), .warning };
                for (snapshot.reefers) |stack| {
                    if (stack.deferred_until > snapshot.now) return .{ shell.message(.telemetry_grid_deferring_reefers, .{}), .warning };
                }
                return .{ shell.message(.telemetry_grid_balanced, .{}), .success };
            }

            fn gridCard(self: *Telemetry, ui: *Ui, shell: *const Shell, snapshot: *const port_feed.Snapshot) void {
                const widgets = shell.widgets;
                shell.openCard(ui, shell.message(.telemetry_grid_load, .{}), .{ .width = .grow, .height = .grow });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 6, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    widgets.readout(ui, grid_load_id, .{ .widest = "88.88 / 88.88", .unit = "MW", .label = shell.message(.telemetry_grid_load_and_cap, .{}) }, "{d:.2} / {d:.2}", .{ @as(f32, @floatFromInt(snapshot.grid.load_kilowatts)) / 1000, @as(f32, @floatFromInt(snapshot.rules.grid_soft_cap_kilowatts)) / 1000 });
                    shell.spacer(ui);
                    const state, const emphasis = gridState(shell, snapshot);
                    shell.chip(ui, state, emphasis);
                }
                if (!self.shown_feeds.get(.grid)) {
                    widgets.labelWith(ui, shell.message(.telemetry_grid_feed_off, .{}), .{ .role = .caption, .tone = .muted, .wrap = .words });
                    return;
                }
                const series = [_]kit.zui_widgets_views.Series{
                    .{ .name = shell.message(.telemetry_series_load, .{}), .values = self.grid_load[0..self.grid_samples] },
                    .{ .name = shell.message(.telemetry_series_soft_cap, .{}), .values = self.grid_cap[0..self.grid_samples] },
                };
                _ = views_of(widgets).chart(ui, grid_chart_id, &series, .{ .kind = .line, .label = shell.message(.telemetry_grid_chart_label, .{}), .height = .grow });
            }

            /// Each feed's lines a second, from the rate sampler's `Latest`,
            /// and what the stream took and refused.
            fn ratesStrip(self: *const Telemetry, ui: *Ui, shell: *const Shell) void {
                const views = views_of(shell.widgets);
                ui.open(.{
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = .symmetric(16, 10), .child_gap = 6 },
                    .decoration = .{ .background = shell.colors.get(.surface), .border = .{ .color = shell.colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = kit.panel_corner_shape },
                });
                defer ui.close();
                self.streamCounts(ui, shell);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 16 } });
                defer ui.close();
                for (feeds) |feed| {
                    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .growWeighted(1) }, .child_gap = 2 } });
                    defer ui.close();
                    const history = self.rate_history.getPtrConst(feed);
                    const feed_name = feedName(shell.messages, feed);
                    {
                        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 4, .child_alignment = .{ .y = .center } } });
                        defer ui.close();
                        shell.label(ui, .caption, feed_name);
                        shell.spacer(ui);
                        shell.widgets.readout(ui, rateReadoutId(feed), .{ .widest = "999", .unit = "/s", .overflow = "999+", .label = feed_name }, "{d:.0}", .{history[rate_history_length - 1]});
                    }
                    views.sparkline(ui, rateSparklineId(feed), history, .{ .label = feed_name, .height = 18, .shade_area = false, .width = .fixed(56) });
                }
            }

            fn streamCounts(self: *const Telemetry, ui: *Ui, shell: *const Shell) void {
                const colors = shell.colors;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                shell.label(ui, .heading, shell.message(.telemetry_lines_a_second, .{}));
                shell.spacer(ui);
                var published: u32 = 0;
                var dropped: u32 = 0;
                for (&shell.port.source_counts.values) |*counts| {
                    published += counts.published.load(.monotonic);
                    dropped += counts.dropped.load(.monotonic);
                }
                shell.label(ui, .caption, shell.message(.telemetry_stream_kept, .{ .kept = @as(u32, @intCast(self.kept_count)), .published = published }));
                shell.labelColored(ui, .caption, if (dropped == 0) colors.get(.on_success_container) else colors.get(.on_danger_container), shell.message(.telemetry_stream_dropped, .{ .dropped = dropped }));
            }

            /// Starts the rate sampler while the page reads its rates, and
            /// lets it stop once it does not.
            pub fn afterFrame(self: *Telemetry, ui: *const Ui, shell: *const Shell) void {
                if (!self.declared_this_frame) self.keepRulesChanged(shell);
                self.declared_this_frame = false;
                if (ui.framesSinceRead(.telemetry_rates) <= unread_frames_before_stopping) {
                    if (self.rate_sampler.demand()) self.tasks.concurrent(shell.io, sampleRates, .{ shell.io, &self.rate_sampler, shell.port.source_counts, &shell.sources.telemetry_rates, shell.waker }) catch {
                        self.rate_sampler.release();
                        _ = self.rate_sampler.keepGoing();
                    };
                } else self.rate_sampler.release();
            }

            pub fn deinit(self: *Telemetry, io: std.Io) void {
                self.tasks.cancel(io);
            }
        };

        fn monoStyle(shell: *const Shell, color: zui.Color) Ui.TextStyle {
            return .{ .size = 13 * shell.text_scale, .font = shell.fonts.mono, .color = color, .wrap = .none };
        }

        fn levelEmphasis(level: Level) kit.Emphasis {
            return switch (level) {
                .info => .accent,
                .warn => .warning,
            };
        }
    };
}
