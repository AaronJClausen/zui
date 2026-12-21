# Data from outside the frame

Declaring only reads. Work runs elsewhere, publishes into a **source**,
and the app wakes to draw what arrived. A screen never waits.

| The data | Source |
|---|---|
| the newest value counts: a sensor, a status | `zui_async.Latest(T)` |
| every item counts, in order: a log, a chat | `zui_async.Stream(T, options)` |
| one piece of work with a result: a load, an export | `zui_async.Task(Result, options)` |
| many, by key, on demand: thumbnails, remote rows | `zui_async.KeyedLoads(Key, Result, options)` |

`zig build add -- loaded <name>` writes a `Task` with its screen, and
`live` a `Latest`. The other two are explained above their declarations
in `core/zui_async/zui_async.zig`. The zui repository's
`examples/samples/feed/` puts a `Stream` behind a paused, filtered list,
and `examples/samples/remote/` draws an app that runs in another
process.

Pixels another thread draws at its own rate, such as video, a game's
view or a live plot, are no source: make a content stream with
`start.streams.make` and show it with `ui.stream`, as the example above
`Streams` in `core/zui_app/zui_app.zig` does. A frame the producer
finishes smaller than the element is drawn stretched to it, so it may
draw fewer pixels than the element has.

A stream's frames are held in memory the renderer reserves at `init`, so
`start.streams.make` can fail with `error.TooLarge`. Ask the renderer
which limit it passed: `renderer.lastStreamRefusal()` names it, its
value and the least value that would fit. A `.cpu` stream of a window's
size is held by default: `copied_texels` (`texels` in the CPU renderer)
is `1 << 23`, one 1920 by 1080 stream with its ring of 4, which is 32
MiB, at most 8 streams together, and `staging_bytes` is 16 MiB, one such
frame beside the scene's uploads. The longest side a frame may have is
the device's, and no option changes it. A larger stream, or more of
them, needs a renderer of your own in `src/renderers/window.zig`:
`zui_gpu_renderer.Renderer(.{ … })` with `.backends` set to
`zui_gpu_renderer.default_backends`, `.materials` to
`&.{zui_gpu.pipelines.patternMaterial(.color)}` to keep the default's
pattern material, and larger `.streams = .{ .copied_texels = … }` and
`.staging_bytes`, such as `1 << 24` and `32 << 20` for twice the
default.

Pick the stream's `max_pixel_size` and `ring` for the largest frame it
draws, and let the producer finish smaller frames when the element is
small, since a frame is drawn stretched to its element.

A test draws a stream with no thread: `harness.makeStream` takes the
function the producer's thread would call for each frame, and after each
frame that places the stream calls it once, with that placement and the
test's clock, so `harness.draw` shows what it drew. `.own` shows a
screen the test declares itself; `src/tests.zig` holds the whole test.

```zig
var painter: Painter = .{};
var screen: PictureScreen = .{ .stream = try harness.makeStream(.{ .producer = .cpu, .max_pixel_size = .{ 640, 360 } }, &painter, Painter.drawFrame) };
harness.show(.{ .own = .{ .context = &screen, .declareFn = PictureScreen.declare } });
const drawn = try harness.draw(view);
```

## Work

```zig
pub const Work = struct {
    wanted: bool = true,

    pub fn refresh(work: *Work) void {
        work.wanted = true;
    }

    pub fn start(work: *Work, source: *Source, group: *std.Io.Group, io: std.Io, waker: zui.Waker) void {
        if (!work.wanted) return;
        const run = source.begin(waker) catch return;
        work.wanted = false;
        group.async(io, Source.publishing(fetch), .{ run, .{io} });
    }
};
```

`start` runs between frames. The screen only calls `refresh`. The
function that does the work runs on another thread and returns its
result or an error.

## Every state, every time

```zig
switch (ui.source(.loaded).status()) {
    .idle, .running => kit.widgets.skeleton(ui, .of("loaded.waiting"), .{ .shape = .{ .lines = 4 } }),
    .failed, .canceled => {
        const failed = kit.widgets.banner(ui, .of("loaded.failed"), .{ .tone = .danger, .title = "Could not load", .message = "Check the connection, then try again.", .action = "Try again" });
        if (failed.acted) kit.work.loaded.refresh();
    },
    .ready => |entries| declareEntries(ui, kit, &entries),
}
```

## Rules

- What a source carries is plain data, copied; a pointer inside it must
  outlive the frames that read it. A result that owns memory or a
  texture is freed only once no frame uses it: `Task.clear`, or
  `KeyedLoads` with `owns_resources` and `toRelease`.
- Work that loops forever uses `group.concurrent` and says so on screen
  when that is refused. Work that ends uses `group.async`.
- Let cancellation through: return `error.Canceled` from a sleep or a
  read rather than carrying on. Closing the app cancels the group and
  waits for it.
- Publish at the rate people read, a few times a second, not the rate
  data arrives.
- The clipboard, links, dialogs, menus and notifications need no work of
  yours: ask in `declare`, with
  `_ = ui.call(.{ .write_clipboard = text }, null)` or
  `.{ .open_url = url }`. First add
  `.limits = .{ .max_service_calls = 4 }` to `Ui` in `src/ui.zig`. For
  an answer, name a source that is a
  `zui_async.Stream(zui.ServiceReply(n), options)` in place of `null`,
  keep the request `ui.call` returns, and compare it with each reply's
  `request`; handle `.failed`.

## Test it without threads

```zig
test "a failed load offers to try again" {
    var harness: Harness = undefined;
    try harness.init(.loaded);
    defer harness.deinit();
    harness.app.work.loaded.wanted = false;

    try harness.deliver(.{ .loaded = .{ .failed = error.ConnectionRefused } });
    try harness.settle();
    _ = try harness.click(Screen.retry_id);
    try std.testing.expect(harness.app.work.loaded.wanted);
}
```
