const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_host = @import("zui_host");
const zui_truetype = @import("zui_truetype");
const zui_test_card = @import("zui_test_card");
const zui_card_check = @import("zui_card_check");
const zui_card_images = @import("zui_card_images");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const window_renderer = @import("window_renderer.zig");

const App = zui_test_card.App(.{
    .Host = zui_host.Host,
    .Renderer = window_renderer.WindowRenderer,
    .Text = zui_truetype.Text,
    .renderer_name = window_renderer.name,
    .host_name = "zui_host",
    .ScriptDriver = if (builtin.os.tag == .linux) ScriptThroughDisplayServerEvents else void,
});

/// Ignores `--hidden`. With `--check` alone, compares every scene's pixels with
/// the CPU reference's instead. With `--review` first, shows the scenes the
/// reference draws differently from the approved files in `--snapshots <dir>`,
/// and approves them there when asked.
pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len == 2 and std.mem.eql(u8, arguments[1], "--check")) return checkAgainstReference(init);
    if (arguments.len >= 2 and std.mem.eql(u8, arguments[1], "--review")) return reviewAgainstApproved(init, arguments[2..]);
    const options = try zui_test_card.Options.parse(arguments);
    if (options.screenshot_path != null) {
        std.log.err("this host's test card saves no screenshot", .{});
        return error.UnknownArgument;
    }
    try zui_test_card.run(App, init, .{ .title = "zui test card (zui_host, " ++ window_renderer.name ++ ")", .size = zui_test_card.window_size, .resizable = false });
}

const Check = zui_card_check.CardCheck(window_renderer.WindowRenderer);

/// Draws every scene offscreen at each scale of `zui_testing.reference_scales`,
/// then in a window at the scale it has, comparing each with the reference's
/// drawing.
fn checkAgainstReference(init: std.process.Init) !void {
    const failures_path = init.environ_map.get(zui_card_check.failures_environment_variable);
    const differing_offscreen = try checkOffscreen(init, failures_path);
    const window = try checkWindow(init);
    if (differing_offscreen + window.differing > 0) {
        std.log.err("the test card differs from the CPU reference in {d} drawings offscreen and {d} in the window", .{ differing_offscreen, window.differing });
        return error.TestCardDiffersFromReference;
    }
    std.log.info("the test card matches the CPU reference: every scene offscreen at {d} scales, and {d} in the window", .{ zui_card_check.scales.len, window.compared });
}

const OffscreenDrawing = struct {
    renderer: *window_renderer.WindowRenderer,

    pub fn drawInto(drawing: OffscreenDrawing, size: [2]u32, frame: anytype, texels: [][4]u8) !void {
        try drawing.renderer.zuiSubmit(.offscreen(.{ .pixel_size = size }), frame);
        try drawing.renderer.readFrame(.main, std.mem.sliceAsBytes(texels));
    }
};

fn checkOffscreen(init: std.process.Init, failures_path: ?[]const u8) !usize {
    const check = try init.gpa.create(Check);
    defer init.gpa.destroy(check);
    try check.init(init.gpa, init.io, try zui_card_check.openFailures(init.io, failures_path));
    defer check.deinit();
    var renderer: window_renderer.WindowRenderer = .{};
    try renderer.init(.{ .gpa = init.gpa, .io = init.io, .surface = null }, &check.harness.text);
    defer renderer.deinit();
    renderer.clear_color = check.harness.card.background();
    std.log.info("offscreen: {f}", .{zui_gpu_renderer.ReportText{ .report = renderer.gpu.startReport() }});
    return check.checkEveryScene(OffscreenDrawing{ .renderer = &renderer });
}

const WindowCheck = struct { compared: usize, differing: usize };

const scenes = std.enums.values(zui_test_card.Scene);

/// What the window's run keeps, which outlives the application it is kept by.
const WindowCaptures = struct {
    check: *Check,
    gpa: std.mem.Allocator,
    references: [scenes.len]?zui_card_check.Captured = @splat(null),
    drawn: [scenes.len]?[][4]u8 = @splat(null),
    skipped: usize = 0,
    frames: u64 = 0,

    fn deinit(captures: *WindowCaptures) void {
        for (captures.references) |maybe_reference| if (maybe_reference) |reference| reference.deinit(captures.gpa);
        for (captures.drawn) |maybe_drawn| if (maybe_drawn) |drawn| captures.gpa.free(drawn);
    }
};

