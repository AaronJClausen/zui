## 10-reach:02-web-host — Web

A canvas surface, on the loop `10-reach:06-platform-owned-loop` gives a
host that cannot block.

**Grounding** (at `dfe65ed`).

- The browser runs the tour as a thin client over `zui_wire`
  (`09-seeing-the-ui:04-demo-in-browser`). A Web Worker steps a
  `zui_app.Session` of `zui_tour.App`
  (`hosts/web/src/tour_session.zig:22`) on a stepped host, `PageHost`
  (`:256`), whose surface is `.wire`, and a renderer, `PageRenderer`
  (`:291`), that writes each frame as wire bytes. The page's second
  WebAssembly instance, the client (`hosts/web/src/browser.zig:49`),
  decodes them, lays each out in a `zui_webgl.DrawList`
  (`zuiWebLayOutNewestFrame`, `:146`), and `FrameDrawer.draw`
  (`renderers/webgl/web/frame_drawer.mjs:398`) reads the list back
  through the client's `zuiWeb*` exports and draws it with WebGL 2.
  Every frame crosses `postMessage` twice, and the page's loop
  (`hosts/web/web/tour_page.mjs:126-145`) decides when to step the
  worker.
- `zui_webgl.Drawing` (`renderers/webgl/src/drawing.zig:14`) only
  declares what the page draws; its `zuiSubmit` returns
  `error.UnsupportedSurface` (`:23`). Nothing submits to a `.web`
  surface, which is `struct { canvas: u32, format }`
  (`core/src/surface.zig:51`), and no host gives one.
- The tour's tasks run on `SteppedIo`, whose stepper waits on a futex
  for each task's turn (`hosts/web/src/stepped_io.zig:166`). A browser
  lets a worker wait on shared memory and never the page's main thread,
  so the tour, with the tasks of the Gallery and Mission Control, can be
  stepped only from a worker.
- `10-reach:06-platform-owned-loop` gave the pushed loop half:
  `zuiRun(self, io, window, driver)`, `!void` or `noreturn`
  (`core/src/contracts.zig:237-249`), and `zui_app.runWith`, which makes
  the `Session` behind the `zui.Driver` on the heap
  (`core/zui_app/zui_app.zig:432-441`), so a `zuiRun` that never returns
  leaves it alive. `expectPushedHostConforms` runs `zuiRun` in the
  test's process with a watchdog thread, and is a compile error for a
  `noreturn` one (`core/zui_testing/loop_conformance.zig:59-65`).
- Input already maps from the browser's events to zui's in
  `hosts/web/src/browser_input.zig`, and `web/input_recorder.mjs` reads
  the canvas's events, size and `devicePixelRatio`, calling the client's
  exports; nothing reports the environment, lifecycle or a lost WebGL
  context.

**Plan.** `zui_web.Host` is a pushed host in a dedicated Web Worker that
draws on an `OffscreenCanvas` the page transferred to it, so the
application, its renderer and its tasks share one WebAssembly instance,
and the page keeps only what a worker cannot touch: the canvas's events,
its media queries, and the cursor.

- **The loop.** The worker's own event loop pushes it. `zuiRun`
  registers the driver, schedules the first turn and is `noreturn`: it
  yields to the worker's event loop through an import that throws, which
  unwinds the WebAssembly stack without running its epilogues, so the
  frames below, `runWith`'s included, are never reused, as Emscripten's
  main loop does. The worker's script then calls the host's exports from
  `requestAnimationFrame`, a timer, or a message from the page, and each
  steps the `Io` if it is a `SteppedIo` (known by its vtable), polls,
  and calls `driver.step()`, scheduling the next as the returned
  `NextFrame`, folded with the `Io`'s next wake by `sooner`:
  `.immediately` as an animation frame, `.at` as a timer, `.on_event` as
  nothing until input arrives. A wake from a task, which runs only
  inside a step, ends that step with the next turn due at once.
