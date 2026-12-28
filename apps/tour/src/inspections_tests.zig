const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");
const manifests_tests = @import("manifests_tests.zig");

const testing = std.testing;
const window = tests.default_window;
const ticks_per_hour = 360;
const most_decode_waits = 200;
const decode_wait_milliseconds = 25;

fn Fixture(comptime kit: type) type {
    return struct {
        const Self = @This();
        const parts = @FieldType(manifests_tests.ScreensOf(kit), "inspections").parts;

        tour_fixture: manifests_tests.Fixture(kit) = .{},

        fn init(fixture: *Self) !void {
            try fixture.tour_fixture.init();
            fixture.harness().ui.release(fixture.harness().settledFrame(.inspections, window));
        }

        fn deinit(fixture: *Self) void {
            fixture.tour_fixture.deinit();
        }

        fn harness(fixture: *Self) *tests.Harness(kit) {
            return &fixture.tour_fixture.harness;
        }

        fn page(fixture: *Self) *@FieldType(manifests_tests.ScreensOf(kit), "inspections") {
            return &fixture.harness().tour.screens.inspections;
        }

        fn verdictAt(fixture: *Self, position: u32) parts.Verdict {
            return fixture.page().verdictOf(fixture.page().captures().at(position));
        }

        fn outcomes(fixture: *Self) parts.PhotoOutcomes {
            return fixture.harness().tour.sources.gate_photo_outcomes.zuiView().get() orelse .{};
        }

        fn waitForDecodes(fixture: *Self, comptime done: anytype) !void {
            for (0..most_decode_waits) |_| {
                fixture.harness().ui.release(fixture.harness().frame(window));
                if (done(fixture.outcomes())) return;
                try std.Io.sleep(testing.io, .fromMilliseconds(decode_wait_milliseconds), .awake);
            }
            return error.DecodesNeverFinished;
        }

        fn drag(fixture: *Self, from: zui.Id, to: zui.Id) !void {
            const placed = fixture.harness().frame(window);
            const start = placed.rectOf(from) orelse return error.NotPlaced;
            const end = placed.rectOf(to) orelse return error.NotPlaced;
            fixture.harness().ui.release(placed);
            dragBetween(fixture.harness(), .{ start.x + start.width / 2, start.y + start.height / 2 }, .{ end.x + end.width / 2, end.y + end.height / 2 });
        }
    };
}

pub fn dragBetween(harness: anytype, start: [2]f32, end: [2]f32) void {
    const middle: [2]f32 = .{ (start[0] + end[0]) / 2, (start[1] + end[1]) / 2 };
    const steps = [_]struct { at: [2]f32, kind: enum { down, move, up } }{
        .{ .at = start, .kind = .down },
        .{ .at = middle, .kind = .move },
        .{ .at = end, .kind = .move },
        .{ .at = end, .kind = .up },
    };
    for (steps) |step| {
        const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = step.at, .at = .fromNanoseconds(harness.frame_number * std.time.ns_per_s / 60) };
        const events: []const zui.Event = switch (step.kind) {
            .down => &.{ .{ .pointer_move = .{ .pointer = pointer } }, .{ .pointer_down = .{ .pointer = pointer } } },
            .move => &.{.{ .pointer_move = .{ .pointer = pointer } }},
            .up => &.{.{ .pointer_up = .{ .pointer = pointer } }},
        };
        harness.ui.release(harness.frameWith(window, events));
    }
    harness.ui.release(harness.frame(window));
}

fn abandonedSome(outcomes: anytype) bool {
    return outcomes.abandoned != 0;
}

fn loadedSome(outcomes: anytype) bool {
    return outcomes.loaded != 0;
}

test "the grid declares only the captures in view, decodes them through KeyedLoads and abandons those scrolled away" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    {
        const shown = fixture.harness().frame(window);
        defer fixture.harness().ui.release(shown);
        try testing.expect(shown.diagnostics.ok());
        var placed: usize = 0;
        for (0..400) |position| placed += @intFromBool(shown.rectOf(parts.captureId(@intCast(position))) != null);
        try testing.expect(placed >= 12 and placed < 120);
        try testing.expect(shown.rectOf(parts.captureId(parts.gate_capture_count - 1)) == null);
    }
    fixture.harness().ui.setScrollOffset(parts.grid_id, .{ 0, 1e7 });
    for (0..30) |_| fixture.harness().ui.release(fixture.harness().frame(window));
    try fixture.waitForDecodes(abandonedSome);
    try fixture.waitForDecodes(loadedSome);
    const shown = fixture.harness().frame(window);
    defer fixture.harness().ui.release(shown);
    try testing.expect(shown.rectOf(parts.captureId(parts.gate_capture_count - 1)) != null);
    try testing.expect(shown.rectOf(parts.captureId(0)) == null);
}

