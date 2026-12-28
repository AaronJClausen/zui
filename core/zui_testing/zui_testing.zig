//! ```zig
//! const Ui = zui.Context(.{ .Text = zui_testing.FixedMetricsText(u16) });
//!
//! test "saving clears the dirty flag" {
//!     var text: zui_testing.FixedMetricsText(u16) = .{};
//!     var ui: Ui = try .init(std.testing.allocator, std.testing.io, &text);
//!     defer ui.deinit(std.testing.allocator);
//!     var driver: zui_testing.Driver(Ui) = .{ .ui = &ui };
//!
//!     var app: App = .{ .dirty = true };
//!     _ = try driver.frame(&app, App.declare, &.{});
//!     _ = try driver.click(&app, App.declare, .of("save"));
//!     try std.testing.expect(!app.dirty);
//! }
//! ```

const std = @import("std");
const zui = @import("zui");
const DescribedViolation = @import("violation.zig").DescribedViolation;

pub const frame_queries = @import("frame_queries.zig");

const misplacement = @import("misplacement.zig");
pub const MisplacementKind = misplacement.MisplacementKind;
pub const MisplacementCounts = misplacement.MisplacementCounts;
pub const Misplacement = misplacement.Misplacement;
pub const findMisplacements = misplacement.findMisplacements;
pub const countMisplacements = misplacement.countMisplacements;
pub const Ink = misplacement.Ink;
pub const GlyphInk = misplacement.GlyphInk;

const late_moves = @import("late_moves.zig");
pub const LateMoveKind = late_moves.LateMoveKind;
pub const LateMove = late_moves.LateMove;
pub const findLateMoves = late_moves.findLateMoves;
pub const LateMoveException = late_moves.LateMoveException;
pub const scrollbar_exceptions = late_moves.scrollbar_exceptions;

pub const CountingAllocator = @import("counting_allocator.zig").CountingAllocator;

pub const expectEach = @import("expect_each.zig").expectEach;

const renderer_conformance = @import("renderer_conformance.zig");
pub const RendererConformance = renderer_conformance.RendererConformance;
pub const RendererError = renderer_conformance.RendererError;
pub const RendererViolation = renderer_conformance.RendererViolation;
pub const renderer_viewport = renderer_conformance.renderer_viewport;
pub const scene_colors = renderer_conformance.scene_colors;
pub const expectRendererConforms = renderer_conformance.expectRendererConforms;
pub const findRendererViolation = renderer_conformance.findRendererViolation;
pub const targetSizeAt = renderer_conformance.targetSizeAt;
pub const largest_reference_target = renderer_conformance.largest_reference_target;

const reference_comparison = @import("reference_comparison.zig");
pub const PixelKind = reference_comparison.PixelKind;
pub const PixelKinds = reference_comparison.PixelKinds;
pub const reference_tolerances = reference_comparison.reference_tolerances;
pub const reference_scales = reference_comparison.reference_scales;
pub const toleranceOf = reference_comparison.toleranceOf;
pub const kindsOf = reference_comparison.kindsOf;
pub const encodedLevels = reference_comparison.encodedLevels;
pub const levelDifference = reference_comparison.levelDifference;

const image_comparison = @import("image_comparison.zig");
pub const ImageComparison = image_comparison.ImageComparison;
pub const DifferingRegion = image_comparison.DifferingRegion;
pub const PixelBounds = image_comparison.PixelBounds;
pub const max_differing_regions = image_comparison.max_differing_regions;
pub const diff_colors = image_comparison.diff_colors;
pub const compareImages = image_comparison.compareImages;

const host_conformance = @import("host_conformance.zig");
pub const HostConformance = host_conformance.HostConformance;
pub const HostError = host_conformance.HostError;
pub const HostViolation = host_conformance.HostViolation;
pub const ServiceScript = host_conformance.ServiceScript;
pub const expectHostConforms = host_conformance.expectHostConforms;
pub const findHostViolation = host_conformance.findHostViolation;
pub const findPacingViolation = host_conformance.findPacingViolation;
const loop_conformance = @import("loop_conformance.zig");
pub const expectPushedHostConforms = loop_conformance.expectPushedHostConforms;
pub const findPushedHostViolation = loop_conformance.findPushedHostViolation;
pub const expectSteppedHostConforms = loop_conformance.expectSteppedHostConforms;
pub const findSteppedHostViolation = loop_conformance.findSteppedHostViolation;

const harness_parts = @import("harness.zig");
pub const RowOrder = harness_parts.RowOrder;
pub const ReadBack = harness_parts.ReadBack;
pub const PolledRecord = harness_parts.PolledRecord;
pub const secondsWaitedFor = harness_parts.secondsWaitedFor;
pub const instantBefore = harness_parts.instantBefore;
pub const titleBarRegions = harness_parts.titleBarRegions;
pub const title_bar_height = harness_parts.title_bar_height;

const snapshot_module = @import("snapshot.zig");
pub const snapshot = snapshot_module.snapshot;
pub const expectSnapshot = snapshot_module.expectSnapshot;
pub const SnapshotPlacement = snapshot_module.SnapshotPlacement;
pub const GlyphCoverage = snapshot_module.GlyphCoverage;
pub const FrameSnapshotHeader = snapshot_module.FrameSnapshotHeader;
pub const writeFrameSnapshot = snapshot_module.writeFrameSnapshot;
pub const SnapshotRegion = snapshot_module.SnapshotRegion;
pub const SnapshotDifference = snapshot_module.SnapshotDifference;
pub const SnapshotDifferences = snapshot_module.SnapshotDifferences;
pub const snapshotDifferences = snapshot_module.snapshotDifferences;
pub const shown_differences = snapshot_module.shown_differences;
pub const expectSnapshotMatches = snapshot_module.expectSnapshotMatches;

/// A text contract without fonts: each byte is `size / 2` wide plus the
/// letter spacing, and `size` tall, so 8×16 at the default size.
pub fn FixedMetricsText(comptime FontId: type) type {
    return struct {
        const Self = @This();

        pub fn zuiMeasure(_: *Self, text: []const u8, key: zui.MeasureKey(FontId)) [2]f32 {
            return .{ @as(f32, @floatFromInt(text.len)) * (key.size / 2 + key.letter_spacing), key.size };
        }
    };
}

/// A content stream a `Driver` draws in place of its producer's thread.
/// After each frame that places the stream, `drawFn` fills one frame of
/// `producer` at that placement, at the driver's clock, and returns the
/// size it drew; a renderer submitted that frame shows it. A ring with no
/// frame free leaves the stream as it was.
pub const StreamDrawing = struct {
    stream: zui.StreamId,
    producer: zui.StreamProducer,
    context: *anyopaque,
    drawFn: *const fn (context: *anyopaque, frame: zui.StreamFrame, placement: zui.StreamPlacement, now: zui.Instant) [2]u32,
};

