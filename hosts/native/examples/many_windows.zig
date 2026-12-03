//! One application with many windows: each declares its own UI in a
//! context of its own, counts its own clicks, and shows a count shared by
//! every window, which the application publishes into each window's
//! sources. Any window can open another or close itself; the run ends when
//! the last one closes.
//!
//! ```sh
//! zig build many-windows                         # interactive windows
//! zig build many-windows -- --check              # open, click and close windows, then quit
//! zig build many-windows -- --measure-idle       # CPU time of two idle windows over 10 s
//! zig build many-windows -- --measure-animation  # frame rates of one, then two, windows animating
//! zig build many-windows -- --measure-pointer    # frame rate of one window animating, then under 1,000 moves a second (Windows, X11)
//! ```

const std = @import("std");
const builtin = @import("builtin");
const zui_host = @import("zui_host");
const zui_sokol = @import("zui_sokol");
const zui_truetype = @import("zui_truetype");
const zui_app = @import("zui_app");
const zui_async = @import("zui_async");
const zui_widgets = @import("zui_widgets");
const zui_design = @import("zui_design");
const zui = @import("zui");
const win32 = zui_host.windows.win32;
const x11 = zui_host.linux.x11;

/// On Wayland a window the compositor never shows gets no frame callbacks,
/// so a frame drawn into it would wait in its swap for ever; Windows draws
/// into a hidden window.
const check_windows_shown = builtin.os.tag != .windows;

const WindowSources = struct { shared_count: zui_async.Latest(u32) = .{} };
const Ui = zui.Context(zui_app.contextConfig(zui_sokol.Renderer, .{ .Text = zui_truetype.Text, .Sources = WindowSources }));
const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
const ids = zui.ids(.{ "root", "add_here", "add_everywhere", "open", "close" });

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    var mode: Mode = .interactive;
    for (arguments[1..]) |argument| {
        mode = std.meta.stringToEnum(Mode, argument) orelse {
            std.debug.print("unknown argument \"{s}\"; expected --check, --measure-idle, --measure-animation or --measure-pointer\n", .{argument});
            return error.UnknownArgument;
        };
    }

    const session = try init.gpa.create(zui_app.Session(ManyWindowsApp));
    defer init.gpa.destroy(session);
    try session.start(.{ .gpa = init.gpa, .io = init.io, .process = init }, .{
        .title = "zui: window 0",
        .size = .{ 480, 320 },
        .visible = mode != .@"--check" or check_windows_shown,
    });
    defer session.stop();
    try session.app.begin(mode);
    while (try session.frame()) {}
    if (session.app.failure) |failure| {
        std.debug.print("many-windows check: {s}\n", .{failure});
        return error.CheckFailed;
    }
    if (mode == .@"--check") std.debug.print("many-windows check: two windows opened, each took only its own clicks, the shared count reached both, and the first drew on after the second closed\n", .{});
}

const Mode = enum { interactive, @"--check", @"--measure-idle", @"--measure-animation", @"--measure-pointer" };

/// What each open window has: its id, its sources and its own count.
const Slot = struct {
    id: ?zui.WindowId = null,
    sources: WindowSources = .{},
    clicks_here: u32 = 0,
    shared_shown: u32 = 0,
    frames: u32 = 0,
};