/// Where the application finds what to keep its captures in.
var window_captures: ?*WindowCaptures = null;

/// Runs the card in a window and compares what it drew with the reference.
/// A host that paces its frames by what its display answers takes a window
/// whose frame stays unanswered for 100 ms to be hidden and draws no more
/// of them, so the work after a frame's presenting is only reading the window
/// back, and what the reference drew is compared once the window is closed.
fn checkWindow(init: std.process.Init) !WindowCheck {
    const check = try init.gpa.create(Check);
    defer init.gpa.destroy(check);
    try check.init(init.gpa, init.io, try zui_card_check.openFailures(init.io, init.environ_map.get(zui_card_check.failures_environment_variable)));
    defer check.deinit();
    var captures: WindowCaptures = .{ .check = check, .gpa = init.gpa };
    defer captures.deinit();
    window_captures = &captures;
    defer window_captures = null;

    const session = try init.gpa.create(zui_app.Session(WindowCaptureApp));
    defer init.gpa.destroy(session);
    try session.start(.{ .gpa = init.gpa, .io = init.io, .process = init }, .{
        .title = "zui test card check (zui_host, " ++ window_renderer.name ++ ")",
        .size = zui_test_card.window_size,
        .resizable = false,
        .render_thread = false,
    });
    {
        errdefer session.stop();
        while (try session.step()) |next| session.wait(next);
    }
    session.stop();
    if (captures.skipped > 0) std.log.warn("{d} scenes of the window are not compared: it is more than the {d} by {d} pixels the check holds", .{ captures.skipped, zui_card_check.largest_target[0], zui_card_check.largest_target[1] });

    var result: WindowCheck = .{ .compared = 0, .differing = 0 };
    for (captures.references, captures.drawn, scenes) |maybe_reference, maybe_drawn, scene| {
        const reference = maybe_reference orelse continue;
        const drawn = maybe_drawn orelse continue;
        result.compared += 1;
        if (!try check.compareCaptured(scene, &reference, drawn)) result.differing += 1;
    }
    if (result.compared == 0) {
        std.log.err("the window drew no scene that could be compared, in {d} frames", .{captures.frames});
        return error.NothingCompared;
    }
    return result;
}

