const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing.zig");
const expectEachReporting = @import("expect_each.zig").expectEachReporting;

const testing = std.testing;

const Visits = struct {
    seen: [40]std.atomic.Value(u32) = @splat(.init(0)),
    failing: []const usize = &.{},

    fn visit(visits: *Visits, index: usize) !void {
        _ = visits.seen[index].fetchAdd(1, .monotonic);
        if (std.mem.indexOfScalar(usize, visits.failing, index) == null) return;
        return if (index == visits.failing[0]) error.LowestFailed else error.LaterFailed;
    }

    fn expectEachSeenOnce(visits: *const Visits) !void {
        for (&visits.seen) |*times| try testing.expectEqual(1, times.load(.monotonic));
    }
};

test "expectEach checks every index once, on threads and without them" {
    for ([_]std.Io{ testing.io, .failing }) |io| {
        var visits: Visits = .{};
        try zui_testing.expectEach(io, visits.seen.len, &visits, Visits.visit);
        try visits.expectEachSeenOnce();
    }
}

test "expectEach checks every index though some fail, and returns the lowest one's error" {
    var visits: Visits = .{ .failing = &.{ 7, 31 } };
    try testing.expectError(error.LowestFailed, expectEachReporting(.nothing, testing.io, visits.seen.len, &visits, Visits.visit));
    try visits.expectEachSeenOnce();
}

test "a frame read back bottom row first is read from the top left" {
    const ReadBack = zui_testing.ReadBack(.sdr);
    const read_back = try testing.allocator.create(ReadBack);
    defer testing.allocator.destroy(read_back);
    read_back.* = .{ .rows = .bottom_up };
    @memset(read_back.bytes(), 0);
    read_back.texels[(ReadBack.height - 1) * ReadBack.width + 3] = .{ 0x10, 0x20, 0x30, 0x40 };

    try testing.expectEqual(zui.Color{ .r = 0x10, .g = 0x20, .b = 0x30, .a = 0x40 }, read_back.pixel(3, 0));
    try testing.expectEqual(zui.Color{ .r = 0, .g = 0, .b = 0, .a = 0 }, read_back.pixel(3, ReadBack.height - 1));

    read_back.rows = .top_down;
    try testing.expectEqual(zui.Color{ .r = 0x10, .g = 0x20, .b = 0x30, .a = 0x40 }, read_back.pixel(3, ReadBack.height - 1));
}

test "a frame read back in floats is read as linear extended colors, its bytes covering every texel" {
    const ReadBack = zui_testing.ReadBack(.scrgb_fp16);
    const read_back = try testing.allocator.create(ReadBack);
    defer testing.allocator.destroy(read_back);
    read_back.* = .{ .rows = .top_down };
    try testing.expectEqual(@as(usize, ReadBack.width * ReadBack.height * 4 * @sizeOf(f32)), read_back.bytes().len);
    read_back.texels[2 * ReadBack.width + 5] = .{ 4, 2, 1, 0.5 };

    try testing.expectEqual(zui.ExtendedColor.linear(4, 2, 1, 0.5), read_back.pixel(5, 2));
}

const TwoWindowHost = struct {
    second_window_open: bool = true,

    pub fn zuiPoll(self: *TwoWindowHost, window: zui.WindowId, record: *zui.RecordBuilder) bool {
        if (window != .main and !self.second_window_open) return false;
        record.begin(.{ .now = .zero, .viewport = .{ 320, 240 } });
        record.append(.{ .key_down = .{ .key = if (window == .main) .h else .i, .at = .zero } });
        record.append(.{ .text = "hi" });
        record.append(.{ .key_down = .{ .key = .enter, .at = .zero } });
        return true;
    }
};

test "a polled record finds the first event of each kind from the window it polled" {
    var host: TwoWindowHost = .{};
    var polled: zui_testing.PolledRecord = .{};
    polled.init();

    try testing.expect(polled.poll(&host));
    try testing.expectEqual(zui.Key.h, polled.find(.key_down).?.key);
    try testing.expectEqualStrings("hi", polled.find(.text).?);
    try testing.expectEqual(null, polled.find(.pointer_move));

    const second: zui.WindowId = @enumFromInt(1);
    try testing.expect(polled.pollWindow(&host, second));
    try testing.expectEqual(zui.Key.i, polled.find(.key_down).?.key);

    host.second_window_open = false;
    try testing.expect(!polled.pollWindow(&host, second));
}

const TypingHost = struct {
    pub fn zuiPoll(_: *TypingHost, _: zui.WindowId, record: *zui.RecordBuilder) bool {
        record.begin(.{ .now = .zero, .viewport = .{ 320, 240 } });
        record.append(.{ .text = "ab" });
        record.append(.{ .key_down = .{ .key = .enter, .at = .zero } });
        record.append(.{ .environment = .{ .system_material = true } });
        record.append(.{ .text = "\u{e9}" });
        record.append(.{ .environment = .{ .system_material = false } });
        return true;
    }
};

test "a polled record joins its typed text, applies its environment reports and finds the first system material" {
    var host: TypingHost = .{};
    var polled: zui_testing.PolledRecord = .{};
    polled.init();
    var buffer: [16]u8 = undefined;

    try testing.expectEqualStrings("", polled.typedText(&buffer));
    try testing.expectEqual(null, polled.systemMaterialOf());
    try testing.expect(polled.poll(&host));
    try testing.expectEqualStrings("ab\u{e9}", polled.typedText(&buffer));
    try testing.expectEqual(true, polled.systemMaterialOf().?);
    try testing.expectEqual(false, polled.reportedEnvironment().system_material);
}

const SteppingClockHost = struct {
    nanoseconds: u64 = 5 * std.time.ns_per_s,
    waits_taken: usize = 0,

    pub fn now(self: *const SteppingClockHost) zui.Instant {
        return .fromNanoseconds(self.nanoseconds);
    }

    pub fn zuiWait(self: *SteppingClockHost, _: zui.NextFrame) void {
        self.waits_taken += 1;
        self.nanoseconds += 250 * std.time.ns_per_ms;
    }
};

test "the time a host waited is read from its own clock, and an instant before now is counted back from it" {
    var host: SteppingClockHost = .{};
    try testing.expectEqual(@as(f64, 0.25), zui_testing.secondsWaitedFor(&host, .on_event));
    try testing.expectEqual(@as(usize, 1), host.waits_taken);
    try testing.expectEqual(zui.Instant.fromNanoseconds(5 * std.time.ns_per_s + 250 * std.time.ns_per_ms - 40 * std.time.ns_per_ms), zui_testing.instantBefore(&host, 40 * std.time.ns_per_ms));
}

test "a custom title bar's regions hang its buttons from the right edge and its grip from the bottom corner" {
    const regions = zui_testing.titleBarRegions(320, 240);
    try testing.expect(regions[0].kind == .title_bar);
    try testing.expectEqual(@as(f32, zui_testing.title_bar_height), regions[0].bounds.height);
    try testing.expectEqual(@as(f32, 320 - 23), regions[4].bounds.x);
    try testing.expect(regions[4].kind == .close_button);
    try testing.expectEqual(@as(f32, 232), regions[5].bounds.y);
}

const SnapshotUi = zui.Context(.{ .Text = zui_testing.FixedMetricsText(u16) });

const Toolbar = struct {
    const ids = zui.ids(.{ "toolbar", "save" });

    fn declare(_: *Toolbar, ui: *SnapshotUi) void {
        ui.open(.{ .id = ids.toolbar, .decoration = .{ .background = .rgb(0x202028) }, .layout = .{ .padding = .all(8) } });
        ui.box(.{ .id = ids.save, .decoration = .{ .background = .rgb(0x3366ff) }, .layout = .{ .sizing = .{ .width = .fixed(40.3), .height = .fixed(20) } } });
        ui.close();
    }
};

test "a frame snapshot heads its commands with its viewport, placement, fonts and glyphs" {
    var text: zui_testing.FixedMetricsText(u16) = .{};
    var ui: SnapshotUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    var driver: zui_testing.Driver(SnapshotUi) = .{ .ui = &ui, .viewport = .{ 640, 384 }, .scale = @splat(2) };
    var toolbar: Toolbar = .{};
    const frame = try driver.frame(&toolbar, Toolbar.declare, &.{});

    var written: std.Io.Writer.Allocating = .init(testing.allocator);
    defer written.deinit();
    try zui_testing.writeFrameSnapshot(&written.writer, frame, Toolbar.ids, .{
        .placement = .pixel_grid,
        .fonts_fingerprint = 0x0123456789abcdef,
        .glyph_coverage = .{ .glyph_count = 87, .hash = 0xfeed },
    });
    try testing.expectEqualStrings(
        \\viewport 640x384, 2 pixels a unit
        \\placement pixel_grid
        \\fonts 0123456789abcdef
        \\glyphs 87, coverage 000000000000feed
        \\rectangle id=toolbar x=0 y=0 w=56.5 h=36 color=#202028
        \\rectangle id=save x=8 y=8 w=40.5 h=20 color=#3366ff
        \\
    , written.written());

    written.clearRetainingCapacity();
    try zui_testing.writeFrameSnapshot(&written.writer, frame, .{}, .{
        .placement = .{ .cells = .{ 8, 16 } },
        .fonts_fingerprint = 0xabc,
        .glyph_coverage = null,
    });
    try testing.expect(std.mem.startsWith(u8, written.written(),
        \\viewport 640x384, 2 pixels a unit
        \\placement cells 8x16
        \\fonts 0000000000000abc
        \\glyphs not rasterized
        \\rectangle x=0 y=0
    ));
}

