const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_glyphs = @import("zui_glyphs");
const zui_truetype = @import("zui_truetype");
const tour = @import("zui_tour");
const tests = @import("tests.zig");
const ScreensOf = @import("manifests_tests.zig").ScreensOf;

const testing = std.testing;
const window = tests.default_window;

/// An offscreen window on a clock that advances a frame per poll, with a
/// clipboard that keeps what is copied and file dialogs that answer with
/// the path a test chose, or cancel without one. A click a test asks for
/// arrives with the next poll.
const ServicesHost = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    polls: u64 = 0,
    closed: bool = false,
    click_at: ?[2]f32 = null,
    copied_bytes: [2048]u8 = undefined,
    copied_len: usize = 0,
    chosen_path: []const u8 = "",
    dialogs_shown: u32 = 0,
    last_dialog: ?zui.FileDialog.Kind = null,

    pub const zuiClipboard = struct {
        pub fn write(host: *ServicesHost, text: []const u8) zui.ServiceError!void {
            if (text.len > host.copied_bytes.len) return error.TooLarge;
            @memcpy(host.copied_bytes[0..text.len], text);
            host.copied_len = text.len;
        }

        pub fn read(host: *ServicesHost, request: zui.ServiceRequest, sink: zui.ServiceSink) zui.ServiceError!void {
            _ = sink.publish(&.{ .request = request, .outcome = .{ .clipboard_text = host.copied() } });
        }
    };

    pub const zuiFileDialogs = struct {
        pub fn show(host: *ServicesHost, shown_in: zui.WindowId, request: zui.ServiceRequest, dialog: zui.FileDialog, sink: zui.ServiceSink) zui.ServiceError!void {
            host.dialogs_shown += 1;
            host.last_dialog = dialog.kind;
            var path_list: [512]u8 = undefined;
            if (host.chosen_path.len + 1 > path_list.len) return error.TooLarge;
            @memcpy(path_list[0..host.chosen_path.len], host.chosen_path);
            path_list[host.chosen_path.len] = 0;
            const outcome: zui.ServiceAnswer.Outcome = if (host.chosen_path.len == 0) .canceled else .{ .files_chosen = path_list[0 .. host.chosen_path.len + 1] };
            _ = sink.publish(&.{ .request = request, .window = shown_in, .outcome = outcome });
        }
    };

    pub fn init(self: *ServicesHost, _: std.Io, _: zui.WindowOptions) !void {
        self.* = .{};
    }

    pub fn deinit(_: *ServicesHost) void {}

    pub fn close(self: *ServicesHost) void {
        self.closed = true;
    }

    pub fn copied(self: *const ServicesHost) []const u8 {
        return self.copied_bytes[0..self.copied_len];
    }

    pub fn zuiPoll(self: *ServicesHost, _: zui.WindowId, record: *zui.RecordBuilder) bool {
        if (self.closed) return false;
        self.polls += 1;
        const now: zui.Instant = .fromNanoseconds(self.polls * std.time.ns_per_s / 60);
        record.begin(.{ .now = now, .viewport = window, .scale = @splat(1) });
        if (self.click_at) |position| {
            self.click_at = null;
            const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = position, .at = now };
            record.append(.{ .pointer_move = .{ .pointer = pointer } });
            record.append(.{ .pointer_down = .{ .pointer = pointer } });
            record.append(.{ .pointer_up = .{ .pointer = pointer } });
        }
        return true;
    }

    pub fn zuiWaker(self: *ServicesHost) zui.Waker {
        return .{ .context = self, .wakeFn = ignoreWake };
    }

    pub fn zuiWait(_: *ServicesHost, _: zui.NextFrame) void {}

    pub fn zuiSurface(_: *ServicesHost, _: zui.WindowId) zui.Surface {
        return .offscreen(.{ .pixel_size = .{ 1440, 900 } });
    }

    pub fn zuiApply(_: *ServicesHost, _: zui.WindowId, _: zui.HostRequests) void {}

    fn ignoreWake(_: *anyopaque) void {}
};