test "C, D and H judge the selected capture, a drag onto a bin files it, and Ctrl+Z undoes them in order" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.harness().pressKey(.c);
        try testing.expectEqual(parts.Verdict.clear, fixture.verdictAt(0));
        fixture.harness().pressKey(.right);
        fixture.harness().pressKey(.d);
        try testing.expectEqual(parts.Verdict.damage, fixture.verdictAt(1));
        try testing.expectEqual(@as(u32, 1), fixture.page().claims_raised);
        try fixture.drag(parts.captureId(2), parts.hold_bin_id);
        try testing.expectEqual(parts.Verdict.hold, fixture.verdictAt(2));
        {
            const shown = fixture.harness().frame(window);
            defer fixture.harness().ui.release(shown);
            try testing.expect(shown.diagnostics.ok());
            try testing.expect(tests.textOf(shown, "Claims · 1"));
        }
        const control: zui.Modifiers = .{ .control = true };
        fixture.harness().pressChord(.z, control);
        try testing.expectEqual(parts.Verdict.unsorted, fixture.verdictAt(2));
        fixture.harness().pressChord(.z, control);
        try testing.expectEqual(parts.Verdict.unsorted, fixture.verdictAt(1));
        fixture.harness().pressChord(.z, control);
        try testing.expectEqual(parts.Verdict.unsorted, fixture.verdictAt(0));
    }
}

fn workingAndDischarged(vessel: ?*const tour.port.Vessel) bool {
    const known = vessel orelse return false;
    return known.phase == .working and known.discharged >= known.moves;
}

fn departingOrGone(vessel: ?*const tour.port.Vessel) bool {
    const known = vessel orelse return true;
    return known.phase == .departing or known.phase == .departed;
}

test "a customs hold set in Manifests and cleared in Inspections lets the vessel depart, and not before" {
    inline for (.{ tests.renderers[0], tests.renderers[2] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const manifest_parts = manifests_tests.Fixture(kit).parts;
        const parts = Fixture(kit).parts;
        var fixture: manifests_tests.Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        var nearest: ?*const tour.port.Vessel = null;
        for (fixture.snapshot().vesselList()) |*vessel| {
            if (vessel.phase != .working) continue;
            if (nearest == null or vessel.discharged * 1000 / vessel.moves > nearest.?.discharged * 1000 / nearest.?.moves) nearest = vessel;
        }
        const serial = nearest.?.serial;
        fixture.page().choose(.{ .serial = serial });
        fixture.settle();
        try fixture.harness.click(manifest_parts.table_id.indexedChild("row", 0));
        try fixture.harness.click(manifest_parts.hold_id);
        fixture.step(1);
        try testing.expectEqual(@as(u16, 1), fixture.vessel(serial).?.customs_holds);

        try fixture.stepUntil(serial, 12, workingAndDischarged);
        for (0..2) |_| {
            fixture.step(ticks_per_hour);
            try testing.expectEqual(tour.port.Phase.working, fixture.vessel(serial).?.phase);
        }

        fixture.harness.ui.release(fixture.harness.settledFrame(.inspections, window));
        const inspections = &fixture.harness.tour.screens.inspections;
        const held = inspections.captures().at(0);
        try testing.expectEqual(serial, held.container.serial);
        try testing.expectEqual(parts.Verdict.unsorted, inspections.verdictOf(held));
        inspections.selected = 0;
        fixture.harness.pressKey(.c);
        fixture.step(1);
        try testing.expectEqual(@as(u16, 0), fixture.vessel(serial).?.customs_holds);
        fixture.harness.pressChord(.z, .{ .control = true });
        fixture.step(1);
        try testing.expectEqual(@as(u16, 1), fixture.vessel(serial).?.customs_holds);
        try testing.expectEqual(tour.port.Phase.working, fixture.vessel(serial).?.phase);
        fixture.harness.pressKey(.c);
        fixture.step(1);
        try testing.expectEqual(@as(u16, 0), fixture.vessel(serial).?.customs_holds);

        try fixture.stepUntil(serial, 3, departingOrGone);
        fixture.harness.ui.release(fixture.harness.settledFrame(.manifests, window));
        try testing.expectEqual(manifest_parts.Inspection.cleared, fixture.page().ledger.entries[0].inspection);
    }
}

test "a Damage verdict on a held box raises a claim in the port, and her History lists it" {
    const kit = tests.KitFor(tests.renderers[0]);
    const manifest_parts = manifests_tests.Fixture(kit).parts;
    var fixture: manifests_tests.Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const working = for (fixture.snapshot().vesselList()) |vessel| {
        if (vessel.phase == .working) break vessel;
    } else return error.NoVesselWorking;
    const serial = working.serial;
    const kind = working.kind;
    fixture.page().choose(.{ .serial = serial });
    fixture.settle();
    try fixture.harness.click(manifest_parts.table_id.indexedChild("row", 0));
    try fixture.harness.click(manifest_parts.hold_id);
    fixture.step(1);

    fixture.harness.ui.release(fixture.harness.settledFrame(.inspections, window));
    const inspections = &fixture.harness.tour.screens.inspections;
    const held = inspections.captures().at(0);
    try testing.expectEqual(serial, held.container.serial);
    inspections.selected = 0;
    fixture.harness.pressKey(.d);
    fixture.step(1);
    try testing.expectEqual(@as(u32, 1), fixture.harness.tour.port_feed.model.damage_claims);

    fixture.harness.ui.release(fixture.harness.settledFrame(.vessels, window));
    const vessels = &fixture.harness.tour.screens.vessels;
    vessels.openLive(serial);
    vessels.tab = .history;
    fixture.settle();
    const listed = fixture.harness.frame(window);
    defer fixture.harness.ui.release(listed);
    const claimed: manifest_parts.Container = .{ .serial = serial, .index = held.container.index, .kind = kind };
    var said_bytes: [64]u8 = undefined;
    const said = try std.fmt.bufPrint(&said_bytes, "  damage claim raised on {f}", .{claimed});
    const listed_claim = for (listed.commands()) |command| {
        if (command.payload == .text and std.mem.endsWith(u8, command.payload.text.content, said)) break true;
    } else false;
    try testing.expect(listed_claim);
}

test "Space opens the loupe over the grid and Escape closes it, and Inspections audits clean in light and dark with it open" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.harness().pressKey(.space);
    try testing.expect(fixture.page().loupe_open);
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const audited = fixture.harness().frameToAudit(.inspections, theme);
        defer fixture.harness().ui.release(audited);
        try testing.expect(audited.rectOf(parts.loupe_id) != null);
        const tokens = &fixture.harness().tour.appearance.tokens;
        const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
        for (findings.slice()) |finding| tests.printFinding(theme, .inspections, finding);
        finding_count += findings.slice().len + findings.dropped;
    }
    try testing.expectEqual(0, finding_count);
    fixture.harness().pressKey(.escape);
    try testing.expect(!fixture.page().loupe_open);
}

