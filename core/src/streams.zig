const std = @import("std");
const style = @import("style.zig");
const surface = @import("surface.zig");
const sources = @import("sources.zig");
const input = @import("input.zig");
const FrameParams = @import("record.zig").FrameParams;

/// Names a content stream: pixels drawn on another schedule than the UI's,
/// which `ui.stream` shows. Given by the renderer that made the stream, and
/// never given twice in a run.
pub const StreamId = enum(u32) { _ };

pub const StreamProducerKind = enum { gpu, cpu, other_process_gpu, other_process_cpu };

/// The layer the system composites a stream as, below or above zui's own
/// pixels.
pub const StreamLayer = enum { none, below, above };

/// What a renderer's `zuiMakeStream` makes a stream from.
///
/// ```zig
/// const minimap = try renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 512, 512 }, .waker = host.zuiWaker() });
/// ```
pub const StreamOptions = struct {
    producer: StreamProducerKind,
    /// The largest frame it draws, which its memory is reserved for.
    max_pixel_size: [2]u32,
    /// Frames kept: one shown, the rest finished or being drawn. A producer
    /// on the GPU needs three more than the frames it leaves queued there,
    /// or it draws over each before it is finished and shown.
    ring: u8 = 4,
    /// Asks for a layer the system composites.
    layer: StreamLayer = .none,
    /// Every pixel it draws has alpha 1, which a layer below needs.
    opaque_pixels: bool = false,
    format: surface.OutputFormat = .sdr,
    /// The host's. A finished frame wakes it, at most once between two
    /// frames zui draws of the stream, so an idle UI shows it.
    waker: ?sources.Waker = null,
};

/// What an element declares: the stream, and the layer it may be here.
pub const StreamHandle = struct { id: StreamId, layer: StreamLayer };

pub const StreamError = error{ TooManyStreams, RingOutOfRange, TooLarge, Unsupported, OutOfMemory, DeviceLost };

/// What `ui.stream` declares.
pub const Stream = struct {
    handle: StreamHandle,
    /// In layout units. A `fit` element takes this size, as an image does
    /// its own.
    natural_size: ?[2]f32 = null,
    /// Each at most half the shorter side, however large declared.
    corner_radius: style.CornerRadius = .zero,
    /// Drawn as `round` by a renderer whose `zui_corner_shapes` lacks it.
    corner_shape: style.CornerShape = .round,
};

/// A rectangle in a surface's pixels, from its top-left.
pub const PixelRect = struct { origin: [2]i32 = .{ 0, 0 }, size: [2]u32 = .{ 0, 0 } };

pub const StreamPlacementPath = enum { texture, layer_below, layer_above };

/// The first reason a stream is not a layer in a frame; `none` when it is
/// one.
pub const StreamNotLayer = enum { none, not_asked, no_layer_free, corners, transformed, effect, covered, in_popup, second_element };

/// Where a frame shows a stream, which its producer draws by.
pub const StreamPlacement = struct {
    stream: StreamId,
    /// The declaring element's id hash.
    element: u64,
    /// The element's box, snapped, without its transforms.
    bounds: PixelRect,
    /// The part of `bounds` shown, inside every clip around it.
    clip: PixelRect,
    /// The frame's scale times its zoom, times how far the transforms
    /// around the element stretch it.
    scale: f32,
    /// What fills `bounds` pixel for pixel: its size times the transforms'
    /// stretch, rounded up.
    pixel_size: [2]u32,
    path: StreamPlacementPath,
    not_layer: StreamNotLayer = .none,
};

/// The placement of a frame's `stream` command, which a renderer publishes
/// to the stream's producer; null for a second element showing the same
/// stream, whose producer draws at the first's size.
///
/// ```zig
/// .stream => if (zui.streamPlacementOf(command, frame.params)) |placement| publish(placement),
/// ```
pub fn streamPlacementOf(command: anytype, params: FrameParams) ?StreamPlacement {
    const stream = command.payload.stream;
    if (stream.not_layer == .second_element) return null;
    const pixels_per_unit: [2]f32 = .{ params.scale[0] * params.zoom, params.scale[1] * params.zoom };
    const bounds = pixelRectOf(command.bounds, pixels_per_unit);
    return .{
        .stream = stream.id,
        .element = command.id,
        .bounds = bounds,
        .clip = pixelRectOf(stream.clip, pixels_per_unit),
        .scale = @max(pixels_per_unit[0], pixels_per_unit[1]) * stream.stretch,
        .pixel_size = .{ stretched(bounds.size[0], stream.stretch), stretched(bounds.size[1], stream.stretch) },
        .path = stream.path,
        .not_layer = stream.not_layer,
    };
}