test "a snapshot rounds to 1/64 unit, and never writes negative zero" {
    const Command = zui.Context(.{ .limits = .{ .max_elements = 8 } }).RenderCommand;
    const commands = [_]Command{
        .{ .bounds = .{ .x = 0.3, .y = -0.001, .width = 10.01, .height = 1.0 / 3.0 }, .id = 1, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .all(2.01) } } },
    };
    try zui_testing.expectSnapshot(&commands, &.{}, .{},
        \\rectangle x=0.296875 y=0 w=10.015625 h=0.328125 color=#ffffff radius=2.015625
        \\
    );
}

test "a snapshot names a text's decoration, with what is not the default" {
    const Command = zui.Context(.{ .limits = .{ .max_elements = 8 } }).RenderCommand;
    const bounds: zui.Rect = .{ .x = 0, .y = 0, .width = 16, .height = 16 };
    const commands = [_]Command{
        .{ .bounds = bounds, .id = 1, .payload = .{ .text = .{ .content = "ab", .style = .{}, .line = 0, .decoration = 0 } } },
        .{ .bounds = bounds, .id = 1, .payload = .{ .text = .{ .content = "cd", .style = .{}, .line = 0, .decoration = 1 } } },
    };
    const decorations = [_]zui.TextDecoration{ .strike, .{ .line = .underline, .color = .white, .thickness = 1.5, .skips_ink = false } };
    try zui_testing.expectSnapshot(&commands, &decorations, .{},
        \\text x=0 y=0 w=16 h=16 size=16 color=#000000 decoration=strike "ab"
        \\text x=0 y=0 w=16 h=16 size=16 color=#000000 decoration=underline decoration_color=#ffffff thickness=1.5 over_ink "cd"
        \\
    );
}

test "a placement with a pixel grid and cells is a snapshot's placement" {
    const Placement = union(enum) { pixel_grid, cells: [2]f32 };
    try testing.expectEqual(zui_testing.SnapshotPlacement.pixel_grid, zui_testing.SnapshotPlacement.of(@as(Placement, .pixel_grid)));
    try testing.expectEqual(zui_testing.SnapshotPlacement{ .cells = .{ 8, 16 } }, zui_testing.SnapshotPlacement.of(Placement{ .cells = .{ 8, 16 } }));
}

const card_regions = [_]zui_testing.SnapshotRegion{
    .{ .name = "text", .rect = .{ .x = 0, .y = 96, .width = 320, .height = 208 } },
    .{ .name = "geometry", .rect = .{ .x = 0, .y = 304, .width = 320, .height = 80 } },
    .{ .name = "heading", .rect = .{ .x = 8, .y = 112, .width = 100, .height = 32 } },
};

const approved_card =
    \\viewport 640x384, 1 pixels a unit
    \\rectangle x=0 y=0 w=640 h=384 color=#ffffff
    \\text x=12 y=120 w=40 h=16 size=16 color=#000000 "Hxgjpqy"
    \\border x=8 y=300 w=40 h=10 color=#000000 widths=1
    \\clip_end
    \\
;

test "snapshots that differ name each differing line and the smallest region holding it, else the one holding its center" {
    const drawn =
        \\viewport 640x384, 2 pixels a unit
        \\rectangle x=0 y=0 w=640 h=384 color=#ffffff
        \\text x=12 y=121 w=40 h=16 size=16 color=#000000 "Hxgjpqy"
        \\border x=8 y=301 w=40 h=10 color=#000000 widths=1
        \\clip_end
        \\rectangle x=700 y=0 w=8 h=8 color=#ffffff
        \\
    ;
    var differences = zui_testing.snapshotDifferences(approved_card, drawn, &card_regions);
    const header = differences.next().?;
    try testing.expectEqual(1, header.line_number);
    try testing.expectEqual(zui_testing.SnapshotDifference.Place.no_bounds, header.place);
    const text_line = differences.next().?;
    try testing.expectEqual(3, text_line.line_number);
    try testing.expectEqualStrings("heading", text_line.place.region);
    try testing.expectEqualStrings(
        \\text x=12 y=120 w=40 h=16 size=16 color=#000000 "Hxgjpqy"
    , text_line.expected.?);
    try testing.expectEqualStrings("geometry", differences.next().?.place.region);
    const added = differences.next().?;
    try testing.expectEqual(6, added.line_number);
    try testing.expectEqualStrings("", added.expected.?);
    try testing.expectEqual(zui_testing.SnapshotDifference.Place.outside_every_region, added.place);
    const past_the_end = differences.next().?;
    try testing.expectEqual(null, past_the_end.expected);
    try testing.expectEqualStrings("", past_the_end.actual.?);
    try testing.expectEqual(null, differences.next());
}

test "a snapshot that matches passes, and one that differs fails" {
    try zui_testing.expectSnapshotMatches(approved_card, approved_card, &card_regions);
    var written: [256]u8 = undefined;
    const moved = try std.fmt.bufPrint(&written, "{s}", .{approved_card});
    moved[std.mem.indexOf(u8, moved, "y=120").? + 4] = '1';
    var differences = zui_testing.snapshotDifferences(approved_card, moved, &card_regions);
    var line: [256]u8 = undefined;
    try testing.expectEqualStrings(
        \\line 3, in the `heading` region:
        \\  expected: text x=12 y=120 w=40 h=16 size=16 color=#000000 "Hxgjpqy"
        \\  actual:   text x=12 y=121 w=40 h=16 size=16 color=#000000 "Hxgjpqy"
        \\
    , try std.fmt.bufPrint(&line, "{f}", .{differences.next().?}));
    try testing.expectEqual(null, differences.next());
}

const fake_refresh_ns = 4 * std.time.ns_per_ms;

/// Shows each committed frame at the next refresh.
const FakeDisplay = struct {
    io: std.Io,
    first_frame: zui.Instant,
    committed: ?zui.FrameShown = null,
    shown: ?zui.FrameShown = null,

    fn init(io: std.Io) FakeDisplay {
        return .{ .io = io, .first_frame = clockNow(io) };
    }

    fn frameAfter(self: *const FakeDisplay, instant: zui.Instant) zui.Instant {
        const since_first = instant.nanoseconds -| self.first_frame.nanoseconds;
        return self.first_frame.addNanoseconds((since_first / fake_refresh_ns + 1) * fake_refresh_ns);
    }

    fn commit(self: *FakeDisplay, frame: u64) void {
        self.committed = .{ .frame = frame, .at = clockNow(self.io) };
    }

    fn showCommittedFrame(self: *FakeDisplay) void {
        const committed = self.committed orelse return;
        const shown_at = self.frameAfter(committed.at);
        if (clockNow(self.io).isBefore(shown_at)) return;
        self.shown = .{ .frame = committed.frame, .at = shown_at };
        self.committed = null;
    }
};

const PacingFlaw = enum { none, never_waits, acknowledges_any_size };

fn PacingHost(comptime flaw: PacingFlaw) type {
    return struct {
        const Self = @This();
        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

        io: std.Io,
        display: FakeDisplay,
        woken: std.Io.Event = .unset,
        pixel_size: [2]u32 = .{ 640, 480 },
        asked_size: ?[2]u32 = null,

        fn init(io: std.Io) Self {
            return .{ .io = io, .display = .init(io) };
        }

        pub fn zuiPoll(self: *Self, _: zui.WindowId, record: *zui.RecordBuilder) bool {
            self.display.showCommittedFrame();
            const size = self.asked_size orelse self.pixel_size;
            const polled_at = clockNow(self.io);
            record.begin(.{ .now = polled_at, .viewport = .{ @floatFromInt(size[0]), @floatFromInt(size[1]) }, .predicted = self.display.frameAfter(polled_at) });
            return true;
        }

        pub fn zuiWaker(self: *Self) zui.Waker {
            return .{ .context = self, .wakeFn = wake };
        }

        pub fn zuiWait(self: *Self, next: zui.NextFrame) void {
            const deadline: zui.Instant = switch (next) {
                .immediately => return,
                .next_display_frame => if (flaw == .never_waits) return else self.display.frameAfter(clockNow(self.io)),
                .at => |instant| instant,
                .on_event => clockNow(self.io).addNanoseconds(fake_refresh_ns),
            };
            const awake_deadline: std.Io.Clock.Timestamp = .{ .raw = .{ .nanoseconds = deadline.nanoseconds }, .clock = .awake };
            while (!self.woken.isSet() and clockNow(self.io).isBefore(deadline)) {
                self.woken.waitTimeout(self.io, .{ .deadline = awake_deadline }) catch {};
            }
            self.woken.reset();
        }

        pub fn zuiSurface(self: *Self, _: zui.WindowId) zui.Surface {
            return .offscreen(.{ .pixel_size = self.pixel_size });
        }

        pub fn zuiApply(_: *Self, _: zui.WindowId, _: zui.HostRequests) void {}

        pub fn zuiFrameClock(self: *Self, _: zui.WindowId) zui.FrameClock {
            self.display.showCommittedFrame();
            return .{
                .predicted = self.display.frameAfter(clockNow(self.io)),
                .refresh_ns = fake_refresh_ns,
                .shown = self.display.shown,
                .unacknowledged_size = self.asked_size,
            };
        }

        pub fn zuiPresenting(self: *Self, _: zui.WindowId, frame: zui.PresentedFrame) void {
            if (self.asked_size) |asked| {
                if (flaw == .acknowledges_any_size or std.meta.eql(asked, frame.pixel_size)) {
                    self.pixel_size = asked;
                    self.asked_size = null;
                }
            }
            self.display.commit(frame.frame);
        }

        fn wake(context: *anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context));
            self.woken.set(self.io);
        }
    };
}

