const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const zui_widgets = @import("zui_widgets");
const hueColor = @import("../shared.zig").hueColor;
pub const tile_grid = @import("../tile_grid.zig");
const screenWidth = @import("../tour.zig").screenWidth;
const port_feed = @import("../port_feed.zig");
const port = port_feed.port;
const Clock = @import("dashboard.zig").Clock;
const messages_module = @import("../messages.zig");
const Messages = messages_module.Messages;
const manifests = @import("manifests.zig");
const Container = manifests.Container;
const CustomsLedger = manifests.CustomsLedger;
const inspections_file = @This();

pub const gate_capture_count = 4980;

pub const GatePhoto = struct {
    sky_top: zui.Color,
    sky_bottom: zui.Color,
    apron: zui.Color,
    body: zui.Color,
    rib: zui.Color,
    plate: zui.Color,
    body_left: f32,
    body_top: f32,
    body_width: f32,
    body_height: f32,
    dent: ?Dent,
};

pub const Dent = struct { across: f32, down: f32, size: f32 };

pub const PhotoError = error{
    Canceled,
    /// No thread to spare, and decoding inline would block the UI.
    NoThreadAvailable,
};

/// A screenful plus what waits for release after a fast scroll.
pub const PhotoLoads = zui_async.KeyedLoads(u64, PhotoError!GatePhoto, .{ .capacity = 512, .unread_frames_before_release = 20, .Progress = f32 });

pub const PhotoOutcomes = struct {
    loaded: u32 = 0,
    abandoned: u32 = 0,
};

/// A source, so a recorded frame carries the counts.
pub const PhotoOutcomesSource = zui_async.Latest(PhotoOutcomes);

/// `Latest.publish` takes one producer at a time; counting and publishing
/// under one lock also keeps a stale count from landing last.
const OutcomeTally = struct {
    mutex: std.Io.Mutex = .init,
    outcomes: PhotoOutcomes = .{},

    fn count(tally: *OutcomeTally, io: std.Io, source: *PhotoOutcomesSource, waker: zui.Waker, result: PhotoError!GatePhoto) void {
        tally.mutex.lockUncancelable(io);
        defer tally.mutex.unlock(io);
        if (result) |_| {
            tally.outcomes.loaded += 1;
        } else |err| switch (err) {
            error.Canceled => tally.outcomes.abandoned += 1,
            error.NoThreadAvailable => return,
        }
        waker.wakeIf(source.publish(tally.outcomes));
    }
};

fn runDecode(tally: *OutcomeTally, io: std.Io, outcomes: *PhotoOutcomesSource, waker: zui.Waker, load: PhotoLoads.Load) void {
    const result = decodePhoto(io, load);
    tally.count(io, outcomes, waker, result);
    load.finish(result);
}

fn mix(key: u64) u64 {
    var mixed = key *% 0xD1B5_4A32_D192_ED03 +% 5;
    mixed ^= mixed >> 29;
    mixed *%= 0x94D0_49BB_1331_11EB;
    mixed ^= mixed >> 32;
    return mixed;
}

const defects = [_]Messages.Key{ .inspections_defect_dent, .inspections_defect_door_seal, .inspections_defect_corner_casting, .inspections_defect_roof, .inspections_defect_hole, .inspections_defect_forklift };

pub fn defectOf(key: u64) ?Messages.Key {
    const bits = mix(key);
    if (bits % 128 != 0) return null;
    return defects[@intCast((bits >> 8) % defects.len)];
}

pub const flagged_gate_captures = flagged: {
    @setEvalBranchQuota(200_000);
    var count: usize = 0;
    for (0..gate_capture_count) |index| count += @intFromBool(defectOf(index) != null);
    var indices: [count]u32 = undefined;
    var at: usize = 0;
    for (0..gate_capture_count) |index| {
        if (defectOf(index) == null) continue;
        indices[at] = index;
        at += 1;
    }
    break :flagged indices;
};

fn decodePhoto(io: std.Io, load: PhotoLoads.Load) PhotoError!GatePhoto {
    var prng: std.Random.DefaultPrng = .init(load.key *% 0x9E37_79B9_7F4A_7C15 +% 11);
    const random = prng.random();
    const total_milliseconds = random.intRangeAtMost(u32, 120, 600);
    const step_milliseconds = 30;
    var elapsed_milliseconds: u32 = 0;
    while (elapsed_milliseconds < total_milliseconds) {
        if (load.abandoned()) return error.Canceled;
        const step = @min(step_milliseconds, total_milliseconds - elapsed_milliseconds);
        io.sleep(.fromMilliseconds(step), .awake) catch return error.Canceled;
        elapsed_milliseconds += step;
        load.progress(@as(f32, @floatFromInt(elapsed_milliseconds)) / @as(f32, @floatFromInt(total_milliseconds)));
    }
    return paint(random, defectOf(load.key) != null);
}

const box_hues = [_]f32{ 0.58, 0.0, 0.33, 0.08, 0.62, 0.95 };

fn paint(random: std.Random, damaged: bool) GatePhoto {
    const hour = random.float(f32);
    const daylight = 0.45 + 0.5 * (1 - @abs(hour - 0.5));
    const box_hue = box_hues[random.uintLessThan(u32, box_hues.len)];
    const box_value = 0.45 + 0.35 * random.float(f32);
    return .{
        .sky_top = hueColor(0.58, 0.45, daylight * 0.85),
        .sky_bottom = hueColor(0.56 - 0.1 * hour, 0.2, @min(1, daylight + 0.1)),
        .apron = hueColor(0.1, 0.05, daylight * 0.45),
        .body = hueColor(box_hue, 0.65, box_value),
        .rib = hueColor(box_hue, 0.7, box_value * 0.7),
        .plate = hueColor(0.15, 0.05, 0.92),
        .body_left = 0.08 + 0.06 * random.float(f32),
        .body_top = 0.26 + 0.08 * random.float(f32),
        .body_width = 0.78 + 0.06 * random.float(f32),
        .body_height = 0.42 + 0.06 * random.float(f32),
        .dent = if (damaged) .{ .across = 0.25 + 0.5 * random.float(f32), .down = 0.3 + 0.4 * random.float(f32), .size = 0.12 + 0.08 * random.float(f32) } else null,
    };
}

pub const Filter = enum { all, flagged, held };

pub const Verdict = enum(u8) { unsorted, clear, damage, hold };

