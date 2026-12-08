const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_design = @import("zui_design");
const support = @import("support");
const App = @import("app.zig").App;

const testing = std.testing;
const Ui = App.Ui;
const Driver = zui_testing.Driver(Ui);
pub const inspector_window: zui.WindowId = @enumFromInt(1);

/// Two windows of one app, each with a context of its own, drawn the way
/// the app's loop draws them: a window declares when it has input or a
/// delivery, and the app publishes between frames.
pub const Rig = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    text: App.Text = .{},
    app: App = undefined,
    uis: [App.max_windows]Ui = undefined,
    drivers: [App.max_windows]Driver = undefined,
    last: [App.max_windows]*const Ui.Frame = undefined,
    opened: usize = 0,
    wakes: u32 = 0,

    const Bound = struct {
        app: *App,
        window: zui.WindowId,

        fn declare(bound: Bound, ui: *Ui) void {
            bound.app.declare(ui, bound.window);
        }
    };

    pub fn start(rig: *Rig, gpa: std.mem.Allocator, io: std.Io) !void {
        rig.* = .{ .gpa = gpa, .io = io };
        try rig.app.init(&rig.text);
        try rig.openWindow(.main);
        try rig.openWindow(inspector_window);
        try rig.settle();
    }

    fn openWindow(rig: *Rig, window: zui.WindowId) !void {
        rig.app.windowOpened(window);
        const index = rig.opened;
        rig.opened += 1;
        rig.uis[index] = try .init(rig.gpa, rig.io, &rig.text);
        rig.drivers[index] = .{ .ui = &rig.uis[index], .sources = rig.app.sourcesOf(window), .viewport = .{ 360, 480 } };
    }

    pub fn stop(rig: *Rig) void {
        for (rig.uis[0..rig.opened]) |*ui| ui.deinit(rig.gpa);
    }

    fn indexOf(window: zui.WindowId) usize {
        return @intFromEnum(window);
    }

    fn waker(rig: *Rig) zui.Waker {
        return .{ .context = rig, .wakeFn = wake };
    }

    fn wake(context: *anyopaque) void {
        const rig: *Rig = @ptrCast(@alignCast(context));
        rig.wakes += 1;
    }

    fn frame(rig: *Rig, window: zui.WindowId, events: []const zui.Event) !*const Ui.Frame {
        const bound: Bound = .{ .app = &rig.app, .window = window };
        const drawn = try rig.drivers[indexOf(window)].frame(bound, Bound.declare, events);
        rig.last[indexOf(window)] = drawn;
        rig.app.publishChanges(rig.waker());
        return drawn;
    }

    fn click(rig: *Rig, window: zui.WindowId, id: zui.Id) !void {
        const bound: Bound = .{ .app = &rig.app, .window = window };
        rig.last[indexOf(window)] = try rig.drivers[indexOf(window)].click(bound, Bound.declare, id);
        rig.app.publishChanges(rig.waker());
    }

    fn tabTo(rig: *Rig, window: zui.WindowId, id: zui.Id) !void {
        const bound: Bound = .{ .app = &rig.app, .window = window };
        rig.last[indexOf(window)] = try rig.drivers[indexOf(window)].tabTo(bound, Bound.declare, id);
    }

    fn pressKeys(rig: *Rig, window: zui.WindowId, keys: []const zui.Key) !void {
        const bound: Bound = .{ .app = &rig.app, .window = window };
        rig.last[indexOf(window)] = try rig.drivers[indexOf(window)].pressKeys(bound, Bound.declare, keys);
        rig.app.publishChanges(rig.waker());
    }

    /// Draws every window that has something to draw, until none has.
    fn settle(rig: *Rig) !void {
        for (0..240) |_| {
            var drew = false;
            for (rig.app.slots[0..rig.opened], 0..) |slot, index| {
                const window = slot.window orelse continue;
                if (rig.drawnOnce(index) and rig.uis[index].nextFrame(&slot.sources) == .on_event) continue;
                _ = try rig.frame(window, &.{});
                drew = true;
            }
            if (!drew) return;
        }
        return error.NeverIdle;
    }

    fn drawnOnce(rig: *Rig, index: usize) bool {
        return rig.app.slots[index].frames > 0;
    }

    fn shows(rig: *Rig, window: zui.WindowId, content: []const u8) bool {
        const frame_drawn = rig.last[indexOf(window)];
        for (frame_drawn.commands()) |command| {
            if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return true;
        }
        return false;
    }

    fn expectGood(rig: *Rig, window: zui.WindowId) !void {
        const frame_drawn = rig.last[indexOf(window)];
        try testing.expectEqual(null, frame_drawn.sweep());
        const slot = rig.app.slots[indexOf(window)];
        var room: [16]zui_design.Finding = undefined;
        const findings = zui_design.audit(frame_drawn, .fromTokensAt(&slot.appearance.tokens, slot.appearance.preferences.?.contrast), &room);
        for (findings.slice()) |finding| std.debug.print("{t}: {any}\n", .{ finding.check(), finding.measured });
        try testing.expect(findings.isEmpty());
    }
};

test "both windows are legible, fit and go idle" {
    var rig: Rig = undefined;
    try rig.start(testing.allocator, testing.io);
    defer rig.stop();
    try rig.expectGood(.main);
    try rig.expectGood(inspector_window);
}

test "a slider moved in the main window reaches the inspector" {
    var rig: Rig = undefined;
    try rig.start(testing.allocator, testing.io);
    defer rig.stop();
    try testing.expect(rig.shows(inspector_window, "#2F6FB3"));

    const inspector_frames = rig.app.framesDrawn(inspector_window);
    try rig.tabTo(.main, App.red_id);
    try rig.pressKeys(.main, &.{.end});
    try rig.settle();
    try testing.expectEqual(255, rig.app.tint.red);
    try testing.expect(rig.shows(inspector_window, "#FF6FB3"));
    try testing.expect(rig.app.framesDrawn(inspector_window) > inspector_frames);
}

test "a button pressed in the inspector reaches the main window" {
    var rig: Rig = undefined;
    try rig.start(testing.allocator, testing.io);
    defer rig.stop();
    const main_frames = rig.app.framesDrawn(.main);

    try rig.click(inspector_window, App.invert_id);
    try rig.settle();
    try testing.expectEqual(255 - 0x2f, rig.app.tint.red);
    try testing.expect(rig.shows(inspector_window, "#D0904C"));
    try testing.expect(rig.app.framesDrawn(.main) > main_frames);

    try rig.click(inspector_window, App.reset_id);
    try rig.settle();
    try testing.expect(rig.shows(inspector_window, "#2F6FB3"));
}

test "a window nothing reached draws no frame" {
    var rig: Rig = undefined;
    try rig.start(testing.allocator, testing.io);
    defer rig.stop();
    const main_frames = rig.app.framesDrawn(.main);
    try rig.click(inspector_window, App.close_inspector_id);
    try rig.settle();
    try testing.expect(!rig.app.wants_inspector);
    try testing.expectEqual(main_frames, rig.app.framesDrawn(.main));
}

test "closing the inspector window leaves the main one to say it can be shown again" {
    var rig: Rig = undefined;
    try rig.start(testing.allocator, testing.io);
    defer rig.stop();
    rig.app.windowClosed(inspector_window);
    rig.app.publishChanges(rig.waker());
    try testing.expectEqual(null, rig.app.inspector());
    try rig.settle();
    try testing.expect(rig.shows(.main, "Show the inspector"));
}
