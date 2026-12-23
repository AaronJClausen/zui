const std = @import("std");
const zui = @import("zui");
const linux = std.os.linux;
const desktop_bus = @import("desktop_bus.zig");
const locale = @import("locale.zig");
const services = @import("services.zig");
const file_watch = @import("file_watch.zig");
const time_zones = @import("time_zones.zig");
const Inbox = @import("../shared/inbox.zig").Inbox;
const environment_changes = @import("../shared/environment_changes.zig");
const InteractionSettings = @import("../shared/interaction_settings.zig").InteractionSettings;
const linux_interaction = @import("../shared/linux_interaction.zig");

pub const DesktopSettings = struct {
    theme: zui.Environment.Theme = .light,
    contrast: zui.Environment.Contrast = .normal,
    reduced_motion: bool = false,
    reduced_transparency: bool = false,
    text_scale: f32 = 1,
    language: locale.Language = .{},
    on_battery: bool = false,
    power_saver: bool = false,
    accent: ?zui.Color = null,
    interaction: InteractionSettings = .{},
    cursor_blink: linux_interaction.CursorBlink = .{},

    pub fn useKeyRepeat(self: *DesktopSettings, repeat: linux_interaction.KeyRepeat) void {
        self.interaction.key_repeat_delay_seconds = repeat.delay_seconds;
        self.interaction.key_repeat_interval_seconds = repeat.interval_seconds;
    }

    pub fn doubleClickSeconds(self: *const DesktopSettings) f32 {
        return self.interaction.double_click_seconds orelse (zui.Environment{}).double_click_seconds;
    }

    pub fn power(self: DesktopSettings) zui.Environment.Power {
        return if (self.power_saver) .saver else if (self.on_battery) .battery else .plugged;
    }
};

pub const ReportedEnvironment = struct {
    theme: zui.Environment.Theme,
    contrast: zui.Environment.Contrast,
    reduced_motion: bool,
    reduced_transparency: bool,
    text_scale: f32,
    locale: zui.Locale,
    direction: zui.ReadingDirection,
    power: zui.Environment.Power,
    system_material: bool,
    custom_title_bar: bool,
    window_state: zui.Environment.WindowState,
    accent: ?zui.Color,

    pub fn of(settings: DesktopSettings, window: WindowFacts) ReportedEnvironment {
        return .{
            .theme = settings.theme,
            .contrast = settings.contrast,
            .reduced_motion = settings.reduced_motion,
            .reduced_transparency = settings.reduced_transparency,
            .text_scale = settings.text_scale,
            .locale = settings.language.locale,
            .direction = settings.language.direction,
            .power = settings.power(),
            .system_material = window.shows_material and !settings.reduced_transparency,
            .custom_title_bar = window.custom_title_bar,
            .window_state = window.state(),
            .accent = settings.accent,
        };
    }

    pub const WindowFacts = struct {
        shows_material: bool = false,
        custom_title_bar: bool = false,
        minimized: bool = false,
        fullscreen: bool = false,
        maximized: bool = false,

        fn state(self: WindowFacts) zui.Environment.WindowState {
            if (self.minimized) return .minimized;
            if (self.fullscreen) return .fullscreen;
            return if (self.maximized) .maximized else .normal;
        }
    };

    pub fn deliverChanges(reported: ?ReportedEnvironment, current: ReportedEnvironment, inbox: *Inbox) bool {
        return environment_changes.deliverChanges(ReportedEnvironment, reported, current, inbox, pushChange);
    }

    const pushChange = Inbox.pushEnvironmentChange;
};

pub fn deliverInteractionChanges(reported: *InteractionSettings, current: *const InteractionSettings, inbox: *Inbox) bool {
    const changed = InteractionSettings.deliverChanges(reported, current, inbox, Inbox.pushEnvironmentChange);
    reported.* = current.*;
    return changed;
}