const ManyWindowsApp = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = SokolRenderer;
    pub const Text = zui_truetype.Text;

    host: *Host = undefined,
    windows: zui_app.Windows(ManyWindowsApp) = undefined,
    waker: zui.Waker = undefined,
    widgets: Widgets = .{ .skin = .{ .tokens = &widget_tokens } },
    slots: [Host.max_windows]Slot = @splat(.{}),
    shared_count: u32 = 0,
    publish_shared: bool = false,
    open_requested: bool = false,
    mode: Mode = .interactive,
    check: Check = .{},
    idle: ?IdleMeasurement = null,
    idle_settle_until: ?zui.Instant = null,
    animation: Animation = .{},
    pointer: PointerMeasurement = .{},
    failure: ?[]const u8 = null,

    pub fn init(app: *ManyWindowsApp, start: zui_app.Start(ManyWindowsApp)) !void {
        app.* = .{ .host = start.host, .windows = start.windows, .waker = start.waker };
        app.slots[0].id = .main;
    }

    /// After `start`, which opens the first window, so the mode is known
    /// before the second opens.
    fn begin(app: *ManyWindowsApp, mode: Mode) !void {
        app.mode = mode;
        switch (mode) {
            .interactive, .@"--measure-idle", .@"--measure-animation" => try app.openWindow(true),
            .@"--check" => {},
            .@"--measure-pointer" => if (comptime builtin.os.tag == .linux) {
                if (app.host.backend != .x11) {
                    std.debug.print("--measure-pointer posts moves to its own window, which a Wayland client cannot; run it with ZUI_HOST_BACKEND=x11\n", .{});
                    return error.MeasurePointerNeedsWindowsOrX11;
                }
            },
        }
    }

    fn openWindow(app: *ManyWindowsApp, visible: bool) !void {
        const slot = for (&app.slots) |*slot| {
            if (slot.id == null) break slot;
        } else return error.TooManyWindows;
        var title_bytes: [32:0]u8 = undefined;
        const index = (@intFromPtr(slot) - @intFromPtr(&app.slots)) / @sizeOf(Slot);
        const title = std.fmt.bufPrintZ(&title_bytes, "zui: window {d}", .{index}) catch unreachable;
        const id = try app.windows.open(.{ .title = title, .size = .{ 480, 320 }, .visible = visible });
        slot.* = .{ .id = id };
        app.publish_shared = true;
    }

    fn slotOf(app: *ManyWindowsApp, window: zui.WindowId) *Slot {
        for (&app.slots) |*slot| if (slot.id == window) return slot;
        unreachable;
    }

    pub fn zuiSources(app: *ManyWindowsApp, window: zui.WindowId) *WindowSources {
        return &app.slotOf(window).sources;
    }

    pub fn zuiDeclare(app: *ManyWindowsApp, ui: *Ui, window: zui.WindowId) void {
        const slot = app.slotOf(window);
        slot.frames += 1;
        if (ui.source(.shared_count).get()) |count| slot.shared_shown = count;
        if (app.mode == .@"--check" or (app.mode == .@"--measure-animation" and app.animation.animates(window))) ui.requestFrame();
        if (app.mode == .@"--measure-idle" and window == .main) app.measureIdle(ui);
        if (app.mode == .@"--measure-pointer") app.pointer.declare(ui);

        ui.open(.{
            .id = ids.root,
            .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(24), .child_gap = 12 },
            .decoration = .{ .background = if (window == .main) .rgb(0x1c1c26) else .rgb(0x1c2620) },
        });
        defer ui.close();
        var line_bytes: [64]u8 = undefined;
        app.widgets.label(ui, std.fmt.bufPrint(&line_bytes, "Window {d}", .{@intFromEnum(window)}) catch unreachable);
        app.widgets.label(ui, std.fmt.bufPrint(&line_bytes, "Clicked here {d} times", .{slot.clicks_here}) catch unreachable);
        app.widgets.label(ui, std.fmt.bufPrint(&line_bytes, "Clicked everywhere {d} times", .{slot.shared_shown}) catch unreachable);
        if (app.widgets.button(ui, ids.add_here, "Add one here", .{})) slot.clicks_here += 1;
        if (app.widgets.button(ui, ids.add_everywhere, "Add one everywhere", .{})) {
            app.shared_count += 1;
            app.publish_shared = true;
        }
        if (app.widgets.button(ui, ids.open, "Open a window", .{})) app.open_requested = true;
        if (app.widgets.button(ui, ids.close, "Close this window", .{})) app.windows.close(window);
    }

    pub fn zuiLoader(app: *ManyWindowsApp, ui: *const Ui, window: zui.WindowId, _: std.Io) void {
        if (app.open_requested) {
            app.open_requested = false;
            app.openWindow(true) catch |err| std.debug.print("could not open a window: {t}\n", .{err});
        }
        if (app.publish_shared) {
            app.publish_shared = false;
            for (&app.slots) |*slot| if (slot.id != null) app.waker.wakeIf(slot.sources.shared_count.publish(app.shared_count));
        }
        switch (app.mode) {
            .@"--check" => app.stepCheck(ui, window),
            .@"--measure-animation" => app.animation.step(app, ui, window),
            .@"--measure-pointer" => app.pointer.step(app, ui),
            else => {},
        }
    }

    pub fn zuiWindowClosed(app: *ManyWindowsApp, window: zui.WindowId) void {
        app.slotOf(window).* = .{};
        if (app.mode == .@"--check") app.check.closed = window;
    }

    /// Opens a second window, hidden on Windows, clicks its buttons through the host,
    /// expects only it to count its own click and both to show the shared
    /// count, then closes it and expects the first to draw on.
    fn stepCheck(app: *ManyWindowsApp, ui: *const Ui, window: zui.WindowId) void {
        const check = &app.check;
        check.turns += 1;
        if (check.turns > 2000) return app.fail("the check did not finish within 2000 frames");
        switch (check.step) {
            .open_second => if (window == .main) {
                app.openWindow(check_windows_shown) catch return app.fail("could not open the second window");
                check.second = app.slots[1].id;
                check.step = .click_second;
            },
            .click_second => if (window == check.second and app.slotOf(window).frames >= 3) {
                app.clickAt(window, ui.rectOf(ids.add_here) orelse return) catch return app.fail("could not click the second window");
                app.clickAt(window, ui.rectOf(ids.add_everywhere) orelse return) catch return app.fail("could not click the second window");
                check.step = .expect_counts;
            },
            .expect_counts => if (window == .main) {
                const second = app.slotOf(check.second.?);
                const first = app.slotOf(.main);
                if (second.clicks_here != 1 or second.shared_shown != 1 or first.shared_shown != 1) return;
                if (first.clicks_here != 0) return app.fail("the first window counted a click made in the second");
                app.windows.close(check.second.?);
                check.step = .expect_closed;
            },
            .expect_closed => if (window == .main and check.closed == check.second) {
                check.frames_after_close = 0;
                check.step = .draw_on;
            },
            .draw_on => if (window == .main) {
                check.frames_after_close += 1;
                if (check.frames_after_close == 3) app.windows.close(.main);
            },
        }
    }

    /// A press and release at the centre of `rect`, reported to the window
    /// as Windows, the compositor or the X server would.
    fn clickAt(app: *ManyWindowsApp, window: zui.WindowId, rect: zui.Rect) !void {
        const center: [2]f32 = .{ rect.x + rect.width / 2, rect.y + rect.height / 2 };
        if (comptime builtin.os.tag == .windows) {
            const target = app.host.windowById(window) orelse return error.WindowNotOpen;
            const pixels_per_unit = app.host.pixelsPerUnit(window);
            const point = win32.lparamFromPoint(@intFromFloat(center[0] * pixels_per_unit), @intFromFloat(center[1] * pixels_per_unit));
            for ([_]win32.UINT{ win32.WM_MOUSEMOVE, win32.WM_LBUTTONDOWN, win32.WM_LBUTTONUP }) |message| {
                _ = win32.SendMessageW(target.hwnd, message, if (message == win32.WM_LBUTTONDOWN) win32.MK_LBUTTON else 0, point);
            }
        } else switch (app.host.backend) {
            .wayland => |*wayland_host| {
                const target = wayland_host.windowById(window) orelse return error.WindowNotOpen;
                const per_unit = wayland_host.surfaceCoordinatesPerUnit(window);
                const left_button = zui_host.linux.keys.evdev_button_left;
                wayland_host.onPointerLeave();
                wayland_host.onPointerEnter(target.surface, 0, .{ center[0] * per_unit, center[1] * per_unit });
                wayland_host.onPointerButton(left_button, true);
                wayland_host.onPointerButton(left_button, false);
            },
            .x11 => |*x11_host| {
                const target = x11_host.windowById(window) orelse return error.WindowNotOpen;
                const per_unit = x11_host.surfaceCoordinatesPerUnit(window);
                const position: [2]f32 = .{ center[0] * per_unit, center[1] * per_unit };
                const primary_x_button = 1;
                x11_host.onPointerLeave();
                x11_host.onPointerEnter(target, position);
                x11_host.onButton(primary_x_button, true, position);
                x11_host.onButton(primary_x_button, false, position);
            },
        }
    }

    fn fail(app: *ManyWindowsApp, failure: []const u8) void {
        if (app.failure == null) app.failure = failure;
        for (app.slots) |slot| if (slot.id) |id| app.windows.close(id);
    }

    /// Settles for a second, then measures from one requested frame to
    /// another 10 s later, with both windows open.
    fn measureIdle(app: *ManyWindowsApp, ui: *Ui) void {
        const now = ui.now();
        const started = app.idle orelse {
            const settle_until = (app.idle_settle_until orelse blk: {
                app.idle_settle_until = now.addSeconds(1);
                break :blk app.idle_settle_until.?;
            });
            if (now.isBefore(settle_until)) return ui.requestFrameAt(settle_until);
            app.idle = .{ .ends_at = now.addSeconds(10), .cpu_ns = processCpuNanoseconds(), .frames = app.totalFrames() };
            return ui.requestFrameAt(app.idle.?.ends_at);
        };
        if (now.isBefore(started.ends_at)) return ui.requestFrameAt(started.ends_at);
        const cpu_ms = @as(f64, @floatFromInt(processCpuNanoseconds() - started.cpu_ns)) / std.time.ns_per_ms;
        // Less the measurement's own frame.
        std.debug.print("idle: {d:.1} ms of CPU over 10 s with two windows open, {d} frames\n", .{ cpu_ms, app.totalFrames() - started.frames - 1 });
        for (app.slots) |slot| if (slot.id) |id| app.windows.close(id);
    }

    fn totalFrames(app: *const ManyWindowsApp) u32 {
        var frames: u32 = 0;
        for (app.slots) |slot| frames += slot.frames;
        return frames;
    }
};

