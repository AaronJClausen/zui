const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const zui_widgets = @import("zui_widgets");
const hueColor = @import("../shared.zig").hueColor;
const port_feed = @import("../port_feed.zig");
const port = port_feed.port;
const Clock = @import("dashboard.zig").Clock;
const messages_module = @import("../messages.zig");
const Messages = messages_module.Messages;
const manifests = @import("manifests.zig");
const Container = manifests.Container;
const CustomsLedger = manifests.CustomsLedger;
const inspections_file = @This();

/// The boxes the gate's cameras photographed today, before the shift.
pub const gate_capture_count = 4980;

/// One gate camera's photo of a container, as its made-up decode paints
/// it: the sky, the apron, the box and its ribs, and a dent where the
/// capture shows damage. Lengths are fractions of the photo.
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
    /// The capture scrolled away before its decode finished.
    Canceled,
    /// The `Io` had no thread to spare, and decoding inline would block the UI.
    NoThreadAvailable,
};

/// Each capture's photo, by its container's key. Enough slots for a
/// screenful plus what waits to be released after a fast scroll.
pub const PhotoLoads = zui_async.KeyedLoads(u64, PhotoError!GatePhoto, .{ .capacity = 512, .unread_frames_before_release = 20, .Progress = f32 });

/// What became of every decode since the tour started.
pub const PhotoOutcomes = struct {
    loaded: u32 = 0,
    abandoned: u32 = 0,
};

/// The counts come through a source rather than straight from the
/// decoders, so a recorded frame carries them and replays the same.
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

/// What the capture of `key` shows wrong with its box, as the message that
/// says it; null for none.
pub fn defectOf(key: u64) ?Messages.Key {
    const bits = mix(key);
    if (bits % 128 != 0) return null;
    return defects[@intCast((bits >> 8) % defects.len)];
}

/// The gate captures a defect flagged, in the order they were taken.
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

/// A slow, made-up decode: sleeps in steps, reporting progress and stopping
/// early once nobody shows the capture, then paints it from its key.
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

/// Which captures the grid shows.
pub const Filter = enum { all, flagged, held };

/// What the inspector made of a capture.
pub const Verdict = enum(u8) { unsorted, clear, damage, hold };

/// One capture in the grid: a gate camera's photo of a box that came by
/// road, or a quay camera's of one customs holds.
pub const Capture = struct {
    container: Container,
    /// Its entry in the ledger, for a box customs holds.
    ledger_index: ?u8 = null,

    pub fn key(capture: Capture) u64 {
        return capture.container.key();
    }

    pub fn gate(capture: Capture) u8 {
        return @intCast(1 + (mix(capture.key()) >> 16) % 3);
    }

    /// When it was taken, in port time.
    pub fn takenAt(capture: Capture, ledger: *const CustomsLedger) u32 {
        if (capture.ledger_index) |index| return ledger.entries[index].held_at;
        return 60 + capture.container.index * 4;
    }

    pub fn defect(capture: Capture) ?Messages.Key {
        return defectOf(capture.key());
    }
};

/// The captures `filter` shows: the boxes customs holds first, then the
/// gate's.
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

    /// Where the capture of `key` is in the list; null when the filter
    /// leaves it out.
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

/// The last verdicts given, newest last, so Ctrl+Z takes them back in
/// order; the oldest falls off once it is full.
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

/// A damage claim raised on a capture, as the page lists it; the port
/// keeps the claim itself.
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
    "inspections.track",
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
/// The bins a capture is dragged onto: Clear, Damage and Hold.
pub const clear_bin_id = ids.@"inspections.clear";
pub const damage_bin_id = ids.@"inspections.damage";
pub const hold_bin_id = ids.@"inspections.hold";
pub const undo_id = ids.@"inspections.undo";
/// The enlarged capture Space opens.
pub const loupe_id = ids.@"inspections.loupe";
/// The decoder's counts: decoded, in flight, abandoned and waiting.
pub const decoder_readout_ids = [_]zui.Id{ ids.@"inspections.decoded", ids.@"inspections.in_flight", ids.@"inspections.abandoned", ids.@"inspections.waiting" };
pub const claims_id = ids.@"inspections.claims";
pub const toasts_id = ids.@"inspections.toasts";