/// Runs complete frames from events, calling `declare(app, ui)` once a frame.
/// Interaction answers for the previous frame's layout, so a helper that
/// targets an element by id needs it declared in an earlier frame.
/// A context with sources needs them set:
///
/// ```zig
/// var driver: zui_testing.Driver(Ui) = .{ .ui = &ui, .sources = &app.sources };
/// ```
pub fn Driver(comptime Ui: type) type {
    return struct {
        const Self = @This();
        const SourcesPointer = if (Ui.has_sources) ?*Ui.Sources else void;
        const shows_streams = @hasField(Ui.RenderCommand.Payload, "stream");

        /// For `frameDelivering`: null for a source that receives nothing.
        pub const OptionalDeliveries = if (Ui.has_sources) optionalDeliveries(Ui.Deliveries) else void;

        ui: *Ui,
        sources: SourcesPointer = if (Ui.has_sources) null else {},
        viewport: [2]f32 = .{ 800, 600 },
        /// Device steps per layout unit on each axis.
        scale: [2]f32 = .{ 1, 1 },
        now: zui.Instant = .zero,
        frame_interval_ns: u64 = std.time.ns_per_s / 60,
        /// Held for every key and pointer event the driver makes.
        modifiers: zui.Modifiers = .{},
        origin: zui.EventOrigin = .host,
        /// Drawn after each frame that places them; `void` for a context
        /// that declares no streams.
        streams: if (shows_streams) []const StreamDrawing else void = if (shows_streams) &.{} else {},

        /// One frame from `events`: begin, declare, end and release. The
        /// frame stays readable until the next one begins.
        pub fn frame(self: *Self, app: anytype, comptime declare: anytype, events: []const zui.Event) !*const Ui.Frame {
            return self.run(app, declare, events, null);
        }

        /// One frame in which each named source takes its delivery instead
        /// of swapping, and every other source receives nothing. What
        /// producers published stays for the next frame.
        ///
        /// ```zig
        /// _ = try driver.frameDelivering(&app, App.declare, .{ .catalog = .{ .ready = &catalog } });
        /// ```
        pub fn frameDelivering(self: *Self, app: anytype, comptime declare: anytype, deliveries: OptionalDeliveries) !*const Ui.Frame {
            if (!Ui.has_sources) @compileError("zui_testing: frameDelivering needs a context with Config.Sources");
            var all: Ui.Deliveries = undefined;
            inline for (@typeInfo(Ui.Deliveries).@"struct".fields) |field| {
                @field(all, field.name) = @field(deliveries, field.name) orelse nothingDelivered(field.type, field.name);
            }
            return self.run(app, declare, &.{}, &all);
        }

        fn run(self: *Self, app: anytype, comptime declare: anytype, events: []const zui.Event, deliveries: ?*const DeliveriesOrVoid) !*const Ui.Frame {
            self.now = self.now.addNanoseconds(self.frame_interval_ns);
            const params: zui.FrameParams = .{ .now = self.now, .viewport = self.viewport, .scale = self.scale };
            const origin_starts: zui.OriginStarts = switch (self.origin) {
                .host => .{},
                .application => .{ .application = 0 },
                .agent => .{ .application = 0, .agent = 0 },
            };
            if (Ui.has_sources) {
                const sources = self.sources orelse @panic("zui_testing: this Driver's context has sources; set `.sources = &app.sources`");
                self.ui.beginFrame(&.{ .params = params, .events = events, .origin_starts = origin_starts, .deliveries = deliveries }, sources);
            } else {
                self.ui.beginFrame(&.{ .params = params, .events = events, .origin_starts = origin_starts });
            }
            declare(app, self.ui);
            const ended = self.ui.endFrame();
            self.ui.release(ended);
            try ended.diagnostics.check();
            self.drawStreams(ended);
            return ended;
        }

        fn drawStreams(self: *const Self, ended: *const Ui.Frame) void {
            if (!shows_streams) return;
            for (self.streams) |drawing| {
                const placement = placementOf(ended, drawing.stream) orelse continue;
                const stream_frame = drawing.producer.acquire() orelse continue;
                drawing.producer.finish(stream_frame, drawing.drawFn(drawing.context, stream_frame, placement, self.now));
            }
        }

        fn placementOf(ended: *const Ui.Frame, stream: zui.StreamId) ?zui.StreamPlacement {
            for (ended.commands()) |*command| {
                if (command.payload != .stream or command.payload.stream.id != stream) continue;
                if (zui.streamPlacementOf(command, ended.params)) |placement| return placement;
            }
            return null;
        }

        const DeliveriesOrVoid = if (Ui.has_sources) Ui.Deliveries else void;

        /// The point at `fractions` of the element's rectangle in the
        /// previous frame: `.{ 0.5, 0.5 }` is its center.
        pub fn pointOn(self: *const Self, element_id: zui.Id, fractions: [2]f32) error{ElementNotFound}![2]f32 {
            const rect = self.ui.rectOf(element_id) orelse return error.ElementNotFound;
            return .{ rect.x + rect.width * fractions[0], rect.y + rect.height * fractions[1] };
        }

        fn mouseAt(self: *const Self, position: [2]f32) zui.Pointer {
            return .{ .id = .mouse, .kind = .mouse, .position = position, .at = self.now, .modifiers = self.modifiers };
        }

        fn touchAt(self: *const Self, finger: usize, position: [2]f32) zui.Pointer {
            return .{ .id = @enumFromInt(1 + finger), .kind = .touch, .position = position, .at = self.now, .modifiers = self.modifiers };
        }

        fn holding(pointer: zui.Pointer, button: zui.Button) zui.Pointer {
            var held = pointer;
            held.buttons = .of(&.{button});
            return held;
        }

        pub fn hover(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id) !*const Ui.Frame {
            const pointer = self.mouseAt(try self.pointOn(element_id, .{ 0.5, 0.5 }));
            return self.frame(app, declare, &.{.{ .pointer_move = .{ .pointer = pointer } }});
        }

        /// Presses and releases the mouse on the element's center in one
        /// frame, whose declarations see the click.
        pub fn click(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id) !*const Ui.Frame {
            return self.clickAt(app, declare, element_id, .{ 0.5, 0.5 });
        }

        pub fn clickAt(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id, fractions: [2]f32) !*const Ui.Frame {
            return self.clickButtonAt(app, declare, element_id, fractions, .primary);
        }

        /// Clicks `button` on the element's center, with `modifiers` held:
        ///
        /// ```zig
        /// driver.modifiers = .{ .control = true };
        /// _ = try driver.clickButton(&app, App.declare, .indexed("row", 4), .primary); // adds row 4 to the selection
        /// ```
        pub fn clickButton(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id, button: zui.Button) !*const Ui.Frame {
            return self.clickButtonAt(app, declare, element_id, .{ 0.5, 0.5 }, button);
        }

        pub fn clickButtonAt(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id, fractions: [2]f32, button: zui.Button) !*const Ui.Frame {
            const pointer = self.mouseAt(try self.pointOn(element_id, fractions));
            return self.frame(app, declare, &.{
                .{ .pointer_move = .{ .pointer = pointer } },
                .{ .pointer_down = .{ .pointer = holding(pointer, button), .button = button } },
                .{ .pointer_up = .{ .pointer = pointer, .button = button } },
            });
        }

        /// A finger down and up on the element's center in one frame.
        pub fn tap(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id) !*const Ui.Frame {
            const pointer = self.touchAt(0, try self.pointOn(element_id, .{ 0.5, 0.5 }));
            return self.frame(app, declare, &.{
                .{ .pointer_down = .{ .pointer = holding(pointer, .primary) } },
                .{ .pointer_up = .{ .pointer = pointer } },
            });
        }

        /// Presses the mouse at `from`, moves to `to` and releases there,
        /// over three frames. Both are fractions of the element's rectangle
        /// when the drag starts, and may lie outside it:
        ///
        /// ```zig
        /// _ = try driver.drag(&app, App.declare, .indexed("task", 3), .{ 0.5, 0.5 }, .{ 2, 0.5 }); // into the next list
        /// ```
        pub fn drag(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id, from: [2]f32, to: [2]f32) !*const Ui.Frame {
            const start = self.mouseAt(try self.pointOn(element_id, from));
            const end_point = try self.pointOn(element_id, to);
            _ = try self.frame(app, declare, &.{
                .{ .pointer_move = .{ .pointer = start } },
                .{ .pointer_down = .{ .pointer = holding(start, .primary) } },
            });
            const end = self.mouseAt(end_point);
            _ = try self.frame(app, declare, &.{.{ .pointer_move = .{ .pointer = holding(end, .primary) } }});
            return self.frame(app, declare, &.{.{ .pointer_up = .{ .pointer = self.mouseAt(end_point) } }});
        }

        pub const Stroke = struct { from: [2]f32, to: [2]f32 };

        pub const max_fingers = 10;

        /// One finger per stroke, down, moved and lifted together over three
        /// frames:
        ///
        /// ```zig
        /// _ = try driver.dragFingers(&app, App.declare, .of("map"), &.{
        ///     .{ .from = .{ 0.4, 0.5 }, .to = .{ 0.2, 0.5 } },
        ///     .{ .from = .{ 0.6, 0.5 }, .to = .{ 0.8, 0.5 } },
        /// });
        /// ```
        pub fn dragFingers(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id, strokes: []const Stroke) !*const Ui.Frame {
            std.debug.assert(strokes.len <= max_fingers);
            var events: [max_fingers]zui.Event = undefined;
            var ends: [max_fingers][2]f32 = undefined;
            for (strokes, 0..) |stroke, finger| {
                ends[finger] = try self.pointOn(element_id, stroke.to);
                events[finger] = .{ .pointer_down = .{ .pointer = holding(self.touchAt(finger, try self.pointOn(element_id, stroke.from)), .primary) } };
            }
            _ = try self.frame(app, declare, events[0..strokes.len]);
            for (0..strokes.len) |finger| events[finger] = .{ .pointer_move = .{ .pointer = holding(self.touchAt(finger, ends[finger]), .primary) } };
            _ = try self.frame(app, declare, events[0..strokes.len]);
            for (0..strokes.len) |finger| events[finger] = .{ .pointer_up = .{ .pointer = self.touchAt(finger, ends[finger]) } };
            return self.frame(app, declare, events[0..strokes.len]);
        }

        /// Two fingers either side of the element's center move from `from`
        /// to `to` apart, as fractions of its width, over three frames:
        ///
        /// ```zig
        /// _ = try driver.pinch(&app, App.declare, .of("map"), 0.2, 0.4); // the map doubles in size
        /// ```
        pub fn pinch(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id, from: f32, to: f32) !*const Ui.Frame {
            return self.dragFingers(app, declare, element_id, &.{
                .{ .from = .{ 0.5 - from / 2, 0.5 }, .to = .{ 0.5 - to / 2, 0.5 } },
                .{ .from = .{ 0.5 + from / 2, 0.5 }, .to = .{ 0.5 + to / 2, 0.5 } },
            });
        }

        /// Presses and releases each key in order, with `modifiers` held, in as
        /// few frames as `limits.max_events_per_frame` allows.
        pub fn pressKeys(self: *Self, app: anytype, comptime declare: anytype, keys: []const zui.Key) !*const Ui.Frame {
            var events: [Ui.limits.max_events_per_frame]zui.Event = undefined;
            var count: usize = 0;
            for (keys) |key| {
                if (count + 2 > events.len) {
                    _ = try self.frame(app, declare, events[0..count]);
                    count = 0;
                }
                const key_event: zui.KeyEvent = .{ .key = key, .modifiers = self.modifiers, .at = self.now };
                events[count] = .{ .key_down = key_event };
                events[count + 1] = .{ .key_up = key_event };
                count += 2;
            }
            return self.frame(app, declare, events[0..count]);
        }

        /// One step of a directional pad, which a host sends as the arrow key:
        ///
        /// ```zig
        /// _ = try driver.pressDirection(&app, App.declare, .down); // the next row, its ring shown
        /// ```
        pub fn pressDirection(self: *Self, app: anytype, comptime declare: anytype, direction: zui.NavigationDirection) !*const Ui.Frame {
            const key: zui.Key = switch (direction) {
                .left => .left,
                .right => .right,
                .up => .up,
                .down => .down,
            };
            return self.pressKeys(app, declare, &.{key});
        }

        /// Presses Tab, a frame each, until `element_id` has focus, so its
        /// ring shows, unlike after `focus`.
        pub fn tabTo(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id) !*const Ui.Frame {
            for (0..Ui.limits.max_elements) |_| {
                const ended = try self.pressKeys(app, declare, &.{.tab});
                if (self.ui.focused(element_id)) return ended;
            }
            return error.NotInTabOrder;
        }

        /// Delivers `text` in frames of at most `limits.max_text_input_bytes`,
        /// split at character boundaries, so nothing is truncated.
        pub fn typeText(self: *Self, app: anytype, comptime declare: anytype, text: []const u8) !*const Ui.Frame {
            var remaining = text;
            while (true) {
                var chunk_len = @min(remaining.len, Ui.limits.max_text_input_bytes);
                while (chunk_len < remaining.len and isContinuationByte(remaining[chunk_len])) chunk_len -= 1;
                const ended = try self.frame(app, declare, &.{.{ .text = remaining[0..chunk_len] }});
                remaining = remaining[chunk_len..];
                if (remaining.len == 0) return ended;
            }
        }

        /// One frame in which an assistive technology asks `element_id` for
        /// `requested`:
        ///
        /// ```zig
        /// _ = try driver.action(&app, App.declare, .of("volume"), .{ .adjust = 1 });
        /// ```
        pub fn action(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id, requested: zui.Action) !*const Ui.Frame {
            return self.frame(app, declare, &.{.{ .action = .{ .target = element_id.hash, .action = requested } }});
        }

        /// Requests focus and runs the frame it moves in, leaving whether
        /// its ring shows as it was.
        pub fn focus(self: *Self, app: anytype, comptime declare: anytype, element_id: zui.Id) !*const Ui.Frame {
            self.ui.requestFocus(element_id);
            return self.frame(app, declare, &.{});
        }

        /// Applies one relayed record as it was: its parameters, events and
        /// deliveries, which sources take instead of swapping. No loader
        /// runs between replayed frames, so a replay starts no work. The
        /// driver's clock continues from the record's.
        ///
        /// ```zig
        /// for (recording.records()) |*record| _ = try driver.replay(&app, App.declare, record);
        /// ```
        pub fn replay(self: *Self, app: anytype, comptime declare: anytype, record: *const Ui.FrameRecord) !*const Ui.Frame {
            self.now = record.params.now;
            if (Ui.has_sources) {
                const sources = self.sources orelse @panic("zui_testing: this Driver's context has sources; set `.sources = &app.sources`");
                self.ui.beginFrame(record, sources);
            } else {
                self.ui.beginFrame(record);
            }
            declare(app, self.ui);
            const ended = self.ui.endFrame();
            self.ui.release(ended);
            try ended.diagnostics.check();
            self.drawStreams(ended);
            return ended;
        }
    };
}