/// Draws nothing, and notes whether a frame it was handed showed `sought`.
const SeekingRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
    pub const zui_commands: zui.CommandSet = .initEmpty();
    pub const zui_corner_shapes: zui.CornerShapeSet = .initOne(.round);
    pub const glyph_placement: zui_glyphs.Placement = .pixel_grid;

    clear_color: zui.Color = .black,
    sought: []const u8 = "",
    seen: bool = false,

    pub fn zuiSubmit(self: *SeekingRenderer, _: zui.Surface, frame: anytype) !void {
        if (self.sought.len == 0) return;
        for (frame.commands()) |command| {
            if (command.payload == .text and std.mem.indexOf(u8, command.payload.text.content, self.sought) != null) self.seen = true;
        }
    }
};

const App = tour.App(.{ .Host = ServicesHost, .Renderer = SeekingRenderer, .Text = zui_truetype.Text, .renderer_name = "a renderer that seeks text" });
const Screens = ScreensOf(App.kit);
const dashboard_parts = @FieldType(Screens, "dashboard").parts;
const vessels_parts = @FieldType(Screens, "vessels").parts;
const manifests_parts = @FieldType(Screens, "manifests").parts;

/// The tour as `zui_app` runs it on `ServicesHost`, its port stepped by
/// its frames.
const Fixture = struct {
    session: *zui_app.Session(App),

    fn start() !Fixture {
        const session = try testing.allocator.create(zui_app.Session(App));
        errdefer testing.allocator.destroy(session);
        try session.start(.{ .gpa = testing.allocator, .io = testing.io }, .{ .notify = ignoreNotice });
        session.app.tour.port_feed.stepOnFrames();
        const fixture: Fixture = .{ .session = session };
        try fixture.frames(4);
        return fixture;
    }

    fn stop(fixture: Fixture) void {
        fixture.session.stop();
        testing.allocator.destroy(fixture.session);
    }

    fn frames(fixture: Fixture, count: usize) !void {
        for (0..count) |_| try testing.expect(try fixture.session.frame());
    }

    fn click(fixture: Fixture, element_id: zui.Id) !void {
        const rect = fixture.session.ui.rectOf(element_id) orelse return error.NotPlaced;
        fixture.session.host.click_at = .{ rect.x + rect.width / 2, rect.y + rect.height / 2 };
        try fixture.frames(3);
    }

    fn show(fixture: Fixture, screen: tour.Screen) !void {
        fixture.session.app.tour.show(screen);
        try fixture.frames(4);
    }

    fn host(fixture: Fixture) *ServicesHost {
        return &fixture.session.host;
    }
};

fn ignoreNotice(_: zui_app.Notice) void {}

fn toastSays(queue: anytype, text: []const u8) bool {
    for (queue.entries[0..queue.len]) |*entry| {
        if (std.mem.indexOf(u8, entry.message(), text) != null) return true;
    }
    return false;
}

test "on a host with a clipboard, Copy IMO copies the vessel's IMO number and says so" {
    const fixture: Fixture = try .start();
    defer fixture.stop();
    const tour_state = &fixture.session.app.tour;
    try testing.expect(tour_state.host_services.offers.clipboard);
    const vessel = tour_state.port_snapshot.vesselList()[0];
    tour_state.screens.vessels.openLive(vessel.serial);
    try fixture.show(.vessels);
    try fixture.click(vessels_parts.copy_imo_id);

    const copied = fixture.host().copied();
    try testing.expect(vessels_parts.isImoNumber(try std.fmt.parseInt(u32, copied, 10)));
    var message_bytes: [32]u8 = undefined;
    try testing.expect(toastSays(&tour_state.screens.vessels.toasts, try std.fmt.bufPrint(&message_bytes, "Copied IMO {s}.", .{copied})));
}

