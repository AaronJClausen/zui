const std = @import("std");
const builtin = @import("builtin");
const zui_draw = @import("zui_draw");
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");

const CpuRenderer = zui_draw.CpuRenderer;
const Harness = headless.Harness(CpuRenderer);
const review = test_card.review;
const Areas = @TypeOf(headless.regionsOf(@as(*const Harness.Ui.Frame, undefined)));

/// Every scene of the test card, each held until it settles and drawn by
/// the CPU reference at the card's size and a scale of 1, cleared to the
/// card's background: the card's approved images. It keeps pointers into
/// itself, so it is initialized where it stays.
pub const CardImages = struct {
    harness: Harness = .{},
    renderer: CpuRenderer = undefined,
    /// The card's regions as the scene last drawn placed them.
    areas: Areas = undefined,

    pub fn init(images: *CardImages, gpa: std.mem.Allocator, io: std.Io) !void {
        images.* = .{};
        try images.harness.init(gpa, io);
        errdefer images.harness.deinit();
        images.renderer = try .init(gpa, &images.harness.text, .{ .target_size_limit = test_card.window_size });
        images.renderer.clear_color = images.harness.card.background();
    }

    pub fn deinit(images: *CardImages, gpa: std.mem.Allocator) void {
        images.renderer.deinit(gpa);
        images.harness.deinit();
    }

    /// `scene` drawn; valid until the next scene is.
    pub fn draw(images: *CardImages, scene: test_card.Scene) !zui_draw.png.Pixels {
        const frame = images.harness.heldFrame(scene);
        defer images.harness.ui.release(frame);
        try frame.diagnostics.check();
        images.areas = headless.regionsOf(frame);
        try images.renderer.zuiSubmit(.offscreen(.{ .pixel_size = test_card.window_size }), frame);
        try images.renderer.diagnostics.check();
        const target = images.renderer.sdrTarget();
        return .{ .width = target.width, .height = target.height, .texels = target.texels };
    }
};

/// The file `apps/test_card/snapshots/` holds `scene`'s approved image in.
pub fn fileName(buffer: []u8, scene: test_card.Scene) error{NoSpaceLeft}![]const u8 {
    return std.fmt.bufPrint(buffer, "{t}.reference.png", .{scene});
}

/// How two drawings of a scene differ: the pixels that do and the first.
pub const Difference = struct {
    count: usize = 0,
    first: [2]u32 = .{ 0, 0 },
    approved: [4]u8 = @splat(0),
    drawn: [4]u8 = @splat(0),
};

/// Null when `drawn` is `approved`, pixel for pixel.
pub fn difference(approved: zui_draw.png.Pixels, drawn: zui_draw.png.Pixels) ?Difference {
    if (approved.width != drawn.width or approved.height != drawn.height) return .{ .count = @max(approved.texels.len, drawn.texels.len) };
    var found: Difference = .{};
    for (approved.texels, drawn.texels, 0..) |approved_texel, drawn_texel, index| {
        if (std.mem.eql(u8, &approved_texel, &drawn_texel)) continue;
        if (found.count == 0) found = .{
            .first = .{ @intCast(index % drawn.width), @intCast(index / drawn.width) },
            .approved = approved_texel,
            .drawn = drawn_texel,
        };
        found.count += 1;
    }
    return if (found.count == 0) null else found;
}

/// What approving a file did to it.
pub const Approval = headless.Approval;

/// The image `directory` holds for `scene`, or null when it holds none or
/// not one that reads; its texels are the caller's to free.
pub fn readApprovedImage(gpa: std.mem.Allocator, io: std.Io, directory: std.Io.Dir, scene: test_card.Scene) !?zui_draw.png.Decoded {
    var name_buffer: [64]u8 = undefined;
    const name = try fileName(&name_buffer, scene);
    const bytes = directory.readFileAlloc(io, name, gpa, .limited(64 << 20)) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    defer gpa.free(bytes);
    return zui_draw.png.read(gpa, bytes) catch null;
}