/// A relay listener that keeps each applied record, in memory reserved by
/// `init`, for `Driver.replay`. A record that does not fit is dropped whole
/// and counted in `dropped`.
///
/// ```zig
/// var recording: zui_testing.Recording(Ui) = try .init(gpa, .{ .records = 600 });
/// defer recording.deinit(gpa);
/// ui.relayTo(recording.listener());
/// ```
pub fn Recording(comptime Ui: type) type {
    return struct {
        const Self = @This();
        const DeliveriesSlice = if (Ui.has_sources) []Ui.Deliveries else void;

        pub const Capacity = struct {
            records: u32,
            events: u32 = 4096,
            borrowed_bytes: u32 = 64 * 1024,
        };

        kept: []Ui.FrameRecord,
        deliveries: DeliveriesSlice,
        events: []zui.Event,
        borrowed_bytes: []u8,
        record_count: usize = 0,
        event_count: usize = 0,
        borrowed_byte_count: usize = 0,
        dropped: u32 = 0,

        pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Self {
            const kept = try gpa.alloc(Ui.FrameRecord, capacity.records);
            errdefer gpa.free(kept);
            const deliveries: DeliveriesSlice = if (Ui.has_sources) try gpa.alloc(Ui.Deliveries, capacity.records) else {};
            errdefer if (Ui.has_sources) gpa.free(deliveries);
            const events = try gpa.alloc(zui.Event, capacity.events);
            errdefer gpa.free(events);
            return .{ .kept = kept, .deliveries = deliveries, .events = events, .borrowed_bytes = try gpa.alloc(u8, capacity.borrowed_bytes) };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            gpa.free(self.borrowed_bytes);
            gpa.free(self.events);
            if (Ui.has_sources) gpa.free(self.deliveries);
            gpa.free(self.kept);
        }

        pub fn listener(self: *Self) Ui.Relay {
            return .{ .context = self, .relayFn = keep };
        }

        pub fn records(self: *const Self) []const Ui.FrameRecord {
            return self.kept[0..self.record_count];
        }

        fn keep(context: *anyopaque, record: *const Ui.FrameRecord) void {
            const self: *Self = @ptrCast(@alignCast(context));
            var bytes_needed: usize = 0;
            for (record.events) |event| bytes_needed += zui.RecordBuilder.borrowedBytes(event).len;
            const fits = self.record_count < self.kept.len and
                record.events.len <= self.events.len - self.event_count and
                bytes_needed <= self.borrowed_bytes.len - self.borrowed_byte_count;
            if (!fits) {
                self.dropped +|= 1;
                return;
            }
            const events = self.events[self.event_count..][0..record.events.len];
            for (record.events, events) |event, *kept_event| {
                kept_event.* = event;
                switch (kept_event.*) {
                    .text => |*text| text.* = self.copy(text.*),
                    .data_dropped => |*drop| drop.items = self.copy(drop.items),
                    .composition => |*composition| composition.text = self.copy(composition.text),
                    .text_edit => |*edit| edit.text = self.copy(edit.text),
                    .environment => |*change| switch (change.*) {
                        .ui_font => |*font| font.family = self.copy(font.family),
                        else => {},
                    },
                    else => {},
                }
            }
            self.event_count += events.len;
            var kept: Ui.FrameRecord = .{ .params = record.params, .events = events, .origin_starts = record.origin_starts };
            if (Ui.has_sources) {
                self.deliveries[self.record_count] = record.deliveries.?.*;
                kept.deliveries = &self.deliveries[self.record_count];
            }
            self.kept[self.record_count] = kept;
            self.record_count += 1;
        }

        fn copy(self: *Self, bytes: []const u8) []const u8 {
            const kept = self.borrowed_bytes[self.borrowed_byte_count..][0..bytes.len];
            @memcpy(kept, bytes);
            self.borrowed_byte_count += bytes.len;
            return kept;
        }
    };
}

fn optionalDeliveries(comptime Deliveries: type) type {
    const fields = @typeInfo(Deliveries).@"struct".fields;
    var names: [fields.len][]const u8 = undefined;
    var types: [fields.len]type = undefined;
    var attributes: [fields.len]std.builtin.Type.StructField.Attributes = undefined;
    for (fields, &names, &types, &attributes) |field, *name, *Type, *attribute| {
        name.* = field.name;
        Type.* = ?field.type;
        attribute.* = .{ .default_value_ptr = &@as(?field.type, null) };
    }
    return @Struct(.auto, null, &names, &types, &attributes);
}

fn nothingDelivered(comptime Delivery: type, comptime source_name: []const u8) Delivery {
    if (Delivery == void) return {};
    if (@typeInfo(Delivery) == .optional) return null;
    switch (@typeInfo(Delivery)) {
        .@"struct", .@"union", .@"enum", .@"opaque" => if (@hasDecl(Delivery, "empty")) return Delivery.empty,
        else => {},
    }
    @compileError("zui_testing: frameDelivering cannot deliver nothing to `" ++ source_name ++ "`, whose Delivery is neither optional nor declares `empty`; give it a delivery");
}

fn isContinuationByte(byte: u8) bool {
    return byte & 0b1100_0000 == 0b1000_0000;
}