const Check = struct {
    step: enum { open_second, click_second, expect_counts, expect_closed, draw_on } = .open_second,
    second: ?zui.WindowId = null,
    closed: ?zui.WindowId = null,
    turns: u32 = 0,
    frames_after_close: u32 = 0,
};

const IdleMeasurement = struct {
    ends_at: zui.Instant,
    cpu_ns: u64,
    frames: u32,
};

/// Counts frames while the first window animates alone for three seconds,
/// then while both do, and reports each window's rate.
const Animation = struct {
    phase: enum { settling, one_window, two_windows, done } = .settling,
    phase_started: zui.Instant = .zero,
    frames: [2]u32 = .{ 0, 0 },
    one_window_rate: f32 = 0,

    const settle_seconds = 1;
    const phase_seconds = 3;

    fn animates(self: *const Animation, window: zui.WindowId) bool {
        return switch (self.phase) {
            .settling, .one_window => window == .main,
            .two_windows => true,
            .done => false,
        };
    }

    fn step(self: *Animation, app: *ManyWindowsApp, ui: *const Ui, window: zui.WindowId) void {
        const now = ui.now();
        if (self.phase_started.nanoseconds == 0) self.phase_started = now;
        const index: usize = if (window == .main) 0 else 1;
        self.frames[index] += 1;
        if (window != .main) return;
        const elapsed = now.secondsSince(self.phase_started);
        switch (self.phase) {
            .settling => if (elapsed >= settle_seconds) self.startPhase(.one_window, now),
            .one_window => if (elapsed >= phase_seconds) {
                self.one_window_rate = @as(f32, @floatFromInt(self.frames[0])) / elapsed;
                self.startPhase(.two_windows, now);
                // A publish makes the idle second window due, and its frame
                // then asks for the next.
                app.publish_shared = true;
            },
            .two_windows => if (elapsed >= phase_seconds) {
                std.debug.print("animation: one window alone at {d:.1} frames a second; both at once at {d:.1} and {d:.1}\n", .{
                    self.one_window_rate,
                    @as(f32, @floatFromInt(self.frames[0])) / elapsed,
                    @as(f32, @floatFromInt(self.frames[1])) / elapsed,
                });
                self.phase = .done;
                for (app.slots) |slot| if (slot.id) |id| app.windows.close(id);
            },
            .done => {},
        }
    }

    fn startPhase(self: *Animation, phase: @TypeOf(self.phase), now: zui.Instant) void {
        self.phase = phase;
        self.phase_started = now;
        self.frames = .{ 0, 0 };
    }
};

