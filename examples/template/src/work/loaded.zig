const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");

/// Plain data, copied into the UI's frame.
pub const Entries = struct {
    names: [8][]const u8,
    count: usize,

    pub fn slice(entries: *const Entries) []const []const u8 {
        return entries.names[0..entries.count];
    }
};

pub const Source = zui_async.Task(anyerror!Entries, .{});

pub const Work = struct {
    wanted: bool = true,

    pub fn refresh(work: *Work) void {
        work.wanted = true;
    }

    pub fn start(work: *Work, source: *Source, group: *std.Io.Group, io: std.Io, waker: zui.Waker) void {
        if (!work.wanted) return;
        const run = source.begin(waker) catch return;
        work.wanted = false;
        group.async(io, Source.publishing(fetch), .{ run, .{io} });
    }
};

/// Off the UI thread: read the file or call the service here.
fn fetch(io: std.Io) anyerror!Entries {
    try io.sleep(.fromMilliseconds(400), .awake);
    return .{ .names = .{ "First entry", "Second entry", "Third entry", "", "", "", "", "" }, .count = 3 };
}