/// Writes `drawn` as `scene`'s approved image into `directory`, leaving the
/// file untouched when it already holds exactly these pixels.
pub fn approveImage(gpa: std.mem.Allocator, io: std.Io, directory: std.Io.Dir, scene: test_card.Scene, drawn: zui_draw.png.Pixels) !Approval {
    if (try readApprovedImage(gpa, io, directory, scene)) |decoded| {
        defer decoded.deinit(gpa);
        if (difference(decoded.pixels(), drawn) == null) return .unchanged;
    }
    var name_buffer: [64]u8 = undefined;
    const name = try fileName(&name_buffer, scene);
    var encoded: std.Io.Writer.Allocating = .init(gpa);
    defer encoded.deinit();
    try zui_draw.png.write(gpa, &encoded.writer, drawn);
    try directory.writeFile(io, .{ .sub_path = name, .data = encoded.written() });
    return .written;
}

/// The marks the review lays over the images: every pixel that differs red
/// and the pixels near it a fainter red, the rest transparent.
fn markDifferences(approved: zui_draw.png.Pixels, drawn: zui_draw.png.Pixels, marks: [][4]u8) void {
    const halo = 3;
    @memset(marks, .{ 0, 0, 0, 0 });
    const width: usize = drawn.width;
    const height: usize = drawn.height;
    for (0..height) |row| for (0..width) |column| {
        const index = row * width + column;
        if (std.mem.eql(u8, &approved.texels[index], &drawn.texels[index])) continue;
        const first_row = row -| halo;
        const first_column = column -| halo;
        for (first_row..@min(row + halo + 1, height)) |near_row| for (first_column..@min(column + halo + 1, width)) |near_column| {
            marks[near_row * width + near_column] = .{ 255, 48, 48, 96 };
        };
    };
    for (marks, approved.texels, drawn.texels) |*mark, approved_texel, drawn_texel| {
        if (!std.mem.eql(u8, &approved_texel, &drawn_texel)) mark.* = .{ 255, 0, 0, 255 };
    }
}

fn largestChannelDifference(approved: [4]u8, drawn: [4]u8) u8 {
    var largest: u8 = 0;
    for (approved, drawn) |approved_channel, drawn_channel| {
        largest = @max(largest, @max(approved_channel, drawn_channel) - @min(approved_channel, drawn_channel));
    }
    return largest;
}

const region_count = std.enums.values(test_card.Region).len;

/// Where the pixels that differ fall, by the region whose rectangle holds
/// their center, with the pixels outside every region last.
fn regionDifferences(arena: std.mem.Allocator, areas: Areas, approved: zui_draw.png.Pixels, drawn: zui_draw.png.Pixels) !struct { total: u32, regions: []const review.RegionDifference } {
    var pixels: [region_count + 1]u32 = @splat(0);
    var largest: [region_count + 1]u8 = @splat(0);
    var total: u32 = 0;
    const width: usize = drawn.width;
    for (approved.texels, drawn.texels, 0..) |approved_texel, drawn_texel, index| {
        if (std.mem.eql(u8, &approved_texel, &drawn_texel)) continue;
        const center_x: f32 = @as(f32, @floatFromInt(index % width)) + 0.5;
        const center_y: f32 = @as(f32, @floatFromInt(index / width)) + 0.5;
        const slot = for (areas, 0..) |area, area_index| {
            const rect = area.rect;
            if (center_x >= rect.x and center_x < rect.x + rect.width and center_y >= rect.y and center_y < rect.y + rect.height) break area_index;
        } else region_count;
        pixels[slot] += 1;
        largest[slot] = @max(largest[slot], largestChannelDifference(approved_texel, drawn_texel));
        total += 1;
    }
    var differing: std.ArrayList(review.RegionDifference) = .empty;
    for (pixels, largest, 0..) |count, most, slot| {
        if (count == 0) continue;
        try differing.append(arena, .{ .region = if (slot < region_count) std.enums.values(test_card.Region)[slot] else null, .pixels = count, .largest_difference = most });
    }
    return .{ .total = total, .regions = try differing.toOwnedSlice(arena) };
}