/// Counts frames while one window animates for three seconds, then while
/// another thread posts it about 1,000 pointer moves a second for three
/// seconds and nothing asks for a frame, and reports both rates: moves
/// should draw no faster than the animation, which the display paces.
const PointerMeasurement = struct {
    phase: enum { settling, animating, moving, done } = .settling,
    phase_started: zui.Instant = .zero,
    frames: u32 = 0,
    animation_rate: f32 = 0,
    mover: ?std.Thread = null,
    stop_moving: std.atomic.Value(bool) = .init(false),
    moves_posted: std.atomic.Value(u32) = .init(0),

    const settle_seconds = 1;
    const phase_seconds = 3;
    const move_interval_100ns = 10_000;

    fn declare(self: *PointerMeasurement, ui: *Ui) void {
        switch (self.phase) {
            .settling, .animating => ui.requestFrame(),
            .moving => ui.requestFrameAt(self.phase_started.addSeconds(phase_seconds)),
            .done => {},
        }
    }

    fn step(self: *PointerMeasurement, app: *ManyWindowsApp, ui: *const Ui) void {
        const now = ui.now();
        if (self.phase_started.nanoseconds == 0) self.phase_started = now;
        self.frames += 1;
        const elapsed = now.secondsSince(self.phase_started);
        switch (self.phase) {
            .settling => if (elapsed >= settle_seconds) self.startPhase(.animating, now),
            .animating => if (elapsed >= phase_seconds) {
                self.animation_rate = @as(f32, @floatFromInt(self.frames)) / elapsed;
                const target = moveTarget(app) orelse return app.fail("the window closed");
                self.mover = std.Thread.spawn(.{}, postPointerMoves, .{ target, &self.stop_moving, &self.moves_posted }) catch return app.fail("could not start the thread that moves the pointer");
                self.startPhase(.moving, now);
            },
            .moving => if (elapsed >= phase_seconds) {
                self.stop_moving.store(true, .release);
                if (self.mover) |mover| mover.join();
                std.debug.print("pointer: animating at {d:.1} frames a second; {d:.0} moves a second posted, drawing {d:.1} frames a second\n", .{
                    self.animation_rate,
                    @as(f32, @floatFromInt(self.moves_posted.load(.acquire))) / elapsed,
                    @as(f32, @floatFromInt(self.frames)) / elapsed,
                });
                self.phase = .done;
                app.windows.close(.main);
            },
            .done => {},
        }
    }

    fn startPhase(self: *PointerMeasurement, phase: @TypeOf(self.phase), now: zui.Instant) void {
        self.phase = phase;
        self.phase_started = now;
        self.frames = 0;
    }

    const MoveTarget = if (builtin.os.tag == .windows) win32.HWND else x11.Window;

    fn moveTarget(app: *ManyWindowsApp) ?MoveTarget {
        if (comptime builtin.os.tag == .windows) return (app.host.windowById(.main) orelse return null).hwnd;
        return switch (app.host.backend) {
            .x11 => |*x11_host| (x11_host.windowById(.main) orelse return null).x_window,
            .wayland => null,
        };
    }

    fn postPointerMoves(target: MoveTarget, stop: *const std.atomic.Value(bool), posted: *std.atomic.Value(u32)) void {
        if (comptime builtin.os.tag == .windows) postWindowsPointerMoves(target, stop, posted) else postX11PointerMoves(target, stop, posted);
    }

    fn postWindowsPointerMoves(hwnd: win32.HWND, stop: *const std.atomic.Value(bool), posted: *std.atomic.Value(u32)) void {
        const timer = win32.CreateWaitableTimerExW(null, null, win32.CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, win32.TIMER_ALL_ACCESS) orelse return;
        defer _ = win32.CloseHandle(timer);
        const due: i64 = -move_interval_100ns;
        var x: i16 = 100;
        while (!stop.load(.acquire)) {
            x = if (x >= 300) 100 else x + 1;
            _ = win32.PostMessageW(hwnd, win32.WM_MOUSEMOVE, 0, win32.lparamFromPoint(x, 100));
            _ = posted.fetchAdd(1, .monotonic);
            if (win32.SetWaitableTimer(timer, &due, 0, null, null, 0) == 0) return;
            _ = win32.WaitForSingleObject(timer, win32.INFINITE);
        }
    }

    /// Sends the window MotionNotify events over a connection of its own,
    /// which the server delivers as it would the pointer's.
    fn postX11PointerMoves(window: x11.Window, stop: *const std.atomic.Value(bool), posted: *std.atomic.Value(u32)) void {
        const display = x11.XOpenDisplay(null) orelse return;
        defer _ = x11.XCloseDisplay(display);
        const connection = x11.XGetXCBConnection(display) orelse return;
        const interval: std.os.linux.timespec = .{ .sec = 0, .nsec = move_interval_100ns * 100 };
        var x: i16 = 100;
        while (!stop.load(.acquire)) {
            x = if (x >= 300) 100 else x + 1;
            const motion: x11.InputEvent = .{ .response_type = x11.motion_notify, .detail = 0, .sequence = 0, .time = 0, .root = 0, .event = window, .child = 0, .root_x = x, .root_y = 100, .event_x = x, .event_y = 100, .state = 0, .same_screen = 1, .pad0 = 0 };
            _ = x11.xcb_send_event(connection, 0, window, x11.event_mask_pointer_motion, @ptrCast(&motion));
            _ = x11.xcb_flush(connection);
            _ = posted.fetchAdd(1, .monotonic);
            _ = std.os.linux.nanosleep(&interval, null);
        }
    }
};