pub const Capture = struct {
    container: Container,
    ledger_index: ?u8 = null,

    pub fn key(capture: Capture) u64 {
        return capture.container.key();
    }

    pub fn gate(capture: Capture) u8 {
        return @intCast(1 + (mix(capture.key()) >> 16) % 3);
    }

    pub fn takenAt(capture: Capture, ledger: *const CustomsLedger) u32 {
        if (capture.ledger_index) |index| return ledger.entries[index].held_at;
        return 60 + capture.container.index * 4;
    }

    pub fn defect(capture: Capture) ?Messages.Key {
        return defectOf(capture.key());
    }
};

pub const CaptureList = struct {
    filter: Filter,
    ledger: *const CustomsLedger,

    pub fn count(list: CaptureList) u32 {
        const held: u32 = list.ledger.count;
        return switch (list.filter) {
            .all => held + gate_capture_count,
            .flagged => held + @as(u32, flagged_gate_captures.len),
            .held => held,
        };
    }

    pub fn at(list: CaptureList, position: u32) Capture {
        const held: u32 = list.ledger.count;
        if (position < held) return .{ .container = list.ledger.entries[position].container(), .ledger_index = @intCast(position) };
        const gate_index = switch (list.filter) {
            .all => position - held,
            .flagged => flagged_gate_captures[position - held],
            .held => unreachable,
        };
        return .{ .container = .{ .serial = 0, .index = gate_index } };
    }

    pub fn positionOf(list: CaptureList, key: u64) ?u32 {
        const container: Container = .{ .serial = @intCast(key >> 32), .index = @truncate(key) };
        if (container.serial != 0) return if (list.ledger.indexOf(container)) |index| @intCast(index) else null;
        const held: u32 = list.ledger.count;
        return switch (list.filter) {
            .all => held + container.index,
            .flagged => if (std.mem.indexOfScalar(u32, &flagged_gate_captures, container.index)) |index| held + @as(u32, @intCast(index)) else null,
            .held => null,
        };
    }
};

const CaptureDrag = struct { key: u64 };

const UndoRing = struct {
    const capacity = 64;

    const Change = struct { key: u64, before: Verdict };

    changes: [capacity]Change = undefined,
    newest: usize = capacity - 1,
    len: usize = 0,

    fn push(ring: *UndoRing, change: Change) void {
        ring.newest = (ring.newest + 1) % capacity;
        ring.changes[ring.newest] = change;
        ring.len = @min(ring.len + 1, capacity);
    }

    fn pop(ring: *UndoRing) ?Change {
        if (ring.len == 0) return null;
        const change = ring.changes[ring.newest];
        ring.newest = (ring.newest + capacity - 1) % capacity;
        ring.len -= 1;
        return change;
    }
};

pub const Claim = struct {
    key: u64,
    serial: u32,
    at: u32,
    defect: Messages.Key,
};

const claim_capacity = 16;
const claims_shown = 3;

const ids = zui.ids(.{
    "inspections.grid",
    "inspections.side",
    "inspections.filter",
    "inspections.clear",
    "inspections.damage",
    "inspections.hold",
    "inspections.ghost",
    "inspections.undo",
    "inspections.next",
    "inspections.picture",
    "inspections.loupe",
    "inspections.loupe.picture",
    "inspections.inspected",
    "inspections.captures",
    "inspections.flagged",
    "inspections.held",
    "inspections.decoded",
    "inspections.in_flight",
    "inspections.abandoned",
    "inspections.waiting",
    "inspections.claims",
    "inspections.toasts",
});

pub const grid_id = ids.@"inspections.grid";
pub const filter_id = ids.@"inspections.filter";
pub const clear_bin_id = ids.@"inspections.clear";
pub const damage_bin_id = ids.@"inspections.damage";
pub const hold_bin_id = ids.@"inspections.hold";
pub const undo_id = ids.@"inspections.undo";
pub const loupe_id = ids.@"inspections.loupe";
pub const loupe_picture_id = ids.@"inspections.loupe.picture";
pub const ghost_id = ids.@"inspections.ghost";
pub const ghost_picture_id = ids.@"inspections.ghost".child("picture");
pub const side_picture_id = ids.@"inspections.picture";
pub const decoder_readout_ids = [_]zui.Id{ ids.@"inspections.decoded", ids.@"inspections.in_flight", ids.@"inspections.abandoned", ids.@"inspections.waiting" };
pub const claims_id = ids.@"inspections.claims";
pub const toasts_id = ids.@"inspections.toasts";

pub fn captureId(position: u32) zui.Id {
    return .indexed("inspections.capture", position);
}

const least_tile_width = 128;
const tile_aspect: f32 = 4.0 / 3.0;
const least_caption_height = 22;
const caption_padding = 2;
const caption_text_gap = 4;
const tile_caption_gap = 2;
pub const tile_gap = 8;
const chosen_ring_width = 2;
const hovered_ring_width = 1;
const ring_offset = 1;
const widest_container_name = "MSKU 888888 8";

const side_width = 300;
const pane_gap = 12;
const grid_panel_padding = 4;
const picture_height = 190;
const loupe_size: [2]f32 = .{ 480, 360 };

comptime {
    std.debug.assert(2 * (ring_offset + chosen_ring_width) <= tile_gap);
}

/// What a photo's corners are: the design's `image` role, fitted to the photo's size.
const PhotoCorners = struct {
    radius: f32,
    shape: zui.CornerShape,

    fn fitted(radii: zui.CornerRadius, shape: zui.CornerShape, size: [2]f32) PhotoCorners {
        return .{ .radius = shape.radiusIn(radii, .{ .width = size[0], .height = size[1] }).top_left, .shape = shape };
    }

    /// How far in from two sides a point lies clear of the corner.
    fn clearance(corners: PhotoCorners) f32 {
        if (corners.radius == 0) return 0;
        const inset = @max(corners.shape.insetAtDiagonal(), zui.CornerShape.round.insetAtDiagonal());
        return @ceil(corners.radius * inset) + 1;
    }
};

/// How tall a tile's caption is and whether it sets the name above the marks.
const CaptionSize = struct {
    height: f32,
    stacked: bool,
};

const TileSize = struct {
    picture: [2]f32,
    caption_gap: f32,
    caption_height: f32,
    stacked_caption: bool,

    fn height(size: TileSize) f32 {
        return size.picture[1] + size.caption_gap + size.caption_height;
    }
};