/// A scene's images for the review to show, each the card's size.
pub const Pictures = struct {
    /// Empty when the directory holds no approved image.
    approved: []const [4]u8,
    /// What the reference draws, valid as long as the review.
    drawn: []const [4]u8,
    marks: []const [4]u8,
};

/// The test card's scenes drawn by the reference, in the order the approved
/// images were drawn in, and compared with the files of a directory: what
/// differs in each, by region and by line, and its images. Approving a
/// scene writes its image and snapshots through the code `zig build approve`
/// uses and compares it again. It keeps pointers into itself, so it is
/// initialized where it stays.
pub const CardReview = struct {
    gpa: std.mem.Allocator = undefined,
    io: std.Io = undefined,
    images: CardImages = .{},
    /// What the reference drew of each scene, which a scene's own draw
    /// would not repeat: the card's frames depend on the scenes before.
    drawn: [test_card.Scene.count][]const [4]u8 = @splat(&.{}),
    areas: [test_card.Scene.count]Areas = undefined,
    drawn_texts: [test_card.Scene.count][placements.len][]const u8 = undefined,
    drawing_arena: std.heap.ArenaAllocator = undefined,
    arenas: [test_card.Scene.count]std.heap.ArenaAllocator = undefined,
    differences: [test_card.Scene.count]review.SceneDifference = undefined,
    pictures: [test_card.Scene.count]?Pictures = @splat(null),
    differing_buffer: [test_card.Scene.count]review.SceneDifference = undefined,

    const placements = std.enums.values(headless.SnapshotPlacement);

    pub fn init(card_review: *CardReview, gpa: std.mem.Allocator, io: std.Io) !void {
        card_review.* = .{ .gpa = gpa, .io = io };
        try card_review.images.init(gpa, io);
        errdefer card_review.images.deinit(gpa);
        card_review.drawing_arena = .init(gpa);
        errdefer card_review.drawing_arena.deinit();
        for (&card_review.arenas, &card_review.differences, std.enums.values(test_card.Scene)) |*arena, *scene_difference, scene| {
            arena.* = .init(gpa);
            scene_difference.* = .{ .scene = scene };
        }
        errdefer for (&card_review.arenas) |*arena| arena.deinit();
        errdefer card_review.freeDrawn();
        for (std.enums.values(test_card.Scene)) |scene| try card_review.drawScene(scene);
    }

    pub fn deinit(card_review: *CardReview) void {
        for (std.enums.values(test_card.Scene)) |scene| card_review.freePictures(scene);
        card_review.freeDrawn();
        for (&card_review.arenas) |*arena| arena.deinit();
        card_review.drawing_arena.deinit();
        card_review.images.deinit(card_review.gpa);
    }

    fn freeDrawn(card_review: *CardReview) void {
        for (card_review.drawn) |texels| if (texels.len != 0) card_review.gpa.free(texels);
    }

    fn drawScene(card_review: *CardReview, scene: test_card.Scene) !void {
        const slot = @intFromEnum(scene);
        const pixels = try card_review.images.draw(scene);
        card_review.drawn[slot] = try card_review.gpa.dupe([4]u8, pixels.texels);
        card_review.areas[slot] = card_review.images.areas;
        inline for (placements, 0..) |placement, placement_index| {
            var text: std.Io.Writer.Allocating = .init(card_review.drawing_arena.allocator());
            try headless.writeSceneSnapshot(card_review.gpa, card_review.io, &text.writer, scene, placement);
            card_review.drawn_texts[slot][placement_index] = text.written();
        }
    }

    fn drawnPixels(card_review: *const CardReview, scene: test_card.Scene) zui_draw.png.Pixels {
        return .{ .width = test_card.window_size[0], .height = test_card.window_size[1], .texels = card_review.drawn[@intFromEnum(scene)] };
    }

    /// Compares every scene with the files in `directory`.
    pub fn compareAll(card_review: *CardReview, directory: std.Io.Dir) !void {
        for (std.enums.values(test_card.Scene)) |scene| try card_review.compare(directory, scene);
    }

    /// The scenes that differ from their files, in the card's order, as of
    /// the last comparison of each; valid until the next comparison.
    pub fn differing(card_review: *CardReview) []const review.SceneDifference {
        var count: usize = 0;
        for (card_review.differences) |scene_difference| {
            if (!scene_difference.differs()) continue;
            card_review.differing_buffer[count] = scene_difference;
            count += 1;
        }
        return card_review.differing_buffer[0..count];
    }

    /// The images of `scene` when it differs, as of its last comparison.
    pub fn picturesOf(card_review: *const CardReview, scene: test_card.Scene) ?Pictures {
        return card_review.pictures[@intFromEnum(scene)];
    }

    fn freePictures(card_review: *CardReview, scene: test_card.Scene) void {
        const pictures = card_review.pictures[@intFromEnum(scene)] orelse return;
        card_review.gpa.free(pictures.approved);
        card_review.gpa.free(pictures.marks);
        card_review.pictures[@intFromEnum(scene)] = null;
    }

    /// Compares what the reference drew of `scene`, its image and its two
    /// snapshots, with the files in `directory`.
    pub fn compare(card_review: *CardReview, directory: std.Io.Dir, scene: test_card.Scene) !void {
        const slot = @intFromEnum(scene);
        card_review.freePictures(scene);
        _ = card_review.arenas[slot].reset(.free_all);
        const arena = card_review.arenas[slot].allocator();

        const drawn = card_review.drawnPixels(scene);
        var found: review.SceneDifference = .{ .scene = scene };
        const approved = try readApprovedImage(card_review.gpa, card_review.io, directory, scene);
        defer if (approved) |decoded| decoded.deinit(card_review.gpa);
        if (approved) |decoded| {
            if (difference(decoded.pixels(), drawn) != null) {
                if (decoded.width == drawn.width and decoded.height == drawn.height) {
                    const where = try regionDifferences(arena, card_review.areas[slot], decoded.pixels(), drawn);
                    found.differing_pixels = where.total;
                    found.regions = where.regions;
                } else {
                    found.differing_pixels = @intCast(drawn.texels.len);
                }
            }
        } else {
            found.image_missing = true;
        }

        var files: std.ArrayList(review.FileDifference) = .empty;
        inline for (placements, 0..) |placement, placement_index| {
            const approved_text = try headless.readApprovedSnapshot(arena, card_review.io, directory, scene, placement);
            const lines = try review.differingLines(arena, approved_text orelse "", card_review.drawn_texts[slot][placement_index]);
            if (lines.len != 0) {
                var name_buffer: [64]u8 = undefined;
                try files.append(arena, .{ .name = try arena.dupe(u8, try headless.snapshotFileName(&name_buffer, scene, placement)), .lines = lines });
                if (placement == .cells) found.terminal_snapshot_stale = true;
            }
        }
        found.files = try files.toOwnedSlice(arena);
        card_review.differences[slot] = found;

        if (!found.differs()) return;
        card_review.pictures[slot] = try card_review.keepPictures(approved, drawn);
    }

    fn keepPictures(card_review: *CardReview, approved: ?zui_draw.png.Decoded, drawn: zui_draw.png.Pixels) !Pictures {
        const gpa = card_review.gpa;
        const marks = try gpa.alloc([4]u8, drawn.texels.len);
        errdefer gpa.free(marks);
        const same_size = if (approved) |decoded| decoded.width == drawn.width and decoded.height == drawn.height else false;
        if (same_size) markDifferences(approved.?.pixels(), drawn, marks) else @memset(marks, .{ 255, 0, 0, 255 });
        const approved_copy = if (approved) |decoded| try gpa.dupe([4]u8, decoded.texels) else try gpa.alloc([4]u8, 0);
        return .{ .approved = approved_copy, .drawn = drawn.texels, .marks = marks };
    }

    /// Writes `scene`'s image and snapshots into `directory`, each file
    /// that already holds what is drawn left untouched, and compares the
    /// scene again. The terminal's snapshot is not written.
    pub fn approve(card_review: *CardReview, directory: std.Io.Dir, scene: test_card.Scene) !void {
        _ = try approveImage(card_review.gpa, card_review.io, directory, scene, card_review.drawnPixels(scene));
        inline for (placements) |placement| {
            _ = try headless.approveSnapshot(card_review.gpa, card_review.io, directory, scene, placement);
        }
        try card_review.compare(directory, scene);
    }
};

