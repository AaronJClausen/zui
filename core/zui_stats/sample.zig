const std = @import("std");
const zui = @import("zui");

/// How many of `zui.Limit`'s fields a sample has room for.
pub const limit_room = 25;
/// How many of `zui.TraceZone`'s fields a detailed sample has room for.
pub const zone_room = 28;

comptime {
    checkRooms(std.enums.values(zui.Limit).len, std.enums.values(zui.TraceZone).len);
}

/// Fails to compile when a sample lacks room for this many limits or zones.
pub fn checkRooms(comptime limits: usize, comptime zones: usize) void {
    if (limits > limit_room) @compileError(std.fmt.comptimePrint("zui_stats: a sample has room for {d} limits, but zui.Limit has {d}; raise limit_room and format_version", .{ limit_room, limits }));
    if (zones > zone_room) @compileError(std.fmt.comptimePrint("zui_stats: a sample has room for {d} zones, but zui.TraceZone has {d}; raise zone_room and format_version", .{ zone_room, zones }));
}

/// One frame of one window: raw clock readings at each phase's edge, and what
/// `zui_app` knows of the frame.
pub const BasicSample = extern struct {
    /// `Frame.number`.
    frame: u64,
    /// Before `beginFrame`.
    began: u64,
    /// After `beginFrame`.
    begun: u64,
    /// After `zuiDeclare`.
    declared: u64,
    /// After `endFrame`.
    ended: u64,
    /// After `zuiObserve`.
    observed: u64,
    /// After the frame's submit, or its entry into the render thread's queue.
    handed_over: u64,
    /// After `zuiLoader`.
    loaded: u64,
    /// The record's `now`.
    now_ns: u64,
    /// The instant of `NextFrame.at`, else 0.
    next_at_ns: u64,
    first_dropped_id: u64,
    window: u32,
    /// The display's frame interval, saturating; 0 when unknown.
    refresh_ns: u32,
    /// The window's last finished `zuiSubmit`, saturating; 0 before one.
    submit_ticks: u32,
    /// `Control.wakes` at this frame.
    wakes: u32,
    elements: u32,
    commands: u32,
    /// The window's calls of the text contract so far, wrapping.
    texts_measured: u32,
    /// Events in the record.
    events: u32,
    dropped_events: u32,
    dropped_text_bytes: u32,
    /// A bit for each `zui.Limit`, by its position.
    exceeded: u32,
    refused_publishes: u32,
    duplicate_ids: u32,
    reason: FrameReason,
    next: NextKind,
    flags: Flags,
    missing_icons: u8,
    /// A bit for each `zui.OptionalCommand`.
    lowered: u16,
    /// A bit for each `zui.CornerShape`.
    lowered_corner_shapes: u16,
    /// By a `zui.Limit`'s position; 0 past the last.
    needed: [limit_room]u32,
};

/// A `BasicSample` with each zone's time and the renderer's statistics.
pub const DetailedSample = extern struct {
    basic: BasicSample,
    /// By a `zui.TraceZone`'s position, saturating; 0 for one that did not run.
    zone_ticks: [zone_room]u32,
    renderer_submit_ticks: u32,
    renderer_submit_ticks_per_second: u32,
    glyph_atlas_overflows: u32,
    layer_overflows: u32,
};

/// Why a frame ran: the first that holds, in this order.
pub const FrameReason = enum(u8) {
    /// The window has drawn no frame.
    first,
    /// The window's surface came back, or is attached again after a failed frame.
    redrawn,
    /// The record has events.
    input,
    /// A new viewport, scale or zoom.
    resized,
    output_format,
    /// A source had something not yet swapped.
    source,
    /// The last frame asked for the next display frame.
    requested,
    /// The instant the last frame asked for came due.
    timer,
    /// A wait ended for none of these, with one window.
    host,
    /// A source lacks `zuiPending`, so every turn draws.
    unjudged,
    _,
};

/// What a frame's `zui.NextFrame` asked for.
pub const NextKind = enum(u8) { immediately, next_display_frame, at, on_event, _ };

pub const Flags = packed struct(u8) {
    unbalanced: bool = false,
    clamped_colors: bool = false,
    sorted_whole_frame: bool = false,
    unordered_contexts: bool = false,
    zones_timed: bool = false,
    submits_on_render_thread: bool = false,
    _: u2 = 0,
};

/// The sample a build at this level writes.
pub fn Sample(comptime at: zui.StatsLevel) type {
    return SampleOf("Sample", at);
}

pub fn SampleOf(comptime asked_by: []const u8, comptime at: zui.StatsLevel) type {
    return switch (at) {
        .basic => BasicSample,
        .detailed => DetailedSample,
        else => @compileError("zui_stats: " ++ asked_by ++ " takes .basic or .detailed, got " ++
            if (std.enums.tagName(zui.StatsLevel, at)) |name| "." ++ name else "a level without a name"),
    };
}
