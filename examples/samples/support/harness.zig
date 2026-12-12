const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_testing = @import("zui_testing");
const views = @import("views.zig");

/// A sample's app without a window, for its tests and `zig build look`.
/// The app declares `Ui`, `Text`, `declare(ui)` and `appearance`, and
/// `afterFrame(io)` for what it does between frames. It points into itself,
/// so it stays where it was started.
///
/// ```zig
/// var harness: Harness(App) = .{ .gpa = testing.allocator, .io = testing.io };
/// try harness.app.init(&harness.text, testing.io);
/// try harness.open();
/// defer harness.close();
/// ```
pub fn Harness(comptime App: type) type {
    return struct {
        const Self = @This();
        const Ui = App.Ui;
        const Driver = zui_testing.Driver(Ui);
        const most_frames_to_settle = 240;

        gpa: std.mem.Allocator,
        io: std.Io,
        text: App.Text = .{},
        app: App = undefined,
        ui: Ui = undefined,
        driver: Driver = undefined,
        last_frame: *const Ui.Frame = undefined,

        /// Opens the window's context once `app` is initialized, and draws the first frames.
        pub fn open(harness: *Self) !void {
            harness.ui = try .init(harness.gpa, harness.io, &harness.text);
            harness.driver = .{ .ui = &harness.ui };
            if (Ui.has_sources) harness.driver.sources = &harness.app.sources;
            try harness.look(views.all[0]);
        }

        pub fn close(harness: *Self) void {
            harness.ui.deinit(harness.gpa);
        }

        /// Puts the window in `view` and draws until the app asks for no more frames.
        pub fn look(harness: *Self, view: views.View) !void {
            harness.driver.viewport = .{ @floatFromInt(view.size[0]), @floatFromInt(view.size[1]) };
            try harness.frame(&view.events());
            try harness.settle();
        }

        pub fn frame(harness: *Self, events: []const zui.Event) !void {
            harness.last_frame = try harness.driver.frame(harness, declare, events);
            harness.afterFrame();
        }

        /// Draws frames until the app asks for no more; one that never stops
        /// asking would drain a battery.
        pub fn settle(harness: *Self) !void {
            for (0..most_frames_to_settle) |_| {
                try harness.frame(&.{});
                if (harness.nextFrame() == .on_event) return;
            }
            return error.NeverIdle;
        }

        pub fn click(harness: *Self, id: zui.Id) !void {
            harness.last_frame = try harness.driver.click(harness, declare, id);
            harness.afterFrame();
        }

        pub fn focus(harness: *Self, id: zui.Id) !void {
            harness.last_frame = try harness.driver.focus(harness, declare, id);
            harness.afterFrame();
        }

        pub fn tabTo(harness: *Self, id: zui.Id) !void {
            harness.last_frame = try harness.driver.tabTo(harness, declare, id);
            harness.afterFrame();
        }

        pub fn pressKeys(harness: *Self, keys: []const zui.Key) !void {
            harness.last_frame = try harness.driver.pressKeys(harness, declare, keys);
            harness.afterFrame();
        }

        pub fn typeText(harness: *Self, text: []const u8) !void {
            harness.last_frame = try harness.driver.typeText(harness, declare, text);
            harness.afterFrame();
        }

        /// One frame in which each source named receives what background
        /// work would have sent it.
        pub fn deliver(harness: *Self, deliveries: Driver.OptionalDeliveries) !void {
            harness.last_frame = try harness.driver.frameDelivering(harness, declare, deliveries);
            harness.afterFrame();
        }

        pub fn shows(harness: *const Self, content: []const u8) bool {
            for (harness.last_frame.commands()) |command| {
                if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return true;
            }
            return false;
        }

        /// Whether the last frame drew a text that starts with `prefix`.
        pub fn showsStartingWith(harness: *const Self, prefix: []const u8) bool {
            for (harness.last_frame.commands()) |command| {
                if (command.payload == .text and std.mem.startsWith(u8, command.payload.text.content, prefix)) return true;
            }
            return false;
        }

        pub fn audit(harness: *const Self, room: []zui_design.Finding) zui_design.Findings {
            const appearance = &harness.app.appearance;
            return zui_design.audit(harness.last_frame, .fromTokensAt(&appearance.tokens, appearance.preferences.?.contrast), room);
        }

        /// Fails unless the last frame is legible, fits, can be hit and has no diagnostics.
        pub fn expectGood(harness: *const Self) !void {
            try std.testing.expectEqual(null, harness.last_frame.sweep());
            try std.testing.expectEqual(0, harness.last_frame.diagnostics.missing_icons);
            var room: [16]zui_design.Finding = undefined;
            const findings = harness.audit(&room);
            for (findings.slice()) |finding| {
                const rect = if (finding.element) |element| harness.last_frame.inspect(@intCast(element)).rect else null;
                std.debug.print("{t} at {any}: {any}\n", .{ finding.check(), rect, finding.measured });
            }
            try std.testing.expect(findings.isEmpty());
        }

        /// Fails unless the app is good in every view, and then goes idle in it.
        pub fn expectGoodInEveryView(harness: *Self) !void {
            for (views.all) |view| {
                errdefer std.debug.print("in the {s} view\n", .{view.name});
                try harness.look(view);
                try harness.expectGood();
            }
        }

        fn afterFrame(harness: *Self) void {
            if (@hasDecl(App, "afterFrame")) harness.app.afterFrame(harness.io);
        }

        fn nextFrame(harness: *const Self) zui.NextFrame {
            return if (Ui.has_sources) harness.ui.nextFrame(&harness.app.sources) else harness.ui.nextFrame();
        }

        fn declare(harness: *Self, ui: *Ui) void {
            harness.app.declare(ui);
        }
    };
}