const testing = std.testing;

const scene_files = struct {
    const count = 3;

    fn names(buffer: *[count][64]u8, scene: test_card.Scene) ![count][]const u8 {
        return .{
            try fileName(&buffer[0], scene),
            try headless.snapshotFileName(&buffer[1], scene, .pixels),
            try headless.snapshotFileName(&buffer[2], scene, .cells),
        };
    }
};

fn readAll(directory: std.Io.Dir, name: []const u8) ![]u8 {
    return directory.readFileAlloc(testing.io, name, testing.allocator, .limited(64 << 20));
}

fn approveEverything(card_review: *CardReview, directory: std.Io.Dir) !void {
    for (std.enums.values(test_card.Scene)) |scene| try card_review.approve(directory, scene);
}

/// Changes `scene`'s three files as a change to the card's geometry region and its first text line would: a pixel of the image there and a line of each snapshot.
fn tamper(directory: std.Io.Dir, scene: test_card.Scene) !void {
    var name_buffers: [scene_files.count][64]u8 = undefined;
    const names = try scene_files.names(&name_buffers, scene);
    const decoded = (try readApprovedImage(testing.allocator, testing.io, directory, scene)).?;
    defer decoded.deinit(testing.allocator);
    decoded.texels[310 * decoded.width + 10] = .{ 1, 2, 3, 255 };
    var encoded: std.Io.Writer.Allocating = .init(testing.allocator);
    defer encoded.deinit();
    try zui_draw.png.write(testing.allocator, &encoded.writer, decoded.pixels());
    try directory.writeFile(testing.io, .{ .sub_path = names[0], .data = encoded.written() });
    for (names[1..]) |name| {
        const text = try readAll(directory, name);
        defer testing.allocator.free(text);
        const line_end = std.mem.indexOfScalar(u8, text, '\n').?;
        const altered = try std.fmt.allocPrint(testing.allocator, "viewport 1x1{s}", .{text[line_end..]});
        defer testing.allocator.free(altered);
        try directory.writeFile(testing.io, .{ .sub_path = name, .data = altered });
    }
}