fn pixelRectOf(rect: style.Rect, pixels_per_unit: [2]f32) PixelRect {
    const left = std.math.lossyCast(i32, @round(rect.x * pixels_per_unit[0]));
    const top = std.math.lossyCast(i32, @round(rect.y * pixels_per_unit[1]));
    const right = std.math.lossyCast(i32, @round((rect.x + rect.width) * pixels_per_unit[0]));
    const bottom = std.math.lossyCast(i32, @round((rect.y + rect.height) * pixels_per_unit[1]));
    return .{ .origin = .{ left, top }, .size = .{ std.math.lossyCast(u32, right -| left), std.math.lossyCast(u32, bottom -| top) } };
}

/// A rotation's stretch is 1 give or take a rounding error, which must not
/// ask for another pixel.
fn stretched(side: u32, stretch: f32) u32 {
    const rounding_slack = 1.0 / 64.0;
    return std.math.lossyCast(u32, @ceil(@as(f32, @floatFromInt(side)) * stretch - rounding_slack));
}

/// The producer's side of a stream, given by the renderer's
/// `zuiStreamProducer` and used on one thread of the producer's. No call
/// waits for the UI, and it is used no more once the stream is destroyed.
///
/// ```zig
/// while (game.running()) {
///     const placement = minimap.placement() orelse continue;
///     const frame = minimap.acquire() orelse continue;
///     game.drawMinimap(frame.pixels.bytes, frame.pixels.stride, placement.pixel_size);
///     minimap.finish(frame, placement.pixel_size);
/// }
/// minimap.close();
/// ```
pub const StreamProducer = struct {
    context: *anyopaque,
    calls: *const Calls,

    pub const Calls = struct {
        placement: *const fn (context: *anyopaque) ?StreamPlacement,
        acquire: *const fn (context: *anyopaque) ?StreamFrame,
        finish: *const fn (context: *anyopaque, frame: StreamFrame, drawn: [2]u32) void,
        close: *const fn (context: *anyopaque) void,
    };

    /// A producer of no stream: it is never placed and never given a frame.
    pub const none: StreamProducer = .{ .context = @ptrCast(@constCast(&NoStream.calls)), .calls = &NoStream.calls };

    /// Where the newest frame submitted shows the stream; null when it
    /// shows it nowhere.
    pub fn placement(self: StreamProducer) ?StreamPlacement {
        return self.calls.placement(self.context);
    }

    /// Where to draw next; null when every frame of the ring is held.
    pub fn acquire(self: StreamProducer) ?StreamFrame {
        return self.calls.acquire(self.context);
    }

    /// Makes `frame` the newest, its first `drawn` pixels from the
    /// top-left the ones shown.
    pub fn finish(self: StreamProducer, frame: StreamFrame, drawn: [2]u32) void {
        self.calls.finish(self.context, frame, drawn);
    }

    /// Ends the producing; the element keeps the last frame finished.
    pub fn close(self: StreamProducer) void {
        self.calls.close(self.context);
    }
};

const NoStream = struct {
    const calls: StreamProducer.Calls = .{ .placement = placement, .acquire = acquire, .finish = finish, .close = close };

    fn placement(_: *anyopaque) ?StreamPlacement {
        return null;
    }
    fn acquire(_: *anyopaque) ?StreamFrame {
        return null;
    }
    fn finish(_: *anyopaque, _: StreamFrame, _: [2]u32) void {}
    fn close(_: *anyopaque) void {}
};

/// What a producer draws one frame into.
pub const StreamFrame = union(enum) {
    /// Rows from the top, `stride` bytes apart, each pixel sRGB-encoded red,
    /// green, blue and straight alpha, a byte each.
    pixels: struct { bytes: []u8, stride: u32 },
    /// The graphics API's texture, and the fence and value its last pass
    /// signals.
    texture: NativeStreamTexture,
    /// The child surface the host placed for the stream's layer, to present
    /// to.
    layer: surface.Surface,
};