pub const CommandError = error{ InvalidBounds, SplitContext, UnbalancedClip, UnbalancedTransform };

pub const Violation = struct {
    kind: CommandError,
    /// `commands.len` for a clip or transform that is never ended.
    command_index: usize,
    reason: []const u8,
};

/// Checks the rules every frame's commands keep, printing the first violation:
/// - bounds are finite and not negative;
/// - clips and transforms are balanced, each ending inside what it began in;
/// - given a frame, each stacking context's commands are contiguous.
///
/// ```zig
/// const frame = ui.endFrame();
/// try zui_testing.checkCommands(frame);
/// ```
pub fn checkCommands(source: anytype) CommandError!void {
    const found = findViolation(source) orelse return;
    std.debug.print("zui_testing.checkCommands: command {d}: {s}\n", .{ found.command_index, found.reason });
    return found.kind;
}

/// `checkCommands` without printing: the first violation, or null.
pub fn findViolation(source: anytype) ?Violation {
    if (comptime !isFrame(@TypeOf(source))) return spanViolation(source);
    const commands = source.commands();
    return spanViolation(commands) orelse splitContextViolation(source, commands);
}

fn isFrame(comptime Source: type) bool {
    const info = @typeInfo(Source);
    if (info != .pointer or info.pointer.size != .one) return false;
    const Pointee = info.pointer.child;
    return @typeInfo(Pointee) == .@"struct" and @hasDecl(Pointee, "commands") and @hasField(Pointee, "element_id");
}

fn splitContextViolation(frame: anytype, commands: anytype) ?Violation {
    const Frame = @typeInfo(@TypeOf(frame)).pointer.child;
    var left: std.StaticBitSet(@typeInfo(@FieldType(Frame, "element_id")).array.len) = .initEmpty();
    var open: [max_nested_contexts]u32 = undefined;
    open[0] = 0;
    var open_count: usize = 1;
    var search_from: u32 = 0;
    for (commands, 0..) |command, index| {
        // A transform is begun again with its declaring element's id, which may lie outside this context.
        if (isTransform(command.payload)) continue;
        // A ghost's element is gone.
        const element = elementWithId(frame, command.id, &search_from) orelse continue;
        const context = contextOf(frame, element);
        while (!encloses(frame, open[open_count - 1], context)) {
            open_count -= 1;
            left.set(open[open_count]);
        }
        var entered: [max_nested_contexts]u32 = undefined;
        var entered_count: usize = 0;
        var inner = context;
        while (inner != open[open_count - 1]) : (inner = enclosingContext(frame, inner)) {
            if (left.isSet(inner)) return .{ .kind = error.SplitContext, .command_index = index, .reason = "a stacking context's commands come again after those of a context outside it" };
            if (entered_count == entered.len or open_count + entered_count == open.len) return null;
            entered[entered_count] = inner;
            entered_count += 1;
        }
        while (entered_count != 0) {
            entered_count -= 1;
            open[open_count] = entered[entered_count];
            open_count += 1;
        }
    }
    return null;
}

const max_nested_contexts = 256;

fn isTransform(payload: anytype) bool {
    return switch (payload) {
        inline else => |_, kind| comptime std.mem.eql(u8, @tagName(kind), "transform_begin") or std.mem.eql(u8, @tagName(kind), "transform_end"),
    };
}

/// Commands come in runs per element, so the search resumes at the last match.
fn elementWithId(frame: anytype, id: u64, search_from: *u32) ?u32 {
    const count: u32 = @intCast(frame.element_count);
    for (0..count) |step| {
        const element: u32 = @intCast((search_from.* + step) % count);
        if (frame.element_id[element] != id) continue;
        search_from.* = element;
        return element;
    }
    return null;
}

fn contextOf(frame: anytype, element: u32) u32 {
    var current = element;
    while (current != 0 and !frame.flags[current].floating and !frame.flags[current].isolate) current = frame.parent[current];
    return current;
}

fn enclosingContext(frame: anytype, context: u32) u32 {
    if (frame.flags[context].floating and frame.floatingOf(@intCast(context)).stack == .frame) return 0;
    return contextOf(frame, frame.parent[context]);
}

fn encloses(frame: anytype, outer: u32, context: u32) bool {
    var inner = context;
    while (true) : (inner = enclosingContext(frame, inner)) {
        if (inner == outer) return true;
        if (inner == 0) return false;
    }
}

fn spanViolation(commands: anytype) ?Violation {
    var opened: OpenedSpans = .{};
    for (commands, 0..) |command, index| {
        const bounds = switch (command.payload) {
            .clip_begin => |clip| clip,
            else => command.bounds,
        };
        for ([_]f32{ bounds.x, bounds.y, bounds.width, bounds.height }) |value| {
            if (!std.math.isFinite(value)) return .{ .kind = error.InvalidBounds, .command_index = index, .reason = "a bound is not finite" };
        }
        if (bounds.width < 0 or bounds.height < 0) return .{ .kind = error.InvalidBounds, .command_index = index, .reason = "the size is negative" };
        switch (command.payload) {
            .clip_begin => if (!opened.begin(.clip)) return .{ .kind = error.UnbalancedClip, .command_index = index, .reason = "clips and transforms nest deeper than zui_testing checks" },
            .clip_end => switch (opened.end()) {
                .clip => {},
                .transform => return .{ .kind = error.UnbalancedClip, .command_index = index, .reason = "clip_end inside a transform begun after its clip_begin" },
                .nothing => return .{ .kind = error.UnbalancedClip, .command_index = index, .reason = "clip_end without clip_begin" },
            },
            inline else => |_, kind| if (comptime std.mem.eql(u8, @tagName(kind), "transform_begin")) {
                if (!opened.begin(.transform)) return .{ .kind = error.UnbalancedTransform, .command_index = index, .reason = "clips and transforms nest deeper than zui_testing checks" };
            } else if (comptime std.mem.eql(u8, @tagName(kind), "transform_end")) switch (opened.end()) {
                .transform => {},
                .clip => return .{ .kind = error.UnbalancedTransform, .command_index = index, .reason = "transform_end inside a clip begun after its transform_begin" },
                .nothing => return .{ .kind = error.UnbalancedTransform, .command_index = index, .reason = "transform_end without transform_begin" },
            },
        }
    }
    return switch (opened.end()) {
        .nothing => null,
        .clip => .{ .kind = error.UnbalancedClip, .command_index = commands.len, .reason = "a clip_begin is never ended" },
        .transform => .{ .kind = error.UnbalancedTransform, .command_index = commands.len, .reason = "a transform_begin is never ended" },
    };
}

const OpenedSpans = struct {
    const Span = enum(u1) { clip, transform };
    const capacity = 4096;

    kinds: std.StaticBitSet(capacity) = .initEmpty(),
    depth: usize = 0,

    fn begin(self: *OpenedSpans, span: Span) bool {
        if (self.depth == capacity) return false;
        self.kinds.setValue(self.depth, span == .transform);
        self.depth += 1;
        return true;
    }

    const Ended = enum { nothing, clip, transform };

    fn end(self: *OpenedSpans) Ended {
        if (self.depth == 0) return .nothing;
        self.depth -= 1;
        return if (self.kinds.isSet(self.depth)) .transform else .clip;
    }
};

/// How a source's items survive between swaps, for `expectSourceConforms`.
pub const SourceOrder = enum {
    /// Every item not refused arrives once, in its producer's order.
    every_item,
    /// Each producer's items arrive in order with gaps, and its last arrives.
    newest_only,
};

pub const SourceConformance = struct {
    /// Runs the producers, concurrently when it can.
    io: std.Io,
    /// One when the harness declares `single_producer`.
    producers: u32 = 4,
    items_per_producer: u32 = 1000,
    seed: u64 = 0,
    /// The suite fails instead of running past this.
    deadline_seconds: i64 = 60,
};

const max_spins_between_publishes = 64;
const max_spins_between_swaps = 256;

/// The item `producer` publishes as its `sequence`th.
pub fn sourceItem(producer: u32, sequence: u32) u64 {
    return @as(u64, producer) << 32 | sequence;
}

/// Stresses `Source` with concurrent producers and random swaps, checking
/// each delivery, its injection, every wake and every item against `order`.
///
/// `harness` is a pointer to a value that declares:
/// - `pub const order: zui_testing.SourceOrder`, and optionally
///   `pub const single_producer = true`;
/// - `fn publish(self, source: *Source, item: u64, last: bool, waker: zui.Waker) error{Full}!void`,
///   called from the producers, which never retry a refused item;
/// - `fn delivered(self, delivery: *const Source.Delivery, items: []u64) []u64`,
///   the items a delivery carries;
/// - `fn expectViewShows(self, view: Source.View, delivery: *const Source.Delivery) !void`;
/// - optionally `fn prepare(self, source: *Source, waker: zui.Waker, conformance: SourceConformance) void`,
///   called before the producers start, and
///   `fn declare(self, view: Source.View) void`, called for both each frame.
///
/// ```zig
/// test "Latest conforms" {
///     var harness: LatestHarness = .{};
///     try zui_testing.expectSourceConforms(zui_async.Latest(u64), &harness, .{ .io = std.testing.io });
/// }
/// ```
pub fn expectSourceConforms(comptime Source: type, harness: anytype, conformance: SourceConformance) !void {
    const violation = try findSourceViolation(Source, harness, conformance) orelse return;
    std.debug.print("zui_testing.expectSourceConforms: {s} {s}\n", .{ @typeName(Source), violation.description() });
    return violation.kind;
}