const UnpacedHost = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    io: std.Io,

    pub fn zuiPoll(self: *UnpacedHost, _: zui.WindowId, record: *zui.RecordBuilder) bool {
        record.begin(.{ .now = clockNow(self.io), .viewport = .{ 640, 480 } });
        return true;
    }

    pub fn zuiWaker(self: *UnpacedHost) zui.Waker {
        return .{ .context = self, .wakeFn = ignoreWake };
    }

    pub fn zuiWait(_: *UnpacedHost, _: zui.NextFrame) void {}

    pub fn zuiSurface(_: *UnpacedHost, _: zui.WindowId) zui.Surface {
        return .offscreen(.{ .pixel_size = .{ 640, 480 } });
    }

    pub fn zuiApply(_: *UnpacedHost, _: zui.WindowId, _: zui.HostRequests) void {}

    fn ignoreWake(_: *anyopaque) void {}
};

/// Presents nothing: the fake hosts commit a frame when `zuiPresenting` names it.
fn PacingHarness(comptime Host: type) type {
    return struct {
        const Self = @This();

        paced_host: Host,

        pub fn host(self: *Self) *Host {
            return &self.paced_host;
        }

        pub fn present(_: *Self, _: zui.WindowId, _: zui.PresentedFrame) void {}

        pub fn resize(self: *Self, _: zui.WindowId, pixel_size: [2]u32) bool {
            if (!@hasField(Host, "asked_size")) return false;
            self.paced_host.asked_size = pixel_size;
            return true;
        }
    };
}

fn clockNow(io: std.Io) zui.Instant {
    return .fromTimestamp(std.Io.Timestamp.now(io, .awake));
}

fn pacingViolation(comptime Host: type, paced_host: Host) !?zui_testing.HostViolation {
    var harness: PacingHarness(Host) = .{ .paced_host = paced_host };
    return zui_testing.findPacingViolation(Host, &harness, .{ .io = testing.io });
}

test "a host that paces by its display passes the pacing checks" {
    if (try pacingViolation(PacingHost(.none), .init(testing.io))) |violation| {
        std.debug.print("{s}\n", .{violation.description()});
        return violation.kind;
    }
}

test "a host that keeps no frame clock fails the pacing checks" {
    try testing.expectEqual(error.NoFrameClock, (try pacingViolation(UnpacedHost, .{ .io = testing.io })).?.kind);
}

test "a host whose display-frame wait returns at once fails the pacing checks" {
    try testing.expectEqual(error.DisplayFrameNotWaited, (try pacingViolation(PacingHost(.never_waits), .init(testing.io))).?.kind);
}

test "a host that acknowledges a resize with a frame of the old size fails the pacing checks" {
    try testing.expectEqual(error.ResizeAcknowledgedEarly, (try pacingViolation(PacingHost(.acknowledges_any_size), .init(testing.io))).?.kind);
}

test "the host suite leaves the pacing checks off unless asked" {
    const conformance: zui_testing.HostConformance = .{ .io = testing.io };
    try testing.expect(!conformance.pacing);
}

const PushedPacingFlaw = enum {
    none,
    holds_a_frame,
    steps_before_clock_is_ready,
    steps_at_once_with_clock_always_ready,
    never_learns_refresh,
    predicts_the_past,
    never_reports_shown,
    stops_stepping,
};

fn PushedPacingHost(comptime flaw: PushedPacingFlaw) type {
    return struct {
        const Self = @This();
        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

        io: std.Io,
        display: FakeDisplay,
        woken: std.Io.Event = .unset,
        surface_change: ?enum { taken, given_back } = null,
        quitting: std.atomic.Value(bool) = .init(false),

        const held_frame = 4;
        const held_ns = 400 * std.time.ns_per_ms;
        const longest_wait_ns = 10 * std.time.ns_per_s;

        fn init(io: std.Io) Self {
            return .{ .io = io, .display = .init(io) };
        }

        pub fn zuiRun(self: *Self, io: std.Io, _: zui.WindowOptions, driver: zui.Driver) !void {
            try driver.start(io);
            defer driver.stop();
            while (!self.quitting.load(.acquire)) {
                if (self.surface_change) |change| {
                    self.surface_change = null;
                    switch (change) {
                        .taken => driver.suspendSurfaces(),
                        .given_back => try driver.resumeSurfaces(),
                    }
                }
                switch (try driver.step() orelse return) {
                    .immediately => {},
                    .next_display_frame => self.awaitDisplayFrame(),
                    .at => |instant| self.waitUntil(instant),
                    .on_event => self.waitUntil(clockNow(io).addNanoseconds(longest_wait_ns)),
                }
            }
        }

        fn awaitDisplayFrame(self: *Self) void {
            switch (flaw) {
                .steps_before_clock_is_ready, .steps_at_once_with_clock_always_ready => return,
                .stops_stepping => {
                    const gives_up_at = clockNow(self.io).addNanoseconds(longest_wait_ns);
                    while (!self.quitting.load(.acquire) and clockNow(self.io).isBefore(gives_up_at)) self.io.sleep(.fromMilliseconds(1), .awake) catch {};
                    return;
                },
                .holds_a_frame => if (self.display.committed) |committed| {
                    if (committed.frame == held_frame) return self.waitUntil(clockNow(self.io).addNanoseconds(held_ns));
                },
                else => {},
            }
            self.waitUntil(self.display.frameAfter(clockNow(self.io)));
        }

        fn waitUntil(self: *Self, instant: zui.Instant) void {
            const deadline: std.Io.Clock.Timestamp = .{ .raw = .{ .nanoseconds = instant.nanoseconds }, .clock = .awake };
            while (!self.woken.isSet() and clockNow(self.io).isBefore(instant)) {
                self.woken.waitTimeout(self.io, .{ .deadline = deadline }) catch {};
            }
            self.woken.reset();
        }

        fn predicted(self: *const Self) ?zui.Instant {
            if (flaw == .predicts_the_past) return self.display.first_frame;
            if (self.display.shown == null) return null;
            return self.display.frameAfter(clockNow(self.io));
        }

        pub fn zuiPoll(self: *Self, _: zui.WindowId, record: *zui.RecordBuilder) bool {
            record.begin(.{ .now = clockNow(self.io), .viewport = .{ 640, 480 }, .predicted = self.predicted() });
            return true;
        }

        pub fn zuiWaker(self: *Self) zui.Waker {
            return .{ .context = self, .wakeFn = wake };
        }

        pub fn zuiSurface(_: *Self, _: zui.WindowId) zui.Surface {
            return .offscreen(.{ .pixel_size = .{ 640, 480 } });
        }

        pub fn zuiApply(_: *Self, _: zui.WindowId, _: zui.HostRequests) void {}

        pub fn zuiFrameClock(self: *Self, _: zui.WindowId) zui.FrameClock {
            self.display.showCommittedFrame();
            return .{
                .ready = self.display.committed == null or flaw == .steps_at_once_with_clock_always_ready,
                .predicted = self.predicted(),
                .refresh_ns = if (self.display.shown == null or flaw == .never_learns_refresh) 0 else fake_refresh_ns,
                .shown = if (flaw == .never_reports_shown) null else self.display.shown,
            };
        }

        pub fn zuiPresenting(self: *Self, _: zui.WindowId, frame: zui.PresentedFrame) void {
            const keeps_unshown_frame = flaw == .steps_at_once_with_clock_always_ready and self.display.committed != null;
            if (!keeps_unshown_frame) self.display.commit(frame.frame);
        }

        fn wake(context: *anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context));
            self.woken.set(self.io);
        }
    };
}

const HarnessWithoutPresent = struct {
    pushed_host: PushedPacingHost(.none),

    pub fn host(self: *HarnessWithoutPresent) *PushedPacingHost(.none) {
        return &self.pushed_host;
    }

    pub fn takeSurfaceAway(self: *HarnessWithoutPresent) void {
        self.pushed_host.surface_change = .taken;
    }

    pub fn giveSurfaceBack(self: *HarnessWithoutPresent) void {
        self.pushed_host.surface_change = .given_back;
    }

    pub fn quit(self: *HarnessWithoutPresent) void {
        self.pushed_host.quitting.store(true, .release);
    }
};

fn PushedPacingHarness(comptime Host: type) type {
    return struct {
        const Self = @This();

        pushed_host: Host,

        pub fn host(self: *Self) *Host {
            return &self.pushed_host;
        }

        pub fn takeSurfaceAway(self: *Self) void {
            self.pushed_host.surface_change = .taken;
        }

        pub fn giveSurfaceBack(self: *Self) void {
            self.pushed_host.surface_change = .given_back;
        }

        pub fn quit(self: *Self) void {
            self.pushed_host.quitting.store(true, .release);
        }

        pub fn present(_: *Self, _: zui.WindowId, _: zui.PresentedFrame) void {}
    };
}

