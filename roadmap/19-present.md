# 19-present: Presentation

Stage 19 of SPEC.md §21, in waves 2 and 3 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.7): the present contract: a
surface as an id, a pixel size, a scale, a format and a present path; a
frame clock for each surface; `zui_app` running frames by it; every host
keeping time and owning its commit; loss and resize as ordinary events;
damage; a scale for each axis, so a terminal snaps to cells. Who shows a
frame, when, and what happens when the surface changes under it.

**Done when:** an animation draws one frame for each display refresh on
each host, two windows on displays of different rates each run at their
own, and an idle application uses no CPU; a removed device is recovered
with its state; a blinking caret redraws its own rectangle.

**Status.** In progress: the present contract is in the spec and the
host contract (`19-present:01-contract`); no host keeps time yet.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `19-present:01-contract` The present contract | done |
| `19-present:02-the-app-loop` The application loop | in progress |
| `19-present:03-hosts-keep-time` Every host keeps time | not started |
| `19-present:04-loss-and-resize` Loss and resize | not started |
| `19-present:05-damage` Damage | not started |
| `19-present:06-units-for-cells` Units a terminal can snap to | done |

---

## 19-present:01-contract — The present contract

SPEC.md says what a surface is, who commits a frame to it, and how a
frame is timed.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-07: The contract has no display timing.** `NextFrame` is
  `immediately`, `at` or `on_event`, and `FrameParams` is `now`,
  viewport, scale and zoom (`core/src/record.zig:40`, `:257`). `now` is
  read when the host is polled. Each host then improvises: Windows and
  X11 return at once from `.immediately`
  (`hosts/native/windows/host.zig:1005`,
  `hosts/native/linux/x11_host.zig:754`), so the rate is however long
  the swap blocks; Wayland holds for its frame callback inside
  `zuiWait`, for all windows together
  (`hosts/native/linux/wayland_host.zig:787`); the terminal does not
  pace at all (`renderers/terminal/src/terminal.zig:87`).
- **F-08: Commit, resize and loss have no owner.** On Wayland the host
  sets the viewport, the scale and the frame callback, and the renderer
  commits through `eglSwapBuffers`. The host learns that a frame was
  drawn from `zuiApply` (`hosts/native/linux/wayland_host.zig:898`),
  which `zui_app` calls before a render thread's submit
  (`core/zui_app/zui_app.zig:921`). Nothing synchronizes a resize with
  the frame drawn for it on any host. There is no damage, and no redraw
  event; a single pulled window redeclares after every wait to make up
  for it (`core/zui_app/zui_app.zig:783`). A renderer's error ends the
  run. Attaching, detaching and stopping wait on the render thread
  without a bound (`:994`, `:1007`, `:1021`).
- **F-09: `Surface` is a union of native handles.** `zui.Surface` is a
  closed union in the core: `win32`, `cocoa`, `wayland` (libwayland's
  display and surface), `x11` (an Xlib display), `web`, `offscreen`,
  `terminal`, `wire`, and `library` for a window raylib or sokol_app
  owns (`core/src/surface.zig:45`). The renderer is given no pixel size,
  which it derives as `round(viewport × scale × zoom)`
  (`renderers/sokol/src/renderer.zig:669`), and no window id, so it
  matches windows by raw handle.

It carries D-05 (*What a surface is*), D-10 (*The instant a frame is
shown*) and D-11 (*A frame clock*), under *Made* in
`roadmap/decisions.md`.

**Plan.** A surface is a window's id, its size in pixels, its scale, its
format and a present path: a handle for the GPU's own window
integration, buffers the host presents, cells, the wire, or an
embedder's target. Each surface has a frame clock: the host says when a
frame was shown and when the next one can be, the record carries the
instant its frame is expected on screen, and `NextFrame` gains "at the
next display frame". A redraw request is an event. A resize is
acknowledged by the frame drawn for it. The swapchain half is written
with `18-gpu:01-contract`. A surface may be a child of a window's,
placed in it and committed with it, so that a host can composite a layer
of `28-embed:01-embedding-in-spec`'s.

**Done when.**

- [x] SPEC.md §6.2, §6.6 and §16.3 to §16.4 state the surface, the frame
  clock, the predicted instant, redraw and resize
- [x] `checkHost` and `checkHostAndRenderer` check present paths, with
  their messages and compile-error cases