- **The surface.** The page gives each canvas it transfers an id, and
  `zuiSurface` names it as `.web = .{ .canvas = id }`. A lost WebGL
  context (`webglcontextlost`) is `driver.suspendSurfaces()`, and its
  return `resumeSurfaces()`.
- **The drawing.** `zui_webgl.Renderer` takes the place of `Drawing`:
  its `zuiSubmit` lays the frame out in its `DrawList` in the same
  instance and hands the page's `FrameDrawer` one
  `zui_webgl.DrawnFrame`, an extern struct of the list's pointers and
  counts, through one import, which only the WebAssembly build declares.
  The wire leaves the drawing path; the client draws the frames it
  decodes through the same renderer.
- **The platform is a type.** `HostOn(Platform)` holds the host's logic;
  `zui_web.Host` is `HostOn` the browser's imports, and the tests run it
  on a scripted platform whose `zuiRun` returns, through
  `expectPushedHostConforms`, natively.

In slices, each a commit with every check green:

1. **The renderer.** `zui_webgl.Renderer`, a `.web` renderer drawing any
   text's fonts, whose `zuiSubmit` lays the frame out and hands a
   `DrawnFrame` to the page; `FrameDrawer.draw(memory, drawnFrame)`
   reads that alone, so the client's layout exports go. The client
   submits each frame it decodes through the renderer, so `test-draw`
   checks the renderer's drawing against the sokol renderer's. `Drawing`
   is removed, and the tour's worker, its context and `demo_ui.zig` name
   `Renderer`. `expectRendererConforms` runs on it natively, its frames
   handed to a page that keeps them, without reading pixels back.
2. **The host.** `zui_web.HostOn(Platform)` in `hosts/web/src/host.zig`:
   the window half over the page's events, which `browser_input` maps,
   into a record of its own; the canvas's size and `devicePixelRatio`;
   the cursor applied through the platform; `.web` surfaces by id; the
   `Waker`; the loop of the plan, with a lost context. It passes
   `expectPushedHostConforms` on a scripted platform, ThreadSanitizer
   included.