const corner_sizes = std.enums.values(zui.design.CornerSize);
const corner_shapes = std.enums.values(zui.CornerShape);
const corner_tolerance = 0.01;
const most_pictures_checked = 30;
const most_pieces = 64;

fn outsideCorner(radius: f32, shape: zui.CornerShape, inset_across: f32, inset_down: f32, slack: f32) bool {
    const across = radius - inset_across;
    const down = radius - inset_down;
    if (across <= corner_tolerance or down <= corner_tolerance) return false;
    const reach = switch (shape) {
        .round => @sqrt(across * across + down * down),
        .continuous => @sqrt(@sqrt(across * across * across * across + down * down * down * down)),
        .chamfer => across + down,
    };
    return reach > radius + slack;
}

const Piece = struct {
    visible: zui.Rect,
    bounds: zui.Rect,
    radii: zui.CornerRadius = .zero,
    shape: zui.CornerShape = .round,

    fn paintsAt(piece: Piece, point: [2]f32) bool {
        if (!piece.visible.contains(point) or !piece.bounds.contains(point)) return false;
        const left = point[0] - piece.bounds.x;
        const top = point[1] - piece.bounds.y;
        const right = piece.bounds.x + piece.bounds.width - point[0];
        const bottom = piece.bounds.y + piece.bounds.height - point[1];
        return !(outsideCorner(piece.radii.top_left, piece.shape, left, top, corner_tolerance) or outsideCorner(piece.radii.top_right, piece.shape, right, top, corner_tolerance) or
            outsideCorner(piece.radii.bottom_left, piece.shape, left, bottom, corner_tolerance) or outsideCorner(piece.radii.bottom_right, piece.shape, right, bottom, corner_tolerance));
    }
};

const Pieces = struct {
    items: [most_pieces]Piece = undefined,
    count: usize = 0,
    gradients: usize = 0,

    fn add(pieces: *Pieces, piece: Piece) !void {
        if (pieces.count == most_pieces) return error.PhotoHasTooManyPieces;
        pieces.items[pieces.count] = piece;
        pieces.count += 1;
    }
};

/// What the commands of the element at `root` and what it holds paint, each cut by the clips around it.
fn piecesPainted(frame: anytype, root: @TypeOf(frame.elementCount())) !Pieces {
    const members = frame.element_id[root..frame.subtree_end[root]];
    var pieces: Pieces = .{};
    var clips: [32]zui.Rect = undefined;
    var clip_depth: usize = 0;
    for (frame.commands()) |command| {
        switch (command.payload) {
            .clip_begin => |clip| {
                clips[clip_depth] = clip;
                clip_depth += 1;
                continue;
            },
            .clip_end => {
                clip_depth -= 1;
                continue;
            },
            else => {},
        }
        if (std.mem.indexOfScalar(u64, members, command.id) == null) continue;
        var visible = command.bounds;
        for (clips[0..clip_depth]) |clip| visible = visible.intersect(clip);
        switch (command.payload) {
            .rectangle => |rectangle| try pieces.add(.{ .visible = visible, .bounds = command.bounds, .radii = rectangle.corner_radius, .shape = rectangle.corner_shape }),
            .gradient => |gradient| {
                pieces.gradients += 1;
                try pieces.add(.{ .visible = visible, .bounds = command.bounds, .radii = gradient.corner_radius, .shape = gradient.corner_shape });
            },
            .text => try pieces.add(.{ .visible = visible, .bounds = command.bounds }),
            else => {},
        }
    }
    return pieces;
}

const PictureKind = enum { ready, unready };