const PushedHostWithoutFrameClock = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    clocked: PushedPacingHost(.none),

    pub fn zuiRun(self: *PushedHostWithoutFrameClock, io: std.Io, window: zui.WindowOptions, driver: zui.Driver) !void {
        return self.clocked.zuiRun(io, window, driver);
    }

    pub fn zuiPoll(self: *PushedHostWithoutFrameClock, window: zui.WindowId, record: *zui.RecordBuilder) bool {
        return self.clocked.zuiPoll(window, record);
    }

    pub fn zuiWaker(self: *PushedHostWithoutFrameClock) zui.Waker {
        return self.clocked.zuiWaker();
    }

    pub fn zuiSurface(self: *PushedHostWithoutFrameClock, window: zui.WindowId) zui.Surface {
        return self.clocked.zuiSurface(window);
    }

    pub fn zuiApply(self: *PushedHostWithoutFrameClock, window: zui.WindowId, requests: zui.HostRequests) void {
        self.clocked.zuiApply(window, requests);
    }
};

const HarnessWithoutFrameClock = struct {
    pushed_host: PushedHostWithoutFrameClock,

    pub fn host(self: *HarnessWithoutFrameClock) *PushedHostWithoutFrameClock {
        return &self.pushed_host;
    }

    pub fn takeSurfaceAway(self: *HarnessWithoutFrameClock) void {
        self.pushed_host.clocked.surface_change = .taken;
    }

    pub fn giveSurfaceBack(self: *HarnessWithoutFrameClock) void {
        self.pushed_host.clocked.surface_change = .given_back;
    }

    pub fn quit(self: *HarnessWithoutFrameClock) void {
        self.pushed_host.clocked.quitting.store(true, .release);
    }

    pub fn present(_: *HarnessWithoutFrameClock, _: zui.WindowId, _: zui.PresentedFrame) void {}
};

fn pushedPacingViolation(comptime flaw: PushedPacingFlaw, conformance: zui_testing.HostConformance) !?zui_testing.HostViolation {
    const Host = PushedPacingHost(flaw);
    var harness: PushedPacingHarness(Host) = .{ .pushed_host = .init(testing.io) };
    return zui_testing.findPushedHostViolation(Host, &harness, conformance);
}

test "a pushed host that measures its display and paces by it passes the pacing checks" {
    const Host = PushedPacingHost(.none);
    var harness: PushedPacingHarness(Host) = .{ .pushed_host = .init(testing.io) };
    try zui_testing.expectPushedHostConforms(Host, &harness, .{ .io = testing.io, .pacing = true });
    try testing.expect(harness.pushed_host.display.shown.?.frame > 8);
}

test "a pushed host's frame clock is left unchecked unless asked" {
    const Host = PushedPacingHost(.steps_before_clock_is_ready);
    var harness: PushedPacingHarness(Host) = .{ .pushed_host = .init(testing.io) };
    try zui_testing.expectPushedHostConforms(Host, &harness, .{ .io = testing.io });
    try testing.expectEqual(null, harness.pushed_host.display.committed);
}

test "a pushed host that holds a frame past its display's next fails the pacing checks" {
    const violation = (try pushedPacingViolation(.holds_a_frame, .{ .io = testing.io, .pacing = true, .prompt_ns = 200 * std.time.ns_per_ms })).?;
    try testing.expectEqual(error.DisplayFrameWaitedLong, violation.kind);
    try testing.expect(std.mem.endsWith(u8, violation.description(), " ms to wait for the next display frame, which comes every 4 ms"));
}

test "a pushed host that steps for a frame while its clock is not ready fails the pacing checks" {
    const violation = (try pushedPacingViolation(.steps_before_clock_is_ready, .{ .io = testing.io, .pacing = true })).?;
    try testing.expectEqual(error.SteppedBeforeClockReady, violation.kind);
    try testing.expect(std.mem.endsWith(u8, violation.description(), " times for .next_display_frame while its frame clock was not ready, over 8 frames"));
}

test "a pushed host that steps at once, its clock always ready, fails the pacing checks" {
    const violation = (try pushedPacingViolation(.steps_at_once_with_clock_always_ready, .{ .io = testing.io, .pacing = true, .paced_frames = 100 })).?;
    try testing.expectEqual(error.DisplayFrameNotWaited, violation.kind);
}

test "a pushed host that never learns its display's refresh fails the pacing checks" {
    const violation = (try pushedPacingViolation(.never_learns_refresh, .{ .io = testing.io, .pacing = true, .event_arrival_ns = 200 * std.time.ns_per_ms })).?;
    try testing.expectEqual(error.NoRefreshInterval, violation.kind);
}

test "a pushed host that predicts its frame before the poll fails the pacing checks" {
    const violation = (try pushedPacingViolation(.predicts_the_past, .{ .io = testing.io, .pacing = true })).?;
    try testing.expectEqual(error.NoPrediction, violation.kind);
}

test "a pushed host that never reports its last frame shown fails the pacing checks" {
    const violation = (try pushedPacingViolation(.never_reports_shown, .{ .io = testing.io, .pacing = true, .event_arrival_ns = 200 * std.time.ns_per_ms })).?;
    try testing.expectEqual(error.FrameShownNotReported, violation.kind);
}

test "a pushed host that stops stepping during the pacing checks is quit, and fails them" {
    const violation = (try pushedPacingViolation(.stops_stepping, .{ .io = testing.io, .pacing = true, .lost_wake_ns = 400 * std.time.ns_per_ms })).?;
    try testing.expectEqual(error.WakeLost, violation.kind);
    try testing.expectEqualStrings("stopped stepping, so the suite quit its platform after 800 ms", violation.description());
}

test "a pushed host that keeps no frame clock fails the pacing checks" {
    var harness: HarnessWithoutFrameClock = .{ .pushed_host = .{ .clocked = .init(testing.io) } };
    const violation = (try zui_testing.findPushedHostViolation(PushedHostWithoutFrameClock, &harness, .{ .io = testing.io, .pacing = true })).?;
    try testing.expectEqual(error.NoFrameClock, violation.kind);
}

test "a pushed host's pacing checks refuse a harness that presents nothing" {
    var harness: HarnessWithoutPresent = .{ .pushed_host = .init(testing.io) };
    const violation = (try zui_testing.findPushedHostViolation(PushedPacingHost(.none), &harness, .{ .io = testing.io, .pacing = true })).?;
    try testing.expectEqual(error.NoPresentation, violation.kind);
}

const OriginUi = zui.Context(.{ .limits = .{ .max_elements = 8 } });

const OriginButton = struct {
    clicks: u32 = 0,
    agent_clicks: u32 = 0,

    const id: zui.Id = .of("send");

    fn declare(self: *OriginButton, ui: *OriginUi) void {
        ui.box(.{ .id = id, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(20) } } });
        if (ui.click(id)) |click| {
            self.clicks += 1;
            if (click.origin == .agent) self.agent_clicks += 1;
        }
    }
};

test "a driver acts as an agent when told, and a recording replays each event with its origin" {
    var ui: OriginUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    var recording: zui_testing.Recording(OriginUi) = try .init(testing.allocator, .{ .records = 4 });
    defer recording.deinit(testing.allocator);
    ui.relayTo(recording.listener());
    var button: OriginButton = .{};
    var driver: zui_testing.Driver(OriginUi) = .{ .ui = &ui };
    _ = try driver.frame(&button, OriginButton.declare, &.{});
    driver.origin = .agent;
    _ = try driver.click(&button, OriginButton.declare, OriginButton.id);
    try testing.expectEqual(@as(u32, 1), button.agent_clicks);
    try testing.expect(ui.inputOrigins(OriginButton.id).contains(.agent));
    ui.relayTo(null);

    var replayed_ui: OriginUi = try .init(testing.allocator, testing.io);
    defer replayed_ui.deinit(testing.allocator);
    var replayed: OriginButton = .{};
    var replayer: zui_testing.Driver(OriginUi) = .{ .ui = &replayed_ui };
    for (recording.records()) |*record| _ = try replayer.replay(&replayed, OriginButton.declare, record);
    try testing.expectEqual(@as(u32, 1), replayed.clicks);
    try testing.expectEqual(@as(u32, 1), replayed.agent_clicks);
}

const StreamUi = zui.Context(.{
    .limits = .{ .max_elements = 8, .max_streams = 1 },
    .stream_paths = .initOne(.pixels_copied),
});

const OneFrameRing = struct {
    texels: [8 * 4][4]u8 = @splat(.{ 0, 0, 0, 0 }),
    finished_size: ?[2]u32 = null,
    drawn_at: ?zui.Instant = null,

    const calls: zui.StreamProducer.Calls = .{ .placement = noPlacement, .acquire = acquire, .finish = finish, .close = close };

    fn producer(ring: *OneFrameRing) zui.StreamProducer {
        return .{ .context = ring, .calls = &calls };
    }

    fn noPlacement(_: *anyopaque) ?zui.StreamPlacement {
        return null;
    }

    fn acquire(context: *anyopaque) ?zui.StreamFrame {
        const ring: *OneFrameRing = @ptrCast(@alignCast(context));
        return .{ .pixels = .{ .bytes = std.mem.sliceAsBytes(&ring.texels), .stride = 8 * 4 } };
    }

    fn finish(context: *anyopaque, _: zui.StreamFrame, drawn: [2]u32) void {
        const ring: *OneFrameRing = @ptrCast(@alignCast(context));
        ring.finished_size = drawn;
    }

    fn close(_: *anyopaque) void {}

    fn fill(context: *anyopaque, frame: zui.StreamFrame, placement: zui.StreamPlacement, now: zui.Instant) [2]u32 {
        const ring: *OneFrameRing = @ptrCast(@alignCast(context));
        ring.drawn_at = now;
        @memset(frame.pixels.bytes, 0xff);
        return placement.pixel_size;
    }
};