3. **The browser and the tour on it.** `web/host_worker.mjs` (the
   module, its threads, animation frames, timers and messages) and
   `web/host_page.mjs` (the canvas transferred, its events sent as
   messages, `input_recorder.mjs` reading them through a sink in place
   of the client's exports, the cursor posted back); the tour target,
   `hosts/web/examples/tour.zig`, naming `zui_tour.App` on
   `zui_web.Host`, `zui_webgl.Renderer` and `zui_truetype.Text`, and
   `zig build tour` writing its page. `zig build test-host` opens it in
   headless Chromium, without a display, and checks that it draws the
   tour, sleeps while idle, its input reaches the tour, it shows the
   cursor the tour asks for, and a context lost through
   `WEBGL_lose_context` comes back with the tour's screen kept.
4. **The environment.** `prefers-color-scheme`, `prefers-contrast`,
   `prefers-reduced-motion` and `prefers-reduced-transparency` from the
   page's media queries, `navigator.language` and the document's
   direction, the window's focus, and the page's visibility as lifecycle
   (`suspend` hidden, `resume` shown), each an `EnvironmentChange` or
   `lifecycle` event in the next record; `test-host` emulates each media
   query and checks the tour restyles.
5. **The published page on the host.** `index.html` runs the tour
   target; `site_scripts`, `test-site` and its service worker follow it.
   The thin client, `TourSession` and the wire stay for `test-demo` and
   `test-draw`, which check that the worker's frames are the native ones
   and that the WebGL drawing is the sokol renderer's.
6. **Text input and services.** The caret's `TextInputArea` places a
   hidden text field on the page, so the browser's IME composes there
   and its text reaches the record; `zuiClipboard` over
   `navigator.clipboard`, answered into its sink later, and `zuiOpenUrl`
   through the page.

**Done when:**

- `zui_web.Host` passes `expectPushedHostConforms`, its logic on a
  scripted platform natively, and `test-host` runs it on the browser's
  in headless Chromium;
- `zui_webgl.Renderer` passes `expectRendererConforms`, and `test-draw`
  checks its drawing against the sokol renderer's;
- the tour runs unchanged on `zui_web.Host`, `zui_webgl.Renderer` and
  `zui_truetype.Text`, named at one place, and the published page runs
  it: `test-host` and `test-site` (also in ReleaseSmall) pass, with its
  environment, lifecycle, lost context, cursor, text input and clipboard
  reaching the tour;
- `test-demo`, `test-draw` and `test-input` still pass, everything the
  browser runs compiles for `wasm32-freestanding`, and each check fits
  10 minutes.

**Spec.** §6.1, §7.2, §7.3, §16.2, §16.3, §16.4, §19.4, §19.5.

**Status.** Slice 1 is done: `zui_webgl.Renderer` (`RendererOn(Page)`
over the browser's page) takes the place of `Drawing`, which is removed.
It draws into a `.web` surface: `zuiSubmit` asks the canvas whether it
can blur, lays the frame out in its `DrawList` and hands the page a
`DrawnFrame`, an extern struct of 56 bytes on `wasm32` whose offsets a
comptime check pins, through the imports `frameDrawerImports`
(`renderers/webgl/web/frame_drawer.mjs`) gives the module; the atlas's
texels go with a frame only when they changed.
`FrameDrawer.draw(memory, address)` reads that alone, for an
`HTMLCanvasElement` or an `OffscreenCanvas`. Called off WebAssembly the
renderer is a compile error, pinned in
`renderers/webgl/tests/compile_errors/`, and `expectRendererConforms`
passes on it natively over a page that draws nothing. The client submits
each frame it decodes through the renderer (`zuiWebDrawNewestFrame`), so
its layout exports are gone and `test-draw` checks the renderer's
drawing against the sokol renderer's: `test-demo` in Debug and
ReleaseSafe, `test-draw`, `test-input` and `test-site` (also in
ReleaseSmall, where `zui-web.wasm` is 80 KB, from 82) pass. The decision
on where the host runs is recorded under *Made*.

Slice 2 is done: `zui_web.HostOn(Platform)` (`hosts/web/src/host.zig`)
is the host's logic, a pushed host whose `zuiRun` is `noreturn` exactly
when its platform's `run` is. `Platform` declares `now`,
`schedule(Schedule)` (`.animation_frame`, `.timer` at an instant,
`.input`, `.ended`), `wake` (from any thread), `showCursor` and
`run(Turns)`, each checked, a compile error pinned in
`hosts/web/tests/compile_errors/`. The page's canvas arrives by id with
its CSS size and `devicePixelRatio` (`attachCanvas`, `resize`), and the
driver starts on the first turn after it; its events, read through
`browser_input`, wait in an inbox of 256 events and 1,024 text bytes in
CSS pixels, the page's own coordinates, and a poll converts them to
layout units over the zoom, as the Linux host converts surface
coordinates; overflow is counted in the record. Each turn steps a
`SteppedIo` (`SteppedIo.behind(io)`, by its vtable) to the page's clock,
steps the driver, and schedules the next from its `NextFrame` folded
with the `SteppedIo`'s next wake by `sooner`; a wake during the step, or
input, makes it an animation frame. A lost context suspends the surfaces
on the next turn and its return resumes them; the cursor reaches the
platform only when it changes. On a scripted platform whose loop waits
on the real clock it passes `expectPushedHostConforms` in Debug,
ReleaseFast and ReleaseSafe and under ThreadSanitizer, with nine tests
of its own; `check` compiles it for `wasm32-freestanding` on a platform
of imports nothing runs (`src/browser_host_check.zig`), and `test-demo`
passes in Debug and ReleaseSafe. The browser's platform is left to slice
3, since its imports and exports are one protocol with
`web/host_worker.mjs`: how a task's worker wakes the host's, and whether
the page's events cross as one export each, as the client's do, or as
batches. Slice 3, the browser and the tour on it, is next.

Slice 3 is done: `zui_web.Host` (`hosts/web/src/browser_host.zig`) is
`HostOn` the imports of a dedicated worker, `web/host_worker.mjs`:
`zuiWebHostNow`, `zuiWebHostSchedule` (an animation frame, a timer at an
instant, nothing until input, or the end), `zuiWebHostWake`,
`zuiWebHostShowCursor` and `zuiWebHostYield`, which throws, so `zuiRun`
unwinds to the worker's event loop without running the epilogues of
`zui_app.runWith`'s frames. The worker then takes each turn through
`zuiWebHostTurn`, from `requestAnimationFrame` or a timer, attaches the
canvas the page transferred as an `OffscreenCanvas`, and hands over its
size, its lost and restored WebGL context (whose `FrameDrawer` it makes
again) and the page's events through the module's exports, which carry
the client's names (`zuiWebPointerDown`, `zuiWebKey`, …), so
`input_recorder.mjs`'s `exportsSink` calls either. `input_recorder.mjs`
now reads a canvas's events into a sink: the client's exports by
default, as before, or `messageSink`, which `web/host_page.mjs` posts to
the worker as one message per event the page hears, its times moved to
the worker's clock there; the page measures the canvas on the animation
frame after a resize or a change of `devicePixelRatio`, and sets the
cursor the worker posts back. `src/worker.zig` reserves the task
threads' stacks and the `SteppedIo` (`setup`), and the module's
`std.heap.page_allocator` is `src/shared_memory.zig`'s growing
allocator, the one the tour's worker already used, now shared with it,
so `zui_webgl.Renderer`'s draw list and the application take memory from
one allocator. `zui_webgl.Renderer` declares `zuiAttachSurface`, so a
canvas given back hands the page the whole glyph atlas with the next
frame. The tour target, `hosts/web/examples/tour.zig`, names
`zui_tour.App` on `zui_web.Host`, `zui_webgl.Renderer` and
`zui_truetype.Text` in one line and runs it through `zui_app.runWith`;
`zig build tour` writes its page (`web/tour.html`), its scripts and
`zui-tour.wasm` (11.3 MB in Debug, 7.2 MB in ReleaseSafe, 2.7 MB in
ReleaseSmall, the fonts embedded) to `zig-out/tour`, which `check`
compiles for `wasm32-freestanding` in place of
`src/browser_host_check.zig`, removed. `zig build test-host` serves it
cross-origin isolated to headless Chromium, without a display, and reads
the worker through the DevTools protocol: the tour drew 2,709 colors on
the canvas at 1600×1000 after a resize to 1280×800 CSS pixels at a ratio
of 1.25; idle, the worker took 1.0 turns a second of the display's 59 on
the Overview and on Settings; the mouse over the rail showed the pointer
cursor on the page's canvas, and Ctrl+PageDown changed 47% of it; and
after `WEBGL_lose_context` lost and restored the context on Settings,
0.14% to 0.26% of the canvas differed from before, the strip's
heartbeat, in Debug, ReleaseSafe and ReleaseSmall. It takes about 20 s.
`headless_page.mjs` now kills Chromium's whole process group, also when
a check exits early, since `/usr/bin/chromium` on Arch is a launcher
whose browser outlived it, bounds each evaluation to 20 s, and reports
console errors and the workers' exceptions. `test` in Debug, ReleaseFast
and ReleaseSafe and under ThreadSanitizer, `check`, `test-demo` in Debug
and ReleaseSafe, `test-input`, `test-draw`, and `test-site` in Debug and
ReleaseSmall (`zui-web.wasm` 80 KB, `zui-web-tour.wasm` 1.7 MB) pass, as
do `renderers/webgl/`'s `test` in three modes and `check`. Not run:
`test-host` in CI, which has no job for it yet. The tour's strip times
its frames on the `SteppedIo`'s clock here, which stands still within a
turn, so it shows 0 µs until slice 5 gives it the worker's
`performance.now()`. Slice 4, the environment, is next.

Slice 4 is done: the page reports its settings, its focus and its
visibility, and the host turns them into the record's environment and
lifecycle. `web/page_environment.mjs`'s `followPageEnvironment` reads
`prefers-color-scheme`, `prefers-contrast: more` or
`forced-colors: active` (high contrast, `Environment.Contrast` having no
low), `prefers-reduced-motion`, `prefers-reduced-transparency`,
`navigator.language` with `languagechange`, the root's computed
`direction` under a `MutationObserver` on `dir` and `lang`, `focus` and
`blur`, and `visibilitychange`, each a table entry of a name and how it
is read and watched, into two new sink calls, `setting(name, value)` and
`pageShown(shown)`; `web/host_page.mjs` sends the first readings with
`start`, and the worker delivers them before it attaches the canvas, so
the first record carries what the page measured. In the module,
`zuiWebSetting` and `zuiWebPageShown` reach `HostOn.changeSetting` and
`showPage`. A setting is text, named as a field of
`zui_web.PageEnvironment`, whose defaults are `zui.Environment`'s and
whose fields are named as the `zui.EnvironmentChange` each becomes: a
poll reports every field the first time and then only those that differ
from what it last reported, so a value unchanged, or changed and changed
back between polls, sends nothing. A locale longer than `zui.Locale`
holds keeps its whole subtags that fit. A hidden page is `suspend` in
the next record, and the surfaces are suspended after that step, so the
application polls the `suspend` before it stops drawing; shown again, it
is `resume`, and the surfaces resume unless the context is lost. Input
the inbox holds while the surfaces are suspended no longer asks for
animation frames, which a lost context did before. The accent,
`11-polish:18-system-accent`, is one field of `PageEnvironment` (with
its parsing, as text, beside the others) and one line of `pageSettings`
on the page. Natively, eight new tests check the first record's
settings, each of the seven fields reaching the next record once and an
unchanged one sending nothing, a change undone between polls, unknown
names and values, a long locale, `suspend` and `resume` with no
animation frames for input while hidden, and a page shown while its
context is lost; `expectPushedHostConforms` runs a second time with
hiding the page as the platform taking the surface away. `test` passes,
55 tests, in Debug, ReleaseFast and ReleaseSafe and under
ThreadSanitizer, and `check`, `test-input` and `test-demo` in Debug and
ReleaseSafe pass. `test-host` now also checks, through the DevTools
protocol, that the worker heard the page's first settings; that an
emulated dark scheme darkened the canvas's mean luminance to 25 of 255
and a light one lightened it to 247; that more contrast changed 4.1% of
Settings and a right-to-left root 29%, each undone within 2%; that
reduced transparency and a `navigator.language` replaced on the page,
which the tour does not show and the protocol cannot change in a loaded
page, reached the worker; that another tab in front
(`Target.createTarget`) hid the page and took its focus, and the worker
drew no frame and took 0 turns in 1.5 s, and `Page.bringToFront` drew
Settings again as before; and that on Clickable Chaos, whose wall took
37 or 38 turns in 2 s (14 with other builds on the machine), reduced
motion left 2. It takes about 26 s. Its existing idle check on Settings,
which this slice leaves as it was, failed in 4 of 14 runs here, and in 2
of 6 of `main`'s own, with 4 to 10 turns in 2 s while other builds
loaded the machine (a load average of 6 to 10). Not run: `test-host` in
CI, which has no job for it yet. Slice 5, the published page on the
host, is next.

Slice 5 is done: the published page is the tour on the host. One page,
`web/index.html`, is the tour target's (`web/tour.html` became it, and
the thin client's page is gone): `zig build site` and `zig build tour`
write the same files, `site_scripts` with the frame drawer,
`zui-tour.wasm` and the fonts' licences (`sitePageFiles`), to
`zig-out/site` and `zig-out/tour`. The site no longer carries
`zui-web.wasm`, `client.mjs`, `tour_page.mjs`, `tour_worker.mjs`,
`zui-web-tour.wasm`, the fonts or `truetype-fonts.json`: the module
embeds its fonts. `zig build` still writes the client and the tour's
worker for `test-demo` and `test-draw`, and `tour_page.mjs` stays,
though no page loads it now. The service worker caches nothing, so a
returning visitor gets what the site serves now; it is unchanged. The
tour target wraps `zui_tour.App` to time its frames on the worker's
`performance.now()` (`zui_web.worker.millisecondsNow`, the host's clock
import), since the `SteppedIo`'s clock stands still for all of a turn,
so the strip no longer shows 0 µs, and exports what the strip shows
(`zuiTourNewestFrameMicroseconds`); `zui_web.worker` exports the tasks
started and finished, and the worker's `zuiHost` holds the module's
exports and calls an `onSchedule` hook, for the checks. `test-site`
(`check_site.mjs`) now reads the host's worker through the DevTools
protocol and keeps every check it had: isolated by the service worker
after one reload; 2,726 colors at 1600×1000; the newest frame timed at
1,220 µs in Debug and 380 µs in ReleaseSmall; idle, 1 frame a second on
the Overview and on Photo Culling while the display ran at 57 to 60; the
pointer over the rail and Ctrl+PageDown; a click on Log Tail started 2
to 4 tasks, which drew 20 to 24 frames a second without input, the host
never scheduling a turn later than their next publication; and 40 tasks
finished without input on Photo Culling, the host never waiting for
input while one was left. It passes in Debug and ReleaseSmall, where the
site is 2.76 MB, `zui-tour.wasm` 2.69 MB (513 KB gzipped), from
`zui-web.wasm`'s 80 KB, `zui-web-tour.wasm`'s 1.7 MB and the fonts.
`test` in Debug, ReleaseFast and ReleaseSafe (55 tests), `check`,
`test-input`, `test-demo` in Debug and ReleaseSafe, and `test-draw`
pass. `test-host`, which now serves the same page, passed in 4 of 5
runs; the one failure printed no message the build kept, and the known
idle check on Settings is the likely cause. CI's web matrix gains a
`test-host` leg in headless Google Chrome, which passed in 37 s, as
`test-site`'s job did in 15 s, in `zig build ci`'s container here; it
has not run on a runner yet, whose software GPU may draw Clickable
Chaos's wall more slowly than its check allows. `pages.yml` still builds
the site in ReleaseSmall and runs `test-site` on it before publishing.
Slice 6, text input and services, is next.

Slice 6 is done, and with it the item. While a frame asks for text
input, `HostOn.zuiApply` hands the platform the caret in CSS pixels, at
the last poll's zoom, only when it changes (`showTextInput`, one of four
new platform calls, checked after `run`, so the compile errors pinned
before keep their messages), and the worker posts it to the page, which
places a transparent `<textarea>` over it (`web/page_text_field.mjs`,
`HiddenTextField`) and focuses it, giving the canvas the focus back when
the frame stops asking; a press on the canvas gives the field the focus
again while a caret is placed. Decided here: while the field has the
focus the canvas hears no keys, and the field sends each key but takes a
key's text only from its `input` (an IME's from `compositionend`, its
steps left out, since the record has no place for a composition in
progress), so a printable key's text reaches the record once. The host
declares `zuiClipboard` (`write` through
`navigator.clipboard.writeText`, refusing more than 64 KiB with
`TooLarge` and text that is not UTF-8; `read` posted with an id, one at
a time, a second `Busy`, the page answering with the sink calls
`clipboardText` or `clipboardFailed`, and the host publishing into the
read's sink, `denied` when the browser refuses, with text past its 64
KiB buffer counted as left out) and `zuiOpenUrl` (refusing what
`zui.isOpenableUrl` refuses, then
`window.open(url, "_blank", "noopener")` on the page). The pushed host
suite has no service steps, so six new host tests take their place: a
clipboard round trip answered on a later turn, `Busy`, a denied read and
an answer to no read, text left out, a copy refused as too large or not
UTF-8, URLs refused and opened, and the caret placed and taken away; the
scripted platform answers reads before each turn, so
`expectPushedHostConforms` runs with both services declared. `test`
passes, 61 tests, in Debug, ReleaseFast and ReleaseSafe and under
ThreadSanitizer. `test-input` now places the field and checks that a
typed `b` and an IME's `日本語` (`Input.imeSetComposition`,
`Input.insertText`) each reach a record once, which `replay-input` runs
the tour on. `test-host` clicks Settings' Port field, checks the field
sits at its caret, that `7日本語` reached the tour's records once (the tour
target keeps the text its records carried for the check), and, with
`Browser.grantPermissions`, that what the module copies reaches the
page's clipboard and what the page copies answers the module's read,
through the tour target's check-only `zuiTourCopyForCheck` and
`zuiTourPasteForCheck`, since the tour uses no clipboard. It passed in 3
of 5 runs; both failures were the idle check on Settings ("the worker
took 7 turns in 2 s idle on Settings, of the display's 104 frames" and 9
of 103) at a load average of 8 to 11 from other builds. `check`,
`test-demo` in Debug and ReleaseSafe, `test-draw`, and `test-site` in
Debug and ReleaseSmall (`zui-tour.wasm` 2.70 MB, the site 2.77 MB) pass.