/// Counts the pieces of the photo that paint a point of its corners that its own outline leaves bare.
fn coveredCornerPoints(frame: anytype, tokens: anytype, picture: zui.Id, scale: f32, kind: *PictureKind) !usize {
    const root = frame.lookup(picture.hash) orelse return error.PictureNotPlaced;
    const rect = frame.rectOf(picture).?;
    const pieces = try piecesPainted(frame, root);
    try testing.expect(pieces.count > 0);
    kind.* = if (pieces.gradients > 0) .ready else .unready;
    const device_pixel = 1 / scale;
    const slack = if (scale == 1) corner_tolerance else device_pixel;
    const role_shape = tokens.corner_shapes.get(.image);
    const role_radius = role_shape.radiusIn(tokens.corner_radii.get(.image), rect).top_left;
    const outline = pieces.items[0].shape;
    const radius = pieces.items[0].radii.top_left;
    const role_fills_the_side = role_radius >= @min(rect.width, rect.height) / 2 - 2 * device_pixel;
    if (!role_fills_the_side) {
        try testing.expectApproxEqAbs(role_radius, radius, device_pixel);
        if (role_radius > 0) try testing.expectEqual(role_shape, outline);
    }
    const step = @max(1, @floor(radius / 32));
    var covered: usize = 0;
    for (0..4) |corner| {
        var across: f32 = 0.5;
        while (across < radius) : (across += step) {
            var down: f32 = 0.5;
            while (down < radius) : (down += step) {
                if (!outsideCorner(radius, outline, across, down, slack)) continue;
                const point: [2]f32 = .{
                    if (corner % 2 == 0) rect.x + across else rect.x + rect.width - across,
                    if (corner < 2) rect.y + down else rect.y + rect.height - down,
                };
                for (pieces.items[0..pieces.count]) |piece| {
                    if (!piece.paintsAt(point)) continue;
                    covered += 1;
                    if (covered <= 8) std.debug.print("{x}: a piece paints {d},{d}, outside its corner of radius {d}\n", .{ picture.hash, point[0] - rect.x, point[1] - rect.y, radius });
                }
            }
        }
    }
    return covered;
}

/// Whether the top left corner of `container` is concentric with `picture`'s, `gap` inside it.
fn expectConcentric(frame: anytype, tokens: anytype, container: zui.Id, picture: zui.Id, gap: f32) !void {
    const outer = frame.lookup(container.hash) orelse return error.ContainerNotPlaced;
    const picture_rect = frame.rectOf(picture).?;
    const role_shape = tokens.corner_shapes.get(.image);
    const radius = role_shape.radiusIn(tokens.corner_radii.get(.image), picture_rect).top_left;
    const outer_rect = frame.inspect(outer).rect;
    const outer_shape = frame.decorationOf(outer).?.corner_shape;
    const concentric = outer_shape.radiusAround(role_shape.drawnAt(.all(radius), picture_rect), radius, gap);
    const expected = if (radius == 0) frame.decorationOf(outer).?.corner_radius.top_left else @min(concentric, @min(outer_rect.width, outer_rect.height) / 2);
    try testing.expectApproxEqAbs(expected, frame.drawnCornerRadius(outer).top_left, 0.5);
}

const PictureCounts = struct {
    ready_tiles: usize = 0,
    unready_tiles: usize = 0,
    ready_loupes: usize = 0,
    unready_loupes: usize = 0,
};

fn sweepPictureCorners(comptime kit: type, fixture: *Fixture(kit), counts: *PictureCounts) !void {
    const parts = Fixture(kit).parts;
    const harness = fixture.harness();
    var covered: usize = 0;
    for (corner_sizes) |size| for (corner_shapes) |shape| {
        harness.tour.appearance.choices.factors = .{ .corner_radius = size, .corner_shape = shape };
        const frame = harness.settledFrame(.inspections, window);
        defer harness.ui.release(frame);
        const tokens = &harness.tour.appearance.tokens;
        var kind: PictureKind = undefined;
        var checked: usize = 0;
        for (0..400) |position| {
            if (checked == most_pictures_checked) break;
            const picture = parts.captureId(@intCast(position)).child("picture");
            if (frame.rectOf(picture) == null) continue;
            checked += 1;
            covered += try coveredCornerPoints(frame, tokens, picture, harness.scale, &kind);
            switch (kind) {
                .ready => counts.ready_tiles += 1,
                .unready => counts.unready_tiles += 1,
            }
        }
        covered += try coveredCornerPoints(frame, tokens, parts.loupe_picture_id, harness.scale, &kind);
        switch (kind) {
            .ready => counts.ready_loupes += 1,
            .unready => counts.unready_loupes += 1,
        }
        _ = try coveredCornerPoints(frame, tokens, parts.side_picture_id, harness.scale, &kind);
        try expectConcentric(frame, tokens, parts.loupe_id, parts.loupe_picture_id, 12);
    };
    try testing.expectEqual(0, covered);
}

test "a photo's four corners show what is behind them, at every corner size and shape, for a ready photo, a placeholder and the loupe" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.harness().pressKey(.space);
    var counts: PictureCounts = .{};
    try sweepPictureCorners(kit, &fixture, &counts);
    try testing.expect(counts.unready_tiles > 0);
    try fixture.harness().awaitDecodes(window);
    counts = .{};
    try sweepPictureCorners(kit, &fixture, &counts);
    try testing.expect(counts.ready_tiles > 0);
    try testing.expect(counts.ready_loupes > 0);
    for ([_]f32{ 1.25, 1.5, 2 }) |scale| {
        fixture.harness().scale = scale;
        try sweepPictureCorners(kit, &fixture, &counts);
    }
}

fn mouseAt(point: [2]f32) zui.Event {
    return .{ .pointer_move = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = point, .at = .zero } } };
}

fn centerOf(rect: zui.Rect) [2]f32 {
    return .{ rect.x + rect.width / 2, rect.y + rect.height / 2 };
}

const away: [2]f32 = .{ 2, 2 };

const PointerState = enum { idle, hovered, chosen };