/// The API's own objects, as integers: a pointer, a Vulkan handle or an
/// OpenGL name.
pub const NativeStreamTexture = struct { texture: u64, fence: u64, value: u64 };

/// What a producer in another process is sent: the shared region, the
/// fence, then each texture of the ring.
pub const StreamExport = struct {
    handles: [18]OsHandle,
    count: u8,

    pub fn slice(self: *const StreamExport) []const OsHandle {
        return self.handles[0..self.count];
    }
};

/// A file descriptor, or a Windows `HANDLE`.
pub const OsHandle = union(enum) { fd: i32, windows: usize };

/// How a renderer shows a stream: as a layer the system composites, from a
/// texture its producer drew on the renderer's device or in another
/// process, or from pixels it copies.
pub const StreamPath = enum { layer, texture_on_device, texture_across_processes, pixels_copied };

/// `.initMany(&.{ .texture_on_device, .pixels_copied })`
pub const StreamPaths = std.EnumSet(StreamPath);

/// Why a stream was made on its texture path and not an earlier one;
/// `first` when it is the first.
pub const StreamPathReason = enum { first, cpu_producer, device_shares_nothing, device_shares_within_only, other_adapter };

/// How a stream is shown and how its producer is doing.
pub const StreamReport = struct {
    /// Its texture path, chosen when it was made.
    path: StreamPath,
    reason: StreamPathReason,
    frames_finished: u64 = 0,
    /// Times every frame of its ring was held.
    acquires_refused: u32 = 0,
    producer_lost: bool = false,
};

/// What breaks a rule of `paths`, worded to follow the name of the set it
/// breaks; null when every rule holds.
pub fn streamPathsMistake(comptime paths: StreamPaths) ?[]const u8 {
    if (paths.contains(.layer) and paths.count() == 1) return "includes .layer but no texture path, which a stream takes when its element cannot be a layer";
    if (paths.contains(.texture_across_processes) and !paths.contains(.texture_on_device)) return "includes .texture_across_processes but not .texture_on_device, whose ring and fences it shares";
    return null;
}

/// An event as it was applied, and the elements it was for, by id hash.
pub const DeliveredEvent = struct {
    event: input.Event,
    /// The topmost element under its pointer, or 0.
    over: u64,
    /// The element its pointer pressed, or for a key or text the focused
    /// one, or 0.
    held_by: u64,
};

/// One frame's input for a stream's element, in order: the pointer events
/// over it or pressed on it, and the key and text events while it is
/// focused.
///
/// ```zig
/// var events = ui.streamInput(.of("minimap"));
/// while (events.next()) |event| game.minimap_input.push(event);
/// ```
pub const StreamInput = struct {
    events: []const DeliveredEvent = &.{},
    element: u64 = 0,
    /// From the window to the element's own units.
    from_window: style.Affine = .identity,
    origin: [2]f32 = .{ 0, 0 },
    pixels_per_unit: f32 = 1,
    next_index: usize = 0,

    /// The next event, its position in layout units from the element's
    /// top-left.
    pub fn next(self: *StreamInput) ?input.Event {
        while (self.next_index < self.events.len) {
            const delivered = &self.events[self.next_index];
            self.next_index += 1;
            if (delivered.over != self.element and delivered.held_by != self.element) continue;
            var event = delivered.event;
            switch (event) {
                .pointer_down, .pointer_up => |*change| change.pointer.position = self.toElement(change.pointer.position),
                .pointer_move => |*move| move.pointer.position = self.toElement(move.pointer.position),
                .wheel => |*wheel| wheel.position = self.toElement(wheel.position),
                .os_gesture => |*gesture| gesture.position = self.toElement(gesture.position),
                else => {},
            }
            return event;
        }
        return null;
    }

    /// What takes an event's position into the placement's pixels, its
    /// `pixel_size`.
    pub fn pixelsPerUnit(self: *const StreamInput) f32 {
        return self.pixels_per_unit;
    }

    fn toElement(self: *const StreamInput, position: [2]f32) [2]f32 {
        const inside = self.from_window.apply(position);
        return .{ inside[0] - self.origin[0], inside[1] - self.origin[1] };
    }
};