/// The card's scenes drawn into the window, each held until it settles: the
/// reference's drawing of the settled frame is kept before it is presented,
/// and the window read back after.
const WindowCaptureApp = struct {
    const Card = zui_test_card.App(.{ .Host = zui_host.Host, .Renderer = window_renderer.WindowRenderer, .Text = zui_truetype.Text, .renderer_name = window_renderer.name, .host_name = "zui_host" });

    pub const Host = zui_host.Host;
    pub const Renderer = window_renderer.WindowRenderer;
    pub const Text = Card.Text;
    pub const Ui = Card.Ui;

    card: Card,
    captures: *WindowCaptures,
    host: *Host,
    renderer: *Renderer,

    pub fn init(app: *WindowCaptureApp, start: zui_app.Start(WindowCaptureApp)) !void {
        app.* = .{ .card = undefined, .captures = window_captures.?, .host = start.host, .renderer = start.renderer };
        try app.card.initWith(Card.startOf(start), .{});
    }

    fn sceneOfFrame(frame_number: u64) ?zui_test_card.Scene {
        const index = frame_number / zui_test_card.settling_frames;
        return if (index < scenes.len) scenes[index] else null;
    }

    fn isSettled(frame_number: u64) bool {
        return frame_number % zui_test_card.settling_frames == zui_test_card.settling_frames - 1;
    }

    pub fn zuiRecord(app: *WindowCaptureApp, record: *zui.RecordBuilder) void {
        app.card.card.prepareRecord(sceneOfFrame(app.captures.frames) orelse scenes[scenes.len - 1], record);
    }

    pub fn zuiDeclare(app: *WindowCaptureApp, ui: *Ui) void {
        ui.requestFrame();
        const scene = sceneOfFrame(app.captures.frames) orelse scenes[scenes.len - 1];
        const next = sceneOfFrame(app.captures.frames + 1) orelse scene;
        app.card.card.declare(ui, scene, next != scene);
    }

    pub fn zuiObserve(app: *WindowCaptureApp, ui: *const Ui, frame: *const Ui.Frame) void {
        app.card.card.observe(ui, frame);
        const scene = sceneOfFrame(app.captures.frames) orelse return;
        if (!isSettled(app.captures.frames)) return;
        app.keepReference(scene, frame) catch |err| std.log.err("the reference's drawing of the {t} scene was not kept: {t}", .{ scene, err });
    }

    fn keepReference(app: *WindowCaptureApp, scene: zui_test_card.Scene, frame: *const Ui.Frame) !void {
        const captures = app.captures;
        const size = app.host.zuiSurface(.main).pixel_size;
        if (size[0] > zui_card_check.largest_target[0] or size[1] > zui_card_check.largest_target[1]) {
            captures.skipped += 1;
            return;
        }
        captures.references[@intFromEnum(scene)] = try captures.check.captureReference(captures.gpa, size, frame);
    }

    /// Runs once the frame has been drawn and presented, which the run's
    /// `render_thread = false` makes happen before it.
    pub fn zuiLoader(app: *WindowCaptureApp, _: *const Ui, _: std.Io) void {
        const captures = app.captures;
        defer captures.frames += 1;
        const scene = sceneOfFrame(captures.frames) orelse return app.host.close();
        if (isSettled(captures.frames) and captures.references[@intFromEnum(scene)] != null) {
            app.readWindow(scene) catch |err| std.log.err("the {t} scene could not be read back from the window: {t}", .{ scene, err });
        }
        if (sceneOfFrame(captures.frames + 1) == null) app.host.close();
    }

    fn readWindow(app: *WindowCaptureApp, scene: zui_test_card.Scene) !void {
        const captures = app.captures;
        const size = captures.references[@intFromEnum(scene)].?.size;
        const texels = try captures.gpa.alloc([4]u8, size[0] * size[1]);
        errdefer captures.gpa.free(texels);
        try app.renderer.readFrame(.main, std.mem.sliceAsBytes(texels));
        captures.drawn[@intFromEnum(scene)] = texels;
    }
};

const ScriptThroughDisplayServerEvents = struct {
    pub fn deliver(_: *ScriptThroughDisplayServerEvents, host: *zui_host.Host, delivery: zui_test_card.script.Delivery) void {
        const input = delivery.input orelse return;
        switch (host.backend) {
            .wayland => |*wayland_host| deliverToWayland(wayland_host, input),
            .x11 => |*x11_host| deliverToX11(x11_host, input),
        }
    }

    fn deliverToWayland(host: *zui_host.linux.WaylandHost, input: zui_test_card.script.Input) void {
        const window = host.windowById(.main) orelse return;
        if (host.keyboard.keymap == null and (input == .key or input == .text)) {
            host.useKeymap(null) catch |err| return std.log.err("a compositor without a seat sends no keymap, and the system's default would not load: {t}", .{err});
        }
        const per_unit = host.surfaceCoordinatesPerUnit(.main);
        switch (input) {
            .pointer_move => |position| {
                const at = inSurfaceCoordinates(position, per_unit);
                if (host.pointer_window == window and !host.pointer_on_host_title_bar) return host.onPointerMotion(at);
                host.onPointerLeave();
                host.onPointerEnter(window.surface, 0, at);
            },
            .press, .release => host.onPointerButton(zui_host.linux.keys.evdev_button_left, input == .press),
            .key => |key| {
                if (host.keyboard_window != window) {
                    host.onKeyboardLeave();
                    host.onKeyboardEnter(window.surface);
                }
                strikeOnWayland(host, key);
            },
            .text => |typed| for (typed) |character| strikeOnWayland(host, keyTyping(character)),
        }
    }

    fn strikeOnWayland(host: *zui_host.linux.WaylandHost, key: zui.Key) void {
        const evdev_code = evdevCodeOf(host, key) orelse return std.log.err("the keymap has no key {t} for the script to press", .{key});
        host.onKey(evdev_code, true);
        host.onKey(evdev_code, false);
    }

    fn deliverToX11(host: *zui_host.linux.X11Host, input: zui_test_card.script.Input) void {
        const window = host.windowById(.main) orelse return;
        const per_unit = host.surfaceCoordinatesPerUnit(.main);
        switch (input) {
            .pointer_move => |position| {
                const at = inSurfaceCoordinates(position, per_unit);
                if (host.pointer_window == window) return host.onPointerMotion(at);
                host.onPointerLeave();
                host.onPointerEnter(window, at);
            },
            .press, .release => host.onButton(primary_x_button, input == .press, host.pointer_position),
            .key => |key| {
                if (host.keyboard_window != window) host.onFocus(window, true);
                strikeOnX11(host, key);
            },
            .text => |typed| for (typed) |character| strikeOnX11(host, keyTyping(character)),
        }
    }

    const primary_x_button = 1;
    const x_keycode_offset = 8;

    fn strikeOnX11(host: *zui_host.linux.X11Host, key: zui.Key) void {
        const evdev_code = evdevCodeOf(host, key) orelse return std.log.err("the keymap has no key {t} for the script to press", .{key});
        const x_keycode: u8 = @intCast(evdev_code + x_keycode_offset);
        host.onKey(x_keycode, true);
        host.onKey(x_keycode, false);
    }

    fn evdevCodeOf(host: anytype, key: zui.Key) ?u32 {
        for (1..248) |evdev_code| {
            if (host.keyOf(@intCast(evdev_code)) == key) return @intCast(evdev_code);
        }
        return null;
    }

    fn keyTyping(character: u8) zui.Key {
        return switch (character) {
            'a'...'z' => @enumFromInt(@intFromEnum(zui.Key.a) + (character - 'a')),
            ' ' => .space,
            else => std.debug.panic("the script types {c}, which keyTyping does not strike", .{character}),
        };
    }

    fn inSurfaceCoordinates(position: [2]f32, per_unit: f32) [2]f32 {
        return .{ position[0] * per_unit, position[1] * per_unit };
    }
};

