const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_design = @import("zui_design");
const zui_widgets = @import("zui_widgets");
const zui_truetype = @import("zui_truetype");
const zui_review = @import("zui_review");

/// Takes every frame and draws none.
pub const FakeRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
    pub const zui_commands: zui.CommandSet = .initFull();
    pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
    pub const MaterialHandle = struct { color: zui.Color };

    clear_color: zui.Color = .black,

    pub fn zuiSubmit(_: *FakeRenderer, _: zui.Surface, _: anytype) !void {}
};

/// A host the session asks to close at the end, which it notes.
pub const FakeHost = struct {
    closed: bool = false,

    pub fn close(host: *FakeHost) void {
        host.closed = true;
    }
};

/// Fine print in a fixed gray, which the audit finds too faint on the
/// page in either theme.
pub const FinePrint = struct {
    pub const Content = struct { text: []const u8 };

    pub const zuiPreviews = .{
        .short = Content{ .text = "Terms apply" },
        .long = Content{ .text = "Prices include every tax and fee the order owes" },
    };

    pub fn declare(_: anytype, ui: anytype, content: Content) void {
        ui.text(content.text, .{ .color = .rgb(0x8a8a8a), .size = 13, .line_height = 18 });
    }
};

/// The components the scripted session reviews.
pub const components = zui_review.typesOf(.{ zui_widgets.previews.Button, zui_widgets.previews.Chip, zui_widgets.previews.Divider, FinePrint });

pub const Review = zui_review.App(.{
    .Host = FakeHost,
    .Renderer = FakeRenderer,
    .Text = zui_truetype.Text,
    .renderer_name = "a fake renderer",
    .components = components,
    .verdict_capacity = 64,
    .finding_capacity = 1024,
});

/// The one token the session changes: a chip's corners.
pub fn restyled() zui.design.Design {
    var design = zui_design.default;
    design.shapes.set(.chip, .smooth);
    return design;
}

/// The review without a host: `zui_app`'s loop, a frame at a time, on a
/// fake renderer. It keeps pointers into itself, so it is initialized
/// where it stays.
pub const Harness = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    host: FakeHost = .{},
    renderer: FakeRenderer = .{},
    text: Review.Text = .{},
    ui: Review.Ui = undefined,
    review: Review = undefined,
    events: [64]zui.Event = undefined,
    text_bytes: [512]u8 = undefined,
    builder: zui.RecordBuilder = undefined,
    frames: u64 = 0,

    pub fn init(harness: *Harness) !void {
        try harness.text.init();
        errdefer harness.text.deinit();
        harness.ui = try .init(harness.gpa, harness.io, &harness.text);
        errdefer harness.ui.deinit(harness.gpa);
        harness.builder = .init(&harness.events, &harness.text_bytes);
        try harness.review.initWith(.{
            .gpa = harness.gpa,
            .io = harness.io,
            .process = null,
            .host = &harness.host,
            .renderer = &harness.renderer,
            .text = &harness.text,
            .waker = .{ .context = harness, .wakeFn = ignoreWake },
            .windows = {},
        }, .{});
    }

    fn ignoreWake(_: *anyopaque) void {}

    pub fn deinit(harness: *Harness) void {
        harness.review.deinit();
        harness.ui.deinit(harness.gpa);
        harness.text.deinit();
    }

    fn at(harness: *const Harness) zui.Instant {
        return .fromNanoseconds(harness.frames * (std.time.ns_per_s / 60));
    }

    /// One frame of the review, with `events` as its input.
    pub fn frame(harness: *Harness, events: []const zui.Event) void {
        harness.builder.begin(.{ .now = harness.at(), .viewport = .{ zui_review.window_size[0], zui_review.window_size[1] } });
        for (events) |event| switch (event) {
            .text => |typed| harness.builder.appendText(typed),
            else => harness.builder.append(event),
        };
        harness.review.zuiRecord(&harness.builder);
        harness.ui.beginFrame(&harness.builder.record());
        harness.review.zuiDeclare(&harness.ui);
        const drawn = harness.ui.endFrame();
        harness.review.zuiObserve(&harness.ui, drawn);
        harness.ui.release(drawn);
        harness.review.zuiLoader(&harness.ui, harness.io);
        harness.frames += 1;
    }

    /// A key pressed and released, with the text it types.
    pub fn press(harness: *Harness, key: zui.Key, typed: ?[]const u8) void {
        var events: [3]zui.Event = undefined;
        var count: usize = 0;
        events[count] = .{ .key_down = .{ .key = key, .at = harness.at() } };
        count += 1;
        if (typed) |text| {
            events[count] = .{ .text = text };
            count += 1;
        }
        events[count] = .{ .key_up = .{ .key = key, .at = harness.at() } };
        count += 1;
        harness.frame(events[0..count]);
    }

    /// A drag over the stage from one point to another, in stage units.
    pub fn drag(harness: *Harness, from: [2]f32, to: [2]f32) void {
        const origin = harness.review.stage_origin.?;
        const start: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ origin[0] + from[0], origin[1] + from[1] }, .at = harness.at() };
        var end = start;
        end.position = .{ origin[0] + to[0], origin[1] + to[1] };
        harness.frame(&.{ .{ .pointer_down = .{ .pointer = start } }, .{ .pointer_move = .{ .pointer = end } }, .{ .pointer_up = .{ .pointer = end } } });
    }
};

/// The scripted session: it accepts every permutation of the four
/// components but the third, which it flags, and the fifth, which it
/// remarks on over a region of the stage; then it changes a chip's corners.
pub fn run(harness: *Harness) void {
    harness.frame(&.{});
    harness.press(.y, "y");
    harness.press(.y, "y");
    harness.press(.n, "n");
    harness.press(.y, "y");
    harness.press(.r, "r");
    harness.frame(&.{.{ .text = "The label crowds the edge" }});
    harness.drag(.{ 20, 16 }, .{ 180, 64 });
    harness.press(.enter, null);
    harness.press(.right, null);
    for (0..Review.Reviewed.count) |_| {
        if (harness.review.session().counts().unanswered == 0) break;
        harness.press(.y, "y");
    }
}

/// What `zig build approve` keeps of the session: its verdict file, and
/// its report once a chip's corners change.
pub const Outputs = struct {
    verdicts: *std.Io.Writer,
    markdown: *std.Io.Writer,
    html: *std.Io.Writer,
};

/// Runs the session, writes its verdicts, changes the token and writes
/// the report.
pub fn runAndWrite(harness: *Harness, outputs: Outputs) !void {
    run(harness);
    try harness.review.writeVerdicts(outputs.verdicts);
    harness.review.examine(restyled());
    try harness.review.writeMarkdown(outputs.markdown, .{});
    try harness.review.writeHtml(outputs.html, .{});
}