pub const SourceError = error{ LostWake, UnknownItem, ItemOutOfOrder, InjectDiffers, Timeout, ItemLost, NewestLost, RefusalsUnreported, TooManyWakes };

pub const SourceViolation = DescribedViolation(SourceError);

/// `expectSourceConforms` without printing: the first violation, or null.
pub fn findSourceViolation(comptime Source: type, harness: anytype, conformance: SourceConformance) !?SourceViolation {
    const Harness = @typeInfo(@TypeOf(harness)).pointer.child;
    const order: SourceOrder = Harness.order;
    const producer_count: u32 = if (@hasDecl(Harness, "single_producer") and Harness.single_producer) 1 else conformance.producers;
    const gpa = std.testing.allocator;

    const Shared = struct {
        harness: @TypeOf(harness),
        source: *Source,
        items_per_producer: u32,
        seed: u64,
        wakes: std.atomic.Value(u32) = .init(0),
        finished_producers: std.atomic.Value(u32) = .init(0),
        refused: []std.atomic.Value(u32),

        fn wake(context: *anyopaque) void {
            const shared: *@This() = @ptrCast(@alignCast(context));
            _ = shared.wakes.fetchAdd(1, .acq_rel);
        }

        fn waker(shared: *@This()) zui.Waker {
            return .{ .context = shared, .wakeFn = wake };
        }

        fn produce(shared: *@This(), producer: u32) void {
            var pacing: std.Random.DefaultPrng = .init(shared.seed +% producer);
            for (0..shared.items_per_producer) |sequence| {
                for (0..pacing.random().uintLessThan(u32, max_spins_between_publishes)) |_| std.atomic.spinLoopHint();
                const last = sequence + 1 == shared.items_per_producer;
                shared.harness.publish(shared.source, sourceItem(producer, @intCast(sequence)), last, shared.waker()) catch {
                    _ = shared.refused[producer].fetchAdd(1, .monotonic);
                };
            }
            _ = shared.finished_producers.fetchAdd(1, .release);
        }
    };

    const source = try gpa.create(Source);
    defer gpa.destroy(source);
    source.* = .{};
    const replica = try gpa.create(Source);
    defer gpa.destroy(replica);
    replica.* = .{};
    const delivery = try gpa.create(Source.Delivery);
    defer gpa.destroy(delivery);
    const replayed = try gpa.create(Source.Delivery);
    defer gpa.destroy(replayed);
    const item_count = producer_count * conformance.items_per_producer;
    const items_buffer = try gpa.alloc(u64, item_count);
    defer gpa.free(items_buffer);
    const replayed_buffer = try gpa.alloc(u64, item_count);
    defer gpa.free(replayed_buffer);
    const refused = try gpa.alloc(std.atomic.Value(u32), producer_count);
    defer gpa.free(refused);
    @memset(refused, .init(0));
    const arrived = try gpa.alloc(u32, producer_count);
    defer gpa.free(arrived);
    @memset(arrived, 0);
    const last_arrived = try gpa.alloc(?u32, producer_count);
    defer gpa.free(last_arrived);
    @memset(last_arrived, null);

    var shared: Shared = .{ .harness = harness, .source = source, .items_per_producer = conformance.items_per_producer, .seed = conformance.seed, .refused = refused };
    if (@hasDecl(Harness, "prepare")) {
        var prepared = conformance;
        prepared.producers = producer_count;
        harness.prepare(source, shared.waker(), prepared);
    }

    const io = conformance.io;
    var group: std.Io.Group = .init;
    for (0..producer_count) |producer| {
        group.concurrent(io, Shared.produce, .{ &shared, @as(u32, @intCast(producer)) }) catch {
            group.async(io, Shared.produce, .{ &shared, @as(u32, @intCast(producer)) });
        };
    }

    var prng: std.Random.DefaultPrng = .init(conformance.seed);
    const random = prng.random();
    const started = std.Io.Clock.awake.now(io);
    var swaps: u32 = 0;
    var refusals_reported: u64 = 0;
    var frame_number: u64 = 0;
    var wakes_before_last_swap: u32 = 0;
    const outcome: anyerror!?SourceViolation = frames: while (true) {
        const producers_finished = shared.finished_producers.load(.acquire) == producer_count;
        if (swaps > 0 and producers_finished and source.zuiPending() and shared.wakes.load(.acquire) == wakes_before_last_swap) {
            break .init(error.LostWake, "is pending, but nothing woke the host since the last swap", .{});
        }
        wakes_before_last_swap = shared.wakes.load(.acquire);
        source.zuiSwap();
        swaps += 1;
        if (@hasDecl(Source, "zuiRefusedCount")) refusals_reported += source.zuiRefusedCount();

        source.zuiDelivery(delivery);
        const items = harness.delivered(delivery, items_buffer);
        for (items) |item| {
            const producer: u32 = @intCast(item >> 32);
            const sequence: u32 = @truncate(item);
            if (producer >= producer_count or sequence >= conformance.items_per_producer) {
                break :frames .init(error.UnknownItem, "delivered {x}, which no producer published", .{item});
            }
            if (last_arrived[producer]) |previous| if (sequence <= previous) {
                break :frames .init(error.ItemOutOfOrder, "delivered producer {d}'s item {d} after its item {d}", .{ producer, sequence, previous });
            };
            last_arrived[producer] = sequence;
            arrived[producer] += 1;
        }
        harness.expectViewShows(source.zuiView(), delivery) catch |err| break err;

        replica.zuiInject(delivery);
        replica.zuiDelivery(replayed);
        const replayed_items = harness.delivered(replayed, replayed_buffer);
        if (!std.mem.eql(u64, items, replayed_items)) {
            break .init(error.InjectDiffers, "delivered {d} items, and injecting them reproduced {d}", .{ items.len, replayed_items.len });
        }
        harness.expectViewShows(replica.zuiView(), delivery) catch |err| break err;

        if (@hasDecl(Harness, "declare")) {
            harness.declare(source.zuiView());
            harness.declare(replica.zuiView());
        }
        const info: zui.EndFrameInfo = .{ .frame_number = frame_number, .frames_in_flight = 2 };
        if (@hasDecl(Source, "zuiEndFrame")) {
            source.zuiEndFrame(info);
            replica.zuiEndFrame(info);
        }
        frame_number += 1;

        if (producers_finished and !source.zuiPending()) break null;
        if (started.durationTo(std.Io.Clock.awake.now(io)).toSeconds() > conformance.deadline_seconds) {
            break .init(error.Timeout, "still had items to swap after {d} s", .{conformance.deadline_seconds});
        }
        for (0..random.uintLessThan(u32, max_spins_between_swaps)) |_| std.atomic.spinLoopHint();
    };
    // Producers never wait, so they finish whatever the reader did.
    group.await(io) catch {};
    if (try outcome) |violation| return violation;

    var refusals: u64 = 0;
    for (0..producer_count) |producer| {
        const producer_refused = refused[producer].load(.monotonic);
        refusals += producer_refused;
        switch (order) {
            .every_item => if (arrived[producer] + producer_refused != conformance.items_per_producer) {
                return .init(error.ItemLost, "delivered {d} and refused {d} of producer {d}'s {d} items", .{ arrived[producer], producer_refused, producer, conformance.items_per_producer });
            },
            .newest_only => if (last_arrived[producer] != conformance.items_per_producer - 1) {
                return .init(error.NewestLost, "never delivered producer {d}'s last item", .{producer});
            },
        }
    }
    if (refusals_reported != refusals) {
        return .init(error.RefusalsUnreported, "refused {d} publishes and reported {d}", .{ refusals, refusals_reported });
    }
    const wakes = shared.wakes.load(.acquire);
    if (wakes > swaps + 1) {
        return .init(error.TooManyWakes, "woke the host {d} times for {d} swaps", .{ wakes, swaps });
    }
    return null;
}

const TestText = FixedMetricsText(u16);
const TestUi = zui.Context(.{
    .limits = .{ .max_elements = 64, .max_text_bytes = 1024, .max_render_commands = 128, .state_slots = 64, .measure_cache_entries = 64 },
    .Text = TestText,
});

const Counter = struct {
    count: u32 = 0,

    const ids = zui.ids(.{ "panel", "increment" });

    fn declare(counter: *Counter, ui: *TestUi) void {
        if (ui.clicked(ids.increment)) counter.count += 1;
        ui.open(.{ .id = ids.panel, .decoration = .{ .background = .rgb(0x202020) }, .layout = .{ .padding = .all(8), .child_gap = 4 } });
        ui.box(.{ .id = ids.increment, .interactive = true, .decoration = .{ .background = .rgba(0x3366ff80), .corner_radius = .all(4) }, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(20) } } });
        ui.text("Add", .{ .color = .white });
        ui.close();
    }
};