/// Must not move after `open`: the signal handler and wakers point into it.
pub const Session = struct {
    io: std.Io,
    /// An eventfd, read only after a wait, so an earlier wake still ends the wait.
    wake_fd: i32,
    desktop: desktop_bus.DesktopBus = .{},
    settings: DesktopSettings = .{},
    services: services.Services,
    file_watches: file_watch.Watches = .{},
    time_zones: time_zones.TimeZones,

    termination_signalled: std.atomic.Value(bool) = .init(false),
    handled_signals: [termination_signals.len]bool = @splat(false),
    replaced_signal_actions: [termination_signals.len]std.posix.Sigaction = undefined,

    /// The wait gives the first frame its settings. Later answers arrive as changes.
    pub const desktop_answer_timeout_ns = 250 * std.time.ns_per_ms;
    const termination_signals = [_]std.posix.SIG{ .INT, .TERM, .HUP };

    pub const descriptor_count = 5;

    pub fn open(self: *Session, io: std.Io, service_fake: ?*services.ServiceFake, locale_variables: locale.LocaleVariables) error{NoWakeEvent}!void {
        self.* = .{
            .io = io,
            .wake_fd = undefined,
            .settings = .{
                .language = .of(locale_variables),
                .interaction = .{ .first_weekday = locale.firstWeekday(locale_variables) },
            },
            .services = .{ .fake = service_fake },
            .time_zones = .{ .database = .ofProcess() },
        };
        const wake_fd = linux.eventfd(0, linux.EFD.CLOEXEC | linux.EFD.NONBLOCK);
        if (linux.errno(wake_fd) != .SUCCESS) return error.NoWakeEvent;
        self.wake_fd = @intCast(wake_fd);
    }

    pub fn close(self: *Session) void {
        self.restoreTerminationSignals();
        self.services.close(self.io);
        self.desktop.close();
        self.file_watches.stopAll();
        self.time_zones.close(self.io);
        _ = linux.close(self.wake_fd);
    }

    pub fn now(self: *const Session) zui.Instant {
        return .fromTimestamp(std.Io.Timestamp.now(self.io, .awake));
    }

    pub fn waker(self: *Session) zui.Waker {
        return .{ .context = self, .wakeFn = wake };
    }

    fn wake(context: *anyopaque) void {
        const self: *Session = @ptrCast(@alignCast(context));
        const one: u64 = 1;
        _ = linux.write(self.wake_fd, std.mem.asBytes(&one), @sizeOf(u64));
    }

    pub fn clearWake(self: *Session) void {
        var count: u64 = 0;
        _ = linux.read(self.wake_fd, std.mem.asBytes(&count), @sizeOf(u64));
    }

    pub fn connectDesktop(self: *Session, addresses: ?desktop_bus.Addresses, listener: anytype) void {
        var session_address: [256]u8 = undefined;
        const chosen = addresses orelse desktop_bus.DesktopBus.addressesFromEnvironment(&session_address);
        self.connectDesktopUntil(chosen, listener, self.now().addNanoseconds(desktop_answer_timeout_ns));
    }

    pub fn connectDesktopUntil(self: *Session, chosen: desktop_bus.Addresses, listener: anytype, deadline: zui.Instant) void {
        self.desktop.open(self.io, chosen, deadline);
        if (chosen.session) |session| self.services.open(self.io, session, deadline);
        while (self.desktop.awaitingReplies()) {
            const remaining_ns = deadline.nanoseconds -| self.now().nanoseconds;
            if (remaining_ns == 0) break;
            const bus_fds = self.desktop.descriptors();
            var descriptors = [_]linux.pollfd{
                .{ .fd = bus_fds[0], .events = linux.POLL.IN, .revents = 0 },
                .{ .fd = bus_fds[1], .events = linux.POLL.IN, .revents = 0 },
            };
            var timeout = timespecOf(remaining_ns);
            _ = linux.ppoll(&descriptors, descriptors.len, &timeout, null);
            self.desktop.receive(listener);
        }
    }

    pub fn applyDesktopReport(self: *Session, report: desktop_bus.Report) ?zui.Lifecycle {
        const settings = &self.settings;
        switch (report) {
            .theme => |theme| settings.theme = theme,
            .contrast => |contrast| settings.contrast = contrast,
            .reduced_motion => |reduced_motion| settings.reduced_motion = reduced_motion,
            .reduced_transparency => |reduced_transparency| settings.reduced_transparency = reduced_transparency,
            .text_scale => |text_scale| settings.text_scale = text_scale,
            .on_battery => |on_battery| settings.on_battery = on_battery,
            .power_saver => |power_saver| settings.power_saver = power_saver,
            .accent => |accent| settings.accent = accent,
            .double_click_seconds => |seconds| settings.interaction.double_click_seconds = seconds,
            .drag_threshold => |units| settings.interaction.drag_threshold = units,
            .scroll_bars => |scroll_bars| settings.interaction.scroll_bars = scroll_bars,
            .ui_font => |font| settings.interaction.ui_font = font,
            .hour_cycle => |hour_cycle| settings.interaction.hour_cycle = hour_cycle,
            .cursor_blinks => |blinks| {
                settings.cursor_blink.blinks = blinks;
                settings.interaction.caret_blink_seconds = settings.cursor_blink.halfCycleSeconds();
            },
            .cursor_blink_cycle_seconds => |cycle| {
                settings.cursor_blink.cycle_seconds = cycle;
                settings.interaction.caret_blink_seconds = settings.cursor_blink.halfCycleSeconds();
            },
            .preparing_for_sleep => |sleeping| return if (sleeping) .@"suspend" else .@"resume",
        }
        return null;
    }

    pub fn publishPending(self: *Session) void {
        self.services.publishPending(self.io, self.waker());
        self.time_zones.publishPending(self.io, self.waker());
    }

    /// In the order `receive` reads them. `ppoll` skips a negative fd.
    pub fn pollDescriptors(self: *const Session) [descriptor_count]linux.pollfd {
        const bus_fds = self.desktop.descriptors();
        return .{
            .{ .fd = self.wake_fd, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = bus_fds[0], .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = bus_fds[1], .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = self.file_watches.descriptor(), .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = self.services.descriptor(), .events = linux.POLL.IN, .revents = 0 },
        };
    }

    pub fn receive(self: *Session, polled: [descriptor_count]linux.pollfd, listener: anytype) bool {
        if (polled[1].revents | polled[2].revents != 0) self.desktop.receive(listener);
        if (polled[3].revents != 0) self.file_watches.receive();
        if (polled[4].revents != 0) self.services.receive(self.io, self.waker());
        return polled[0].revents & linux.POLL.IN != 0;
    }

    pub fn timespecOf(nanoseconds: u64) linux.timespec {
        return .{ .sec = @intCast(nanoseconds / std.time.ns_per_s), .nsec = @intCast(nanoseconds % std.time.ns_per_s) };
    }

    /// Leaves alone a signal the application handles or ignores. Each
    /// handler is reset as it runs, so a second Ctrl+C ends a process that
    /// did not end at the first.
    pub fn handleTerminationSignals(self: *Session) void {
        if (signalled_session.cmpxchgStrong(null, self, .acq_rel, .monotonic) != null) return;
        const action: std.posix.Sigaction = .{
            .handler = .{ .handler = onTerminationSignal },
            .mask = std.posix.sigemptyset(),
            .flags = std.posix.SA.RESETHAND,
        };
        for (termination_signals, &self.handled_signals, &self.replaced_signal_actions) |signal, *handled, *replaced| {
            std.posix.sigaction(signal, null, replaced);
            handled.* = replaced.handler.handler == std.posix.SIG.DFL;
            if (handled.*) std.posix.sigaction(signal, &action, null);
        }
    }

    fn restoreTerminationSignals(self: *Session) void {
        if (signalled_session.load(.acquire) != self) return;
        for (termination_signals, self.handled_signals, &self.replaced_signal_actions) |signal, handled, *replaced| {
            if (!handled) continue;
            var installed: std.posix.Sigaction = undefined;
            std.posix.sigaction(signal, null, &installed);
            if (installed.handler.handler == onTerminationSignal) std.posix.sigaction(signal, replaced, null);
        }
        signalled_session.store(null, .release);
    }

    pub fn handlesSignal(self: *const Session, signal: std.posix.SIG) bool {
        if (signalled_session.load(.acquire) != self) return false;
        for (termination_signals, self.handled_signals) |handled_signal, handled| if (handled_signal == signal) return handled;
        return false;
    }

    pub fn takeTerminationSignal(self: *Session) bool {
        return self.termination_signalled.swap(false, .acq_rel);
    }
};

