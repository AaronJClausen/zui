const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_web = @import("zui_web");
const zui_webgl = @import("zui_webgl");
const zui_truetype = @import("zui_truetype");
const zui_tour = @import("zui_tour");

const Tour = zui_tour.App(.{ .Host = zui_web.Host, .Renderer = zui_webgl.Renderer, .Text = zui_truetype.Text, .renderer_name = "WebGL 2" });

pub const std_options = zui_web.worker.std_options;
pub const os = zui_web.worker.os;

const task_threads = 16;

export fn zuiWebRun() void {
    const setup = zui_web.worker.setup(.{ .task_threads = task_threads }) catch |err| return zui_web.worker.fail(err);
    zui_app.runWith(TourInWorker, setup, .{ .title = "zui tour" }) catch |err| zui_web.worker.fail(err);
}

var running_tour: ?*Tour = null;

export fn zuiTourNewestFrameMicroseconds() f64 {
    const tour = running_tour orelse return 0;
    return tour.tour.perf.latest().totalMicroseconds();
}

var text_received: [256]u8 = undefined;
var text_received_len: usize = 0;

export fn zuiTourTextReceivedForCheck() usize {
    return @intFromPtr(&text_received);
}

export fn zuiTourTextReceivedBytesForCheck() usize {
    return text_received_len;
}

var composition_shown: [256]u8 = undefined;
var composition_shown_len: usize = 0;

/// The focused field's composition, as the newest frame declared it.
export fn zuiTourCompositionForCheck() usize {
    return @intFromPtr(&composition_shown);
}

export fn zuiTourCompositionBytesForCheck() usize {
    return composition_shown_len;
}

fn keepCompositionShown(ui: *const Tour.Ui) void {
    const composed = if (ui.composition()) |composition| composition.text else "";
    composition_shown_len = @min(composed.len, composition_shown.len);
    @memcpy(composition_shown[0..composition_shown_len], composed[0..composition_shown_len]);
}

var backgrounds_received: u32 = 0;
var foregrounds_received: u32 = 0;

export fn zuiTourBackgroundsReceivedForCheck() u32 {
    return backgrounds_received;
}

export fn zuiTourForegroundsReceivedForCheck() u32 {
    return foregrounds_received;
}

var redraws_received: u32 = 0;

export fn zuiTourRedrawsReceivedForCheck() u32 {
    return redraws_received;
}

export fn zuiTourRefreshNanosecondsForCheck() f64 {
    const tour = running_tour orelse return 0;
    return @floatFromInt(Tour.Host.zuiFrameClock(tour.host, .main).refresh_ns);
}

export fn zuiTourLastShownFrameNumberForCheck() f64 {
    const tour = running_tour orelse return 0;
    const shown = Tour.Host.zuiFrameClock(tour.host, .main).shown orelse return 0;
    return @floatFromInt(shown.frame);
}

fn keepEventsReceived(record: *const zui.RecordBuilder) void {
    for (record.events()) |event| switch (event) {
        .redraw => redraws_received += 1,
        .lifecycle => |change| switch (change) {
            .background => backgrounds_received += 1,
            .foreground => foregrounds_received += 1,
            else => {},
        },
        .text => |typed| {
            const kept = @min(typed.len, text_received.len - text_received_len);
            @memcpy(text_received[text_received_len..][0..kept], typed[0..kept]);
            text_received_len += kept;
        },
        else => {},
    };
}

const PastedForCheck = zui.ServiceReply(256);

const PastesForCheck = struct {
    newest: ?PastedForCheck = null,

    pub fn publish(self: *PastesForCheck, reply: PastedForCheck) zui.Wake {
        self.newest = reply;
        return .needed;
    }
};

var pastes_for_check: PastesForCheck = .{};
const text_copied_for_check = "zui \u{2713} copied from the worker";

export fn zuiTourCopyForCheck() bool {
    const tour = running_tour orelse return false;
    Tour.Host.zuiClipboard.write(tour.host, text_copied_for_check) catch return false;
    return true;
}

export fn zuiTourPasteForCheck() bool {
    const tour = running_tour orelse return false;
    pastes_for_check.newest = null;
    Tour.Host.zuiClipboard.read(tour.host, .of("check paste"), .of(&pastes_for_check)) catch return false;
    return true;
}

export fn zuiTourPastedForCheck() [*:0]const u8 {
    const State = struct {
        var text: [PastedForCheck.capacity + 1]u8 = undefined;
    };
    const pasted = pastes_for_check.newest orelse return "";
    if (pasted.kind != .clipboard_text) return if (pasted.kind == .failed) @tagName(pasted.failure) else @tagName(pasted.kind);
    @memcpy(State.text[0..pasted.len], pasted.text());
    State.text[pasted.len] = 0;
    return State.text[0..pasted.len :0];
}

const TourInWorker = struct {
    pub const Host = Tour.Host;
    pub const Renderer = Tour.Renderer;
    pub const Text = Tour.Text;

    tour: Tour,
    sources: *zui_tour.Sources,

    pub fn init(app: *TourInWorker, start: zui_app.Start(TourInWorker)) !void {
        app.sources = &app.tour.tour.sources;
        try app.tour.init(Tour.startOf(start));
        // `SteppedIo`'s clock stands still during a turn, so the strip would show 0 µs.
        app.tour.stopwatch = .{ .clock = zui_web.worker.millisecondsNow };
        running_tour = &app.tour;
    }

    pub fn deinit(app: *TourInWorker) void {
        running_tour = null;
        app.tour.deinit();
    }

    pub fn zuiRecord(app: *TourInWorker, record: *zui.RecordBuilder) void {
        keepEventsReceived(record);
        app.tour.zuiRecord(record);
    }

    pub fn zuiDeclare(app: *TourInWorker, ui: *Tour.Ui) void {
        keepCompositionShown(ui);
        app.tour.zuiDeclare(ui);
    }

    pub fn zuiObserve(app: *TourInWorker, ui: *const Tour.Ui, frame: *const Tour.Ui.Frame) void {
        app.tour.zuiObserve(ui, frame);
    }

    pub fn zuiLoader(app: *TourInWorker, ui: *const Tour.Ui, io: std.Io) void {
        app.tour.zuiLoader(ui, io);
    }
};