const StreamScreen = struct {
    shown: bool = true,

    const handle: zui.StreamHandle = .{ .id = @enumFromInt(1), .layer = .none };

    fn declare(screen: *StreamScreen, ui: *StreamUi) void {
        if (screen.shown) ui.stream(.{ .handle = handle }, .{ .layout = .{ .sizing = .{ .width = .fixed(6), .height = .fixed(4) } } });
    }
};

test "a driver draws a stream once after each frame that places it, at that placement and the driver's clock" {
    var ui: StreamUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    var ring: OneFrameRing = .{};
    const drawings = [_]zui_testing.StreamDrawing{.{ .stream = StreamScreen.handle.id, .producer = ring.producer(), .context = &ring, .drawFn = OneFrameRing.fill }};
    var driver: zui_testing.Driver(StreamUi) = .{ .ui = &ui, .streams = &drawings };
    var screen: StreamScreen = .{ .shown = false };
    _ = try driver.frame(&screen, StreamScreen.declare, &.{});
    try testing.expectEqual(null, ring.finished_size);

    screen.shown = true;
    _ = try driver.frame(&screen, StreamScreen.declare, &.{});
    try testing.expectEqual([2]u32{ 6, 4 }, ring.finished_size.?);
    try testing.expectEqual(driver.now, ring.drawn_at.?);
    try testing.expectEqual([4]u8{ 0xff, 0xff, 0xff, 0xff }, ring.texels[0]);
}

test "a recording keeps a UI font's family after the host reuses its bytes" {
    var ui: OriginUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    var recording: zui_testing.Recording(OriginUi) = try .init(testing.allocator, .{ .records = 1 });
    defer recording.deinit(testing.allocator);
    ui.relayTo(recording.listener());
    var button: OriginButton = .{};
    var driver: zui_testing.Driver(OriginUi) = .{ .ui = &ui };
    var family = "Adwaita Sans".*;
    _ = try driver.frame(&button, OriginButton.declare, &.{.{ .environment = .{ .ui_font = .{ .family = &family, .size = 15 } } }});
    family = @splat('x');
    ui.relayTo(null);

    var replayed_ui: OriginUi = try .init(testing.allocator, testing.io);
    defer replayed_ui.deinit(testing.allocator);
    var replayer: zui_testing.Driver(OriginUi) = .{ .ui = &replayed_ui };
    _ = try replayer.replay(&button, OriginButton.declare, &recording.records()[0]);
    try testing.expectEqualStrings("Adwaita Sans", replayed_ui.environment().ui_font.family());
    try testing.expectEqual(ui.environment().*, replayed_ui.environment().*);
}

const FakeKinds = struct {
    rectangle_interior: bool = false,
    rectangle_edge: bool = false,
    border: bool = false,
    gradient: bool = false,
    glyph: bool = false,
    image: bool = false,
    shadow: bool = false,
    topmost: zui_testing.PixelKind = .rectangle_interior,
};

const FakeReference = struct {
    size: [2]u32,

    pub fn kindsAt(reference: FakeReference, x: u32, y: u32) FakeKinds {
        if (y == reference.size[1] - 1) return .{};
        if (x == reference.size[0] - 1) return .{ .rectangle_edge = true, .topmost = .rectangle_edge };
        return .{ .rectangle_interior = true };
    }
};

const compared_size: [2]u32 = .{ 8, 4 };
const compared_texels = compared_size[0] * compared_size[1];
const grey: [4]u8 = .{ 100, 100, 100, 255 };

fn comparedAreas() [2]zui_testing.SnapshotRegion {
    return .{
        .{ .name = "left", .rect = .{ .x = 0, .y = 0, .width = 2, .height = 4 } },
        .{ .name = "right", .rect = .{ .x = 2, .y = 0, .width = 6, .height = 4 } },
    };
}

test "an image within each kind's tolerance passes, its largest difference known" {
    var expected: [compared_texels][4]u8 = @splat(grey);
    var drawn = expected;
    drawn[0] = .{ 101, 100, 100, 255 };
    drawn[7] = .{ 100, 100, 104, 255 };
    const comparison = zui_testing.compareImages(FakeReference{ .size = compared_size }, compared_size, &drawn, &expected, &comparedAreas(), .{ 1, 1 }, null);
    try testing.expect(comparison.passes());
    try testing.expectEqual(4, comparison.largest_difference);
    try testing.expectEqual([2]u32{ 7, 0 }, comparison.largest_difference_at);
    try testing.expectEqual(zui_testing.PixelKind.rectangle_edge, comparison.largest_difference_kind);
    try testing.expectEqual(0, comparison.differingRegions().len);
}

test "pixels beyond their tolerance are gathered by the area and kind they fall in, with their bounds" {
    var expected: [compared_texels][4]u8 = @splat(grey);
    var drawn = expected;
    drawn[1 * 8 + 1] = .{ 100, 100, 101, 255 };
    drawn[2 * 8 + 3] = .{ 120, 100, 100, 255 };
    drawn[1 * 8 + 4] = .{ 100, 90, 100, 255 };
    drawn[2 * 8 + 7] = .{ 100, 100, 110, 255 };
    drawn[3 * 8 + 5] = .{ 0, 0, 0, 255 };
    var diff: [compared_texels][4]u8 = undefined;
    const comparison = zui_testing.compareImages(FakeReference{ .size = compared_size }, compared_size, &drawn, &expected, &comparedAreas(), .{ 1, 1 }, &diff);
    try testing.expect(!comparison.passes());
    try testing.expectEqual(3, comparison.beyond_tolerance);
    try testing.expectEqual(1, comparison.background_changed);
    try testing.expectEqual([2]u32{ 4, 1 }, comparison.first_beyond.?);
    try testing.expectEqual(20, comparison.largest_difference);
    const regions = comparison.differingRegions();
    try testing.expectEqual(3, regions.len);
    try testing.expectEqualStrings("right", regions[0].area);
    try testing.expectEqual(zui_testing.PixelKind.rectangle_interior, regions[0].kind.?);
    try testing.expectEqual(2, regions[0].count);
    try testing.expectEqual(20, regions[0].largest_difference);
    try testing.expectEqual(zui_testing.PixelBounds{ .left = 3, .top = 1, .right = 4, .bottom = 2 }, regions[0].bounds);
    try testing.expectEqual(zui_testing.PixelKind.rectangle_edge, regions[1].kind.?);
    try testing.expectEqual(zui_testing.PixelBounds{ .left = 7, .top = 2, .right = 7, .bottom = 2 }, regions[1].bounds);
    try testing.expectEqual(null, regions[2].kind);

    try testing.expectEqual(zui_testing.diff_colors.beyond_tolerance, diff[2 * 8 + 3]);
    try testing.expectEqual(zui_testing.diff_colors.within_tolerance, diff[1 * 8 + 1]);
    try testing.expectEqual(zui_testing.diff_colors.background_changed, diff[3 * 8 + 5]);
    try testing.expectEqual([4]u8{ 25, 25, 25, 255 }, diff[0]);

    var text: [512]u8 = undefined;
    const written = try std.fmt.bufPrint(&text, "{f}", .{comparison});
    try testing.expect(std.mem.indexOf(u8, written, "\n  right, rectangle's edge: 1 pixels, largest difference 10, x 7 to 7, y 2 to 2") != null);
}

test "a pixel the reference drew nothing on is its own when exactly the same, and a region named only when it is not" {
    const expected: [compared_texels][4]u8 = @splat(grey);
    const comparison = zui_testing.compareImages(FakeReference{ .size = compared_size }, compared_size, &expected, &expected, &.{}, .{ 1, 1 }, null);
    try testing.expect(comparison.passes());
    try testing.expectEqual(0, comparison.largest_difference);

    var drawn = expected;
    drawn[3 * 8] = .{ 99, 100, 100, 255 };
    const changed = zui_testing.compareImages(FakeReference{ .size = compared_size }, compared_size, &drawn, &expected, &.{}, .{ 1, 1 }, null);
    try testing.expect(!changed.passes());
    try testing.expectEqualStrings("", changed.differingRegions()[0].area);
}

test "regions past the most are counted, not named" {
    const count = zui_testing.max_differing_regions + 2;
    const size: [2]u32 = .{ count + 1, 2 };
    var names: [count][3]u8 = undefined;
    var areas: [count]zui_testing.SnapshotRegion = undefined;
    const expected: [size[0] * size[1]][4]u8 = @splat(grey);
    var drawn = expected;
    for (&areas, &names, 0..) |*area, *name, index| {
        _ = try std.fmt.bufPrint(name, "{d:0>3}", .{index});
        area.* = .{ .name = name, .rect = .{ .x = @floatFromInt(index), .y = 0, .width = 1, .height = 2 } };
        drawn[index] = .{ 200, 100, 100, 255 };
    }
    const comparison = zui_testing.compareImages(FakeReference{ .size = size }, size, &drawn, &expected, &areas, .{ 1, 1 }, null);
    try testing.expectEqual(count, comparison.beyond_tolerance);
    try testing.expectEqual(zui_testing.max_differing_regions, comparison.differingRegions().len);
    try testing.expectEqual(2, comparison.regions_left_out);
}