test "on a host with file dialogs, the shift report is exported to the file its save dialog chose" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    var path_bytes: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_bytes, ".zig-cache/tmp/{s}/shift-report.txt", .{directory.sub_path});

    const fixture: Fixture = try .start();
    defer fixture.stop();
    fixture.host().chosen_path = path;
    const dashboard = &fixture.session.app.tour.screens.dashboard;
    try fixture.show(.dashboard);
    try fixture.click(dashboard_parts.export_id);
    try fixture.frames(150);

    try testing.expectEqual(@as(u32, 1), fixture.host().dialogs_shown);
    try testing.expectEqual(zui.FileDialog.Kind.save_file, fixture.host().last_dialog.?);
    var saved_bytes: [2048]u8 = undefined;
    const saved = try directory.dir.readFile(testing.io, "shift-report.txt", &saved_bytes);
    try testing.expect(std.mem.startsWith(u8, saved, "Berthline shift report, "));
    try testing.expectEqualStrings(dashboard.report(), saved);
    try testing.expect(toastSays(&dashboard.toasts, "Saved the shift report"));
    try testing.expect(toastSays(&dashboard.toasts, "as shift-report.txt."));

    try fixture.click(dashboard_parts.copy_id);
    try testing.expect(std.mem.startsWith(u8, fixture.host().copied(), "Saltmere at "));
    try testing.expect(toastSays(&dashboard.toasts, "Copied the summary: "));
}

test "a save dialog closed without a choice keeps the report for Copy, which copies it whole" {
    const fixture: Fixture = try .start();
    defer fixture.stop();
    const dashboard = &fixture.session.app.tour.screens.dashboard;
    try fixture.show(.dashboard);
    try fixture.click(dashboard_parts.export_id);
    try fixture.frames(150);
    try testing.expectEqual(@as(u32, 1), fixture.host().dialogs_shown);
    try testing.expect(toastSays(&dashboard.toasts, "It is kept for Copy."));
    try testing.expect(fixture.host().copied().len == 0);

    const kept = for (dashboard.toasts.entries[0..dashboard.toasts.len]) |entry| {
        if (entry.action().len != 0) break entry;
    } else return error.NoToastToCopyFrom;
    try fixture.click(dashboard_parts.toasts_id.indexedChild("toast", kept.key).child("action"));
    try testing.expectEqualStrings(dashboard.report(), fixture.host().copied());
    try testing.expect(toastSays(&dashboard.toasts, "Copied the shift report, "));
}

test "on a host with file dialogs, Import reads the chosen .csv in its task, and its lines take the place of the vessel's first" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    var id_bytes: [3][16]u8 = undefined;
    var ids: [3][]const u8 = undefined;
    const containers = [_]struct { owner: []const u8, number: u32, size: []const u8, weight: []const u8, contents: []const u8 }{
        .{ .owner = "TGHU", .number = 123456, .size = "40HC", .weight = "24.5", .contents = "Bananas" },
        .{ .owner = "MSKU", .number = 7, .size = "20GP", .weight = "11", .contents = "Coffee, roasted" },
        .{ .owner = "CMAU", .number = 990001, .size = "45hc", .weight = "30.2", .contents = "Spare parts" },
    };
    var csv_bytes: [512]u8 = undefined;
    var csv: std.Io.Writer = .fixed(&csv_bytes);
    try csv.writeAll("\xEF\xBB\xBFID,Size,Gross weight (t),Contents\r\n");
    for (containers, &id_bytes, &ids, 0..) |container, *bytes, *id, index| {
        const check_digit = manifests_parts.checkDigitOf(container.owner, container.number);
        id.* = try std.fmt.bufPrint(bytes, "{s} {d:0>6} {d}", .{ container.owner, container.number, check_digit });
        try csv.print("{s},{s},{s},{s}\r\n", .{ id.*, container.size, container.weight, container.contents });
        if (index == 1) try csv.print("{s} {d:0>6} {d},40HC,10,A wrong check digit\r\n", .{ container.owner, container.number, (check_digit + 1) % 10 });
    }
    try directory.dir.writeFile(testing.io, .{ .sub_path = "pre-arrival.csv", .data = csv.buffered() });
    var path_bytes: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_bytes, ".zig-cache/tmp/{s}/pre-arrival.csv", .{directory.sub_path});

    const fixture: Fixture = try .start();
    defer fixture.stop();
    fixture.host().chosen_path = path;
    const manifests = &fixture.session.app.tour.screens.manifests;
    try fixture.show(.manifests);
    try fixture.click(manifests_parts.import_id);
    try fixture.click(manifests_parts.drop_id.child("browse"));
    try testing.expectEqual(zui.FileDialog.Kind.open_file, fixture.host().last_dialog.?);
    try fixture.frames(60);

    try testing.expect(!manifests.import_open);
    try testing.expectEqual(@as(u32, 3), manifests.imported_lines.count);
    const serial = manifests.imported_lines.serial;
    try testing.expect(serial != 0);
    try testing.expectEqual(serial, manifests.chosenScope(fixture.session.app.tour.port_snapshot).?.serial);
    try testing.expect(toastSays(&manifests.toasts, "Read pre-arrival.csv: 3 containers for "));
    try testing.expect(toastSays(&manifests.toasts, ", 1 line refused."));

    const imported = manifests.imported_lines.of(serial);
    try testing.expectEqual(manifests_parts.Size.forty_five_hc, imported[2].size);
    try testing.expectEqual(@as(u32, 110), imported[1].gross_decitonnes);
    try testing.expectEqualStrings("Coffee, roasted", imported[1].contents());

    fixture.session.renderer.sought = ids[0];
    fixture.session.app.tour.live = true;
    try fixture.frames(2);
    try testing.expect(fixture.session.renderer.seen);
}