fn expectFilesOfSceneHold(directory: std.Io.Dir, scene: test_card.Scene, expected: *const [scene_files.count][]u8) !void {
    var name_buffers: [scene_files.count][64]u8 = undefined;
    const names = try scene_files.names(&name_buffers, scene);
    for (names, expected) |name, bytes| {
        const found = try readAll(directory, name);
        defer testing.allocator.free(found);
        testing.expectEqualSlices(u8, bytes, found) catch |err| {
            std.debug.print("{s} is not as expected\n", .{name});
            return err;
        };
    }
}

fn readFilesOfScene(directory: std.Io.Dir, scene: test_card.Scene) ![scene_files.count][]u8 {
    var name_buffers: [scene_files.count][64]u8 = undefined;
    const names = try scene_files.names(&name_buffers, scene);
    var read: [scene_files.count][]u8 = undefined;
    var filled: usize = 0;
    errdefer for (read[0..filled]) |bytes| testing.allocator.free(bytes);
    for (names, &read) |name, *bytes| {
        bytes.* = try readAll(directory, name);
        filled += 1;
    }
    return read;
}

fn freeFiles(files: *const [scene_files.count][]u8) void {
    for (files) |bytes| testing.allocator.free(bytes);
}

test "approving a scene of the review writes its files alone, after which every comparison passes" {
    if (builtin.os.tag == .wasi) return error.SkipZigTest; // `run_wasi.mjs` gives the tests no directory.
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const card_review = try testing.allocator.create(CardReview);
    defer testing.allocator.destroy(card_review);
    try card_review.init(testing.allocator, testing.io);
    defer card_review.deinit();

    try approveEverything(card_review, tmp.dir);
    try card_review.compareAll(tmp.dir);
    try testing.expectEqual(0, card_review.differing().len);

    var unchanged_files: [test_card.Scene.count][scene_files.count][]u8 = undefined;
    for (std.enums.values(test_card.Scene), &unchanged_files) |scene, *files| files.* = try readFilesOfScene(tmp.dir, scene);
    defer for (&unchanged_files) |*files| freeFiles(files);

    try tamper(tmp.dir, .hovered);
    try tamper(tmp.dir, .scrolled);
    var tampered_scrolled = try readFilesOfScene(tmp.dir, .scrolled);
    defer freeFiles(&tampered_scrolled);

    try card_review.compareAll(tmp.dir);
    const differing = card_review.differing();
    try testing.expectEqual(2, differing.len);
    try testing.expectEqual(test_card.Scene.hovered, differing[0].scene);
    try testing.expectEqual(test_card.Scene.scrolled, differing[1].scene);
    try testing.expectEqual(1, differing[0].differing_pixels);
    try testing.expectEqual(test_card.Region.geometry, differing[0].regions[0].region.?);
    try testing.expectEqual(2, differing[0].files.len);
    try testing.expect(differing[0].terminal_snapshot_stale);
    try testing.expectEqualStrings("hovered.pixels.txt", differing[0].files[0].name);
    try testing.expect(card_review.picturesOf(.hovered) != null);
    try testing.expect(card_review.picturesOf(.rest) == null);

    try card_review.approve(tmp.dir, .hovered);
    for (std.enums.values(test_card.Scene), &unchanged_files) |scene, *files| {
        if (scene == .scrolled) {
            try expectFilesOfSceneHold(tmp.dir, scene, &tampered_scrolled);
        } else {
            try expectFilesOfSceneHold(tmp.dir, scene, files);
        }
    }
    try testing.expectEqual(1, card_review.differing().len);
    try testing.expectEqual(test_card.Scene.scrolled, card_review.differing()[0].scene);

    try card_review.approve(tmp.dir, .scrolled);
    for (std.enums.values(test_card.Scene), &unchanged_files) |scene, *files| try expectFilesOfSceneHold(tmp.dir, scene, files);
    try card_review.compareAll(tmp.dir);
    try testing.expectEqual(0, card_review.differing().len);
}

test "a directory without a scene's files reviews it as new, and approving writes them" {
    if (builtin.os.tag == .wasi) return error.SkipZigTest; // `run_wasi.mjs` gives the tests no directory.
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const card_review = try testing.allocator.create(CardReview);
    defer testing.allocator.destroy(card_review);
    try card_review.init(testing.allocator, testing.io);
    defer card_review.deinit();

    try card_review.compare(tmp.dir, .dialog);
    const differing = card_review.differing();
    try testing.expectEqual(1, differing.len);
    try testing.expect(differing[0].image_missing);
    try testing.expectEqual(2, differing[0].files.len);
    try card_review.approve(tmp.dir, .dialog);
    try testing.expectEqual(0, card_review.differing().len);
}