test "a counting allocator counts each allocation, resize and remap, and the bytes it allocated, but not a free" {
    var counting: zui_testing.CountingAllocator = .{ .backing = testing.allocator };
    const gpa = counting.allocator();

    var bytes = try gpa.alloc(u8, 16);
    try testing.expectEqual(1, counting.allocations);
    try testing.expectEqual(16, counting.bytes_allocated);

    _ = gpa.resize(bytes, 16);
    try testing.expectEqual(2, counting.allocations);
    bytes = gpa.remap(bytes, 16) orelse bytes;
    try testing.expectEqual(3, counting.allocations);
    try testing.expectEqual(16, counting.bytes_allocated);

    gpa.free(bytes);
    try testing.expectEqual(3, counting.allocations);
}

/// Draws its parts where a test puts them, so what the query finds does not
/// depend on how the engine rounds.
const Placed = struct {
    const Ui = zui.Context(.{ .Text = zui_testing.FixedMetricsText(u16), .limits = .{ .max_elements = 32, .max_render_commands = 64 }, .features = .{ .flex_wrap = true } });

    text: zui_testing.FixedMetricsText(u16) = .{},
    scale: [2]f32 = undefined,
    ui: Ui = undefined,
    frame: *const Ui.Frame = undefined,
    unrounded: *const Ui.Frame = undefined,

    fn init(placed: *Placed, comptime declare: fn (*Ui) void) !void {
        return placed.initAt(.{ 1.25, 1.25 }, declare);
    }

    fn initAt(placed: *Placed, scale: [2]f32, comptime declare: fn (*Ui) void) !void {
        placed.* = .{ .scale = scale };
        placed.ui = try .init(testing.allocator, testing.io, &placed.text);
        for ([_]**const Ui.Frame{ &placed.frame, &placed.unrounded }, [_]f32{ 1, 1024 }) |frame, fineness| {
            placed.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 400, 400 }, .scale = .{ scale[0] * fineness, scale[1] * fineness } } });
            declare(&placed.ui);
            frame.* = placed.ui.endFrame();
        }
    }

    fn deinit(placed: *Placed) void {
        placed.ui.release(placed.unrounded);
        placed.ui.release(placed.frame);
        placed.ui.deinit(testing.allocator);
    }

    fn draw(placed: *Placed, id: zui.Id, axis: zui.Axis, start: f32, end: f32) void {
        for (@constCast(placed.frame).render_commands[0..placed.frame.command_count]) |*command| {
            if (command.id != id.hash) continue;
            const bounds = &command.bounds;
            const origin, const length = if (axis == .x) .{ &bounds.x, &bounds.width } else .{ &bounds.y, &bounds.height };
            const steps_per_unit = placed.scale[@intFromEnum(axis)];
            origin.* = start / steps_per_unit;
            length.* = (end - start) / steps_per_unit;
        }
    }

    fn expectFound(placed: *Placed, ink: anytype, expected: zui_testing.MisplacementCounts) !void {
        const found = try zui_testing.findMisplacements(testing.allocator, placed.frame, placed.unrounded, &.{}, ink);
        defer testing.allocator.free(found);
        var counts: zui_testing.MisplacementCounts = .{};
        zui_testing.countMisplacements(&counts, found);
        try testing.expectEqual(expected, counts);
    }

    fn box(ui: *Ui, id: zui.Id, layout: zui.Layout) void {
        ui.box(.{ .id = id, .layout = layout, .decoration = .{ .background = .black } });
    }

    fn openBox(ui: *Ui, id: zui.Id, layout: zui.Layout) void {
        ui.open(.{ .id = id, .layout = layout, .decoration = .{ .background = .white } });
    }

    fn fixed(width: f32, height: f32) zui.Sizing2 {
        return .{ .width = .fixed(width), .height = .fixed(height) };
    }
};

test "content filling a box padded alike is misplaced when its insets differ by a pixel, through an undrawn part too" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("outer"), .{ .sizing = Placed.fixed(40, 40), .padding = .all(4) });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .grow }, .padding = .all(4) } });
            Placed.box(ui, .of("inner"), .{ .sizing = .{ .width = .grow, .height = .grow } });
            ui.close();
            ui.close();
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    placed.draw(.of("inner"), .x, 10, 40);
    try placed.expectFound({}, .{});
    placed.draw(.of("inner"), .x, 10, 39);
    try placed.expectFound({}, .{ .inset = 1 });
    placed.draw(.of("inner"), .x, 11, 40);
    placed.draw(.of("inner"), .y, 11, 41);
    try placed.expectFound({}, .{ .inset = 2 });
}

test "a centered child is misplaced past the odd pixel it leaves after it" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("outer"), .{ .sizing = Placed.fixed(40, 40), .child_alignment = .{ .x = .center, .y = .center } });
            Placed.box(ui, .of("inner"), .{ .sizing = Placed.fixed(28, 24) });
            ui.close();
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    placed.draw(.of("inner"), .x, 7, 42);
    placed.draw(.of("inner"), .y, 10, 40);
    try placed.expectFound({}, .{});
    placed.draw(.of("inner"), .x, 8, 43);
    try placed.expectFound({}, .{ .centering = 1 });
    placed.draw(.of("inner"), .y, 11, 41);
    try placed.expectFound({}, .{ .centering = 2 });
}

test "an odd row of cells lies on either side of a centered child, but above one under a line" {
    const scene = struct {
        fn of(comptime line: zui.Edges) type {
            return struct {
                fn declare(ui: *Placed.Ui) void {
                    ui.open(.{ .id = .of("outer"), .layout = .{ .sizing = Placed.fixed(80, 64), .child_alignment = .{ .y = .center } }, .decoration = .{ .background = .white, .border = .{ .color = .black, .widths = line } } });
                    Placed.box(ui, .of("inner"), .{ .sizing = Placed.fixed(16, 16) });
                    ui.close();
                }
            };
        }
    }.of;
    const Case = struct { declare: *const fn (*Placed.Ui) void, first_row: f32, misplaced: u32 };
    inline for ([_]Case{
        .{ .declare = scene(.{ .bottom = 1 }).declare, .first_row = 1, .misplaced = 0 },
        .{ .declare = scene(.{ .bottom = 1 }).declare, .first_row = 2, .misplaced = 0 },
        .{ .declare = scene(.{ .bottom = 1 }).declare, .first_row = 3, .misplaced = 1 },
        .{ .declare = scene(.{ .top = 1 }).declare, .first_row = 1, .misplaced = 1 },
        .{ .declare = scene(.{ .top = 1 }).declare, .first_row = 2, .misplaced = 0 },
    }) |case| {
        var placed: Placed = undefined;
        try placed.initAt(.{ 1.0 / 8.0, 1.0 / 16.0 }, case.declare.*);
        defer placed.deinit();
        placed.draw(.of("inner"), .y, case.first_row, case.first_row + 1);
        try placed.expectFound({}, .{ .centering = case.misplaced });
    }
}

test "a mirrored row leaves the odd pixel to the left of its centered child" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("outer"), .{ .sizing = Placed.fixed(40, 40), .child_alignment = .{ .x = .center }, .mirrored = .yes });
            Placed.box(ui, .of("inner"), .{ .sizing = Placed.fixed(28, 24) });
            ui.close();
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    placed.draw(.of("inner"), .x, 8, 43);
    try placed.expectFound({}, .{});
    placed.draw(.of("inner"), .x, 7, 42);
    try placed.expectFound({}, .{ .centering = 1 });
    placed.draw(.of("inner"), .x, 9, 44);
    try placed.expectFound({}, .{ .centering = 1 });
}

test "a floating child centered by its anchor is misplaced off the middle, and one that is offset is not judged" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("outer"), .{ .sizing = Placed.fixed(40, 40) });
            ui.box(.{
                .id = .of("thumb"),
                .floating = .{ .anchor = .center_left, .attach_point = .center_left, .offset = .{ 4, 0 } },
                .layout = .{ .sizing = Placed.fixed(24, 24) },
                .decoration = .{ .background = .black },
            });
            ui.close();
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    placed.draw(.of("thumb"), .x, 5, 35);
    placed.draw(.of("thumb"), .y, 10, 40);
    try placed.expectFound({}, .{});
    placed.draw(.of("thumb"), .x, 7, 37);
    placed.draw(.of("thumb"), .y, 9, 39);
    try placed.expectFound({}, .{ .floating_centering = 1 });
}

test "gaps of one row are misplaced when they differ, and neighbours without a gap when they do not meet" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom } });
            for ([_][3][]const u8{ .{ "a", "b", "c" }, .{ "d", "e", "f" } }, [_]f32{ 4, 0 }) |names, gap| {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(200) }, .child_gap = gap } });
                for (names) |name| Placed.box(ui, .dynamic(name), .{ .sizing = Placed.fixed(20, 20) });
                ui.close();
            }
            ui.close();
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    for ([_][]const u8{ "a", "b", "c" }, [_]f32{ 0, 30, 60 }) |name, start| placed.draw(.dynamic(name), .x, start, start + 25);
    for ([_][]const u8{ "d", "e", "f" }, [_]f32{ 0, 25, 50 }) |name, start| placed.draw(.dynamic(name), .x, start, start + 25);
    try placed.expectFound({}, .{});
    placed.draw(.of("c"), .x, 61, 86);
    try placed.expectFound({}, .{ .gap = 1 });
    placed.draw(.of("f"), .x, 49, 74);
    try placed.expectFound({}, .{ .gap = 2 });
}