/// User and kernel time of every thread of this process.
fn processCpuNanoseconds() u64 {
    if (comptime builtin.os.tag == .windows) {
        var creation: u64 = 0;
        var exit: u64 = 0;
        var kernel: u64 = 0;
        var user: u64 = 0;
        _ = win32.GetProcessTimes(win32.GetCurrentProcess(), &creation, &exit, &kernel, &user);
        return (kernel + user) * 100;
    }
    const usage = std.posix.getrusage(std.posix.rusage.SELF);
    return nanosecondsOf(usage.utime) + nanosecondsOf(usage.stime);
}

fn nanosecondsOf(time: anytype) u64 {
    return @as(u64, @intCast(time.sec)) * std.time.ns_per_s + @as(u64, @intCast(time.usec)) * std.time.ns_per_us;
}

/// The sokol renderer as `zui_app` opens one, with each window after the
/// first attached to it.
const SokolRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = zui_host.Host.zui_surfaces;
    pub const ImageHandle = zui_sokol.Renderer.ImageHandle;

    sokol: zui_sokol.Renderer,

    pub fn init(self: *SokolRenderer, setup: zui.RendererSetup, text: anytype) !void {
        self.sokol = try .initForSurface(text, setup.surface orelse return error.SurfaceRequired);
    }

    pub fn deinit(self: *SokolRenderer) void {
        self.sokol.deinit();
    }

    pub fn zuiSubmit(self: *SokolRenderer, surface: zui.Surface, frame: anytype) !void {
        try self.sokol.zuiSubmit(surface, frame);
    }

    pub fn zuiAttachSurface(self: *SokolRenderer, surface: zui.Surface) !void {
        try self.sokol.zuiAttachSurface(surface);
    }

    pub fn zuiDetachSurface(self: *SokolRenderer, surface: zui.Surface) void {
        self.sokol.zuiDetachSurface(surface);
    }
};

/// zui's default design in dark, resolved during the build.
const widget_tokens: zui.design.Tokens(Ui, void) = resolved: {
    @setEvalBranchQuota(10_000_000);
    var dark: zui.design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(zui_design.default, .{ .theme = .dark }, &dark);
    break :resolved dark;
};