test "without the host's services, Copy IMO, Copy summary and Import's browse keep their toasts and ask nothing" {
    const kit = tests.KitFor(tests.renderers[0]);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const parts = @FieldType(ScreensOf(kit), "dashboard").parts;
    harness.ui.release(harness.settledFrame(.dashboard, window));
    try harness.click(parts.copy_id);
    try testing.expect(toastSays(&harness.tour.screens.dashboard.toasts, "This host gives Berthline no clipboard."));

    const manifests = @FieldType(ScreensOf(kit), "manifests").parts;
    harness.ui.release(harness.settledFrame(.manifests, window));
    try harness.click(manifests.import_id);
    try harness.click(manifests.drop_id.child("browse"));
    try testing.expect(toastSays(&harness.tour.screens.manifests.toasts, "This host offers Berthline no file dialog"));
    try testing.expect(harness.tour.host_services.pending_dialog == null);
    try testing.expect(harness.tour.host_services.pending_copy == null);
}

test "a manifest's line names a container by its ID, size, weight and contents, or is refused" {
    const Line = manifests_parts.ImportedLine;
    const check_digit = manifests_parts.checkDigitOf("MSKU", 418820);
    var text_bytes: [96]u8 = undefined;
    const line = Line.parse(try std.fmt.bufPrint(&text_bytes, " MSKU 418820 {d} , 40HC , 24.5 , Machinery\r", .{check_digit})).?;
    var id_bytes: [16]u8 = undefined;
    var expected_bytes: [16]u8 = undefined;
    try testing.expectEqualStrings(try std.fmt.bufPrint(&expected_bytes, "MSKU 418820 {d}", .{check_digit}), try std.fmt.bufPrint(&id_bytes, "{f}", .{line}));
    try testing.expectEqual(manifests_parts.Size.forty_hc, line.size);
    try testing.expectEqual(@as(u32, 245), line.gross_decitonnes);
    try testing.expectEqualStrings("Machinery", line.contents());
    try testing.expect(Line.parse(try std.fmt.bufPrint(&text_bytes, "MSKU418820{d},40HC,24.5,Machinery", .{check_digit})) != null);
    try testing.expect(Line.parse(try std.fmt.bufPrint(&text_bytes, "MSKU 418820 {d},40HC,24.5,Machinery", .{(check_digit + 1) % 10})) == null);
    try testing.expect(Line.parse(try std.fmt.bufPrint(&text_bytes, "MSKU 418820 {d},40XX,24.5,Machinery", .{check_digit})) == null);
    try testing.expect(Line.parse(try std.fmt.bufPrint(&text_bytes, "MSKU 418820 {d},40HC,24.55,Machinery", .{check_digit})) == null);
    try testing.expect(Line.parse(try std.fmt.bufPrint(&text_bytes, "MSKU 418820 {d},40HC,24.5,", .{check_digit})) == null);
    try testing.expect(Line.parse("ID,Size,Weight,Contents") == null);
    const long = Line.parse(try std.fmt.bufPrint(&text_bytes, "MSKU 418820 {d},40HC,24.5,Frozen fish and prawns, Atlantic", .{check_digit})).?;
    try testing.expectEqual(@as(usize, 24), long.contents().len);
}