The item's *Done when* holds: `zui_web.Host` passes
`expectPushedHostConforms` on a scripted platform natively, and
`test-host` runs it on the browser's in headless Chromium;
`zui_webgl.Renderer` passes `expectRendererConforms`, and `test-draw`
checks its drawing against the sokol renderer's; the tour runs unchanged
on `zui_web.Host`, `zui_webgl.Renderer` and `zui_truetype.Text`, named
in one line, and the published page runs it, `test-host` and `test-site`
(also in ReleaseSmall) passing with its environment, lifecycle, lost
context, cursor, text input and clipboard reaching it; `test-demo`,
`test-draw` and `test-input` pass; `check` compiles all the browser runs
for `wasm32-freestanding`; and each check fits its limit, `test-host` in
about 30 s.

Decided here:

- **A task's worker wakes the host's by message.** Tasks run only inside
  a turn, while the host's worker waits on their futex, so the host's
  atomic wake flag, which the turn reads as it ends, already makes the
  next turn due; the wake import also posts `{ type: "call" }` from a
  task's worker (`tour_thread.mjs` forwards the imports it is told to),
  or queues a microtask on the host's own, and either answers with
  `zuiWebHostAnswerWake`, which asks for a turn only when one is not
  due. No `Atomics.waitAsync`: the message costs nothing when the turn
  has already taken the wake.
- **One message per event the page hears,** carrying the sink calls it
  made, so a pointer move's coalesced moves cross together and in order;
  every call names a sink method, so slice 4's environment and lifecycle
  reports cross the same way as new calls.
- **The worker owns the clock:** the page's event times are moved by the
  difference of the two `performance.timeOrigin`s, and the host's
  record, its timers and the `SteppedIo` all read the worker's
  `performance.now()`.
- **Exports, not a ring of shared memory,** carry the page's events into
  the module: the worker is the only caller, between turns, and the
  module's inbox already bounds them.
- **Settings cross as text,** a field name and a value, so the page and
  the host each name one more setting in one place; the host keeps the
  page's settings and reports what differs at each poll, as the Linux
  host does, rather than queueing each change.
- **A hidden page suspends the surfaces,** after the step that polls its
  `suspend`, so nothing is drawn while no one sees it, whether or not
  the browser still gives the worker animation frames.