/// A signal handler has no context.
var signalled_session: std.atomic.Value(?*Session) = .init(null);

/// Only async-signal-safe work is allowed here.
fn onTerminationSignal(_: std.posix.SIG) callconv(.c) void {
    const session = signalled_session.load(.acquire) orelse return;
    session.termination_signalled.store(true, .release);
    Session.wake(session);
}

const testing = std.testing;

fn environmentOf(inbox: *const Inbox) zui.Environment {
    var environment: zui.Environment = .{};
    for (inbox.events[0..inbox.event_count]) |event| environment.apply(event.environment);
    return environment;
}

test "the first report carries the language the environment variables name, and a text scale the desktop changes follows" {
    var session: Session = undefined;
    try session.open(testing.io, null, .{ .lc_messages = "ar_EG.UTF-8", .lang = "en_US.UTF-8" });
    defer session.close();

    var inbox: Inbox = .{};
    const first: ReportedEnvironment = .of(session.settings, .{});
    try testing.expect(ReportedEnvironment.deliverChanges(null, first, &inbox));
    try testing.expectEqual(std.meta.fields(ReportedEnvironment).len, inbox.event_count);
    const reported = environmentOf(&inbox);
    try testing.expectEqualStrings("ar-EG", reported.locale.tag());
    try testing.expectEqual(zui.ReadingDirection.right_to_left, reported.direction);
    try testing.expectEqual(@as(f32, 1), reported.text_scale);

    try testing.expectEqual(null, session.applyDesktopReport(.{ .text_scale = 1.25 }));
    inbox = .{};
    try testing.expect(ReportedEnvironment.deliverChanges(first, .of(session.settings, .{}), &inbox));
    try testing.expectEqual(1, inbox.event_count);
    try testing.expectEqual(zui.EnvironmentChange{ .text_scale = 1.25 }, inbox.events[0].environment);
}