fn settleWith(comptime kit: type, harness: *tests.Harness(kit), point: [2]f32) *const kit.Ui.Frame {
    for (0..3) |_| harness.ui.release(harness.frameWith(window, &.{mouseAt(point)}));
    return harness.frameWith(window, &.{mouseAt(point)});
}

/// The border drawn around `picture` and clear of it, if any.
fn ringAround(frame: anytype, picture: zui.Rect, gap: f32) ?@TypeOf(frame.commands()[0]) {
    for (frame.commands()) |command| {
        if (command.payload != .border) continue;
        const bounds = command.bounds;
        const around = bounds.x <= picture.x and bounds.y <= picture.y and bounds.x + bounds.width >= picture.x + picture.width and bounds.y + bounds.height >= picture.y + picture.height;
        if (around and bounds.width < picture.width + 2 * gap) return command;
    }
    return null;
}

test "a photo's rectangle is the same idle, hovered and chosen, and its ring lies outside it within half the gap, at every scale" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const harness = fixture.harness();
    const position = 7;
    const tile_id = parts.captureId(position);
    const picture_id = tile_id.child("picture");
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| {
        harness.scale = scale;
        var tile_rects: [3]zui.Rect = undefined;
        var picture_rects: [3]zui.Rect = undefined;
        for (std.enums.values(PointerState), 0..) |state, at| {
            fixture.page().selected = if (state == .chosen) position else 0;
            const placed = settleWith(kit, harness, away);
            const picture_center = centerOf(placed.rectOf(picture_id).?);
            harness.ui.release(placed);
            const frame = settleWith(kit, harness, if (state == .hovered) picture_center else away);
            defer harness.ui.release(frame);
            tile_rects[at] = frame.rectOf(tile_id).?;
            picture_rects[at] = frame.rectOf(picture_id).?;
            const ring = ringAround(frame, picture_rects[at], parts.tile_gap);
            const colors = harness.tour.appearance.tokens.colors.get(.idle);
            switch (state) {
                .idle => try testing.expect(ring == null),
                .hovered => try testing.expectEqual(colors.get(.on_surface_muted), ring.?.payload.border.color),
                .chosen => try testing.expectEqual(colors.get(.accent), ring.?.payload.border.color),
            }
            if (ring) |drawn| {
                const picture = picture_rects[at];
                const growth = [_]f32{
                    picture.x - drawn.bounds.x,
                    picture.y - drawn.bounds.y,
                    drawn.bounds.x + drawn.bounds.width - picture.x - picture.width,
                    drawn.bounds.y + drawn.bounds.height - picture.y - picture.height,
                };
                for (growth) |side| {
                    try testing.expect(side > 0);
                    try testing.expect(side <= parts.tile_gap / 2);
                }
            }
        }
        try testing.expectEqual(picture_rects[0], picture_rects[1]);
        try testing.expectEqual(picture_rects[0], picture_rects[2]);
        try testing.expectEqual(tile_rects[0], tile_rects[1]);
        try testing.expectEqual(tile_rects[0], tile_rects[2]);
    }
}

fn textWithin(frame: anytype, region: zui.Rect, content: []const u8) ?@TypeOf(frame.commands()[0]) {
    for (frame.commands()) |command| {
        if (command.payload != .text or !std.mem.eql(u8, command.payload.text.content, content)) continue;
        if (region.contains(.{ command.bounds.x, command.bounds.y })) return command;
    }
    return null;
}

fn expectWithin(inner: zui.Rect, outer: zui.Rect) !void {
    const slack = 0.01;
    try testing.expect(inner.x >= outer.x - slack and inner.y >= outer.y - slack);
    try testing.expect(inner.x + inner.width <= outer.x + outer.width + slack);
    try testing.expect(inner.y + inner.height <= outer.y + outer.height + slack);
}

test "a photo of every verdict shows hover and choice and still shows its verdict beside the container's number, at every text scale and direction" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const harness = fixture.harness();
    const page = fixture.page();
    const verdicts = [_]parts.Verdict{ .unsorted, .clear, .damage, .hold };
    for ([_]f32{ 1, 1.5, 2 }) |text_scale| for (std.enums.values(zui.ReadingDirection)) |direction| {
        harness.tour.appearance.choices.text_scale = text_scale;
        harness.tour.settings.layout_direction = direction;
        for (verdicts, 1..) |verdict, position_number| {
            const position: u32 = @intCast(position_number);
            const capture = page.captures().at(position);
            page.gate_verdicts[capture.container.index] = verdict;
            var name_bytes: [24]u8 = undefined;
            const name = try std.fmt.bufPrint(&name_bytes, "{f}", .{capture.container});
            const tile_id = parts.captureId(position);
            const picture_id = tile_id.child("picture");
            for (std.enums.values(PointerState)) |state| {
                page.selected = if (state == .chosen) position else 0;
                const placed = settleWith(kit, harness, away);
                const picture_center = centerOf(placed.rectOf(picture_id).?);
                harness.ui.release(placed);
                const frame = settleWith(kit, harness, if (state == .hovered) picture_center else away);
                defer harness.ui.release(frame);
                const tile = frame.rectOf(tile_id).?;
                const colors = harness.tour.appearance.tokens.colors.get(.idle);
                const ring = ringAround(frame, frame.rectOf(picture_id).?, parts.tile_gap);
                try testing.expectEqual(state != .idle, ring != null);
                const named = textWithin(frame, tile, name) orelse return error.NameNotShown;
                try expectWithin(named.bounds, tile);
                if (verdict == .unsorted) continue;
                const word = switch (verdict) {
                    .clear => "Clear",
                    .damage => "Damage",
                    .hold => "Hold",
                    .unsorted => unreachable,
                };
                const marked = textWithin(frame, tile, word) orelse {
                    std.debug.print("{t}, {t}, text scale {d}, {t}: the verdict is not in its caption\n", .{ verdict, state, text_scale, direction });
                    return error.VerdictNotShown;
                };
                try expectWithin(marked.bounds, tile);
                try testing.expect(named.bounds.intersect(marked.bounds).isEmpty());
                try testing.expectEqual(colors.get(switch (verdict) {
                    .clear => .on_success_container,
                    .damage => .on_warning_container,
                    .hold => .on_danger_container,
                    .unsorted => unreachable,
                }), marked.payload.text.style.color);
            }
        }
    };
}