const ReviewArguments = struct {
    snapshots_path: []const u8,
    frame_limit: ?u64 = null,

    const usage = "--snapshots <dir>, the test card's snapshots/ directory, which zig build test-card -- --review passes, and --frames <count>";

    fn parse(arguments: []const [:0]const u8) !ReviewArguments {
        var snapshots_path: ?[]const u8 = null;
        var frame_limit: ?u64 = null;
        var index: usize = 0;
        while (index < arguments.len) : (index += 1) {
            const has_value = index + 1 < arguments.len;
            if (std.mem.eql(u8, arguments[index], "--snapshots") and has_value) {
                index += 1;
                snapshots_path = arguments[index];
            } else if (std.mem.eql(u8, arguments[index], "--frames") and has_value) {
                index += 1;
                frame_limit = try std.fmt.parseInt(u64, arguments[index], 10);
            } else {
                std.log.err("the review takes {s}", .{usage});
                return error.UnknownArgument;
            }
        }
        return .{ .snapshots_path = snapshots_path orelse {
            std.log.err("the review needs {s}", .{usage});
            return error.UnknownArgument;
        }, .frame_limit = frame_limit };
    }
};

/// What the review's application reads, since the session makes it by its type
/// alone.
var review_arguments: ReviewArguments = undefined;

fn reviewAgainstApproved(init: std.process.Init, arguments: []const [:0]const u8) !void {
    review_arguments = try .parse(arguments);
    try zui_test_card.run(ReviewOnHost, init, .{ .title = "zui test card review (zui_host, " ++ window_renderer.name ++ ")", .size = zui_test_card.review.window_size, .resizable = false });
}

const Review = zui_test_card.review.App(.{ .Host = zui_host.Host, .Renderer = window_renderer.WindowRenderer, .Text = zui_truetype.Text });