fn verdictKey(verdict: Verdict) Messages.Key {
    return switch (verdict) {
        .clear => .inspections_verdict_clear,
        .damage => .inspections_verdict_damage,
        .hold => .inspections_verdict_hold,
        .unsorted => .inspections_verdict_to_inspect,
    };
}

pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    return struct {
        pub const Inspections = struct {
            pub const parts = inspections_file;

            run: u32 = 0,
            tasks: std.Io.Group = .init,
            outcome_tally: OutcomeTally = .{},
            decodes_started: u32 = 0,
            gate_verdicts: [gate_capture_count]Verdict = @splat(.unsorted),
            gate_counts: std.EnumArray(Verdict, u32) = .initFill(0),
            undo: UndoRing = .{},
            filter: Filter = .all,
            selected: u32 = 0,
            shown_grid: ?tile_grid.Grid = null,
            reveal_selected: bool = false,
            loupe_open: bool = false,
            claims: [claim_capacity]Claim = undefined,
            claims_newest: usize = claim_capacity - 1,
            claims_count: usize = 0,
            claims_raised: u32 = 0,
            toast_storage: [4]zui_widgets.ToastEntry = undefined,
            toasts: zui_widgets.ToastQueue = undefined,
            ledger: CustomsLedger = .{},
            ledger_changed: bool = false,

            pub fn init(page: *Inspections) void {
                page.toasts = .init(&page.toast_storage);
                page.gate_counts.set(.unsorted, gate_capture_count);
            }

            pub fn declare(page: *Inspections, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != page.run) page.restart(snapshot.run);
                page.ledger = manifests.ledgerOf(ui.source(.customs_ledger).get(), snapshot.run);
                page.ledger_changed = false;
                const list = page.captures();
                if (page.selected >= list.count()) page.selected = list.count() -| 1;
                page.handleKeys(ui, shell);
                const photos = ui.source(.gate_photos);

                page.intro(ui, shell);
                var on_screen: std.EnumArray(std.meta.Tag(PhotoLoads.Status), u32) = .initFill(0);
                var dragged: ?Capture = null;
                {
                    ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = pane_gap } });
                    defer ui.close();
                    page.grid(ui, shell, photos, &on_screen, &dragged);
                    page.sidePanel(ui, shell, photos);
                }
                decoderLine(ui, shell, on_screen);
                if (dragged) |capture| dragGhost(ui, shell, capture, photos.get(capture.key()));
                _ = shell.widgets.toasts(ui, toasts_id, &page.toasts);
                if (page.ledger_changed) {
                    _ = shell.sources.customs_ledger.publish(page.ledger);
                    ui.requestFrame();
                }
            }

            /// Runs on every page, so decodes finish after the page is left.
            pub fn afterFrame(page: *Inspections, _: *const Ui, shell: *const Shell) void {
                var to_start = shell.sources.gate_photos.toStart(shell.waker);
                while (to_start.next()) |load| {
                    page.decodes_started += 1;
                    page.tasks.concurrent(shell.io, runDecode, .{ &page.outcome_tally, shell.io, &shell.sources.gate_photo_outcomes, shell.waker, load }) catch load.finish(error.NoThreadAvailable);
                }
            }

            pub fn deinit(page: *Inspections, io: std.Io) void {
                page.tasks.cancel(io);
            }

            pub fn captures(page: *const Inspections) CaptureList {
                return .{ .filter = page.filter, .ledger = &page.ledger };
            }

            pub fn verdictOf(page: *const Inspections, capture: Capture) Verdict {
                if (capture.ledger_index) |index| return switch (page.ledger.entries[index].inspection) {
                    .awaiting => .unsorted,
                    .held => .hold,
                    .damaged => .damage,
                    .cleared => .clear,
                };
                return page.gate_verdicts[capture.container.index];
            }

            pub fn claimAt(page: *const Inspections, age: usize) ?Claim {
                if (age >= page.claims_count) return null;
                return page.claims[(page.claims_newest + claim_capacity - age) % claim_capacity];
            }

            fn restart(page: *Inspections, run: u32) void {
                page.run = run;
                page.gate_verdicts = @splat(.unsorted);
                page.gate_counts = .initFill(0);
                page.gate_counts.set(.unsorted, gate_capture_count);
                page.undo = .{};
                page.selected = 0;
                page.claims_count = 0;
                page.claims_raised = 0;
            }

            fn intro(page: *Inspections, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                ui.wrapChildren();
                const row = shell.beside(ui, .readout);
                widgets.readout(ui, ids.@"inspections.captures", .{ .widest = "8,888", .label = shell.message(.inspections_captures_label, .{}) }, "{f}", .{manifests.Thousands{ .value = @as(u64, gate_capture_count) + page.ledger.count }});
                row.label(ui, .body, shell.message(.inspections_captures, .{}));
                widgets.readout(ui, ids.@"inspections.flagged", .{ .widest = "888", .label = shell.message(.inspections_flagged_label, .{}) }, "{d}", .{flagged_gate_captures.len + page.ledger.count});
                row.label(ui, .body, shell.message(.inspections_flagged, .{}));
                var held: u32 = 0;
                for (page.ledger.slice()) |entry| held += @intFromBool(entry.inspection.holds());
                widgets.readout(ui, ids.@"inspections.held", .{ .widest = "88", .label = shell.message(.inspections_held_label, .{}) }, "{d}", .{held});
                row.label(ui, .body, shell.message(.inspections_held, .{}));
                shell.spacer(ui);
                row.label(ui, .caption, shell.message(.inspections_keys, .{}));
                if (widgets.choice(ui, filter_id, &page.filter, .{ .label = shell.message(.inspections_show, .{}), .labels = shell.tagLabels(Filter, "inspections_filter_", "") })) {
                    page.selected = 0;
                    ui.setScrollOffset(grid_id, .{ 0, 0 });
                }
                if (widgets.button(ui, ids.@"inspections.next", shell.message(.inspections_next_unsorted, .{}), .{ .variant = .secondary, .size = .small })) page.selectNextUnsorted();
                if (widgets.button(ui, undo_id, shell.message(.inspections_undo, .{}), .{ .variant = .secondary, .size = .small, .disabled = page.undo.len == 0 })) page.undoLast(shell);
            }

            fn handleKeys(page: *Inspections, ui: *Ui, shell: *const Shell) void {
                const list = page.captures();
                const last = list.count() -| 1;
                const columns = if (page.shown_grid) |shown| shown.columns.count else 1;
                for (ui.keyEvents()) |key_event| {
                    if (key_event.modifiers.control) {
                        if (key_event.key == .z and !key_event.modifiers.shift and !key_event.modifiers.alt) page.undoLast(shell);
                        continue;
                    }
                    if (key_event.modifiers.alt or key_event.modifiers.super) continue;
                    const before = page.selected;
                    switch (key_event.key) {
                        .left => page.selected -|= 1,
                        .right => page.selected = @min(last, page.selected + 1),
                        .up => page.selected -|= columns,
                        .down => page.selected = @min(last, page.selected + columns),
                        .home => page.selected = 0,
                        .end => page.selected = last,
                        .c => page.judgeSelected(shell, .clear),
                        .d => page.judgeSelected(shell, .damage),
                        .h => page.judgeSelected(shell, .hold),
                        .u => page.judgeSelected(shell, .unsorted),
                        .space => page.loupe_open = !page.loupe_open,
                        .escape => page.loupe_open = false,
                        else => {},
                    }
                    if (page.selected != before) page.reveal_selected = true;
                }
            }

            fn judgeSelected(page: *Inspections, shell: *const Shell, verdict: Verdict) void {
                const list = page.captures();
                if (list.count() == 0) return;
                page.judge(shell, list.at(page.selected), verdict);
            }

            pub fn judge(page: *Inspections, shell: *const Shell, capture: Capture, verdict: Verdict) void {
                const before = page.verdictOf(capture);
                if (before == verdict) return;
                if (!page.apply(shell, capture, verdict)) return;
                page.undo.push(.{ .key = capture.key(), .before = before });
            }

            fn apply(page: *Inspections, shell: *const Shell, capture: Capture, verdict: Verdict) bool {
                if (capture.ledger_index) |index| {
                    const entry = &page.ledger.entries[index];
                    const was_held = entry.inspection.holds();
                    const holds = verdict != .clear;
                    if (was_held != holds) {
                        const command: port.Command = if (holds) .{ .customs_hold = .{ .vessel = entry.serial, .containers = 1 } } else .{ .clear_customs_hold = .{ .vessel = entry.serial, .containers = 1 } };
                        if (!shell.port.submit(command)) {
                            _ = page.toasts.push(.{ .tone = .danger, .message = shell.message(.inspections_port_busy, .{}) });
                            return false;
                        }
                    }
                    entry.inspection = switch (verdict) {
                        .unsorted => .awaiting,
                        .clear => .cleared,
                        .damage => .damaged,
                        .hold => .held,
                    };
                    page.ledger_changed = true;
                } else page.setGateVerdict(capture.container.index, verdict);
                if (verdict == .damage) page.raiseClaim(shell, capture);
                return true;
            }

            fn setGateVerdict(page: *Inspections, index: u32, verdict: Verdict) void {
                page.gate_counts.getPtr(page.gate_verdicts[index]).* -= 1;
                page.gate_counts.getPtr(verdict).* += 1;
                page.gate_verdicts[index] = verdict;
            }

            fn raiseClaim(page: *Inspections, shell: *const Shell, capture: Capture) void {
                if (!shell.port.submit(.{ .raise_damage_claim = .{ .vessel = capture.container.serial, .manifest_line = capture.container.index } })) {
                    _ = page.toasts.push(.{ .tone = .danger, .message = shell.message(.inspections_port_busy_claim, .{}) });
                    return;
                }
                page.claims_newest = (page.claims_newest + 1) % claim_capacity;
                page.claims[page.claims_newest] = .{ .key = capture.key(), .serial = capture.container.serial, .at = shell.port.snapshot.now, .defect = capture.defect() orelse .inspections_defect_by_inspector };
                page.claims_count = @min(page.claims_count + 1, claim_capacity);
                page.claims_raised += 1;
            }

            fn undoLast(page: *Inspections, shell: *const Shell) void {
                const change = page.undo.pop() orelse return;
                const list = page.captures();
                const container: Container = .{ .serial = @intCast(change.key >> 32), .index = @truncate(change.key) };
                const capture: Capture = if (container.serial == 0) .{ .container = container } else blk: {
                    const index = page.ledger.indexOf(container) orelse return;
                    break :blk .{ .container = page.ledger.entries[index].container(), .ledger_index = @intCast(index) };
                };
                _ = page.apply(shell, capture, change.before);
                if (list.positionOf(change.key)) |position| {
                    page.selected = position;
                    page.reveal_selected = true;
                }
            }

            fn selectNextUnsorted(page: *Inspections) void {
                const list = page.captures();
                const count = list.count();
                for (1..count) |step| {
                    const position: u32 = @intCast((page.selected + step) % count);
                    if (page.verdictOf(list.at(position)) == .unsorted) {
                        page.selected = position;
                        page.reveal_selected = true;
                        return;
                    }
                }
            }

            fn grid(page: *Inspections, ui: *Ui, shell: *const Shell, photos: anytype, on_screen: anytype, dragged: *?Capture) void {
                const colors = shell.colors;
                const list = page.captures();
                const viewport = ui.rectOf(grid_id) orelse zui.Rect{ .width = screenWidth(ui) - side_width - pane_gap - grid_panel_padding, .height = 600 };
                const room = viewport.width - 2 * tile_gap - shell.scrollStripRoom(ui);
                const columns = tile_grid.columnsOf(room, least_tile_width, tile_gap, ui.pixelsPerUnit()[0]);
                const caption_size = captionSizeOf(ui, shell, page.ledger.count != 0, columns.narrowest());
                const rows = tile_grid.gridOf(columns, .{
                    .aspect = tile_aspect,
                    .caption_gap = tile_caption_gap,
                    .caption_height = caption_size.height,
                    .gap = tile_gap,
                    .tile_count = list.count(),
                });
                const tile_pitch = rows.pitch;
                const total_rows = rows.row_count;

                if (page.shown_grid) |shown| {
                    if (shown.columns.count != columns.count or shown.pitch != rows.pitch) {
                        const leading = shown.leadAt(ui.scrollOffset(grid_id)[1]);
                        ui.setScrollOffset(grid_id, .{ ui.scrollOffset(grid_id)[0], rows.offsetKeeping(leading, viewport.height) });
                    }
                }
                page.shown_grid = rows;

                if (page.reveal_selected) {
                    page.reveal_selected = false;
                    const row_top = rows.rowTop(rows.rowOf(page.selected));
                    var offset = ui.scrollOffset(grid_id);
                    if (row_top < offset[1]) offset[1] = row_top;
                    if (row_top + tile_pitch + tile_gap > offset[1] + viewport.height) offset[1] = row_top + tile_pitch + tile_gap - viewport.height;
                    ui.setScrollOffset(grid_id, offset);
                }
                const offset = std.math.clamp(ui.scrollOffset(grid_id)[1], 0, rows.maxOffset(viewport.height));
                const first_row: u32 = @min(total_rows, @as(u32, @intFromFloat(@max(0, @floor(offset / tile_pitch) - 1))));
                const last_row: u32 = @min(total_rows, @as(u32, @intFromFloat(@max(0, @ceil((offset + viewport.height) / tile_pitch)))) + 1);

                ui.open(.{
                    .layout = .{ .sizing = .grow_both, .padding = .{ .left = grid_panel_padding, .top = grid_panel_padding, .bottom = grid_panel_padding } },
                    .decoration = .{ .background = shell.cardSurface(), .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8) },
                });
                defer ui.close();
                {
                    const tiles = shell.scrollPane(ui, .{
                        .id = grid_id,
                        .layout = .{ .sizing = .grow_both },
                        .scroll = .{},
                        .semantics = .{ .role = .list_box, .label = shell.message(.inspections_grid_label, .{}) },
                    }, .{ .direction = .top_to_bottom, .padding = .{ .left = tile_gap, .top = tile_gap } });
                    defer tiles.end(ui);
                    if (list.count() == 0) {
                        shell.labelColored(ui, .body, colors.get(.on_surface_muted), shell.message(.inspections_none_held, .{}));
                    }
                    ui.box(.{ .layout = .{ .sizing = .{ .height = .fixed(@as(f32, @floatFromInt(first_row)) * tile_pitch) } } });
                    for (first_row..last_row) |row| {
                        ui.open(.{ .layout = .{ .sizing = .{ .height = .fixed(tile_pitch) }, .child_gap = columns.gap() } });
                        defer ui.close();
                        const first_position = rows.firstPositionIn(@intCast(row));
                        for (first_position..@min(first_position + columns.count, list.count())) |position_usize| {
                            const position: u32 = @intCast(position_usize);
                            const size: TileSize = .{
                                .picture = .{ columns.width(position - first_position), rows.picture_height },
                                .caption_gap = rows.caption_gap,
                                .caption_height = rows.caption_height,
                                .stacked_caption = caption_size.stacked,
                            };
                            const capture = list.at(position);
                            const status = photos.get(capture.key());
                            on_screen.getPtr(std.meta.activeTag(status)).* += 1;
                            if (page.tile(ui, shell, position, capture, status, size)) dragged.* = capture;
                        }
                    }
                    ui.box(.{ .layout = .{ .sizing = .{ .height = .fixed(@as(f32, @floatFromInt(total_rows - last_row)) * tile_pitch) } } });
                }
                if (page.loupe_open and list.count() != 0) page.loupe(ui, shell, list.at(page.selected), photos.get(list.at(page.selected).key()));
            }

            fn tile(page: *Inspections, ui: *Ui, shell: *const Shell, position: u32, capture: Capture, status: PhotoLoads.Status, size: TileSize) bool {
                const id = captureId(position);
                const verdict = page.verdictOf(capture);
                const is_selected = position == page.selected;
                if (ui.clicked(id)) page.selected = position;
                const is_dragged = ui.dragging(id) != null;
                if (is_dragged) ui.startDrag(id, CaptureDrag{ .key = capture.key() });

                var name_bytes: [24]u8 = undefined;
                const name = std.fmt.bufPrint(&name_bytes, "{f}", .{capture.container}) catch "";
                ui.open(.{
                    .id = id,
                    .interactive = true,
                    .cursor = if (is_dragged) .grabbing else .pointer,
                    .gestures = .{ .drag = true },
                    .semantics = .{ .role = .option, .label = name, .value = .{ .text = verdictWord(shell, verdict) }, .state = .{ .selected = is_selected } },
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(size.picture[0]), .height = .fixed(size.height()) }, .child_gap = size.caption_gap },
                });
                defer ui.close();
                {
                    const corners = photoCornersOf(shell, size.picture);
                    ui.open(.{
                        .layout = .{ .sizing = .{ .width = .fixed(size.picture[0]), .height = .fixed(size.picture[1]) } },
                        .decoration = .{
                            .border = ringOf(ui, shell, id, is_selected),
                            .corner_radius = .all(corners.radius),
                            .corner_shape = corners.shape,
                            .nested_corners = .{ .lead = .itself, .painted_at_rest = false },
                        },
                    });
                    defer ui.close();
                    picture(ui, shell, id.child("picture"), status, size.picture);
                }
                caption(ui, shell, size, name, verdict, is_selected, capture.ledger_index != null);
                return is_dragged;
            }

            fn sidePanel(page: *Inspections, ui: *Ui, shell: *const Shell, photos: anytype) void {
                const colors = shell.colors;
                const side = shell.scrollPane(ui, .{
                    .id = ids.@"inspections.side",
                    .layout = .{ .sizing = .{ .width = .fixed(side_width), .height = .grow } },
                    .scroll = .{},
                }, .{ .direction = .top_to_bottom, .child_gap = 12 });
                defer side.end(ui);
                const list = page.captures();
                if (list.count() != 0) {
                    shell.openCard(ui, "", .{ .width = .grow });
                    defer ui.close();
                    const capture = list.at(page.selected);
                    picture(ui, shell, ids.@"inspections.picture", photos.get(capture.key()), .{ side_width - 34, picture_height });
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    shell.print(ui, .heading, "{f}", .{capture.container});
                    shell.spacer(ui);
                    switch (page.verdictOf(capture)) {
                        .clear => shell.chip(ui, shell.message(.inspections_verdict_clear, .{}), .success),
                        .damage => shell.chip(ui, shell.message(.inspections_verdict_damage, .{}), .warning),
                        .hold => shell.chip(ui, shell.message(.inspections_verdict_hold, .{}), .danger),
                        .unsorted => shell.chip(ui, shell.message(.inspections_verdict_to_inspect, .{}), .neutral),
                    }
                    ui.close();
                    page.details(ui, shell, capture);
                }
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = .{ .right = shell.scrollStripRoom(ui) }, .child_gap = 8 } });
                    defer ui.close();
                    page.bin(ui, shell, clear_bin_id, shell.message(.inspections_verdict_clear, .{}), .clear, .success);
                    page.bin(ui, shell, damage_bin_id, shell.message(.inspections_verdict_damage, .{}), .damage, .warning);
                    page.bin(ui, shell, hold_bin_id, shell.message(.inspections_verdict_hold, .{}), .hold, .danger);
                }
                const inspected = page.inspectedCount();
                const total = gate_capture_count + @as(u32, page.ledger.count);
                shell.labelColored(ui, .caption, colors.get(.on_surface_muted), shell.message(.inspections_progress, .{ .inspected = inspected, .total = total, .to_go = total - inspected }));
                shell.widgets.progressBar(ui, ids.@"inspections.inspected", @as(f32, @floatFromInt(inspected)) / @as(f32, @floatFromInt(total)), .{ .label = shell.message(.inspections_progress_label, .{}) });
                {
                    ui.open(.{ .id = claims_id, .semantics = .{ .role = .group, .label = shell.message(.inspections_claims_group, .{}) }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = 4 } });
                    defer ui.close();
                    shell.label(ui, .heading, shell.message(.inspections_claims_heading, .{ .count = page.claims_raised }));
                    if (page.claims_count == 0) shell.labelColored(ui, .caption, colors.get(.on_surface_muted), shell.message(.inspections_claims_none, .{}));
                    for (0..claims_shown) |age| {
                        const claim = page.claimAt(age) orelse break;
                        const container: Container = .{ .serial = @intCast(claim.key >> 32), .index = @truncate(claim.key) };
                        var time_bytes: [16]u8 = undefined;
                        var container_bytes: [24]u8 = undefined;
                        var vessel_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                        const time = messages_module.textOf(Clock.of(claim.at % std.time.s_per_day, shell.units), &time_bytes);
                        const container_text = messages_module.textOf(container, &container_bytes);
                        if (shell.port.snapshot.vesselBySerial(claim.serial)) |vessel| {
                            shell.label(ui, .caption, shell.message(.inspections_claim_on_vessel, .{ .time = time, .container = container_text, .vessel = messages_module.textOf(vessel.name, &vessel_bytes) }));
                        } else shell.label(ui, .caption, shell.message(.inspections_claim_by_road, .{ .time = time, .container = container_text }));
                        shell.labelColored(ui, .caption, colors.get(.on_surface_muted), messages_module.plainText(shell.messages, claim.defect));
                    }
                }
            }

            fn details(page: *const Inspections, ui: *Ui, shell: *const Shell, capture: Capture) void {
                const colors = shell.colors;
                var time_bytes: [16]u8 = undefined;
                const time = messages_module.textOf(Clock.of(capture.takenAt(&page.ledger) % std.time.s_per_day, shell.units), &time_bytes);
                const seen = messages_module.plainText(shell.messages, capture.defect() orelse .inspections_no_damage_seen);
                const muted = colors.get(.on_surface_muted);
                if (capture.ledger_index != null) {
                    if (shell.port.snapshot.vesselBySerial(capture.container.serial)) |vessel| {
                        var vessel_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                        shell.labelColored(ui, .caption, muted, shell.message(.inspections_quay_camera_vessel, .{ .time = time, .vessel = messages_module.textOf(vessel.name, &vessel_bytes) }));
                    } else shell.labelColored(ui, .caption, muted, shell.message(.inspections_quay_camera, .{ .time = time }));
                } else shell.labelColored(ui, .caption, muted, shell.message(.inspections_gate_camera, .{ .gate = capture.gate(), .time = time, .contents = capture.container.contents() }));
                shell.labelColored(ui, .caption, muted, seen);
            }

            fn inspectedCount(page: *const Inspections) u32 {
                var inspected = gate_capture_count - page.gate_counts.get(.unsorted);
                for (page.ledger.slice()) |entry| inspected += @intFromBool(entry.inspection != .awaiting);
                return inspected;
            }

            fn binCount(page: *const Inspections, verdict: Verdict) u32 {
                var count = page.gate_counts.get(verdict);
                const inspection: manifests.Inspection = switch (verdict) {
                    .clear => .cleared,
                    .damage => .damaged,
                    .hold => .held,
                    .unsorted => .awaiting,
                };
                for (page.ledger.slice()) |entry| count += @intFromBool(entry.inspection == inspection);
                return count;
            }

            fn bin(page: *Inspections, ui: *Ui, shell: *const Shell, id: zui.Id, name: []const u8, verdict: Verdict, emphasis: kit.Emphasis) void {
                const colors = shell.colors;
                if (ui.dropped(id, CaptureDrag)) |drop| {
                    const list = page.captures();
                    if (list.positionOf(drop.key)) |position| {
                        page.judge(shell, list.at(position), verdict);
                        page.selected = position;
                    }
                }
                const hovering = ui.draggedOver(id, CaptureDrag) != null;
                ui.open(.{
                    .id = id,
                    .interactive = true,
                    .semantics = .{ .role = .group, .label = name },
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .fixed(76) }, .padding = .all(8), .child_gap = 2, .child_alignment = .{ .x = .center, .y = .center } },
                    .decoration = .{
                        .background = if (hovering) emphasis.container(colors) else shell.cardSurface(),
                        .border = .{ .color = if (hovering) emphasis.fill(colors) else colors.get(.outline_muted), .widths = .all(if (hovering) 2 else 1) },
                        .corner_radius = .all(8),
                    },
                });
                defer ui.close();
                shell.printCentered(ui, .title, if (hovering) emphasis.onContainer(colors) else emphasis.text(colors), "{d}", .{page.binCount(verdict)});
                shell.labelCentered(ui, .caption, if (hovering) emphasis.onContainer(colors) else colors.get(.on_surface_muted), if (hovering) shell.message(.inspections_drop_to_file, .{}) else name);
            }

            fn decoderLine(ui: *Ui, shell: *const Shell, on_screen: anytype) void {
                const widgets = shell.widgets;
                const outcomes = ui.source(.gate_photo_outcomes).get() orelse PhotoOutcomes{};
                ui.open(.{ .semantics = .{ .role = .group, .label = shell.message(.inspections_decoder, .{}) }, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 6, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                const row = shell.beside(ui, .readout);
                row.label(ui, .caption, shell.message(.inspections_decoded, .{}));
                widgets.readout(ui, decoder_readout_ids[0], .{ .widest = "88888", .overflow = "99999+", .label = shell.message(.inspections_decoded_label, .{}) }, "{d}", .{outcomes.loaded});
                row.label(ui, .caption, shell.message(.inspections_in_flight, .{}));
                widgets.readout(ui, decoder_readout_ids[1], .{ .widest = "888", .label = shell.message(.inspections_in_flight_label, .{}) }, "{d}", .{on_screen.get(.running)});
                row.label(ui, .caption, shell.message(.inspections_abandoned, .{}));
                widgets.readout(ui, decoder_readout_ids[2], .{ .widest = "88888", .overflow = "99999+", .label = shell.message(.inspections_abandoned_label, .{}) }, "{d}", .{outcomes.abandoned});
                row.label(ui, .caption, shell.message(.inspections_waiting, .{}));
                widgets.readout(ui, decoder_readout_ids[3], .{ .widest = "888", .label = shell.message(.inspections_waiting_label, .{}) }, "{d}", .{on_screen.get(.idle)});
            }

            fn loupe(page: *const Inspections, ui: *Ui, shell: *const Shell, capture: Capture, status: PhotoLoads.Status) void {
                const colors = shell.colors;
                ui.open(.{
                    .id = loupe_id,
                    .floating = .{ .attach_to = .parent, .offset = .{ 24, 24 }, .z = 60 },
                    .semantics = .{ .role = .dialog, .label = shell.message(.inspections_loupe, .{}) },
                    .layout = .{ .direction = .top_to_bottom, .padding = .all(12), .child_gap = 8 },
                    .decoration = .{ .background = colors.get(.surface_raised), .border = .{ .color = colors.get(.accent), .widths = .all(1) }, .corner_radius = .all(10), .nested_corners = .{ .lead = .children } },
                });
                defer ui.close();
                picture(ui, shell, ids.@"inspections.loupe.picture", status, loupe_size);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                shell.print(ui, .heading, "{f}", .{capture.container});
                shell.spacer(ui);
                shell.label(ui, .caption, shell.message(.inspections_loupe_closes, .{}));
                ui.close();
                page.details(ui, shell, capture);
            }
        };

        fn photoCornersOf(shell: *const Shell, size: [2]f32) PhotoCorners {
            return .fitted(shell.tokens.corner_radii.get(.image), shell.tokens.corner_shapes.get(.image), size);
        }

        fn verdictWord(shell: *const Shell, verdict: Verdict) []const u8 {
            return messages_module.plainText(shell.messages, verdictKey(verdict));
        }

        /// Sized for the widest container name beside the widest verdict at the text scale, and for a held mark when a customs hold is listed, within the narrowest picture.
        fn captionSizeOf(ui: *Ui, shell: *const Shell, has_held_captures: bool, narrowest_picture: f32) CaptionSize {
            const text = shell.style(.tiny, shell.colors.get(.on_surface));
            const line = @ceil(ui.measureText("Ag", text)[1]);
            var widest_marks: f32 = 0;
            for ([_]Verdict{ .clear, .damage, .hold }) |verdict| widest_marks = @max(widest_marks, marksWidth(ui, shell, verdict, has_held_captures));
            const name_width = ui.measureText(widest_container_name, text)[0];
            const room = narrowest_picture - 2 * caption_padding;
            const stacked = name_width + caption_text_gap + widest_marks > room;
            const lines: f32 = if (stacked) 2 else 1;
            return .{ .height = @max(least_caption_height, lines * line + 2 * caption_padding), .stacked = stacked };
        }

        fn marksWidth(ui: *Ui, shell: *const Shell, verdict: Verdict, held: bool) f32 {
            const text = shell.style(.tiny, shell.colors.get(.on_surface));
            var width: f32 = 0;
            if (verdict != .unsorted) width += ui.measureText(verdictWord(shell, verdict), text)[0];
            if (held) {
                if (width > 0) width += caption_text_gap;
                width += ui.measureText(messages_module.plainText(shell.messages, .inspections_tile_held), text)[0];
            }
            return width;
        }

        fn ringOf(ui: *Ui, shell: *const Shell, id: zui.Id, is_selected: bool) ?zui.Border {
            if (is_selected) return .{ .color = shell.colors.get(.accent), .widths = .all(chosen_ring_width), .offset = ring_offset };
            if (ui.hovered(id)) return .{ .color = shell.colors.get(.on_surface_muted), .widths = .all(hovered_ring_width), .offset = ring_offset };
            return null;
        }

        fn caption(ui: *Ui, shell: *const Shell, size: TileSize, name: []const u8, verdict: Verdict, is_selected: bool, held: bool) void {
            const colors = shell.colors;
            const name_color = if (is_selected) colors.get(.on_surface) else colors.get(.on_surface_muted);
            const room = size.picture[0] - 2 * caption_padding;
            const marks = marksWidth(ui, shell, verdict, held);
            const caption_layout: zui.Layout = .{
                .direction = if (size.stacked_caption) .top_to_bottom else .left_to_right,
                .sizing = .{ .width = .grow, .height = .fixed(size.caption_height) },
                .padding = .{ .left = caption_padding, .right = caption_padding, .top = if (size.stacked_caption) caption_padding else 0 },
                .child_gap = if (size.stacked_caption) 0 else caption_text_gap,
                .child_alignment = .{ .y = if (size.stacked_caption) .start else .center },
            };
            ui.open(.{ .layout = caption_layout });
            defer ui.close();
            if (size.stacked_caption) {
                captionName(ui, shell, name, name_color, room);
                if (marks == 0) return;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = caption_text_gap } });
                defer ui.close();
                drawMarks(ui, shell, verdict, held, .spread);
            } else {
                const marks_gap: f32 = if (marks > 0) caption_text_gap else 0;
                captionName(ui, shell, name, name_color, room - marks - marks_gap);
                shell.spacer(ui);
                drawMarks(ui, shell, verdict, held, .together);
            }
        }

        fn captionName(ui: *Ui, shell: *const Shell, name: []const u8, color: zui.Color, room: f32) void {
            var text = shell.style(.tiny, color);
            text.wrap = .none;
            const width = ui.measureText(name, text)[0];
            if (width > room and room > 0) text.size = @floor(text.size * room / width);
            ui.text(name, text);
        }

        fn drawMarks(ui: *Ui, shell: *const Shell, verdict: Verdict, held: bool, spacing: enum { together, spread }) void {
            if (verdict != .unsorted) shell.labelColored(ui, .tiny, verdictEmphasis(verdict).text(shell.colors), verdictWord(shell, verdict));
            if (verdict != .unsorted and held and spacing == .spread) shell.spacer(ui);
            if (held) shell.labelColored(ui, .tiny, shell.colors.get(.on_surface), messages_module.plainText(shell.messages, .inspections_tile_held));
        }

        fn verdictEmphasis(verdict: Verdict) kit.Emphasis {
            return switch (verdict) {
                .clear => .success,
                .damage => .warning,
                .hold => .danger,
                .unsorted => .neutral,
            };
        }

        fn picture(ui: *Ui, shell: *const Shell, id: zui.Id, status: PhotoLoads.Status, size: [2]f32) void {
            const colors = shell.colors;
            const corners = photoCornersOf(shell, size);
            switch (status) {
                .ready => |photo| containerPhoto(ui, id, photo, size, corners),
                .idle => shell.widgets.skeleton(ui, id, .{ .shape = .{ .block_aspect = size[0] / size[1] }, .width = .fixed(size[0]), .label = shell.message(.inspections_waiting_label, .{}) }),
                .running => |progress| {
                    ui.open(placeholderOf(shell, id, size, corners));
                    defer ui.close();
                    shell.widgets.progressBar(ui, id.child("progress"), progress, .{ .label = shell.message(.inspections_decoding, .{}), .width = .fixed(size[0] * 0.6) });
                },
                .failed, .canceled => {
                    ui.open(placeholderOf(shell, id, size, corners));
                    defer ui.close();
                    shell.labelColored(ui, .tiny, colors.get(.on_surface_muted), shell.message(.inspections_not_decoded, .{}));
                },
            }
        }

        fn placeholderOf(shell: *const Shell, id: zui.Id, size: [2]f32, corners: PhotoCorners) Ui.Element {
            return .{
                .id = id,
                .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
                .decoration = .{ .background = shell.colors.get(.surface_sunken), .corner_radius = .all(corners.radius), .corner_shape = corners.shape },
            };
        }

        fn containerPhoto(ui: *Ui, id: zui.Id, photo: GatePhoto, size: [2]f32, corners: PhotoCorners) void {
            const width = size[0];
            const height = size[1];
            const sky: Ui.Effects = .{ .gradient = .{ .from = photo.sky_top, .to = photo.sky_bottom, .angle = std.math.pi / 2.0 } };
            ui.open(.{
                .id = id,
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(width), .height = .fixed(height) } },
                .decoration = .{ .background = photo.sky_top.mix(photo.sky_bottom, 0.5), .corner_radius = .all(corners.radius), .corner_shape = corners.shape },
                .effects = &sky,
                .clip = .both,
            });
            defer ui.close();
            apron(ui, size, zui_widgets.wholeSteps(ui, @round(height * 0.72), .y), photo.apron, corners);
            const clearance = corners.clearance();
            const body_x = @max(@round(width * photo.body_left), clearance);
            const body_y = @max(@round(height * photo.body_top), clearance);
            const body_width = @min(@round(width * photo.body_left) + @round(width * photo.body_width), width - clearance) - body_x;
            const body_height = @min(@round(height * photo.body_top) + @round(height * photo.body_height), height - clearance) - body_y;
            floatingBox(ui, .{ body_x, body_y }, .{ body_width, body_height }, photo.body, 1);
            const ribs = 7;
            const rib_width = @max(1, @round(body_width / 60));
            for (1..ribs + 1) |rib| {
                const across = body_x + @round(body_width * @as(f32, @floatFromInt(rib)) / (ribs + 1));
                floatingBox(ui, .{ across, body_y + 2 }, .{ rib_width, body_height - 4 }, photo.rib, 0);
            }
            floatingBox(ui, .{ body_x + @round(body_width * 0.05), body_y + @round(body_height * 0.1) }, .{ @round(body_width * 0.22), @max(2, @round(body_height * 0.12)) }, photo.plate, 0);
            if (photo.dent) |dent| {
                const side = @round(body_height * dent.size * 2);
                const dent_width = side * 1.4;
                ui.box(.{
                    .floating = .{
                        .offset = .{
                            @min(body_x + @round(body_width * dent.across), body_x + body_width - dent_width),
                            @min(body_y + @round(body_height * dent.down), body_y + body_height - side),
                        },
                        .clip = .target,
                        .capture = false,
                    },
                    .layout = .{ .sizing = .{ .width = .fixed(dent_width), .height = .fixed(side) } },
                    .decoration = .{ .background = photo.rib.mix(.black, 0.45), .corner_radius = .all(side / 2) },
                });
            }
        }

        /// The photo's bottom band: the visible slice of a box as large as the photo, so its lower corners are the photo's.
        fn apron(ui: *Ui, size: [2]f32, top: f32, color: zui.Color, corners: PhotoCorners) void {
            ui.open(.{
                .floating = .{ .offset = .{ 0, top }, .clip = .target, .capture = false },
                .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1] - top) } },
                .clip = .both,
            });
            defer ui.close();
            ui.box(.{
                .floating = .{ .offset = .{ 0, -top }, .clip = .target, .capture = false },
                .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) } },
                .decoration = .{ .background = color, .corner_radius = .all(corners.radius), .corner_shape = corners.shape },
            });
        }

        fn floatingBox(ui: *Ui, offset: [2]f32, size: [2]f32, color: zui.Color, radius: f32) void {
            ui.box(.{
                .floating = .{ .offset = offset, .clip = .target, .capture = false },
                .layout = .{ .sizing = .{ .width = .fixed(@max(0, size[0])), .height = .fixed(@max(0, size[1])) } },
                .decoration = .{ .background = color, .corner_radius = .all(radius) },
            });
        }

        fn dragGhost(ui: *Ui, shell: *const Shell, capture: Capture, status: PhotoLoads.Status) void {
            const colors = shell.colors;
            const pointer = ui.primaryPointer() orelse return;
            ui.open(.{
                .id = ids.@"inspections.ghost",
                .floating = .{ .attach_to = .root, .offset = .{ pointer.position[0] + 14, pointer.position[1] + 14 }, .z = 400, .capture = false },
                .layout = .{ .direction = .top_to_bottom, .padding = .all(6), .child_gap = 4 },
                .decoration = .{ .background = colors.get(.surface_raised), .border = .{ .color = colors.get(.accent), .widths = .all(1) }, .corner_radius = .all(8), .nested_corners = .{ .lead = .children } },
            });
            defer ui.close();
            picture(ui, shell, ids.@"inspections.ghost".child("picture"), status, .{ 96, 72 });
            shell.print(ui, .tiny, "{f}", .{capture.container});
        }
    };
}