test "siblings of one fixed size are misplaced when drawn at different sizes" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(200) }, .child_gap = 4 } });
            Placed.box(ui, .of("first"), .{ .sizing = Placed.fixed(20, 20) });
            Placed.box(ui, .of("wider"), .{ .sizing = Placed.fixed(24, 20) });
            Placed.box(ui, .of("last"), .{ .sizing = Placed.fixed(20, 20) });
            ui.close();
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    placed.draw(.of("last"), .x, 65, 90);
    try placed.expectFound({}, .{});
    placed.draw(.of("last"), .x, 65, 91);
    try placed.expectFound({}, .{ .size = 1 });
}

test "a column's children are misplaced when their shared edge is drawn apart, or apart from the box they fill" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("column"), .{ .direction = .top_to_bottom, .sizing = Placed.fixed(80, 80), .padding = .{ .right = 8 } });
            Placed.box(ui, .of("short"), .{ .sizing = Placed.fixed(20, 20) });
            Placed.box(ui, .of("long"), .{ .sizing = Placed.fixed(40, 20) });
            ui.close();
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    placed.draw(.of("short"), .x, 0, 25);
    placed.draw(.of("long"), .x, 0, 50);
    try placed.expectFound({}, .{});
    placed.draw(.of("long"), .x, 1, 51);
    try placed.expectFound({}, .{ .edge = 1 });
}

test "a lone text's ink is misplaced when moving it a whole pixel would center it better" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("button"), .{ .sizing = Placed.fixed(80, 40), .child_alignment = .{ .x = .center, .y = .center } });
            ui.text("Save", .{ .size = 16 });
            ui.close();
        }
    };
    const FakeInk = struct {
        left: f32,

        pub fn inkOf(ink: @This(), _: zui.Rect, _: anytype, _: [2]f32) ?zui_testing.Ink {
            return .{ .edges = .{ .{ ink.left, ink.left + 40 }, .{ 20, 30 } } };
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    try placed.expectFound(FakeInk{ .left = 30 }, .{});
    try placed.expectFound(FakeInk{ .left = 30.5 }, .{});
    try placed.expectFound(FakeInk{ .left = 31 }, .{ .ink = 1 });
}

test "a lone text's own padding, uneven to center its ink, is judged by the ink" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("button"), .{ .sizing = Placed.fixed(80, 40), .child_alignment = .{ .x = .center, .y = .center } });
            ui.paddedText("Save", .{ .size = 16 }, .{ .left = 1.6, .bottom = 2.4 });
            ui.close();
        }
    };
    const FakeInk = struct {
        left: f32,
        top: f32 = 20,

        pub fn inkOf(ink: @This(), _: zui.Rect, _: anytype, _: [2]f32) ?zui_testing.Ink {
            return .{ .edges = .{ .{ ink.left, ink.left + 40 }, .{ ink.top, ink.top + 10 } } };
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    try placed.expectFound(FakeInk{ .left = 30 }, .{});
    try placed.expectFound(FakeInk{ .left = 31 }, .{ .ink = 1 });
    try placed.expectFound(FakeInk{ .left = 31, .top = 22 }, .{ .ink = 2 });
}

test "a lone label larger than the box that centers it lies in the middle, and one beside another part is misplaced" {
    const centered: @FieldType(zui.Layout, "child_alignment") = .{ .x = .center, .y = .center };
    const Scene = struct {
        fn day(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("day"), .{ .sizing = Placed.fixed(60, 60), .child_alignment = centered });
        }

        fn drawnRing(ui: *Placed.Ui) void {
            day(ui);
            Placed.openBox(ui, .of("ring"), .{ .sizing = Placed.fixed(40, 16), .child_alignment = centered });
            ui.text("27", .{ .size = 20 });
            ui.close();
            ui.close();
        }

        fn undrawnRing(ui: *Placed.Ui) void {
            day(ui);
            ui.open(.{ .layout = .{ .sizing = Placed.fixed(40, 16), .child_alignment = centered } });
            ui.text("27", .{ .size = 20 });
            ui.close();
            ui.close();
        }

        fn paddedLabel(ui: *Placed.Ui) void {
            day(ui);
            Placed.openBox(ui, .of("ring"), .{ .sizing = Placed.fixed(40, 16), .child_alignment = centered });
            ui.open(.{ .layout = .{ .padding = .{ .top = 4, .bottom = 4 } } });
            ui.text("27", .{ .size = 20 });
            ui.close();
            ui.close();
            ui.close();
        }

        fn labelWithItsOwnPadding(ui: *Placed.Ui) void {
            day(ui);
            Placed.openBox(ui, .of("ring"), .{ .sizing = Placed.fixed(40, 16), .child_alignment = centered });
            ui.paddedText("27", .{ .size = 20 }, .{ .top = 4, .bottom = 2 });
            ui.close();
            ui.close();
        }

        fn labelBesideAMark(ui: *Placed.Ui) void {
            day(ui);
            Placed.openBox(ui, .of("ring"), .{ .sizing = Placed.fixed(40, 16), .child_alignment = centered });
            ui.text("27", .{ .size = 20 });
            ui.box(.{ .layout = .{ .sizing = Placed.fixed(4, 4) } });
            ui.close();
            ui.close();
        }

        fn roomyForItsPadding(ui: *Placed.Ui) void {
            day(ui);
            Placed.openBox(ui, .of("ring"), .{ .sizing = Placed.fixed(40, 24), .child_alignment = centered });
            ui.paddedText("27", .{ .size = 20 }, .{ .top = 0.8 });
            ui.close();
            ui.close();
        }

        fn roomy(ui: *Placed.Ui) void {
            day(ui);
            Placed.openBox(ui, .of("ring"), .{ .sizing = Placed.fixed(40, 24), .child_alignment = centered });
            ui.text("27", .{ .size = 20 });
            ui.close();
            ui.close();
        }

        fn narrowing(ui: *Placed.Ui) void {
            day(ui);
            Placed.openBox(ui, .of("ring"), .{ .sizing = Placed.fixed(30, 40), .child_alignment = centered });
            ui.text("A wide label", .{ .size = 20, .wrap = .ellipsis });
            ui.close();
            ui.close();
        }

        fn clipped(ui: *Placed.Ui) void {
            day(ui);
            ui.open(.{ .id = .of("ring"), .clip = .vertical, .layout = .{ .sizing = Placed.fixed(40, 16), .child_alignment = centered }, .decoration = .{ .background = .black } });
            ui.text("27", .{ .size = 20 });
            ui.close();
            ui.close();
        }

        fn scrolled(ui: *Placed.Ui) void {
            day(ui);
            ui.open(.{ .id = .of("ring"), .scroll = .{}, .layout = .{ .sizing = Placed.fixed(40, 16), .child_alignment = centered }, .decoration = .{ .background = .black } });
            ui.text("27", .{ .size = 20 });
            ui.close();
            ui.close();
        }
    };
    const cases = .{
        .{ Scene.drawnRing, zui_testing.MisplacementCounts{} },
        .{ Scene.undrawnRing, zui_testing.MisplacementCounts{} },
        .{ Scene.paddedLabel, zui_testing.MisplacementCounts{} },
        .{ Scene.labelWithItsOwnPadding, zui_testing.MisplacementCounts{} },
        .{ Scene.labelBesideAMark, zui_testing.MisplacementCounts{ .overflow = 1 } },
        .{ Scene.roomyForItsPadding, zui_testing.MisplacementCounts{} },
        .{ Scene.roomy, zui_testing.MisplacementCounts{} },
        .{ Scene.narrowing, zui_testing.MisplacementCounts{} },
        .{ Scene.clipped, zui_testing.MisplacementCounts{} },
        .{ Scene.scrolled, zui_testing.MisplacementCounts{} },
    };
    inline for (cases) |case| {
        var placed: Placed = undefined;
        try placed.init(case[0]);
        defer placed.deinit();
        try placed.expectFound(LineBoxInk{}, case[1]);
    }
}

test "an overflowing label drawn off the middle of its box is misplaced past the odd pixel" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("ring"), .{ .sizing = Placed.fixed(40, 16), .child_alignment = .{ .x = .center, .y = .center } });
            ui.text("27", .{ .size = 20 });
            ui.close();
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    try placed.expectFound(LineBoxInk{}, .{});
    for (@constCast(placed.frame).render_commands[0..placed.frame.command_count]) |*command| {
        if (command.payload == .text) command.bounds.y += 2 / placed.scale[1];
    }
    try placed.expectFound(LineBoxInk{}, .{ .ink = 1, .centering = 1 });
}

const LateUi = zui.Context(.{ .limits = .{ .max_elements = 32 } });

