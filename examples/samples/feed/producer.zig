const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const Entry = @import("entries.zig").Entry;
const Level = @import("entries.zig").Level;

pub const Connection = enum { connecting, connected, failed };

/// What the producer hands to the UI, read with `ui.source(.name)`.
pub const Sources = struct {
    /// Only the newest state counts.
    connection: zui_async.Latest(Connection) = .{},
    /// Every entry counts, in order; one that finds the stream full is dropped.
    entries: zui_async.Stream(Entry, .{ .capacity = 64 }) = .{},
};

/// What the UI asks of the producer. `start` runs between frames; the UI only writes down what it wants.
pub const Work = struct {
    pub const Pace = struct { connect_ms: i64 = 800, entry_ms: i64 = 250 };

    pace: Pace = .{},
    wanted: bool = true,
    unavailable: bool = false,
    outage_requested: std.atomic.Value(bool) = .init(false),
    next_number: u32 = 1,

    pub fn reconnect(work: *Work) void {
        work.wanted = true;
    }

    /// Makes the producer lose its connection, as a network does.
    pub fn simulateOutage(work: *Work) void {
        work.outage_requested.store(true, .release);
    }

    pub fn start(work: *Work, sources: *Sources, group: *std.Io.Group, io: std.Io, waker: zui.Waker) void {
        if (!work.wanted) return;
        work.wanted = false;
        work.outage_requested.store(false, .release);
        group.concurrent(io, produce, .{ work, sources, io, waker }) catch {
            work.unavailable = true;
        };
    }
};

/// Off the UI thread until the connection is lost or the app closes: read the socket here.
fn produce(work: *Work, sources: *Sources, io: std.Io, waker: zui.Waker) std.Io.Cancelable!void {
    waker.wakeIf(sources.connection.publish(.connecting));
    try io.sleep(.fromMilliseconds(work.pace.connect_ms), .awake);
    waker.wakeIf(sources.connection.publish(.connected));
    while (!work.outage_requested.load(.acquire)) {
        const wake = sources.entries.publish(entryNumbered(work.next_number)) catch .already_pending;
        waker.wakeIf(wake);
        work.next_number += 1;
        try io.sleep(.fromMilliseconds(work.pace.entry_ms), .awake);
    }
    waker.wakeIf(sources.connection.publish(.failed));
}

const services = [_][]const u8{ "orders", "payments", "search", "mailer" };

fn entryNumbered(number: u32) Entry {
    const level: Level = if (number % 7 == 0) .failure else if (number % 3 == 0) .warning else .info;
    var message: [Entry.message_capacity]u8 = undefined;
    const text = std.fmt.bufPrint(&message, "{s}: {s} {d}", .{
        services[number % services.len],
        switch (level) {
            .info => "request served",
            .warning => "slow response",
            .failure => "request failed",
        },
        number,
    }) catch unreachable;
    return .init(number, level, text);
}