fn initTestUi(text: *TestText) !TestUi {
    return .init(std.testing.allocator, std.testing.io, text);
}

test "the driver clicks by id" {
    var text_contract: TestText = .{};
    var ui = try initTestUi(&text_contract);
    defer ui.deinit(std.testing.allocator);
    var driver: Driver(TestUi) = .{ .ui = &ui };

    var counter: Counter = .{};
    try std.testing.expectError(error.ElementNotFound, driver.click(&counter, Counter.declare, Counter.ids.increment));
    _ = try driver.frame(&counter, Counter.declare, &.{});
    _ = try driver.click(&counter, Counter.declare, Counter.ids.increment);
    try std.testing.expectEqual(@as(u32, 1), counter.count);
    _ = try driver.clickAt(&counter, Counter.declare, Counter.ids.panel, .{ 0.95, 0.5 });
    try std.testing.expectEqual(@as(u32, 1), counter.count);
}

test "snapshots name the ids they are given" {
    var text_contract: TestText = .{};
    var ui = try initTestUi(&text_contract);
    defer ui.deinit(std.testing.allocator);
    var driver: Driver(TestUi) = .{ .ui = &ui };

    var counter: Counter = .{};
    const frame = try driver.frame(&counter, Counter.declare, &.{});
    try checkCommands(frame);
    try expectSnapshot(frame.commands(), frame.textDecorations(), Counter.ids,
        \\rectangle id=panel x=0 y=0 w=84 h=36 color=#202020
        \\rectangle id=increment x=8 y=8 w=40 h=20 color=#3366ff80 radius=4
        \\text x=52 y=8 w=24 h=16 size=16 color=#ffffff "Add"
        \\
    );
    try expectSnapshot(frame.commands(), frame.textDecorations(), .{ .panel = Counter.ids.panel },
        \\rectangle id=panel x=0 y=0 w=84 h=36 color=#202020
        \\rectangle x=8 y=8 w=40 h=20 color=#3366ff80 radius=4
        \\text x=52 y=8 w=24 h=16 size=16 color=#ffffff "Add"
        \\
    );
}

test "snapshots write an image's handle, tint and corner radius" {
    const Command = zui.Context(.{ .limits = .{ .max_elements = 8 }, .ImageHandle = u32 }).RenderCommand;
    const commands = [_]Command{
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 1, .payload = .{ .image = .{ .handle = 7 } } },
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 2, .payload = .{ .image = .{ .handle = 8, .tint = .rgba(0xff800080), .corner_radius = .all(4) } } },
    };
    try expectSnapshot(&commands, &.{}, .{},
        \\image x=0 y=0 w=8 h=8 handle=7
        \\image x=0 y=0 w=8 h=8 handle=8 tint=#ff800080 radius=4
        \\
    );
}

test "snapshots write a gradient's ends and angle and a shadow's offset, blur and spread" {
    const Command = zui.Context(.{ .limits = .{ .max_elements = 8 }, .commands = .initMany(&.{ .gradient, .shadow }) }).RenderCommand;
    const commands = [_]Command{
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 1, .payload = .{ .shadow = .{ .color = .rgba(0x00000060), .offset = .{ 0, 4 }, .blur = 12, .spread = 2, .corner_radius = .all(4) } } },
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 1, .payload = .{ .shadow = .{ .color = .white } } },
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 1, .payload = .{ .gradient = .{ .from = .rgb(0x3a1c71), .to = .rgb(0xffaf7b), .angle = 1.5 } } },
    };
    try expectSnapshot(&commands, &.{}, .{},
        \\shadow x=0 y=0 w=8 h=8 color=#00000060 offset=0,4 blur=12 spread=2 radius=4
        \\shadow x=0 y=0 w=8 h=8 color=#ffffff
        \\gradient x=0 y=0 w=8 h=8 from=#3a1c71 to=#ffaf7b angle=1.5
        \\
    );
}

test "snapshots write a backdrop blur's radius as its blur, beside its tint and corners" {
    const Command = zui.Context(.{ .limits = .{ .max_elements = 8 }, .commands = .initOne(.backdrop_blur) }).RenderCommand;
    const commands = [_]Command{
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 1, .payload = .{ .backdrop_blur = .{ .radius = 12, .tint = .rgba(0xffffff40), .corner_radius = .all(4) } } },
    };
    try expectSnapshot(&commands, &.{}, .{},
        \\backdrop_blur x=0 y=0 w=8 h=8 blur=12 tint=#ffffff40 radius=4
        \\
    );
}

test "snapshots write a material's handle beside its fallback and corners" {
    const Command = zui.Context(.{ .limits = .{ .max_elements = 8 }, .commands = .initOne(.material), .MaterialHandle = enum(u8) { frosted_glass } }).RenderCommand;
    const commands = [_]Command{
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 1, .payload = .{ .material = .{ .handle = .frosted_glass, .fallback = .rgb(0x202830), .corner_radius = .all(4) } } },
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 1, .payload = .{ .material = .{ .handle = .frosted_glass, .fallback = .transparent } } },
    };
    try expectSnapshot(&commands, &.{}, .{},
        \\material x=0 y=0 w=8 h=8 handle=frosted_glass fallback=#202830 radius=4
        \\material x=0 y=0 w=8 h=8 handle=frosted_glass fallback=#00000000
        \\
    );
}

test "snapshots write what a transform changes from its defaults, and its end alone" {
    const Command = zui.Context(.{ .limits = .{ .max_elements = 8 }, .commands = .initOne(.transform) }).RenderCommand;
    const bounds: zui.Rect = .{ .width = 8, .height = 8 };
    const commands = [_]Command{
        .{ .bounds = bounds, .id = 1, .payload = .{ .transform_begin = .{ .translation = .{ 2, -3 }, .scale = .{ 2, 1 }, .rotation = 0.5, .origin = .{ 0, 1 } } } },
        .{ .bounds = bounds, .id = 1, .payload = .{ .transform_begin = .{} } },
        .{ .bounds = bounds, .id = 1, .payload = .transform_end },
        .{ .bounds = bounds, .id = 1, .payload = .transform_end },
    };
    try expectSnapshot(&commands, &.{}, .{},
        \\transform_begin x=0 y=0 w=8 h=8 translate=2,-3 scale=2,1 rotate=0.5 origin=0,1
        \\transform_begin x=0 y=0 w=8 h=8
        \\transform_end
        \\transform_end
        \\
    );
}

test "typeText splits long input at UTF-8 boundaries" {
    const Recorder = struct {
        received: [512]u8 = undefined,
        len: usize = 0,
        frames: usize = 0,

        fn declare(recorder: *@This(), ui: *TestUi) void {
            const typed = ui.typedText();
            @memcpy(recorder.received[recorder.len..][0..typed.len], typed);
            recorder.len += typed.len;
            recorder.frames += 1;
        }
    };
    var text_contract: TestText = .{};
    var ui = try initTestUi(&text_contract);
    defer ui.deinit(std.testing.allocator);
    var driver: Driver(TestUi) = .{ .ui = &ui };

    const text = "é" ** 200;
    var recorder: Recorder = .{};
    _ = try driver.typeText(&recorder, Recorder.declare, text);
    try std.testing.expectEqualStrings(text, recorder.received[0..recorder.len]);
    try std.testing.expectEqual(@as(usize, 2), recorder.frames);
}

test "the driver taps and drags with several fingers" {
    const Pad = struct {
        taps: u32 = 0,
        pressed_together: bool = false,

        fn declare(pad: *@This(), ui: *TestUi) void {
            if (ui.clicked(.of("pad"))) pad.taps += 1;
            if (ui.pressed(.of("pad")) and ui.pressed(.of("other"))) pad.pressed_together = true;
            ui.open(.{ .layout = .{ .child_gap = 10 } });
            ui.box(.{ .id = .of("pad"), .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(40) } } });
            ui.box(.{ .id = .of("other"), .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(40) } } });
            ui.close();
        }
    };
    var text_contract: TestText = .{};
    var ui = try initTestUi(&text_contract);
    defer ui.deinit(std.testing.allocator);
    var driver: Driver(TestUi) = .{ .ui = &ui };

    var pad: Pad = .{};
    _ = try driver.frame(&pad, Pad.declare, &.{});
    _ = try driver.tap(&pad, Pad.declare, .of("pad"));
    try std.testing.expectEqual(@as(u32, 1), pad.taps);
    _ = try driver.dragFingers(&pad, Pad.declare, .of("pad"), &.{
        .{ .from = .{ 0.5, 0.5 }, .to = .{ 0.5, 0.5 } },
        .{ .from = .{ 1.75, 0.5 }, .to = .{ 1.75, 0.5 } },
    });
    try std.testing.expect(pad.pressed_together);
    try std.testing.expectEqual(@as(u32, 2), pad.taps);
}