- [x] the host suites have checks for pacing, written to fail on today's
  hosts
- [x] the surface can be a child of a window's, as
  `28-embed:04-compositor-layers` needs, though no host makes one yet

**To settle.** Whether motion reads the predicted instant in place of
`now` or beside it; default: animation reads the predicted instant,
timers and gestures keep `now`.

**Waits for** `18-gpu:01-contract`.

**Spec.** §6.2, §6.6, §16.3, §16.4, which this item rewrites.

**Status.** Done. SPEC.md §6.2, §6.6, §16.3 and §16.4 state the surface
(a window's id, pixel size, scale, format and present path, and a child
placed in a window's surface), who commits on each path, the frame
clock, the predicted instant, redraw and resize; §19.4 the pacing
checks. In code: `zui.PresentPath` and `zui_present_paths`, by default
the paths of a party's surface kinds, which `checkHostAndRenderer`
requires a pair to share; `zuiFrameClock` and `zuiPresenting`, declared
together; `FrameParams.predicted`, carried on the wire;
`NextFrame.next_display_frame`, which every host and `zui_app` take as
`.immediately` for now; `zui.ChildPlacement`; and the `embedded` kind,
an embedder's target, in place of `library`, which the sokol renderer
and its conformance harness draw sokol_app's swapchain through. Six new
compile-error cases pin the messages. The host suite's pacing checks,
`HostConformance.pacing` and `findPacingViolation`, are off by default;
a fake host that paces passes them, and one with no clock, one whose
display-frame wait returns at once and one that acknowledges a resize
with a frame of the old size each fail them. The To settle took its
default, recorded under *Made* in `roadmap/decisions.md`. What remains
of the contract in code, the spec's `Surface` struct, requested frames
at the display frame, motion on the predicted instant and `.redraw`, is
`19-present:02-the-app-loop`'s; hosts keeping time,
`19-present:03-hosts-keep-time`'s; a child surface,
`28-embed:04-compositor-layers`'s.

## 19-present:02-the-app-loop — The application loop

`zui_app` runs frames by the clock, per surface, and survives what a
renderer reports.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-08: Commit, resize and loss have no owner.** On Wayland the host
  sets the viewport, the scale and the frame callback, and the renderer
  commits through `eglSwapBuffers`. The host learns that a frame was
  drawn from `zuiApply` (`hosts/native/linux/wayland_host.zig:898`),
  which `zui_app` calls before a render thread's submit
  (`core/zui_app/zui_app.zig:921`). Nothing synchronizes a resize with
  the frame drawn for it on any host. There is no damage, and no redraw
  event; a single pulled window redeclares after every wait to make up
  for it (`core/zui_app/zui_app.zig:783`). A renderer's error ends the
  run. Attaching, detaching and stopping wait on the render thread
  without a bound (`:994`, `:1007`, `:1021`).
- **F-28: `zui_app` fixes the renderer in ways a choice at run time
  cannot use.** `contextConfig` copies one renderer type's declarations
  into the context (`core/zui_app/zui_app.zig:32`). A renderer's `init`
  takes a surface and optionally the text, with no allocator, `Io` or
  preference (`:647`, `:1231`). `zui_render_thread` is a comptime
  constant (`:750`). Lowering is decided at comptime alone (SPEC.md
  §13.3). A host holds four windows in fixed slots, the owner's choice
  over a comptime parameter (`roadmap/decisions.md`).

**Plan.** A step asks each surface's clock whether a frame is due. The
host is told a frame was shown when it was, not before it is submitted.
A renderer is started with an allocator, an `Io` and its preferences, is
told which window it draws, and can start before any surface exists.
Waits on a render thread are bounded. A renderer's error suspends its
surfaces and is retried; it does not end the run. `zuiPresenting` is
called on the thread that submits, just before the renderer presents,
since Wayland's configure acknowledgement and frame callback must be in
the commit the renderer's swap makes; a host takes the call on that
thread, which may be the render thread. The step also makes what
`19-present:01-contract` left to it: `zui.Surface` as the spec's struct
(a window's id, pixel size, scale, format and present path), a requested
frame waiting for `.next_display_frame`, animation and `ui.dt()` reading
`expectedOnScreen()`, and the `.redraw` event. For content streams
(SPEC.md §16.9.7), a renderer's streams are made and destroyed on the
thread that submits, through the session when that is a render thread;
each layer `zuiApply` placed or removed is handed from the host's
`zuiStreamSurface` to the renderer's before the frame that shows it is
submitted; and a wake from a stream's finished frame draws at the next
display frame, not at once.

**Done when.**

- [x] `zui_app`'s tests cover a frame clock for each window, on a
  scripted host
- [x] with a render thread, the host learns of a frame after it is
  presented
- [x] a renderer that fails a frame is restarted and the application
  lives on
- [x] no wait on the render thread is unbounded

**Waits for** `19-present:01-contract`.

**Spec.** §6.1, §19.5.

**Status.** In progress. Slice 1, inside `core/zui_app/`, is done.
`zui_app` reads each window's frame clock after the wait, on a host that
declares `zuiFrameClock`: a window whose clock is not `ready` is neither
polled nor declared, and the turn waits for `.next_display_frame`.
`zuiPresenting` is called on the thread that submits, just before
`zuiSubmit`, with the frame's number and its pixel size, the record's
viewport at its scale, since `zui.Surface` carries no size yet.
Attaching and detaching a surface and stopping wait for the render
thread at most `Options.render_thread_answer_ns`, by default two seconds
(`default_render_thread_answer_ns`): a slow driver's swap or a GPU's
reset takes well under it. A surface change that is not answered lives
in the session, not on the stack, so a late answer corrupts nothing: an
attach fails with `error.RenderThreadUnanswered`, a closing window keeps
its context until a later turn finds the detach done, and `stop` frees
nothing and may be called again. A failed frame detaches the window's
surface after its queued frames, which are released undrawn, attaches it
on the next turn and draws the window again, notifying `.frame_failed`
once; after `max_frame_retries` (3) failures in a row, or at once for
`error.OutOfMemory`, `step()` returns the error. Four tests in
`core/zui_app/tests.zig` cover two windows' clocks with and without a
render thread, a failed frame redrawn, a renderer that always fails
ending after four attempts, and a hung detach whose detaches and stop
return within 20 ms bounds; the render-thread tests pass under
ThreadSanitizer. `zui_app`'s tests rose from 36 to 39. Slice 2, inside
`core/zui_app/`, is done. SPEC.md §16.3 and §19.5 already settled who
tells the host of a frame: `zuiApply` carries requests and no frame, on
the UI thread before a render thread is handed the frame, and the host
is told of a frame only by `zuiPresenting`, on the render thread just
before its submit, and of its showing by the platform, as its clock's
`shown`; §19.5 now says so. A test holds frame 0 in the renderer's
submit while the UI thread declares and applies frame 1, and finds the
host told of frame 0 alone, then of each frame just before its submit,
in order, on the render thread. A pulled loop no longer waits in
`beginFrame` for a frame the render thread holds: `zui_app` waits for a
release itself, at most `Options.render_thread_answer_ns`, and past it
reports `.render_thread_unanswered` once, with the new request
`.release`, leaves the window unpolled that turn and returns
`.immediately`, so a present that blocks, as a hidden window's may, does
not end the run; with many windows, only the first held window of a turn
waits. A test with a 20 ms bound finds the held turn returns within a
second, polls nothing and the run then finishes every frame. `zui_app`'s
tests rose from 39 to 41, and the render-thread tests pass under
ThreadSanitizer. Slice 3, in the core and `zui_app`, is done. `.redraw`
is a `zui.Event`: it changes no state, so the record that carries it is
declared and drawn like any other, and the wire relays and replays it
with the other events, adding a kind without a new version. A requested
frame asks `.next_display_frame` rather than `.immediately`, which a
source with something to swap still asks, so an animation draws once per
refresh on a host with a frame clock and at once on one without. The
context keeps the record's `expectedOnScreen()` beside `now`, as
`ui.expectedOnScreen()`: `ui.dt()` is the seconds between two of them, 0
on the first frame and when a record expects its frame no later than the
last; tweens, exit animations and the widgets' looping animations read
it, while timers, gestures, momentum and deadlines keep `now`, and a
tween's delay asks for the frame polled as far from `now` as its start
is from the instant on screen. A core test drives records whose
predicted instants differ from `now`, and finds `dt()`, a tween and a
delayed tween's deadline on the predicted timeline and the fallback to
`now` without one; a test sees a `.redraw` record declared and drawn;
the wire's round-trip covers `.redraw`; a `zui_app` test steps an
application on a host without a frame clock or a wait, and finds a
requested frame declared on the very next turn after
`.next_display_frame`, and a `.redraw` declaring a frame on a turn that
would otherwise declare none. Core's `zui` tests rose from 387 to 389
and `zui_app`'s from 41 to 42. Slice 4, across the core, the renderers,
the hosts and `gpu/`, is done. `zui.Surface` is the spec's struct: a
window's id, its `pixel_size`, its `scale`, its `format` and a `path`
over `PresentPath`, with `child` declared and set by nothing. A native
window is a union by its kind, `wayland` and `x11` carrying
`transparent`; a target is `offscreen` or `embedded`; `host_buffers`
names the window whose buffers a host would lend, and no host lends one.
`SurfaceKind` stays what `zui_surfaces` declares, read from a surface
with `surface.kind()`, and `.offscreen(.{ .pixel_size = … })`,
`.embedded(…)` and `.cells(window, columns, rows, output)` make the
common ones. The Wayland host fills `pixel_size` with its buffer's size,
the surface's size at its fractional or buffer scale; the X11 host with
the window's size; the Win32 host with the client area; the web host
with the canvas's CSS size at `devicePixelRatio`; the wire hosts with
the client's viewport at its scale; and the terminal with its grid in
cells, which SPEC.md §16.4 now says, with why the scale is one number.
`zuiPresenting` is given the surface's `pixel_size`, and a `zui_app`
test finds it given 501 by 375 where the viewport at a scale of 1.25 is
500 by 375. The sokol renderer matches a window's context by
`surface.window`, not by its handle, and sizes a Wayland or X11
swapchain by the surface; `zui_gpu.SwapchainDescription.of(surface)`
takes its size from it. The host suite fails a surface given for another
window. A core test finds every kind on its own path and lent buffers of
their window's kind. Core's `zui` tests rose from 389 to 390 and
`zui_app`'s from 42 to 43. Slice 5, across the core, the renderers, the
hosts and the examples, is done. A renderer's `init` takes a
`zui.RendererSetup`, its allocator, its `Io`, the window it draws first,
null for one started before any surface exists, and
`zui.RendererPreferences`, a `zui.PowerPreference` with
`zui_gpu.PowerPreference`'s cases and whether to turn on the API's
validation layers; with the application's text it takes the text after
it. `zui_app` passes its own allocator and `Io`, the main window's
surface and the new `Options.renderer_preferences`. The forms that took
a `zui.Surface` are compile errors naming the new shape, pinned by
`app_renderer_init_takes_surface` and the two cases updated; a renderer
that needs a surface and is given none returns `error.SurfaceRequired`,
as the terminal, WebGL, wire and page renderers and the sokol adapters
do. The terminal and WebGL renderers fix their memory from the setup's
allocator instead of the page allocator, the browser's client from
`std.heap.wasm_allocator`. A `zui_app` test finds the renderer given the
session's allocator and `Io`, the main surface and a low-power,
validating preference, its memory allocated from that allocator and
freed by its `deinit`, and another the default preferences. `zui_app`'s
tests rose from 43 to 45. Remains: hosts appending `.redraw`
(`19-present:03-hosts-keep-time`); content streams.

## 19-present:03-hosts-keep-time — Every host keeps time

Each host implements the frame clock with the best its platform has, and
owns its commit.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-07: The contract has no display timing.** `NextFrame` is
  `immediately`, `at` or `on_event`, and `FrameParams` is `now`,
  viewport, scale and zoom (`core/src/record.zig:40`, `:257`). `now` is
  read when the host is polled. Each host then improvises: Windows and
  X11 return at once from `.immediately`
  (`hosts/native/windows/host.zig:1005`,
  `hosts/native/linux/x11_host.zig:754`), so the rate is however long
  the swap blocks; Wayland holds for its frame callback inside
  `zuiWait`, for all windows together
  (`hosts/native/linux/wayland_host.zig:787`); the terminal does not
  pace at all (`renderers/terminal/src/terminal.zig:87`).
- **F-08: Commit, resize and loss have no owner.** On Wayland the host
  sets the viewport, the scale and the frame callback, and the renderer
  commits through `eglSwapBuffers`. The host learns that a frame was
  drawn from `zuiApply` (`hosts/native/linux/wayland_host.zig:898`),
  which `zui_app` calls before a render thread's submit
  (`core/zui_app/zui_app.zig:921`). Nothing synchronizes a resize with
  the frame drawn for it on any host. There is no damage, and no redraw
  event; a single pulled window redeclares after every wait to make up
  for it (`core/zui_app/zui_app.zig:783`). A renderer's error ends the
  run. Attaching, detaching and stopping wait on the render thread
  without a bound (`:994`, `:1007`, `:1021`).

**Plan.** Windows from the compositor's own clock or a waitable
swapchain; Wayland from frame callbacks and presentation feedback, for
each surface; X11 from the Present extension; the web from the animation
frame's timestamp; the terminal at a fixed rate inside synchronized
output.

**Done when.**

- [ ] every host passes the pacing checks of `19-present:01-contract`
- [ ] an animation draws one frame for each display refresh and no more,
  on each host
- [ ] two windows on displays of different rates each run at their own
- [ ] a hidden or covered window draws nothing, and an idle application
  still uses no CPU
- [ ] the jitter of an animation's frames is measured on each host,
  before and after

**Waits for** `19-present:02-the-app-loop`, `18-gpu:03-direct3d`,
`18-gpu:04-opengl`.

**Spec.** §6.6, §16.3; the frame clock as `19-present:01-contract`
writes it.

**Status.** Not started.

## 19-present:04-loss-and-resize — Loss and resize

A lost device, a lost surface and a resize are ordinary events.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-04: Overflow and failure in the renderer are silent.** sokol_gl is
  set up for 524,288 vertices and 16,384 commands
  (`renderers/sokol/src/renderer.zig:136`) and nothing reads its error,
  so the rest of a frame past either is not drawn. The glyph atlas is
  `create(...) catch null` (`:139`), so text disappears if it fails.
  Present and resize results are discarded
  (`renderers/sokol/src/composition.zig:75`, `:105`). There is no path
  for a lost device.
- **F-08: Commit, resize and loss have no owner.** On Wayland the host
  sets the viewport, the scale and the frame callback, and the renderer
  commits through `eglSwapBuffers`. The host learns that a frame was
  drawn from `zuiApply` (`hosts/native/linux/wayland_host.zig:898`),
  which `zui_app` calls before a render thread's submit
  (`core/zui_app/zui_app.zig:921`). Nothing synchronizes a resize with
  the frame drawn for it on any host. There is no damage, and no redraw
  event; a single pulled window redeclares after every wait to make up
  for it (`core/zui_app/zui_app.zig:783`). A renderer's error ends the
  run. Attaching, detaching and stopping wait on the render thread
  without a bound (`:994`, `:1007`, `:1021`).

**Plan.** A lost device takes the path a suspended surface already has,
on every host and not only a pushed one. A resize shows no frame of the
wrong size: the host and the swapchain agree on the size a frame was
drawn for. A lost device loses every content stream's ring: the renderer
makes each again under its id once the device is back, its producer's
`acquire` returning null meanwhile, and a producer in another process is
sent its stream's handles again; a child surface the host loses leaves
its stream on its textures until the host places one again (SPEC.md
§16.9). A lost device the program made is never made again by zui:
`zui_app` stops the backend and asks the program for another through
`zuiDevice` (SPEC.md §16.10.9), so the path that restores zui's own
device restores from a device it is handed as well; that path is built
here, and the adopted case is `31-compute:08-adopted-loss`'s.

**Done when.**

- [ ] a device removed under a running application is recovered with its
  state intact, on each backend that can simulate it
- [ ] a window dragged by its edge shows no stretched or cut frame, on
  each host
- [ ] the conformance suites cover both

**Waits for** `19-present:03-hosts-keep-time`.

**Spec.** §16.3, §16.4, §17.2.

**Status.** Not started.

## 19-present:05-damage — Damage

A frame that changes little draws and presents little.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-08: Commit, resize and loss have no owner.** On Wayland the host
  sets the viewport, the scale and the frame callback, and the renderer
  commits through `eglSwapBuffers`. The host learns that a frame was
  drawn from `zuiApply` (`hosts/native/linux/wayland_host.zig:898`),
  which `zui_app` calls before a render thread's submit
  (`core/zui_app/zui_app.zig:921`). Nothing synchronizes a resize with
  the frame drawn for it on any host. There is no damage, and no redraw
  event; a single pulled window redeclares after every wait to make up
  for it (`core/zui_app/zui_app.zig:783`). A renderer's error ends the
  run. Attaching, detaching and stopping wait on the render thread
  without a bound (`:994`, `:1007`, `:1021`).

**Plan.** The drawing stage compares a frame's layers with the last
one's and gives the region that changed; a backend redraws and presents
that region where its swapchain allows. A content stream whose newest
finished frame changed damages its element's clip, and one that is a
layer damages nothing of zui's, so a minimap over an idle UI redraws
only its element (SPEC.md §16.9, §22).

**Done when.**

- [ ] a blinking caret redraws its own rectangle, shown by a count of
  pixels drawn
- [ ] an unchanged frame is not presented again
- [ ] the cost of finding the damage is within a budget set here

**Waits for** `19-present:03-hosts-keep-time`.

**Spec.** §13.2; damage is to be written by this item.

**Status.** Not started.

## 19-present:06-units-for-cells — Units a terminal can snap to

The core snaps to whatever a surface can address, a pixel or a cell.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-21: Cells are not a unit the core knows.** The terminal maps 8 ×
  16 layout units to a cell inside its own package
  (`renderers/terminal/src/root.zig:31`), and paints a cell when its
  center lies in a command's bounds
  (`renderers/terminal/src/cells.zig:27`). The core snaps to pixels
  only, with one scale for both axes (`core/src/emission.zig:410`,
  `snap`, and `:420`-`:439`, the lengths and line widths). The cell size
  has three sources: `default_cell_size`, `Text.cell_size` and
  `InputDecoder.cell_size` (`renderers/terminal/src/input.zig:18`).
  Every codepoint takes one cell (`text/glyphs/src/layout.zig:90`), and
  the screen assumes the cursor moved one column
  (`renderers/terminal/src/screen.zig:52`). A cell is a codepoint and
  two colors (`renderers/terminal/src/cells.zig:5`). The lines are as at
  `514fc48`, before this item.

**Plan.** The record's scale becomes one for each axis, so a terminal's
surface declares its cell as the step. Emission then snaps to cells as
it snaps to pixels, and its rule that a line is at least one step wide
gives a divider one cell. The cell size has one source.

**Done when.**

- [x] a one-unit divider and a thin scrollbar show in the terminal's
  test card
- [x] the terminal package holds no mapping of its own from units to
  cells
- [x] the box tree's instruction counts do not grow past CI's gate

**Waits for** `19-present:01-contract`.

**Spec.** §6.2, §13.2.

**Status.** Done. `FrameParams.scale` and
`RecordBuilder.HostParams.scale` are `[2]f32`, device steps per layout
unit on each axis; every host with square pixels gives both axes its
scale, and `Ui.pixelsPerUnit()` returns both. Emission snaps each axis
to its own step, and its lengths and line widths round on their axis, a
line at least one step thick, so a one-unit divider is one cell at a
terminal's scale and one unit at a pixel's
(`core/src/tests/frames.zig`). The wire writes both axes, at
`zui_wire.version` 2. The terminal's cell has one source,
`zui_terminal.scale`, `.{ 1.0 / 8.0, 1.0 / 16.0 }`: the host declares it
in its records, its viewport and pointer divided by the zoom; the
renderer paints the cells of the frame's scale and zoom; `Text`,
`glyph_placement` and `InputDecoder` read `units_per_cell` from it, and
`default_cell_size` and the `cell_size` fields are gone. A renderer
suite's harness may declare the scale its records carry, as the
terminal's does. The test card draws its hairlines as dividers and its
scroll box with `zui_widgets`' scrollbar, which `.shown = .always` keeps
shown, so each scene stays a function of its state; the reference's
images changed only at the thumb, and the terminal's snapshots gained
the thumb's column and a 15-cell divider. Measured with
`zig build counts -- --compare`: the box tree's 438142 instructions to
declare are 438148, and its 1268035 to end the frame 1268036. Left out:
a terminal still lays out one code point a cell
(`text/glyphs/src/layout.zig:90`,
`renderers/terminal/src/screen.zig:52`), and `zui.Surface` keeps one
scale.