fn sweepGhostCorners(comptime kit: type, fixture: *Fixture(kit), counts: *PictureCounts) !void {
    const parts = Fixture(kit).parts;
    const harness = fixture.harness();
    var covered: usize = 0;
    for (corner_sizes) |size| for (corner_shapes) |shape| {
        harness.tour.appearance.choices.factors = .{ .corner_radius = size, .corner_shape = shape };
        const frame = harness.settledFrame(.inspections, window);
        defer harness.ui.release(frame);
        var kind: PictureKind = undefined;
        covered += try coveredCornerPoints(frame, &harness.tour.appearance.tokens, parts.ghost_picture_id, harness.scale, &kind);
        switch (kind) {
            .ready => counts.ready_tiles += 1,
            .unready => counts.unready_tiles += 1,
        }
        try expectConcentric(frame, &harness.tour.appearance.tokens, parts.ghost_id, parts.ghost_picture_id, 6);
    };
    try testing.expectEqual(0, covered);
}

test "the photo that follows the pointer in a drag keeps its four corners, ready or not, at every corner size and shape" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const harness = fixture.harness();
    const placed = harness.frame(window);
    const start = centerOf(placed.rectOf(parts.captureId(0)).?);
    harness.ui.release(placed);
    const moved = [_][2]f32{ start, .{ start[0] + 30, start[1] + 20 }, .{ start[0] + 60, start[1] + 40 } };
    const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = start, .at = .zero };
    harness.ui.release(harness.frameWith(window, &.{ mouseAt(start), .{ .pointer_down = .{ .pointer = pointer } } }));
    for (moved) |point| harness.ui.release(harness.frameWith(window, &.{mouseAt(point)}));
    var counts: PictureCounts = .{};
    try sweepGhostCorners(kit, &fixture, &counts);
    try testing.expect(counts.unready_tiles > 0);
    try harness.awaitDecodes(window);
    counts = .{};
    try sweepGhostCorners(kit, &fixture, &counts);
    try testing.expect(counts.ready_tiles > 0);
}

const grid_scales = [_]f32{ 1, 1.25, 1.5, 2 };
const least_photo_width = 128;
const photo_gap = 8;
const pixel_tolerance = 1e-3;

fn expectWholePixels(pixels: f32) !void {
    try testing.expectApproxEqAbs(@round(pixels), pixels, pixel_tolerance);
}

fn columnsFit(count: u32, room: f32) bool {
    const columns: f32 = @floatFromInt(count);
    return columns * least_photo_width + (columns - 1) * photo_gap <= room + pixel_tolerance;
}

test "the last column ends at the room's pixel_tolerance to a pixel, no column is under the least width where one fits, and a column is added only where it fits" {
    for (grid_scales) |scale| {
        var room: f32 = 0;
        var previous: u32 = 1;
        while (room < 3000) : (room += 0.25) {
            const columns = tile_grid.columnsOf(room, least_photo_width, photo_gap, scale);
            const last = columns.count - 1;
            const edge_of_room = columns.start(last) + columns.width(last);
            try testing.expect(edge_of_room <= room + pixel_tolerance);
            try testing.expect(edge_of_room > room - 1 / scale - pixel_tolerance);
            const whole_room = room >= least_photo_width;
            for (0..columns.count) |column| {
                const index: u32 = @intCast(column);
                if (whole_room) try testing.expect(columns.width(index) >= least_photo_width - pixel_tolerance);
                try testing.expect(columns.width(index) <= @max(room, 0) + pixel_tolerance);
                try testing.expect(columns.width(index) - columns.narrowest() <= 1 / scale + pixel_tolerance);
                try testing.expect(columns.width(index) >= columns.narrowest() - pixel_tolerance);
                try expectWholePixels(columns.start(index) * scale);
                try expectWholePixels(columns.width(index) * scale);
                if (index > 0) try testing.expectApproxEqAbs(columns.start(index - 1) + columns.width(index - 1) + columns.gap(), columns.start(index), pixel_tolerance);
            }
            try testing.expect(columns.count == 1 or columnsFit(columns.count, room));
            try testing.expect(!columnsFit(columns.count + 1, room - 1 / scale));
            try testing.expect(columns.count >= previous);
            try testing.expect(columns.count - previous <= 1);
            previous = columns.count;
        }
    }
}

