const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");

/// What a content stream's producer and the thread that submits tell each
/// other besides the frames themselves: where the stream is shown, that a
/// frame is finished, and how the producer is doing. No call waits for the
/// other thread.
///
/// ```zig
/// // The thread that submits:
/// if (link.placeIn(surface.window, id, frame.commands(), frame.params)) sample(ring.holdNewest());
/// // The producer's:
/// ring.finish(index);
/// link.frameFinished();
/// ```
pub const ProducerLink = struct {
    waker: ?zui.Waker = null,
    wake_is_pending: std.atomic.Value(bool) = .init(false),
    closed: std.atomic.Value(bool) = .init(false),
    frames_finished: std.atomic.Value(usize) = .init(0),
    acquires_refused: std.atomic.Value(u32) = .init(0),
    placement: zui_async.Latest(?zui.StreamPlacement) = .{},
    /// The window whose last frame placed it.
    placed_in: ?zui.WindowId = null,

    /// Submitting thread. Publishes where `commands`, the frame about to be
    /// drawn into `window`, shows the stream; false when it does not. The
    /// newest frame is held after this, so a frame finished later wakes the
    /// submitter again.
    pub fn placeIn(link: *ProducerLink, window: zui.WindowId, id: zui.StreamId, commands: anytype, params: zui.FrameParams) bool {
        const Command = @typeInfo(@TypeOf(commands)).pointer.child;
        const placement = if (@hasField(Command.Payload, "stream")) placementIn(commands, params, id) else null;
        if (placement) |placed| {
            _ = link.placement.publish(placed);
            link.placed_in = window;
            _ = link.wake_is_pending.swap(false, .acq_rel);
            return true;
        }
        if (link.placed_in == window) {
            _ = link.placement.publish(null);
            link.placed_in = null;
        }
        return false;
    }

    fn placementIn(commands: anytype, params: zui.FrameParams, id: zui.StreamId) ?zui.StreamPlacement {
        for (commands) |*command| {
            if (command.payload != .stream or command.payload.stream.id != id) continue;
            if (zui.streamPlacementOf(command, params)) |placement| return placement;
        }
        return null;
    }

    /// Submitting thread. Wakes the submitter for a frame this one could
    /// not show.
    pub fn wakeAgain(link: *const ProducerLink) void {
        if (link.waker) |waker| waker.wake();
    }

    /// Submitting thread.
    pub fn report(link: *const ProducerLink, path: zui.StreamPath, reason: zui.StreamPathReason) zui.StreamReport {
        return .{
            .path = path,
            .reason = reason,
            .frames_finished = link.frames_finished.load(.monotonic),
            .acquires_refused = link.acquires_refused.load(.monotonic),
        };
    }

    /// Producer thread.
    pub fn newestPlacement(link: *ProducerLink) ?zui.StreamPlacement {
        link.placement.zuiSwap();
        return link.placement.zuiView().get() orelse null;
    }

    /// Producer thread.
    pub fn frameFinished(link: *ProducerLink) void {
        _ = link.frames_finished.fetchAdd(1, .monotonic);
        const waker = link.waker orelse return;
        if (!link.wake_is_pending.swap(true, .acq_rel)) waker.wake();
    }

    /// Producer thread.
    pub fn acquireRefused(link: *ProducerLink) void {
        _ = link.acquires_refused.fetchAdd(1, .monotonic);
    }

    /// Either thread.
    pub fn close(link: *ProducerLink) void {
        link.closed.store(true, .monotonic);
    }

    pub fn isClosed(link: *const ProducerLink) bool {
        return link.closed.load(.monotonic);
    }
};
