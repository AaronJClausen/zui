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
in `core/zui_async/zui_async.zig`.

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
- Files, dialogs, the clipboard and notifications are work too, through
  `zui_app.ServicesOf(Host)`.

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