/// The review of the scenes the reference draws differently from the files in a
/// directory, approving the one asked for by writing its files there.
const ReviewOnHost = struct {
    pub const Host = Review.Host;
    pub const Renderer = Review.Renderer;
    pub const Text = Review.Text;

    review: Review,
    gpa: std.mem.Allocator,
    io: std.Io,
    renderer: *Renderer,
    snapshots: std.Io.Dir,
    card_review: *zui_card_images.CardReview,
    pictures: [zui_test_card.Scene.count]Review.ScreenOnUi.Pictures = @splat(.{}),
    frame_limit: ?u64,

    pub fn init(app: *ReviewOnHost, start: zui_app.Start(ReviewOnHost)) !void {
        try app.review.init(Review.startOf(start));
        app.gpa = start.gpa;
        app.io = start.io;
        app.renderer = start.renderer;
        app.pictures = @splat(.{});
        app.frame_limit = review_arguments.frame_limit;
        app.snapshots = try std.Io.Dir.cwd().openDir(start.io, review_arguments.snapshots_path, .{});
        errdefer app.snapshots.close(start.io);
        app.card_review = try start.gpa.create(zui_card_images.CardReview);
        errdefer start.gpa.destroy(app.card_review);
        try app.card_review.init(start.gpa, start.io);
        errdefer app.card_review.deinit();
        try app.card_review.compareAll(app.snapshots);
        for (app.card_review.differing()) |difference| app.uploadPictures(difference.scene);
        app.review.screen.setDifferences(app.card_review.differing());
        std.log.info("{d} of {d} scenes differ from the files in {s}", .{ app.card_review.differing().len, zui_test_card.Scene.count, review_arguments.snapshots_path });
    }

    pub fn deinit(app: *ReviewOnHost) void {
        for (std.enums.values(zui_test_card.Scene)) |scene| app.destroyPictures(scene);
        app.card_review.deinit();
        app.gpa.destroy(app.card_review);
        app.snapshots.close(app.io);
    }

    fn uploadPictures(app: *ReviewOnHost, scene: zui_test_card.Scene) void {
        const kept = app.card_review.picturesOf(scene) orelse return;
        const made: Review.ScreenOnUi.Pictures = .{
            .approved = if (kept.approved.len == 0) null else app.makeImage(kept.approved),
            .drawn = app.makeImage(kept.drawn),
            .difference = app.makeImage(kept.marks),
        };
        app.pictures[@intFromEnum(scene)] = made;
        app.review.screen.setPictures(scene, made);
    }

    fn makeImage(app: *ReviewOnHost, texels: []const [4]u8) ?Renderer.ImageHandle {
        return app.renderer.makeImage(.{ .size = zui_test_card.window_size, .rgba = std.mem.sliceAsBytes(texels) }) catch |err| {
            std.log.err("the review's image was not made: {t}", .{err});
            return null;
        };
    }

    fn destroyPictures(app: *ReviewOnHost, scene: zui_test_card.Scene) void {
        const held = app.pictures[@intFromEnum(scene)];
        for ([_]?Renderer.ImageHandle{ held.approved, held.drawn, held.difference }) |maybe_image| {
            if (maybe_image) |image| app.renderer.destroyImage(image);
        }
        app.pictures[@intFromEnum(scene)] = .{};
        app.review.screen.setPictures(scene, .{});
    }

    fn approve(app: *ReviewOnHost, scene: zui_test_card.Scene) void {
        app.card_review.approve(app.snapshots, scene) catch |err| {
            std.log.err("the {t} scene was not approved: {t}", .{ scene, err });
            return app.review.screen.showNotice("the {t} scene was not approved: {t}", .{ scene, err });
        };
        app.destroyPictures(scene);
        app.review.screen.approved_count += 1;
        app.review.screen.showNotice("approved the {t} scene: its image and snapshots are written", .{scene});
        app.review.screen.setDifferences(app.card_review.differing());
    }

    pub fn scriptOutcome(_: *const ReviewOnHost) zui_test_card.script.Outcome {
        return .not_asked;
    }

    pub fn runWasClean(app: *const ReviewOnHost) bool {
        return app.review.diagnostics_ok;
    }

    pub fn zuiDeclare(app: *ReviewOnHost, ui: *Review.Ui) void {
        if (app.frame_limit != null) ui.requestFrame();
        app.review.zuiDeclare(ui);
    }

    pub fn zuiObserve(app: *ReviewOnHost, ui: *const Review.Ui, frame: *const Review.Ui.Frame) void {
        app.review.zuiObserve(ui, frame);
    }

    pub fn zuiLoader(app: *ReviewOnHost, ui: *const Review.Ui, io: std.Io) void {
        app.review.zuiLoader(ui, io);
        if (app.review.screen.takeApprovalRequest()) |scene| app.approve(scene);
        if (app.frame_limit) |limit| if (app.review.frames_drawn >= limit) app.review.closeHost();
    }
};