const LateScreen = struct {
    const card: zui.Id = .of("late.card");
    const badge: zui.Id = card.child("badge");
    const list: zui.Id = .of("late.list");

    ui: LateUi,
    card_x: f32 = 10,
    badge_width: f32 = 20,
    shows_badge: bool = true,
    row_width: f32 = 40,

    fn frame(screen: *LateScreen) *const LateUi.Frame {
        const ui = &screen.ui;
        ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 200, 100 } } });
        ui.open(.{ .id = card, .floating = .{ .offset = .{ screen.card_x, 10 } }, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(40) } } });
        ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(8), .height = .fixed(8) } } });
        if (screen.shows_badge) ui.box(.{ .id = badge, .layout = .{ .sizing = .{ .width = .fixed(screen.badge_width), .height = .fixed(8) } } });
        ui.close();
        ui.open(.{ .id = list, .scroll = .{}, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(50), .height = .fixed(20) } } });
        ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(50), .height = .fixed(20) } } });
        ui.box(.{ .id = list.child("below"), .layout = .{ .sizing = .{ .width = .fixed(screen.row_width), .height = .fixed(20) } } });
        ui.close();
        return ui.endFrame();
    }
};

const LateChange = struct {
    card_x: f32 = 10,
    badge_width: f32 = 20,
    shows_badge: bool = true,
    row_width: f32 = 40,
    expected: ?struct { kind: zui_testing.LateMoveKind, part: zui.Id } = null,
};

test "a late move is a part that appears, vanishes, moves or changes size in sight, measured from what holds it" {
    for ([_]LateChange{
        .{},
        .{ .row_width = 30 },
        .{ .card_x = 60, .expected = .{ .kind = .moved, .part = LateScreen.card } },
        .{ .badge_width = 30, .expected = .{ .kind = .resized, .part = LateScreen.badge } },
        .{ .shows_badge = false, .expected = .{ .kind = .vanished, .part = LateScreen.badge } },
    }) |change| {
        var screen: LateScreen = .{ .ui = try .init(testing.allocator, testing.io) };
        defer screen.ui.deinit(testing.allocator);
        const first = screen.frame();
        defer screen.ui.release(first);
        screen.card_x = change.card_x;
        screen.badge_width = change.badge_width;
        screen.shows_badge = change.shows_badge;
        screen.row_width = change.row_width;
        const later = screen.frame();
        defer screen.ui.release(later);
        const found = try zui_testing.findLateMoves(testing.allocator, first, later);
        defer testing.allocator.free(found);
        const expected = change.expected orelse {
            try testing.expectEqual(0, found.len);
            continue;
        };
        try testing.expectEqual(1, found.len);
        try testing.expectEqual(expected.kind, found[0].kind);
        try testing.expectEqual(expected.part.hash, found[0].id);

        if (expected.kind != .vanished) continue;
        const backwards = try zui_testing.findLateMoves(testing.allocator, later, first);
        defer testing.allocator.free(backwards);
        try testing.expectEqual(1, backwards.len);
        try testing.expectEqual(.appeared, backwards[0].kind);
    }
}

fn badgeOf(holder: zui.Id) zui.Id {
    return holder.child("badge");
}

test "an exception covers a part alone, all inside it, or a child so named of any element" {
    var screen: LateScreen = .{ .ui = try .init(testing.allocator, testing.io) };
    defer screen.ui.deinit(testing.allocator);
    const frame = screen.frame();
    defer screen.ui.release(frame);
    const card = frame.lookup(LateScreen.card.hash).?;
    const badge = frame.lookup(LateScreen.badge.hash).?;
    const list = frame.lookup(LateScreen.list.hash).?;
    const Covered = struct { part: zui_testing.LateMoveException.Part, card: bool, badge: bool };
    for ([_]Covered{
        .{ .part = .{ .only = LateScreen.card }, .card = true, .badge = false },
        .{ .part = .{ .inside = LateScreen.card }, .card = true, .badge = true },
        .{ .part = .{ .child_of_any = badgeOf }, .card = false, .badge = true },
    }) |covered| {
        const exception: zui_testing.LateMoveException = .{ .part = covered.part, .because = "" };
        try testing.expectEqual(covered.card, exception.covers(frame, card));
        try testing.expectEqual(covered.badge, exception.covers(frame, badge));
        try testing.expect(!exception.covers(frame, list));
    }
}

const LineBoxInk = struct {
    pub fn inkOf(_: LineBoxInk, bounds: zui.Rect, _: anytype, pixels_per_unit: [2]f32) ?zui_testing.Ink {
        const bottom = (bounds.y + bounds.height) * pixels_per_unit[1];
        return .{
            .edges = .{ .{ bounds.x * pixels_per_unit[0], (bounds.x + bounds.width) * pixels_per_unit[0] }, .{ bounds.y * pixels_per_unit[1], bottom } },
            .baseline = bottom,
        };
    }
};

test "neighboring labels are misplaced on different baselines, and one in a box of its own is not judged" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            ui.open(.{ .layout = .{ .child_gap = 8 } });
            ui.text("Wind", .{ .size = 16 });
            ui.open(.{ .layout = .{ .padding = .{ .top = 4 } } });
            ui.text("knots", .{ .size = 12 });
            ui.close();
            Placed.openBox(ui, .of("badge"), .{ .sizing = Placed.fixed(30, 24) });
            ui.text("7", .{ .size = 8 });
            ui.close();
            ui.close();
        }

        fn declareApart(ui: *Placed.Ui) void {
            ui.open(.{ .layout = .{ .child_gap = 8 } });
            ui.text("Wind", .{ .size = 16 });
            ui.text("knots", .{ .size = 12 });
            ui.close();
        }
    };
    inline for (.{ Scene.declare, Scene.declareApart }, .{ 0, 1 }) |declare, count| {
        var placed: Placed = undefined;
        try placed.init(declare);
        defer placed.deinit();
        try placed.expectFound(LineBoxInk{}, .{ .baseline = count });
    }
}

test "labels of one column are misplaced when they start apart by less than an indent" {
    const Scene = struct {
        fn declare(comptime indent: f32) fn (*Placed.Ui) void {
            return struct {
                fn column(ui: *Placed.Ui) void {
                    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = 4 } });
                    ui.text("Name", .{ .size = 16 });
                    ui.open(.{ .layout = .{ .padding = .{ .left = indent } } });
                    ui.text("Berth", .{ .size = 16 });
                    ui.close();
                    ui.close();
                }
            }.column;
        }
    };
    inline for (.{ 0, 2, 16 }, .{ 0, 1, 0 }) |indent, count| {
        var placed: Placed = undefined;
        try placed.init(Scene.declare(indent));
        defer placed.deinit();
        try placed.expectFound(LineBoxInk{}, .{ .label_edge = count });
    }
}

test "a control is misplaced off the middle of its neighbor, and not once it wraps to a line of its own" {
    const Scene = struct {
        fn declare(comptime width: f32, comptime alignment: zui.Alignment) fn (*Placed.Ui) void {
            return struct {
                fn row(ui: *Placed.Ui) void {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(width) }, .child_gap = 8, .child_alignment = .{ .y = alignment } } });
                    ui.wrapChildren();
                    for ([_][]const u8{ "date", "time" }, [_]f32{ 32, 96 }) |name, height| {
                        ui.box(.{ .id = .dynamic(name), .focusable = true, .layout = .{ .sizing = Placed.fixed(80, height) } });
                    }
                    ui.close();
                }
            }.row;
        }
    };
    inline for (.{ 200, 200, 100 }, .{ .center, .start, .start }, .{ 0, 1, 0 }) |width, alignment, count| {
        var placed: Placed = undefined;
        try placed.init(Scene.declare(width, alignment));
        defer placed.deinit();
        try placed.expectFound({}, .{ .row_middle = count });
    }
}

test "a misplacement names its element by the text inside it, and by its semantic label before that" {
    const Scene = struct {
        fn declare(ui: *Placed.Ui) void {
            Placed.openBox(ui, .of("outer"), .{ .sizing = Placed.fixed(40, 40), .padding = .all(8) });
            Placed.openBox(ui, .of("inner"), .{ .sizing = .{ .width = .grow, .height = .grow } });
            ui.text("Hi", .{ .size = 8 });
            ui.close();
            ui.close();
        }
    };
    var placed: Placed = undefined;
    try placed.init(Scene.declare);
    defer placed.deinit();
    placed.draw(.of("inner"), .x, 11, 40);
    const inner: zui.Id = .of("inner");
    const node: zui.SemanticNode = .{ .id = inner.hash, .parent = .none, .role = .button, .label = "Greeting", .value = .none, .bounds = .{}, .state = .{}, .actions = .{} };
    for ([_][]const zui.SemanticNode{ &.{}, &.{node} }, [_][]const u8{ "Hi", "Greeting" }) |nodes, label| {
        const found = try zui_testing.findMisplacements(testing.allocator, placed.frame, placed.unrounded, nodes, {});
        defer testing.allocator.free(found);
        const inset = for (found) |misplacement| {
            if (misplacement.kind == .inset) break misplacement;
        } else return error.NotFound;
        try testing.expectEqual(inner.hash, inset.id);
        try testing.expectEqual(zui.Id.of("outer").hash, inset.against_id);
        try testing.expectEqual(zui.Axis.x, inset.axis);
        try testing.expectEqualStrings(label, inset.label);
        try testing.expectApproxEqAbs(11, inset.drawn[0], 1e-3);
        try testing.expectApproxEqAbs(10, inset.drawn[1], 1e-3);
    }
}
