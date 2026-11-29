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

/// A host whose file watch takes one directory, whose changes the test
/// publishes as the OS would.
pub const WatchingHost = struct {
    closed: bool = false,
    watched_directory: [64]u8 = undefined,
    watched_directory_len: usize = 0,
    sink: ?zui.FileChangeSink = null,

    pub fn close(host: *WatchingHost) void {
        host.closed = true;
    }

    pub const zuiFileWatch = struct {
        pub fn watch(host: *WatchingHost, directory: []const u8, sink: zui.FileChangeSink) zui.FileWatchError!void {
            if (host.sink != null) return error.TooManyWatches;
            if (directory.len > host.watched_directory.len) return error.DirectoryUnavailable;
            @memcpy(host.watched_directory[0..directory.len], directory);
            host.watched_directory_len = directory.len;
            host.sink = sink;
        }
    };

    pub fn watchedDirectory(host: *const WatchingHost) []const u8 {
        return host.watched_directory[0..host.watched_directory_len];
    }

    /// A file of the watched directory saved, as the OS reports it.
    pub fn save(host: *WatchingHost, name: []const u8) zui.Wake {
        return host.sink.?.publish(.of(.modified, name));
    }
};

/// Takes every frame and draws none, with images named by a number.
pub const ImageRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
    pub const zui_commands: zui.CommandSet = .initFull();
    pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
    pub const MaterialHandle = struct { color: zui.Color };
    pub const ImageHandle = u32;

    clear_color: zui.Color = .black,

    pub fn zuiSubmit(_: *ImageRenderer, _: zui.Surface, _: anytype) !void {}
};

/// The workbench of the scripted components, on a host with a file watch
/// and a renderer with images.
pub const WorkbenchReview = zui_review.App(.{
    .Host = WatchingHost,
    .Renderer = ImageRenderer,
    .Text = zui_truetype.Text,
    .renderer_name = "a fake renderer with images",
    .components = components,
    .verdict_capacity = 64,
    .finding_capacity = 1024,
});

/// The review without a host: `zui_app`'s loop, a frame at a time, on a
/// fake renderer.
pub const Harness = HarnessOf(Review);

/// `App`, a review, without a host: `zui_app`'s loop, a frame at a time,
/// on `App.Renderer`. It keeps pointers into itself, so it is initialized
/// where it stays.
pub fn HarnessOf(comptime App: type) type {
    return struct {
        const Self = @This();

        gpa: std.mem.Allocator,
        io: std.Io,
        host: App.Host = .{},
        renderer: App.Renderer = .{},
        text: App.Text = .{},
        ui: App.Ui = undefined,
        review: App = undefined,
        events: [64]zui.Event = undefined,
        text_bytes: [512]u8 = undefined,
        builder: zui.RecordBuilder = undefined,
        frames: u64 = 0,
        wakes: u32 = 0,

        pub fn init(harness: *Self) !void {
            return harness.initWith(.{});
        }

        pub fn initWith(harness: *Self, options: zui_review.Options) !void {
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
                .waker = .{ .context = harness, .wakeFn = countWake },
                .windows = {},
            }, options);
        }

        fn countWake(context: *anyopaque) void {
            const harness: *Self = @ptrCast(@alignCast(context));
            harness.wakes += 1;
        }

        pub fn deinit(harness: *Self) void {
            harness.review.deinit();
            harness.ui.deinit(harness.gpa);
            harness.text.deinit();
        }

        fn at(harness: *const Self) zui.Instant {
            return .fromNanoseconds(harness.frames * (std.time.ns_per_s / 60));
        }

        /// One frame of the review, with `events` as its input.
        pub fn frame(harness: *Self, events: []const zui.Event) void {
            harness.frameSeen(events, {});
        }

        /// `frame`, handing the frame drawn to `seer.see(frame)` before it is
        /// released.
        pub fn frameSeen(harness: *Self, events: []const zui.Event, seer: anytype) void {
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
            if (@TypeOf(seer) != void) seer.see(drawn);
            harness.ui.release(drawn);
            harness.review.zuiLoader(&harness.ui, harness.io);
            harness.frames += 1;
        }

        /// A key pressed and released, with the text it types.
        pub fn press(harness: *Self, key: zui.Key, typed: ?[]const u8) void {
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
        pub fn drag(harness: *Self, from: [2]f32, to: [2]f32) void {
            const origin = harness.review.stage_origin.?;
            const start: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ origin[0] + from[0], origin[1] + from[1] }, .at = harness.at() };
            var end = start;
            end.position = .{ origin[0] + to[0], origin[1] + to[1] };
            harness.frame(&.{ .{ .pointer_down = .{ .pointer = start } }, .{ .pointer_move = .{ .pointer = end } }, .{ .pointer_up = .{ .pointer = end } } });
        }
    };
}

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