test "the driver pinches an element that zooms" {
    const Map = struct {
        zoom: f32 = 1,

        fn declare(map: *@This(), ui: *TestUi) void {
            if (ui.manipulation(.of("map"))) |moved| map.zoom *= moved.scale;
            ui.box(.{ .id = .of("map"), .gestures = .{ .pan = .both, .zoom = true }, .layout = .{ .sizing = .{ .width = .fixed(400), .height = .fixed(300) } } });
        }
    };
    var text_contract: TestText = .{};
    var ui = try initTestUi(&text_contract);
    defer ui.deinit(std.testing.allocator);
    var driver: Driver(TestUi) = .{ .ui = &ui };

    var map: Map = .{};
    _ = try driver.frame(&map, Map.declare, &.{});
    _ = try driver.pinch(&map, Map.declare, .of("map"), 0.2, 0.4);
    try std.testing.expectApproxEqAbs(@as(f32, 2), map.zoom, 1e-5);
}

test "the driver drags an item between two lists, out of one that scrolls by dragging" {
    const Board = struct {
        const Task = struct { number: u8 };

        lists: [2][8]u8 = .{ .{ 1, 2, 3, 4, 5, 6, 0, 0 }, .{ 7, 0, 0, 0, 0, 0, 0, 0 } },
        counts: [2]usize = .{ 6, 1 },

        fn declare(board: *@This(), ui: *TestUi) void {
            var moved: ?struct { task: Task, to: usize } = null;
            ui.open(.{ .layout = .{ .child_gap = 50 } });
            for (0..2) |list| {
                const pan: zui.Gestures.Pan = if (list == 0) .vertical else .none;
                ui.open(.{ .id = .indexed("list", list), .scroll = .{}, .gestures = .{ .pan = pan }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(200), .height = .fixed(300) } } });
                for (board.lists[list][0..board.counts[list]]) |number| {
                    const task: zui.Id = .indexed("task", number);
                    ui.open(.{ .id = task, .gestures = .{ .drag = true }, .layout = .{ .sizing = .{ .width = .fixed(200), .height = .fixed(60) } } });
                    if (ui.dragging(task)) |drag| {
                        ui.startDrag(task, Task{ .number = number });
                        ui.box(.{ .floating = .{ .offset = drag.translation, .capture = false }, .layout = .{ .sizing = .{ .width = .fixed(200), .height = .fixed(60) } } });
                    }
                    ui.close();
                }
                ui.close();
                if (ui.dropped(.indexed("list", list), Task)) |task| moved = .{ .task = task, .to = list };
            }
            ui.close();
            if (moved) |drop| board.move(drop.task.number, drop.to);
        }

        fn move(board: *@This(), number: u8, to: usize) void {
            for (&board.lists, &board.counts) |*list, *count| {
                const index = std.mem.indexOfScalar(u8, list[0..count.*], number) orelse continue;
                std.mem.copyForwards(u8, list[index .. count.* - 1], list[index + 1 .. count.*]);
                count.* -= 1;
            }
            board.lists[to][board.counts[to]] = number;
            board.counts[to] += 1;
        }
    };
    var text_contract: TestText = .{};
    var ui = try initTestUi(&text_contract);
    defer ui.deinit(std.testing.allocator);
    var driver: Driver(TestUi) = .{ .ui = &ui };

    var board: Board = .{};
    _ = try driver.frame(&board, Board.declare, &.{});
    _ = try driver.drag(&board, Board.declare, .indexed("task", 1), .{ 0.5, 0.5 }, .{ 0.5, -0.5 });
    try std.testing.expectEqual([2]f32{ 0, 60 }, ui.scrollOffset(.indexed("list", 0)));
    try std.testing.expectEqual(@as(usize, 6), board.counts[0]);

    _ = try driver.drag(&board, Board.declare, .indexed("task", 3), .{ 0.5, 0.5 }, .{ 2, 0.5 });
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 4, 5, 6 }, board.lists[0][0..board.counts[0]]);
    try std.testing.expectEqualSlices(u8, &.{ 7, 3 }, board.lists[1][0..board.counts[1]]);

    _ = try driver.drag(&board, Board.declare, .indexed("task", 7), .{ 0.5, 0.5 }, .{ -1, 0.5 });
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 4, 5, 6, 7 }, board.lists[0][0..board.counts[0]]);
    try std.testing.expectEqualSlices(u8, &.{3}, board.lists[1][0..board.counts[1]]);
}

test "findViolation rejects broken command lists" {
    const Command = TestUi.RenderCommand;
    const rect: zui.Rect = .{ .width = 10, .height = 10 };
    const fill: Command.Payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } };

    try checkCommands(&[_]Command{ .{ .bounds = rect, .id = 1, .payload = .{ .clip_begin = rect } }, .{ .bounds = rect, .id = 1, .payload = .clip_end } });
    try expectViolation(error.UnbalancedClip, 1, &.{.{ .bounds = rect, .id = 1, .payload = .{ .clip_begin = rect } }});
    try expectViolation(error.UnbalancedClip, 0, &.{.{ .bounds = rect, .id = 1, .payload = .clip_end }});
    try expectViolation(error.InvalidBounds, 0, &.{.{ .bounds = .{ .width = -1 }, .id = 1, .payload = fill }});
    try expectViolation(error.InvalidBounds, 0, &.{.{ .bounds = .{ .x = std.math.nan(f32) }, .id = 1, .payload = fill }});
}

const FloatingPanel = struct {
    const ids = zui.ids(.{ "page", "panel", "part", "content" });

    fn declare(_: *FloatingPanel, ui: *TestUi) void {
        const square: zui.Layout = .{ .sizing = .{ .width = .fixed(20), .height = .fixed(20) } };
        ui.box(.{ .id = ids.page, .decoration = .{ .background = .black }, .layout = square });
        ui.open(.{ .id = ids.panel, .decoration = .{ .background = .white }, .floating = .{ .z = 1 }, .layout = square });
        ui.box(.{ .id = ids.part, .decoration = .{ .background = .black }, .floating = .{ .z = -1 }, .layout = square });
        ui.box(.{ .id = ids.content, .decoration = .{ .background = .white }, .layout = square });
        ui.close();
    }
};

test "given the frame, findViolation rejects a stacking context whose commands are split" {
    var text_contract: TestText = .{};
    var ui = try initTestUi(&text_contract);
    defer ui.deinit(std.testing.allocator);
    var driver: Driver(TestUi) = .{ .ui = &ui };

    var panel: FloatingPanel = .{};
    const frame = try driver.frame(&panel, FloatingPanel.declare, &.{});
    try checkCommands(frame);
    const painted = frame.commands();
    try std.testing.expectEqual(4, painted.len);
    try std.testing.expectEqual(FloatingPanel.ids.page.hash, painted[0].id);

    var split: [4]TestUi.RenderCommand = .{ painted[1], painted[0], painted[2], painted[3] };
    const found = splitContextViolation(frame, &split) orelse return error.TestExpectedViolation;
    try std.testing.expectEqual(error.SplitContext, found.kind);
    try std.testing.expectEqual(2, found.command_index);

    split = .{ painted[0], painted[2], painted[1], painted[3] };
    try std.testing.expectEqual(null, splitContextViolation(frame, &split));
}

test "findViolation rejects transforms that are not ended, or not ended inside what they began in" {
    const Command = zui.Context(.{ .limits = .{ .max_elements = 8 }, .commands = .initOne(.transform) }).RenderCommand;
    const rect: zui.Rect = .{ .width = 10, .height = 10 };
    const begin_clip: Command = .{ .bounds = rect, .id = 1, .payload = .{ .clip_begin = rect } };
    const end_clip: Command = .{ .bounds = rect, .id = 1, .payload = .clip_end };
    const begin_transform: Command = .{ .bounds = rect, .id = 1, .payload = .{ .transform_begin = .{ .rotation = 1 } } };
    const end_transform: Command = .{ .bounds = rect, .id = 1, .payload = .transform_end };

    try checkCommands(&[_]Command{ begin_transform, begin_clip, end_clip, end_transform });
    try checkCommands(&[_]Command{ begin_clip, begin_transform, end_transform, end_clip });
    const cases = [_]struct { commands: []const Command, kind: CommandError, at: usize }{
        .{ .commands = &.{begin_transform}, .kind = error.UnbalancedTransform, .at = 1 },
        .{ .commands = &.{end_transform}, .kind = error.UnbalancedTransform, .at = 0 },
        .{ .commands = &.{ begin_transform, begin_clip, end_transform, end_clip }, .kind = error.UnbalancedTransform, .at = 2 },
        .{ .commands = &.{ begin_clip, begin_transform, end_clip, end_transform }, .kind = error.UnbalancedClip, .at = 2 },
    };
    for (cases) |case| {
        const found = findViolation(case.commands) orelse return error.TestExpectedViolation;
        try std.testing.expectEqual(case.kind, found.kind);
        try std.testing.expectEqual(case.at, found.command_index);
    }
}