/// The id of the capture at `position` in the grid.
pub fn captureId(position: u32) zui.Id {
    return .indexed("inspections.capture", position);
}

const thumbnail_width = 128;
const thumbnail_height = 96;
const caption_height = 22;
const tile_gap = 8;
const tile_pitch = thumbnail_height + caption_height + tile_gap;
const side_width = 300;
const grid_panel_padding = 4;
const track_width = 10;
const picture_height = 190;
const loupe_size: [2]f32 = .{ 480, 360 };

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    return struct {
        /// Clearing the containers customs or the gate flagged, from their
        /// photos: a virtual grid of the day's captures, each decoded
        /// through `KeyedLoads` on other threads with progress and
        /// cancelled once scrolled away; bins to drag a capture onto, or
        /// C, D and H, Ctrl+Z to undo, and Space for the loupe. Clearing a
        /// held box clears its customs hold in the port, so its vessel may
        /// sail once her last is cleared; finding one damaged raises a
        /// claim in the port, which her History lists.
        pub const Inspections = struct {
            /// The page's ids and its captures, for a test that reaches
            /// into Inspections.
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
            columns: u32 = 1,
            /// Set when the keyboard moves the selection, so the grid
            /// scrolls it into view once.
            reveal_selected: bool = false,
            loupe_open: bool = false,
            claims: [claim_capacity]Claim = undefined,
            claims_newest: usize = claim_capacity - 1,
            claims_count: usize = 0,
            claims_raised: u32 = 0,
            toast_storage: [4]zui_widgets.ToastEntry = undefined,
            toasts: zui_widgets.ToastQueue = undefined,
            /// This frame's copy of the ledger, published once it changes.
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
                    ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 12 } });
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

            /// The decoder. Runs after every frame, on whichever page, so
            /// decodes finish and release even once the page is left.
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

            /// The captures the grid shows, in its order.
            pub fn captures(page: *const Inspections) CaptureList {
                return .{ .filter = page.filter, .ledger = &page.ledger };
            }

            /// What the inspector made of `capture`.
            pub fn verdictOf(page: *const Inspections, capture: Capture) Verdict {
                if (capture.ledger_index) |index| return switch (page.ledger.entries[index].inspection) {
                    .awaiting => .unsorted,
                    .held => .hold,
                    .damaged => .damage,
                    .cleared => .clear,
                };
                return page.gate_verdicts[capture.container.index];
            }

            /// The claims raised, newest first.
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
                widgets.readout(ui, ids.@"inspections.captures", .{ .widest = "8,888", .label = shell.message(.inspections_captures_label, .{}) }, "{f}", .{manifests.Thousands{ .value = @as(u64, gate_capture_count) + page.ledger.count }});
                shell.label(ui, .body, shell.message(.inspections_captures, .{}));
                widgets.readout(ui, ids.@"inspections.flagged", .{ .widest = "888", .label = shell.message(.inspections_flagged_label, .{}) }, "{d}", .{flagged_gate_captures.len + page.ledger.count});
                shell.label(ui, .body, shell.message(.inspections_flagged, .{}));
                var held: u32 = 0;
                for (page.ledger.slice()) |entry| held += @intFromBool(entry.inspection.holds());
                widgets.readout(ui, ids.@"inspections.held", .{ .widest = "88", .label = shell.message(.inspections_held_label, .{}) }, "{d}", .{held});
                shell.label(ui, .body, shell.message(.inspections_held, .{}));
                shell.spacer(ui);
                shell.label(ui, .caption, shell.message(.inspections_keys, .{}));
                if (widgets.segmented(ui, filter_id, &page.filter, .{ .label = shell.message(.inspections_show, .{}), .labels = shell.tagLabels(Filter, "inspections_filter_", "") })) {
                    page.selected = 0;
                    ui.setScrollOffset(grid_id, .{ 0, 0 });
                }
                if (widgets.button(ui, ids.@"inspections.next", shell.message(.inspections_next_unsorted, .{}), .{ .variant = .secondary, .size = .small })) page.selectNextUnsorted();
                if (widgets.button(ui, undo_id, shell.message(.inspections_undo, .{}), .{ .variant = .secondary, .size = .small, .disabled = page.undo.len == 0 })) page.undoLast(shell);
            }

            fn handleKeys(page: *Inspections, ui: *Ui, shell: *const Shell) void {
                const list = page.captures();
                const last = list.count() -| 1;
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
                        .up => page.selected -|= page.columns,
                        .down => page.selected = @min(last, page.selected + page.columns),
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

            /// Gives `capture` `verdict`, as a key or a drop on a bin does:
            /// a held box cleared or held again tells the port.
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
                const viewport = ui.rectOf(grid_id) orelse zui.Rect{ .width = 840, .height = 600 };
                page.columns = @max(1, @as(u32, @intFromFloat((viewport.width - tile_gap) / (thumbnail_width + tile_gap))));
                const columns = page.columns;
                const total_rows = (list.count() + columns - 1) / columns;
                const content_height = @as(f32, @floatFromInt(total_rows)) * tile_pitch + tile_gap;

                if (page.reveal_selected) {
                    page.reveal_selected = false;
                    const row_top = @as(f32, @floatFromInt(page.selected / columns)) * tile_pitch;
                    var offset = ui.scrollOffset(grid_id);
                    if (row_top < offset[1]) offset[1] = row_top;
                    if (row_top + tile_pitch + tile_gap > offset[1] + viewport.height) offset[1] = row_top + tile_pitch + tile_gap - viewport.height;
                    ui.setScrollOffset(grid_id, offset);
                }
                const offset = std.math.clamp(ui.scrollOffset(grid_id)[1], 0, @max(0, content_height - viewport.height));
                const first_row: u32 = @min(total_rows, @as(u32, @intFromFloat(@max(0, @floor(offset / tile_pitch) - 1))));
                const last_row: u32 = @min(total_rows, @as(u32, @intFromFloat(@max(0, @ceil((offset + viewport.height) / tile_pitch)))) + 1);

                ui.open(.{
                    .layout = .{ .sizing = .grow_both, .padding = .{ .left = grid_panel_padding, .top = grid_panel_padding, .bottom = grid_panel_padding } },
                    .decoration = .{ .background = colors.get(.surface), .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8) },
                });
                defer ui.close();
                {
                    ui.open(.{
                        .id = grid_id,
                        .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .{ .left = tile_gap, .top = tile_gap } },
                        .scroll = .{},
                        .semantics = .{ .role = .list_box, .label = shell.message(.inspections_grid_label, .{}) },
                    });
                    defer ui.close();
                    if (list.count() == 0) {
                        shell.labelColored(ui, .body, colors.get(.on_surface_muted), shell.message(.inspections_none_held, .{}));
                    }
                    ui.box(.{ .layout = .{ .sizing = .{ .height = .fixed(@as(f32, @floatFromInt(first_row)) * tile_pitch) } } });
                    for (first_row..last_row) |row| {
                        ui.open(.{ .layout = .{ .sizing = .{ .height = .fixed(tile_pitch) }, .child_gap = tile_gap } });
                        defer ui.close();
                        const first_position = row * columns;
                        for (first_position..@min(first_position + columns, list.count())) |position_usize| {
                            const position: u32 = @intCast(position_usize);
                            const capture = list.at(position);
                            const status = photos.get(capture.key());
                            on_screen.getPtr(std.meta.activeTag(status)).* += 1;
                            if (page.tile(ui, shell, position, capture, status)) dragged.* = capture;
                        }
                    }
                    ui.box(.{ .layout = .{ .sizing = .{ .height = .fixed(@as(f32, @floatFromInt(total_rows - last_row)) * tile_pitch) } } });
                }
                scrollTrack(ui, shell, offset, viewport.height, content_height);
                if (page.loupe_open and list.count() != 0) page.loupe(ui, shell, list.at(page.selected), photos.get(list.at(page.selected).key()));
            }

            /// Returns whether a pointer is dragging the capture.
            fn tile(page: *Inspections, ui: *Ui, shell: *const Shell, position: u32, capture: Capture, status: PhotoLoads.Status) bool {
                const colors = shell.colors;
                const id = captureId(position);
                const verdict = page.verdictOf(capture);
                const is_selected = position == page.selected;
                if (ui.clicked(id)) page.selected = position;
                const is_dragged = ui.dragging(id) != null;
                if (is_dragged) ui.startDrag(id, CaptureDrag{ .key = capture.key() });

                const ring: ?zui.Color = if (is_selected) colors.get(.accent) else switch (verdict) {
                    .clear => colors.get(.success),
                    .damage => colors.get(.warning),
                    .hold => colors.get(.danger),
                    .unsorted => if (ui.hovered(id)) colors.get(.on_surface_muted) else null,
                };
                var name_bytes: [24]u8 = undefined;
                const name = std.fmt.bufPrint(&name_bytes, "{f}", .{capture.container}) catch "";
                ui.open(.{
                    .id = id,
                    .interactive = true,
                    .cursor = if (is_dragged) .grabbing else .pointer,
                    .gestures = .{ .drag = true },
                    .semantics = .{ .role = .option, .label = name, .state = .{ .selected = is_selected } },
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(thumbnail_width), .height = .fixed(thumbnail_height + caption_height) }, .child_gap = 2 },
                });
                defer ui.close();
                {
                    ui.open(.{
                        .layout = .{ .sizing = .{ .width = .fixed(thumbnail_width), .height = .fixed(thumbnail_height) }, .padding = .all(if (ring != null) 2 else 0) },
                        .decoration = .{ .background = ring, .corner_radius = .all(6) },
                    });
                    defer ui.close();
                    const inner: [2]f32 = if (ring != null) .{ thumbnail_width - 4, thumbnail_height - 4 } else .{ thumbnail_width, thumbnail_height };
                    picture(ui, shell, id.child("picture"), status, inner, 4);
                }
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(caption_height) }, .padding = .{ .left = 2, .right = 2 }, .child_gap = 4, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    shell.labelColored(ui, .tiny, if (is_selected) colors.get(.on_surface) else colors.get(.on_surface_muted), name);
                    shell.spacer(ui);
                    if (capture.ledger_index != null) shell.labelColored(ui, .tiny, colors.get(.on_surface), shell.message(.inspections_tile_held, .{}));
                }
                return is_dragged;
            }

            fn sidePanel(page: *Inspections, ui: *Ui, shell: *const Shell, photos: anytype) void {
                const colors = shell.colors;
                ui.open(.{
                    .id = ids.@"inspections.side",
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(side_width), .height = .grow }, .child_gap = 12 },
                    .scroll = .{},
                });
                defer ui.close();
                const list = page.captures();
                if (list.count() != 0) {
                    shell.openCard(ui, "", .{ .width = .grow });
                    defer ui.close();
                    const capture = list.at(page.selected);
                    picture(ui, shell, ids.@"inspections.picture", photos.get(capture.key()), .{ side_width - 34, picture_height }, 6);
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
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8 } });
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
                        .background = if (hovering) emphasis.container(colors) else colors.get(.surface),
                        .border = .{ .color = if (hovering) emphasis.fill(colors) else colors.get(.outline_muted), .widths = .all(if (hovering) 2 else 1) },
                        .corner_radius = .all(8),
                    },
                });
                defer ui.close();
                shell.printColored(ui, .title, if (hovering) emphasis.onContainer(colors) else emphasis.text(colors), "{d}", .{page.binCount(verdict)});
                shell.labelColored(ui, .caption, if (hovering) emphasis.onContainer(colors) else colors.get(.on_surface_muted), if (hovering) shell.message(.inspections_drop_to_file, .{}) else name);
            }

            fn decoderLine(ui: *Ui, shell: *const Shell, on_screen: anytype) void {
                const widgets = shell.widgets;
                const outcomes = ui.source(.gate_photo_outcomes).get() orelse PhotoOutcomes{};
                ui.open(.{ .semantics = .{ .role = .group, .label = shell.message(.inspections_decoder, .{}) }, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 6, .child_alignment = .{ .y = .center } } });
                defer ui.close();
                shell.label(ui, .caption, shell.message(.inspections_decoded, .{}));
                widgets.readout(ui, decoder_readout_ids[0], .{ .widest = "88888", .overflow = "99999+", .label = shell.message(.inspections_decoded_label, .{}) }, "{d}", .{outcomes.loaded});
                shell.label(ui, .caption, shell.message(.inspections_in_flight, .{}));
                widgets.readout(ui, decoder_readout_ids[1], .{ .widest = "888", .label = shell.message(.inspections_in_flight_label, .{}) }, "{d}", .{on_screen.get(.running)});
                shell.label(ui, .caption, shell.message(.inspections_abandoned, .{}));
                widgets.readout(ui, decoder_readout_ids[2], .{ .widest = "88888", .overflow = "99999+", .label = shell.message(.inspections_abandoned_label, .{}) }, "{d}", .{outcomes.abandoned});
                shell.label(ui, .caption, shell.message(.inspections_waiting, .{}));
                widgets.readout(ui, decoder_readout_ids[3], .{ .widest = "888", .label = shell.message(.inspections_waiting_label, .{}) }, "{d}", .{on_screen.get(.idle)});
            }

            fn loupe(page: *const Inspections, ui: *Ui, shell: *const Shell, capture: Capture, status: PhotoLoads.Status) void {
                const colors = shell.colors;
                ui.open(.{
                    .id = loupe_id,
                    .floating = .{ .attach_to = .parent, .offset = .{ 24, 24 }, .z = 60 },
                    .semantics = .{ .role = .dialog, .label = shell.message(.inspections_loupe, .{}) },
                    .layout = .{ .direction = .top_to_bottom, .padding = .all(12), .child_gap = 8 },
                    .decoration = .{ .background = colors.get(.surface_raised), .border = .{ .color = colors.get(.accent), .widths = .all(1) }, .corner_radius = .all(10) },
                });
                defer ui.close();
                picture(ui, shell, ids.@"inspections.loupe.picture", status, loupe_size, 6);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                shell.print(ui, .heading, "{f}", .{capture.container});
                shell.spacer(ui);
                shell.label(ui, .caption, shell.message(.inspections_loupe_closes, .{}));
                ui.close();
                page.details(ui, shell, capture);
            }
        };

        /// The capture once decoded, and a placeholder of its size until then.
        fn picture(ui: *Ui, shell: *const Shell, id: zui.Id, status: PhotoLoads.Status, size: [2]f32, radius: f32) void {
            const colors = shell.colors;
            switch (status) {
                .ready => |photo| containerPhoto(ui, photo, size, radius),
                .idle => shell.widgets.skeleton(ui, id, .{ .shape = .{ .block_aspect = size[0] / size[1] }, .width = .fixed(size[0]), .label = shell.message(.inspections_waiting_label, .{}) }),
                .running => |progress| {
                    ui.open(placeholderOf(shell, size, radius));
                    defer ui.close();
                    shell.widgets.progressBar(ui, id, progress, .{ .label = shell.message(.inspections_decoding, .{}), .width = .fixed(size[0] * 0.6) });
                },
                .failed, .canceled => {
                    ui.open(placeholderOf(shell, size, radius));
                    defer ui.close();
                    shell.labelColored(ui, .tiny, colors.get(.on_surface_muted), shell.message(.inspections_not_decoded, .{}));
                },
            }
        }

        fn placeholderOf(shell: *const Shell, size: [2]f32, radius: f32) Ui.Element {
            return .{
                .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
                .decoration = .{ .background = shell.colors.get(.surface_sunken), .corner_radius = .all(radius) },
            };
        }

        fn containerPhoto(ui: *Ui, photo: GatePhoto, size: [2]f32, radius: f32) void {
            const width = size[0];
            const height = size[1];
            const sky: Ui.Effects = .{ .gradient = .{ .from = photo.sky_top, .to = photo.sky_bottom, .angle = std.math.pi / 2.0 } };
            ui.open(.{
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(width), .height = .fixed(height) } },
                .decoration = .{ .background = photo.sky_top.mix(photo.sky_bottom, 0.5), .corner_radius = .all(radius) },
                .effects = &sky,
                .clip = .both,
            });
            defer ui.close();
            const apron_top = @round(height * 0.72);
            floatingBox(ui, .{ 0, apron_top }, .{ width, height - apron_top }, photo.apron, 0);
            const body_x = @round(width * photo.body_left);
            const body_y = @round(height * photo.body_top);
            const body_width = @round(width * photo.body_width);
            const body_height = @round(height * photo.body_height);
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
                ui.box(.{
                    .floating = .{ .offset = .{ body_x + @round(body_width * dent.across), body_y + @round(body_height * dent.down) }, .clip = .target, .capture = false },
                    .layout = .{ .sizing = .{ .width = .fixed(side * 1.4), .height = .fixed(side) } },
                    .decoration = .{ .background = photo.rib.mix(.black, 0.45), .corner_radius = .all(side / 2) },
                });
            }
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
                .decoration = .{ .background = colors.get(.surface_raised), .border = .{ .color = colors.get(.accent), .widths = .all(1) }, .corner_radius = .all(8) },
            });
            defer ui.close();
            picture(ui, shell, ids.@"inspections.ghost".child("picture"), status, .{ 96, 72 }, 4);
            shell.print(ui, .tiny, "{f}", .{capture.container});
        }

        /// A scrollbar zui does not draw for you: the thumb follows the
        /// offset, and pressing or dragging on the track sets it.
        fn scrollTrack(ui: *Ui, shell: *const Shell, offset: f32, visible_height: f32, content_height: f32) void {
            const colors = shell.colors;
            const track_id = ids.@"inspections.track";
            const maximum_offset = @max(1, content_height - visible_height);
            const track_height = (ui.rectOf(track_id) orelse zui.Rect{ .height = visible_height }).height;
            const thumb_height = std.math.clamp(track_height * visible_height / @max(1, content_height), 24, @max(24, track_height));
            const thumb_top = @max(0, track_height - thumb_height) * std.math.clamp(offset / maximum_offset, 0, 1);
            if (ui.pressed(track_id)) if (ui.pointerLocal(track_id)) |local| {
                const fraction = std.math.clamp((local[1] - thumb_height / 2) / @max(1, track_height - thumb_height), 0, 1);
                ui.setScrollOffset(grid_id, .{ 0, fraction * maximum_offset });
            };
            ui.open(.{
                .id = track_id,
                .interactive = true,
                .cursor = .resize_vertical,
                .layout = .{ .sizing = .{ .width = .fixed(shell.tokens.target_floors.get(.pointer)), .height = .grow }, .padding = .{ .right = grid_panel_padding }, .child_alignment = .{ .x = .end } },
            });
            defer ui.close();
            ui.open(.{
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(track_width), .height = .grow } },
                .decoration = .{ .background = colors.get(.surface_sunken), .corner_radius = .all(track_width / 2) },
            });
            defer ui.close();
            ui.box(.{ .layout = .{ .sizing = .{ .height = .fixed(thumb_top) } } });
            ui.box(.{
                .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(thumb_height) } },
                .decoration = .{ .background = if (ui.hovered(track_id) or ui.pressed(track_id)) colors.get(.accent) else colors.get(.on_surface_muted), .corner_radius = .all(track_width / 2) },
            });
        }
    };
}