test "one column in a room narrower than the least width is as wide as the room" {
    for (grid_scales) |scale| {
        for ([_]f32{ 0, 1, 40, 100.5, 127 }) |room| {
            const columns = tile_grid.columnsOf(room, least_photo_width, photo_gap, scale);
            try testing.expectEqual(@as(u32, 1), columns.count);
            try testing.expect(columns.width(0) <= room + pixel_tolerance);
            try testing.expect(columns.width(0) >= room - 1 / scale - pixel_tolerance);
        }
    }
}

test "pictures are 4:3 on the columns' mean width and a row's pitch adds up, at every scale and room" {
    for (grid_scales) |scale| {
        var room: f32 = 130;
        while (room < 2000) : (room += 7) {
            const columns = tile_grid.columnsOf(room, least_photo_width, photo_gap, scale);
            const grid = tile_grid.gridOf(columns, .{ .aspect = 4.0 / 3.0, .caption_gap = 2, .caption_height = 22.4, .gap = photo_gap, .tile_count = 50 });
            try testing.expectApproxEqAbs(@as(f32, 22.4), grid.caption_height, pixel_tolerance);
            try testing.expectApproxEqAbs(grid.picture_height + grid.caption_gap + grid.caption_height, grid.tile_height, pixel_tolerance);
            try testing.expectApproxEqAbs(grid.tile_height + photo_gap, grid.pitch, pixel_tolerance);
            try testing.expectApproxEqAbs(columns.meanWidth() * 3 / 4, grid.picture_height, pixel_tolerance);
            try testing.expect(columns.narrowest() * 3 / 4 <= grid.picture_height + pixel_tolerance);
            try testing.expect(columns.narrowest() * 3 / 4 >= grid.picture_height - 1 / scale);
            try testing.expectEqual((50 + columns.count - 1) / columns.count, grid.row_count);
        }
    }
}

test "a photo that leads the view is still in view after the columns or the pitch change" {
    const spec: tile_grid.RowSpec = .{ .aspect = 4.0 / 3.0, .caption_gap = 2, .caption_height = 22, .gap = photo_gap, .tile_count = 400 };
    const view_height = 600;
    var narrow_room: f32 = 300;
    while (narrow_room < 1500) : (narrow_room += 37) {
        var wide_room = narrow_room + 11;
        while (wide_room < 1800) : (wide_room += 53) {
            for ([_]f32{ 22, 40 }) |caption_height| {
                var after_spec = spec;
                after_spec.caption_height = caption_height;
                const before = tile_grid.gridOf(tile_grid.columnsOf(narrow_room, least_photo_width, photo_gap, 1), spec);
                const after = tile_grid.gridOf(tile_grid.columnsOf(wide_room, least_photo_width, photo_gap, 1), after_spec);
                var offset: f32 = 0;
                while (offset <= before.maxOffset(view_height)) : (offset += 13) {
                    const lead = before.leadAt(offset);
                    try testing.expect(before.rowTop(before.rowOf(lead)) + before.tile_height + photo_gap > offset);
                    const kept = after.offsetKeeping(lead, view_height);
                    const row = after.rowOf(lead);
                    try testing.expect(after.rowTop(row) + photo_gap + after.tile_height > kept);
                    try testing.expect(after.rowTop(row) + photo_gap < kept + view_height);
                    try testing.expect(kept <= after.maxOffset(view_height));
                }
            }
        }
    }
}

const tile_grid = Fixture(tests.KitFor(tests.renderers[0])).parts.tile_grid;

const grid_windows = [_]f32{ 900, 1011, 1123, 1240, 1337, 1440, 1555, 1672, 1790, 1900 };

fn tileRects(frame: anytype, positions: []const u32, out: []zui.Rect, captureId: anytype) !void {
    for (positions, out) |position, *rect| rect.* = frame.rectOf(captureId(position)) orelse return error.NotPlaced;
}

const most_settling_frames = 240;
const resizing_frames = 90;

fn settleIn(comptime kit: type, harness: *tests.Harness(kit), viewport: [2]f32) *const kit.Ui.Frame {
    var previous = harness.frame(viewport);
    for (0..most_settling_frames) |_| {
        const grid_before = previous.rectOf(Fixture(kit).parts.grid_id);
        harness.ui.release(previous);
        previous = harness.frame(viewport);
        const grid_now = previous.rectOf(Fixture(kit).parts.grid_id);
        if (grid_before != null and grid_now != null and std.meta.eql(grid_before.?, grid_now.?)) break;
    }
    return previous;
}

