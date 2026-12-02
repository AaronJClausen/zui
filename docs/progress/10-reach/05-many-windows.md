## 10-reach:05-many-windows — Many windows

**Grounding.** Where the code stood when `10-reach:05-many-windows` was
taken (`daba4a7`, with `hosts/native/` at `dbbef70` and
`renderers/sokol/` at `d66de6c`):

- *The core.* A window is a `zui.WindowId` (`core/src/host.zig:5-8`),
  and a host says how many it opens in `HostCapabilities.windows`,
  default `.one` (`:14-24`). `zuiPoll`, `zuiSurface` and `zuiApply`
  already take a `WindowId`; `zuiWaker` and `zuiWait` take none, so one
  wake and one wait serve the whole host
  (`core/src/contracts.zig:117-121`). No host call opened or closed a
  window, and nothing told a renderer that a surface went away.
- *Contexts and sources.* SPEC.md §15.4 already settled the shape:
  contexts share nothing, each has its own sources, and data shared
  between windows is published into each. A source has one reader
  (§14.8). `nextFrame(sources)` is `.immediately` when a source with
  `zuiPending` holds something (`core/src/context.zig`'s
  `nextFrameWithSources`), and every `zui_async` source declares
  `zuiPending`.
- *`zui_app`.* `Runner` hard-coded `const window: zui.WindowId = .main`
  (`core/zui_app/zui_app.zig:324`) and owned one `Ui`, one
  `RecordBuilder` and one render-thread queue (`:327-345`). `frame`
  polled, declared, handed the frame to the host and the renderer, and
  waited on that one context's `nextFrame` (`:442-477`). `checkApp`
  accepted only `zuiDeclare(app, ui)` (`:592-600`).
- *The Windows host* is `.one` (`hosts/native/windows/host.zig:43`). It
  holds one `hwnd`, one `Inbox`, one `requests`, one
  `WindowThreadState`, one chrome snapshot, one accessibility bridge and
  one set of service state (`:191-220`), and asserts `.main` in every
  call that takes a window (`:122`, `:144`, `:157`, `:395`, `:489-518`).
  Its waits are already host-wide. The window procedure finds the host
  through `GWLP_USERDATA` (`:619`, `:671`), and `WM_DESTROY` ends the
  window thread (`:695`).