fn expectViolation(kind: CommandError, command_index: usize, commands: []const TestUi.RenderCommand) !void {
    const found = findViolation(commands) orelse return error.TestExpectedViolation;
    try std.testing.expectEqual(kind, found.kind);
    try std.testing.expectEqual(command_index, found.command_index);
}

/// A spin-locked queue: the plainest source that conforms.
fn LockedQueue(comptime loses_items: bool) type {
    return struct {
        const Self = @This();
        const capacity = 64;

        pub const Delivery = struct {
            items: [capacity]u64 = undefined,
            len: usize = 0,

            pub const empty: Delivery = .{};

            fn slice(self: *const Delivery) []const u64 {
                return self.items[0..self.len];
            }
        };
        pub const View = *const Delivery;

        lock: std.atomic.Mutex = .unlocked,
        published: Delivery = .{},
        refused: u32 = 0,
        pending: std.atomic.Value(bool) = .init(false),
        front: Delivery = .{},

        fn acquire(self: *Self) void {
            while (!self.lock.tryLock()) std.atomic.spinLoopHint();
        }

        fn publish(self: *Self, item: u64) error{Full}!zui.Wake {
            self.acquire();
            defer self.lock.unlock();
            if (self.published.len == capacity) {
                self.refused += 1;
                return error.Full;
            }
            if (!(loses_items and item % 10 == 3)) {
                self.published.items[self.published.len] = item;
                self.published.len += 1;
            }
            return if (self.pending.swap(true, .monotonic)) .already_pending else .needed;
        }

        pub fn zuiSwap(self: *Self) void {
            self.acquire();
            defer self.lock.unlock();
            self.front = self.published;
            self.published.len = 0;
            self.pending.store(false, .monotonic);
        }

        pub fn zuiView(self: *Self) View {
            return &self.front;
        }

        pub fn zuiDelivery(self: *const Self, delivery: *Delivery) void {
            delivery.* = self.front;
        }

        pub fn zuiInject(self: *Self, delivery: *const Delivery) void {
            self.front = delivery.*;
        }

        pub fn zuiPending(self: *const Self) bool {
            return self.pending.load(.monotonic);
        }

        pub fn zuiRefusedCount(self: *Self) u32 {
            self.acquire();
            defer self.lock.unlock();
            defer self.refused = 0;
            return self.refused;
        }
    };
}

fn QueueHarness(comptime Queue: type) type {
    return struct {
        pub const order: SourceOrder = .every_item;

        pub fn publish(_: *@This(), queue: *Queue, item: u64, _: bool, waker: zui.Waker) error{Full}!void {
            waker.wakeIf(try queue.publish(item));
        }

        pub fn delivered(_: *@This(), delivery: *const Queue.Delivery, items: []u64) []u64 {
            @memcpy(items[0..delivery.len], delivery.slice());
            return items[0..delivery.len];
        }

        pub fn expectViewShows(_: *@This(), view: Queue.View, delivery: *const Queue.Delivery) !void {
            try std.testing.expectEqualSlices(u64, delivery.slice(), view.slice());
        }
    };
}

test "a source that conforms passes the suite, with threads and on a single-threaded Io" {
    var harness: QueueHarness(LockedQueue(false)) = .{};
    try expectSourceConforms(LockedQueue(false), &harness, .{ .io = std.testing.io, .items_per_producer = 500 });
    var single_threaded: std.Io.Threaded = .init_single_threaded;
    try expectSourceConforms(LockedQueue(false), &harness, .{ .io = single_threaded.io(), .items_per_producer = 500 });
}

test "a source that loses items fails the suite" {
    var harness: QueueHarness(LockedQueue(true)) = .{};
    var single_threaded: std.Io.Threaded = .init_single_threaded;
    const violation = (try findSourceViolation(LockedQueue(true), &harness, .{ .io = single_threaded.io(), .producers = 1, .items_per_producer = 20 })).?;
    try std.testing.expectEqual(error.ItemLost, violation.kind);
    try std.testing.expectEqualStrings("delivered 18 and refused 0 of producer 0's 20 items", violation.description());
}

const QueueSources = struct {
    first: LockedQueue(false) = .{},
    second: LockedQueue(false) = .{},
};
const SourcesUi = zui.Context(.{ .limits = .{ .max_elements = 8 }, .Sources = QueueSources });

const QueueReader = struct {
    sources: QueueSources = .{},
    first: []const u64 = &.{},
    second: []const u64 = &.{},

    fn declare(reader: *QueueReader, ui: *SourcesUi) void {
        reader.first = ui.source(.first).slice();
        reader.second = ui.source(.second).slice();
    }
};

test "the driver swaps the application's sources, or delivers what a test names" {
    var ui: SourcesUi = try .init(std.testing.allocator, std.testing.io);
    defer ui.deinit(std.testing.allocator);
    var reader: QueueReader = .{};
    var driver: Driver(SourcesUi) = .{ .ui = &ui, .sources = &reader.sources };

    _ = try reader.sources.first.publish(1);
    _ = try reader.sources.second.publish(2);
    _ = try driver.frame(&reader, QueueReader.declare, &.{});
    try std.testing.expectEqualSlices(u64, &.{1}, reader.first);
    try std.testing.expectEqualSlices(u64, &.{2}, reader.second);

    _ = try reader.sources.second.publish(3);
    var delivered: LockedQueue(false).Delivery = .{ .len = 2 };
    delivered.items[0..2].* = .{ 7, 8 };
    _ = try driver.frameDelivering(&reader, QueueReader.declare, .{ .first = delivered });
    try std.testing.expectEqualSlices(u64, &.{ 7, 8 }, reader.first);
    try std.testing.expectEqualSlices(u64, &.{}, reader.second);

    _ = try driver.frame(&reader, QueueReader.declare, &.{});
    try std.testing.expectEqualSlices(u64, &.{}, reader.first);
    try std.testing.expectEqualSlices(u64, &.{3}, reader.second);
}

test "a recorded session replays to what each source delivered, and its typed text" {
    var ui: SourcesUi = try .init(std.testing.allocator, std.testing.io);
    defer ui.deinit(std.testing.allocator);
    var reader: QueueReader = .{};
    var driver: Driver(SourcesUi) = .{ .ui = &ui, .sources = &reader.sources };
    var recording: Recording(SourcesUi) = try .init(std.testing.allocator, .{ .records = 4 });
    defer recording.deinit(std.testing.allocator);
    ui.relayTo(recording.listener());

    var seen_items: [3][2][4]u64 = undefined;
    var seen_counts: [3][2]usize = undefined;
    for (0..3) |index| {
        _ = try reader.sources.first.publish(index);
        if (index == 1) _ = try reader.sources.second.publish(10);
        _ = try driver.frame(&reader, QueueReader.declare, &.{.{ .text = "typed" }});
        for ([_][]const u64{ reader.first, reader.second }, &seen_items[index], &seen_counts[index]) |items, *storage, *count| {
            @memcpy(storage[0..items.len], items);
            count.* = items.len;
        }
    }
    ui.relayTo(null);
    try std.testing.expectEqual(3, recording.records().len);
    try std.testing.expectEqual(0, recording.dropped);

    var replayed_ui: SourcesUi = try .init(std.testing.allocator, std.testing.io);
    defer replayed_ui.deinit(std.testing.allocator);
    var replayed: QueueReader = .{};
    var replay_driver: Driver(SourcesUi) = .{ .ui = &replayed_ui, .sources = &replayed.sources };
    _ = try replayed.sources.first.publish(99);
    for (recording.records(), seen_items, seen_counts) |*record, items, counts| {
        _ = try replay_driver.replay(&replayed, QueueReader.declare, record);
        try std.testing.expectEqualStrings("typed", replayed_ui.typedText());
        try std.testing.expectEqualSlices(u64, items[0][0..counts[0]], replayed.first);
        try std.testing.expectEqualSlices(u64, items[1][0..counts[1]], replayed.second);
    }
    try std.testing.expectEqual(recording.records()[2].params.now, replay_driver.now);
}

test "a recording drops a record that does not fit, whole" {
    var text_contract: TestText = .{};
    var ui = try initTestUi(&text_contract);
    defer ui.deinit(std.testing.allocator);
    var driver: Driver(TestUi) = .{ .ui = &ui };
    var recording: Recording(TestUi) = try .init(std.testing.allocator, .{ .records = 4, .borrowed_bytes = 4 });
    defer recording.deinit(std.testing.allocator);
    ui.relayTo(recording.listener());
    var counter: Counter = .{};
    _ = try driver.frame(&counter, Counter.declare, &.{.{ .text = "fits" }});
    _ = try driver.frame(&counter, Counter.declare, &.{.{ .text = "too long" }});
    _ = try driver.frame(&counter, Counter.declare, &.{});
    try std.testing.expectEqual(2, recording.records().len);
    try std.testing.expectEqual(1, recording.dropped);
    try std.testing.expectEqualStrings("fits", recording.records()[0].events[0].text);
}

test {
    _ = snapshot_module;
    _ = renderer_conformance;
    _ = host_conformance;
    _ = loop_conformance;
}

test {
    _ = @import("tests.zig");
}
