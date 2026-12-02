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
  over a comptime parameter (`docs/roadmap/decisions.md`).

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

**Status.** Done, closed on 2026-12-02 by the owner's decision, in five
slices, with two leftovers handed on. Slice 1, inside `core/zui_app/`,
is done. `zui_app` reads each window's frame clock after the wait, on a
host that declares `zuiFrameClock`: a window whose clock is not `ready`
is neither polled nor declared, and the turn waits for
`.next_display_frame`. `zuiPresenting` is called on the thread that
submits, just before `zuiSubmit`, with the frame's number and its pixel
size, the record's viewport at its scale, since `zui.Surface` carries no
size yet. Attaching and detaching a surface and stopping wait for the
render thread at most `Options.render_thread_answer_ns`, by default two
seconds (`default_render_thread_answer_ns`): a slow driver's swap or a
GPU's reset takes well under it. A surface change that is not answered
lives in the session, not on the stack, so a late answer corrupts
nothing: an attach fails with `error.RenderThreadUnanswered`, a closing
window keeps its context until a later turn finds the detach done, and
`stop` frees nothing and may be called again. A failed frame detaches
the window's surface after its queued frames, which are released
undrawn, attaches it on the next turn and draws the window again,
notifying `.frame_failed` once; after `max_frame_retries` (3) failures
in a row, or at once for `error.OutOfMemory`, `step()` returns the
error. Four tests in `core/zui_app/tests.zig` cover two windows' clocks
with and without a render thread, a failed frame redrawn, a renderer
that always fails ending after four attempts, and a hung detach whose
detaches and stop return within 20 ms bounds; the render-thread tests
pass under ThreadSanitizer. `zui_app`'s tests rose from 36 to 39. Slice
2, inside `core/zui_app/`, is done. SPEC.md §16.3 and §19.5 already
settled who tells the host of a frame: `zuiApply` carries requests and
no frame, on the UI thread before a render thread is handed the frame,
and the host is told of a frame only by `zuiPresenting`, on the render
thread just before its submit, and of its showing by the platform, as
its clock's `shown`; §19.5 now says so. A test holds frame 0 in the
renderer's submit while the UI thread declares and applies frame 1, and
finds the host told of frame 0 alone, then of each frame just before its
submit, in order, on the render thread. A pulled loop no longer waits in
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
tests rose from 43 to 45. Two leftovers moved: hosts appending `.redraw`
to `19-present:03-hosts-keep-time`, and content streams' part of the
loop to `28-embed:02-shared-textures`.

**Changes.** Built as planned but for two leftovers. The content-stream
part of the Plan, streams made and destroyed on the thread that submits,
layers handed from `zuiStreamSurface` to the renderer, and a stream's
wake drawn at the next display frame, moved to
`28-embed:02-shared-textures`, the first item that shows a stream. Each
host's appending `.redraw` when its platform asks for a redraw moved to
`19-present:03-hosts-keep-time`.