- *The sokol renderer* draws a `.win32` surface through one
  `native.Context` (`renderers/sokol/src/renderer.zig:92`), made in
  `initForSurface`, which also runs `sg.setup` on its device
  (`:139-146`). sokol_gfx is process-wide, so a second window needs a
  second swapchain on the same device, not a second renderer.
  `zuiSubmit` uses the one context for any `.win32` surface (`:184`,
  `:221`). The scRGB and backdrop-blur targets are made again whenever
  the size changes (`renderers/sokol/src/destination.zig`'s `prepare`,
  `renderers/sokol/src/backdrop_blur.zig`'s `prepare`).

**Plan.** An application opens a window through `zui_app`, between
frames, never in declaration. `zui_app` gives each window a context of
its own, made with `gpa` when the window opens, and the application
declares each window with `zuiDeclare(app, ui, window)`. Sources stay
one per context: the application returns each window's from
`zuiSources(app, window)`. One `zuiWait` covers every window: it waits
for the earliest of the contexts' `nextFrame`, and after it only the
windows that are due run a frame. The renderer stays one, with
per-surface state it attaches when a window opens and detaches before it
closes. The one-window form is untouched. In three slices:

1. **The contract and `zui_app`** (core only): `zui.OpenWindowError`;
   `zuiOpenWindow` and `zuiCloseWindow`, required with `.many` and
   refused with `.one`; `zuiAttachSurface` and `zuiDetachSurface`,
   declared together; `zui_app`'s windowed form, `Windows(App)`,
   `max_windows`; the host suite's many-windows steps; the compile-error
   cases.
2. **The Windows host opens many windows** (`hosts/native/`): a slot per
   window, `max_windows = 4`, each with its id, `hwnd`, inbox, requests,
   window thread state, chrome snapshot, accessibility bridge and
   per-window service state (the menu bar); a message-only window that
   anchors the window thread and owns the clipboard, so `.main` closes
   like any other; ids never reused; the console's terminate and low
   memory to every window; hosts in the conformance tests off the stack;
   the harness's `postTo`.
3. **Two windows drawn by the sokol renderer** (`renderers/sokol/`, then
   `hosts/native/`): one D3D11 device shared by a composition swapchain
   per window, found by `hwnd`, each with its own scRGB and
   backdrop-blur targets; `zuiAttachSurface` and `zuiDetachSurface`; the
   native hosts' `examples/many_windows.zig`, with `--check` and
   `--measure-idle`.

**When a window is due.** After the wait, each open window is polled and
given to `zuiRecord`. It is declared only when its record has an event,
its viewport, scale, zoom or output format changed, its `nextFrame`
asked again is `.immediately` or an instant that has passed, or it has
not had a frame. When a source of `Ui.Sources` lacks `zuiPending`, a
wake cannot be told apart, so every window is due on every turn.

**Done when.**

- `zui_app`'s tests, with a host of many windows: input reaches only its
  window; a window the user closes is closed and the others go on; the
  wait is the earliest `nextFrame`; a publish makes only its own window
  due; a render thread runs every window's frames, attaches and
  detaches; opening past the host's or `zui_app`'s limit is refused; a
  one-window application runs as before on a host with many.
- The host suite's many-windows steps pass on a host that keeps windows
  apart, and fail on one that reports every event in the first or reuses
  a closed window's id.
- `hosts/native/`'s `zig build test`: the suite passes on the Windows
  host, now `.many`, against hidden windows; `WM_CLOSE` closes one
  window; a DPI change moves one window's scale; Ctrl+C reaches every
  window; a fifth window is refused; the clipboard works after `.main`
  closes.
- `zig build many-windows -- --check` draws two windows, a click changes
  only its window, and the first draws on after the second closes.
- By a person: on `zig build many-windows`, each window's counter moves
  alone and the shared one in both; closing one leaves the other
  running; two windows idle at 0% CPU; two animating windows both hold
  the display's rate.
- Unchanged: the native hosts' tour, the raylib renderer's
  `zig build check`, and `01-measure:03-instruction-counts-in-ci`.

**Spec.** §6.1, §6.8, §15.4, §16.2, §16.3, §16.6, §19.4, §19.5.

**Status.** Slice 1, the contract and `zui_app`, is done:

- `zui.OpenWindowError` (`TooManyWindows`, `WindowNotCreated`).
  `checkHost` requires `zuiOpenWindow(options) OpenWindowError!WindowId`
  and `zuiCloseWindow(window)` of a host whose
  `zui_capabilities.windows` is `.many`, and refuses them on `.one`.
  `checkRenderer` checks `zuiAttachSurface(surface) !void` and
  `zuiDetachSurface(surface)`, and that they come together.
- `zui_app`'s windowed form: `zuiDeclare(app, ui, window)`, each hook
  with the window, `zuiSources(app, window)` in place of the `sources`
  field, and an optional `zuiWindowClosed(app, window)`.
  `Start(App).windows`, a `Windows(App)`, opens and closes windows;
  `open` on a host with one window is a compile error unless guarded by
  `has_many_windows`, and opening one during `zuiDeclare` panics.
  `max_windows` is 8.
- Each window is a heap `Window` holding its context and its record
  builder, made when it opens. The render thread's queue carries frames
  tagged with their context, and attaches and detaches that the UI
  thread waits for, so the renderer is used by one thread at a time and
  a closed window's frames are released before its context is freed.
- The one-window form keeps its fields and its path: a frame every turn.
- `expectHostConforms` opens a second window on a host with many, posts
  to each through the harness's `postTo`, closes it, and opens a third.
- `01-measure:03-instruction-counts-in-ci`, measured by CI's counts job
  on `ea5ab47`: every scenario's count is identical to `6b6ce6f`'s run,
  its code parent (`daba4a7` changed only documents). `core/src/` gains
  an error set and comptime checks only, and the `zui-counts`
  executable's `.text` (1,171,081 bytes) and `.rodata` (145,243 bytes)
  are byte-identical to `daba4a7`'s.

Slice 2, the Windows host (`bf64f7c`), is done:

- The host is `.many`, with `Host.max_windows = 4` slots. Each slot
  holds the window's `HWND`, inbox, requests, scale, terminate and
  low-memory state, window-thread state, chrome snapshot, accessibility
  bridge and menu bar (`services.MenuBar`). Every call that takes a
  window finds its slot by id; the `.main` asserts are gone, and ids are
  never reused.
- `zuiOpenWindow` creates a window on the window thread before it
  returns. `zuiCloseWindow` closes any window, `.main` included, once a
  dialog or menu open over it has closed, and the window thread frees
  the slot at `WM_NCDESTROY`.
- A message-only window anchors the window thread. It opens and closes
  the windows, owns the clipboard and the notification icon, and answers
  clipboard reads, URLs and notifications, so every service works after
  `.main` closes. File dialogs and popup menus are owned by the window
  named and answer with its id. The console's terminate and low memory
  reach every window.
- The conformance harness declares `postTo`, so the host suite opens a
  second hidden window, routes input to each and closes it. The host's
  own tests close one window alone, change one window's DPI, deliver
  Ctrl+C to every window, refuse a fifth window and give a new id after
  one closes, and use the clipboard and a dialog over a second window
  after `.main` has closed.
- `zig build test` passes in Debug and ReleaseSafe,
  `zig build conformance` passed 12 runs of 12 with fresh seeds,
  `services` and `title-bar -- --check` pass, and the tour idles at 0.0
  ms of CPU over 10 s.

Slice 3, the sokol renderer drawing many windows (`9ad703d`) and the
example (`c19a504`), is done:

- `zuiAttachSurface` makes a composition swapchain for each `.win32`
  window after the first, on the first one's Direct3D 11 device, and
  `zuiDetachSurface` frees it. `composition.c` takes the device to share
  and holds a reference to it, and the renderer keeps one of its own
  from `initForSurface` to `deinit`, so the first window can close while
  the others draw on.
- Each attached window has its own scRGB offscreen and backdrop-blur
  targets, swapped in for its frames, so windows of two sizes do not
  remake them every frame. With `-Dgl=true`, and on Wayland until
  `10-reach:01-linux-host`, attaching returns
  `error.UnsupportedSurface`.
- `zig build many-windows` runs one `zui_app` application in two
  windows. Each window declares its own UI and counts its own clicks,
  and a count shared by both is published into each window's
  `Latest(u32)`. Any window opens another or closes itself.
- `-- --check` opens a hidden second window and clicks its buttons
  through the host. It exits 0 only when the second window counted its
  click, both show the shared count, the first counted none, and the
  first drew on after the second closed.
- **The present-wait risk, measured** on this machine's 144 Hz monitor
  with `-- --measure-animation`: one window animating alone draws 144.0
  frames a second, and two at once draw 143.3 and 143.0, in two runs of
  two. Presenting each window with a sync interval of 1 does not halve
  the rate, so nothing was changed for it.
- `-- --measure-idle` with two windows open: 0.0 ms of CPU over 10 s,
  with no frames.

Measured across the item:

- `01-measure:03-instruction-counts-in-ci`: unchanged. CI's counts on
  `ea5ab47` are identical to `6b6ce6f`'s scenario by scenario, and
  slices 2 and 3 do not touch zui.
- Idle: 0.0 ms of CPU over 10 s for two windows, and for the sokol
  renderer's tour, which runs on the host unchanged.
- Animation: 144 Hz for one window, and 143 Hz for each of two.
- The native hosts' 77 tests pass in Debug and ReleaseSafe.
  `zig build conformance` passed 12 runs of 12 with fresh seeds.
- `services`, `title-bar`, `theme`, `remote` and `many-windows` pass
  `--check`.

What remains, and where it went:

- **Seen by the owner on 2026-11-23,** at `ebef8a6` on Windows 11, after
  `zig build many-windows -- --check` passed there:
  `zig build many-windows` on the desktop. Open a third window from
  either. Click in each and see only its own count move, while the
  shared count moves in all. Drag each window and resize it while the
  other draws. Move one to a monitor at another scale. Close the first
  window and see the others run on, then close the last and see the
  process end. Each held.
- **`10-reach:01-linux-host`, done in its slice 7 and slice 9's fifth
  sub-slice, and `14-macos:01-macos-host` once macOS is taken up:** the
  Wayland host is `.many`, and the sokol renderer's EGL path attaches a
  `wl_egl_window` and an EGL surface per window on one EGL context; the
  X11 host is `.many` too, an X window per window, each drawn through an
  EGL surface on the same context. macOS implements the same contract,
  and its host stays `.one` until then.
- **`zui_wire`:** a connection carries one window. Many windows over the
  wire would take a connection per window, and is not queued.
- **Docking and tear-off panels** (*Later*) can now build on it.