test "photos share the grid's width, the last column ending at the same distance from its edge, at every window width, scale and direction" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const harness = fixture.harness();
    for (grid_scales) |scale| for (std.enums.values(zui.ReadingDirection)) |direction| {
        harness.scale = scale;
        harness.tour.settings.layout_direction = direction;
        var widest_margin: f32 = 0;
        var narrowest_margin: f32 = std.math.floatMax(f32);
        var columns_before: u32 = 0;
        for (grid_windows) |width| {
            const frame = settleIn(kit, harness, .{ width, 900 });
            defer harness.ui.release(frame);
            const shown = fixture.page().shown_grid.?;
            const grid_rect = frame.rectOf(parts.grid_id).?;
            var first_row: [32]zui.Rect = undefined;
            const count = shown.columns.count;
            try testing.expect(count <= first_row.len);
            for (first_row[0..count], 0..) |*rect, column| rect.* = frame.rectOf(parts.captureId(@intCast(column))) orelse return error.NotPlaced;
            var left = std.math.floatMax(f32);
            var right: f32 = 0;
            for (first_row[0..count], 0..) |rect, column| {
                try testing.expectApproxEqAbs(shown.columns.width(@intCast(column)), rect.width, 0.01);
                try testing.expectApproxEqAbs(first_row[0].y, rect.y, 0.01);
                try testing.expect(rect.width >= least_photo_width - 0.01);
                left = @min(left, rect.x);
                right = @max(right, rect.x + rect.width);
            }
            try testing.expect(frame.rectOf(parts.captureId(count)).?.y > first_row[0].y);
            try testing.expectApproxEqAbs(shown.pitch, frame.rectOf(parts.captureId(count)).?.y - first_row[0].y, 1 / scale + 0.01);
            const margins = [2]f32{ left - grid_rect.x, grid_rect.x + grid_rect.width - right };
            try testing.expectApproxEqAbs(@as(f32, parts.tile_gap), @min(margins[0], margins[1]), 0.01);
            widest_margin = @max(widest_margin, @max(margins[0], margins[1]));
            narrowest_margin = @min(narrowest_margin, @max(margins[0], margins[1]));
            try testing.expect(count >= columns_before and count - columns_before <= 1 or columns_before == 0);
            columns_before = count;
        }
        try testing.expect(widest_margin - narrowest_margin <= 1 / scale + 0.01);
    };
}

fn pressWithin(comptime kit: type, harness: *tests.Harness(kit), key: zui.Key, viewport: [2]f32) void {
    const at: zui.Instant = .fromNanoseconds(harness.frame_number * std.time.ns_per_s / 60);
    harness.ui.release(harness.frameWith(viewport, &.{ .{ .key_down = .{ .key = key, .at = at } }, .{ .key_up = .{ .key = key, .at = at } } }));
    harness.ui.release(harness.frame(viewport));
    harness.ui.release(harness.frame(viewport));
}

/// A row showing less than this is not the first in view: its edge moves by a pixel with the rounding.
const sliver = 2;

fn firstPhotoInView(frame: anytype, parts: anytype, count: u32) ?u32 {
    const grid_rect = frame.rectOf(parts.grid_id) orelse return null;
    for (0..count) |position| {
        const rect = frame.rectOf(parts.captureId(@intCast(position))) orelse continue;
        if (rect.y + rect.height > grid_rect.y + sliver) return @intCast(position);
    }
    return null;
}

fn expectInView(frame: anytype, parts: anytype, position: u32) !void {
    const grid_rect = frame.rectOf(parts.grid_id).?;
    const rect = frame.rectOf(parts.captureId(position)) orelse return error.NotPlaced;
    try testing.expect(rect.y + rect.height > grid_rect.y and rect.y < grid_rect.y + grid_rect.height);
}

fn expectWithinGrid(frame: anytype, parts: anytype, position: u32) !void {
    const grid_rect = frame.rectOf(parts.grid_id).?;
    const rect = frame.rectOf(parts.captureId(position)) orelse return error.NotPlaced;
    try testing.expect(rect.y >= grid_rect.y - 0.01 and rect.y + rect.height <= grid_rect.y + grid_rect.height + 0.01);
}

test "after the window is resized, the first photo in view stays in view in every frame, and the arrow keys and their reveal follow the new columns" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const harness = fixture.harness();
    const page = fixture.page();
    const count = page.captures().count();
    for (grid_scales) |scale| {
        harness.scale = scale;
        var window_now: [2]f32 = .{ 1440, 900 };
        harness.ui.release(settleIn(kit, harness, window_now));
        harness.ui.setScrollOffset(parts.grid_id, .{ 0, 37 * page.shown_grid.?.pitch + 20 });
        for ([_]f32{ 1900, 1100, 1700, 900, 1440 }) |width| {
            harness.ui.release(settleIn(kit, harness, window_now));
            const columns_before = page.shown_grid.?.columns.count;
            window_now = .{ width, 900 };
            var shown = harness.frame(window_now);
            var lead = firstPhotoInView(shown, parts, count) orelse return error.NothingInView;
            for (0..resizing_frames) |_| {
                harness.ui.release(shown);
                shown = harness.frame(window_now);
                try expectInView(shown, parts, lead);
                lead = firstPhotoInView(shown, parts, count) orelse return error.NothingInView;
            }
            harness.ui.release(shown);

            const columns = page.shown_grid.?.columns.count;
            try testing.expect(columns != columns_before);
            page.selected = lead;
            page.reveal_selected = true;
            harness.ui.release(settleIn(kit, harness, window_now));
            for (0..14) |_| {
                const before = page.selected;
                pressWithin(kit, harness, .down, window_now);
                try testing.expectEqual(@min(count - 1, before + columns), page.selected);
                const frame = harness.frame(window_now);
                defer harness.ui.release(frame);
                try expectWithinGrid(frame, parts, page.selected);
            }
            for (0..14) |_| {
                const before = page.selected;
                pressWithin(kit, harness, .up, window_now);
                try testing.expectEqual(before -| columns, page.selected);
                const frame = harness.frame(window_now);
                defer harness.ui.release(frame);
                try expectWithinGrid(frame, parts, page.selected);
            }
        }
    }
}