test "interaction settings are sent once the desktop gives them, and the caret blinks at half the cursor's cycle" {
    var session: Session = undefined;
    try session.open(testing.io, null, .{});
    defer session.close();
    var inbox: Inbox = .{};
    var reported: InteractionSettings = .{};
    try testing.expect(!deliverInteractionChanges(&reported, &session.settings.interaction, &inbox));

    const font = linux_interaction.uiFontFromPangoDescription("Adwaita Sans 12").?;
    for ([_]desktop_bus.Report{
        .{ .double_click_seconds = 0.4 },
        .{ .drag_threshold = 5 },
        .{ .scroll_bars = .overlay },
        .{ .ui_font = font },
        .{ .hour_cycle = .h12 },
        .{ .cursor_blink_cycle_seconds = 1.2 },
        .{ .cursor_blinks = true },
    }) |report| try testing.expectEqual(null, session.applyDesktopReport(report));
    session.settings.useKeyRepeat(.ofRate(25, 600));
    try testing.expect(deliverInteractionChanges(&reported, &session.settings.interaction, &inbox));
    try testing.expectEqual(8, inbox.event_count);
    const environment = environmentOf(&inbox);
    try testing.expectEqual(@as(f32, 0.4), environment.double_click_seconds);
    try testing.expectEqual(@as(f32, 5), environment.drag_threshold);
    try testing.expectEqual(zui.ScrollBars.overlay, environment.scroll_bars);
    try testing.expectEqualStrings("Adwaita Sans", environment.ui_font.family());
    try testing.expectEqual(zui.HourCycle.h12, environment.hour_cycle.?);
    try testing.expectEqual(@as(f32, 0.6), environment.caret_blink_seconds);
    try testing.expectEqual(@as(f32, 0.6), environment.key_repeat_delay_seconds);
    try testing.expectEqual(@as(f32, 0.04), environment.key_repeat_interval_seconds);

    _ = session.applyDesktopReport(.{ .cursor_blinks = false });
    inbox = .{};
    try testing.expect(deliverInteractionChanges(&reported, &session.settings.interaction, &inbox));
    try testing.expectEqual(1, inbox.event_count);
    try testing.expectEqual(zui.EnvironmentChange{ .caret_blink_seconds = 0 }, inbox.events[0].environment);
}

test "closing a session keeps a handler the application installed after it, and puts the default back for a signal still its own" {
    var session: Session = undefined;
    try session.open(testing.io, null, .{});
    session.handleTerminationSignals();
    const handled = session.handlesSignal(.TERM) and session.handlesSignal(.INT);
    const application_action: std.posix.Sigaction = .{
        .handler = .{ .handler = struct {
            fn onSignal(_: std.posix.SIG) callconv(.c) void {}
        }.onSignal },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    if (handled) std.posix.sigaction(.TERM, &application_action, null);
    session.close();
    if (!handled) return error.SkipZigTest;

    const default_action: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.DFL }, .mask = std.posix.sigemptyset(), .flags = 0 };
    var after_close: std.posix.Sigaction = undefined;
    std.posix.sigaction(.TERM, &default_action, &after_close);
    try testing.expectEqual(application_action.handler.handler, after_close.handler.handler);
    std.posix.sigaction(.INT, null, &after_close);
    try testing.expectEqual(std.posix.SIG.DFL, after_close.handler.handler);
}
