# The web host

`zui_web` is zui in the browser: the web host, `Host`, which runs an
application in a dedicated worker drawing on the canvas its page
transferred (`10-reach:02-web-host`), and the
[tour](../../apps/tour/README.md) on it, the page GitHub Pages publishes
by the Pages workflow; and a thin client that draws an application
streamed over `zui_wire` (`09-seeing-the-ui:04-demo-in-browser`), with
the tour in a Web Worker writing its frames to it, which the checks use
to compare the browser's frames and drawing with the native ones. It
exports no module yet: its steps run from `hosts/web/` (see
*Development*). Everything under its `src/` that the browser runs
compiles for `wasm32-freestanding`.

## Development

Run from `hosts/web/`. `test-demo` needs Node on the `PATH`, with
`worker_threads`; `test-draw`, `test-gpu`, `test-input`, `test-site` and
`test-host` also need Chromium or Google Chrome (`chromium` on the
`PATH`, or `-Dbrowser=<path>`), run headless, and none of them needs a
display:

| Command | What it does |
|---|---|
| `zig build test` | run the client's, the stepped `Io`'s, the tour session's and the web host's unit tests, the web host's conformance on a scripted page, and its compile errors |
| `zig build` | write the client, `zig-out/web/zui-web.wasm`, and the tour for a worker, `zig-out/web/zui-web-tour.wasm` |
| `zig build check` | compile without running: the client, the tour and the appearance review on the web host and the tour's and the test card's workers for `wasm32-freestanding`, and the native tools that run or draw them |
| `zig build test-demo` | stream the tour to the client under Node, and check every frame decodes to what was drawn; run the tour, then the [test card](../../apps/test_card/README.md)'s scenes, in a worker under Node, and check every frame is the one drawn natively |
| `zig build test-draw` | draw a frame of each of the tour's screens in headless Chromium through the client's renderer on WebGL 2, with text and without, a frame of images the check's module declares and makes the image of, and the test card's seven scenes, and check each against the CPU reference's drawing of it, backdrop blurs blurred, failing on any pixel beyond its kind's tolerance, the test card's named by the region that holds it, and on a full scene or glyph atlas; it reports each kind's largest difference, and the bytes uploaded and draw calls a frame |
| `zig build test-gpu` | run [`zui_gpu_webgl`](../../gpu/webgl/README.md)'s browser suite in headless Chromium, a test at a time, printing each test's outcome and what it printed: the WebGL 2 backend through the GPU contract's conformance suite, every pipeline of the drawing stage made from its GLSL ES, the present pass's pixels, a broken stage refused, and a canvas the page registers drawn, read back, resized and lost, and one not registered refused; then [`zui_webgl`](../../renderers/webgl/README.md)'s conformance the same way: zui's renderer suite on a canvas, compared with the CPU reference at scales of 1, 1.25, 1.5 and 2 |
| `zig build test-input` | give the page input in headless Chromium, also through the hidden text field an IME composes in, run the tour on the records the client wrote of it, and check the tour took them and the page shows the cursor it asks for |
| `zig build site` | write the published page, the tour on the web host, to `zig-out/site`: its page, the scripts of its page and worker, the WebGL 2 backend's executor, `zui-tour.wasm` and its fonts' licences; serve that directory over HTTP (or HTTPS, off `localhost`) to run the tour in a browser |
| `zig build test-site` | serve the site without isolation headers, open it in headless Chromium, and check its service worker isolates it, the tour draws and times its frames, sleeps while idle, and its input wakes it and reaches the tour, whose tasks run without input |
| `zig build tour` | write the same page to `zig-out/tour`; serve that directory cross-origin isolated (`Cross-Origin-Opener-Policy: same-origin`, `Cross-Origin-Embedder-Policy: require-corp`), or over HTTPS, where its service worker isolates it, to run the tour |
| `zig build test-host` | serve the tour on the web host cross-origin isolated, open it in headless Chromium without a display, and check its worker draws the tour, sleeps while idle, takes the page's input, shows the cursor the tour asks for on the page's canvas, draws the same screen again after its WebGL context is lost and restored, hears the page's settings, the tour restyled as the emulated media queries and the document's direction change, draws nothing while another tab hides the page, takes typed and composed text once through the hidden text field at the Port field's caret, and copies to and reads from the page's clipboard; then serve the appearance review the same way and check its worker draws it |
| `zig build review` | write the [appearance review](../../apps/review/README.md) on the web host to `zig-out/review`: the published page's scripts with `web/review.html` as its page, the WebGL 2 backend's executor, `zui-review.wasm` and its fonts' licences; serve it cross-origin isolated, as the tour, to judge every `zui_widgets`, `zui_widgets_data` and `zui_widgets_views` permutation in a browser, whose verdicts last while the page is open |

Each check covers what it exercises: `test-demo`, also with
`-Doptimize=ReleaseSafe`, the client, `src/demo_ui.zig`, the tour's and
the test card's workers (`src/tour_*.zig`, `src/test_card_*.zig`,
`src/page_session.zig`, `src/session_worker.zig`, `src/stepped_io.zig`,
`web/session_worker.mjs`, `web/task_thread.mjs`), core, `text/`,
`apps/tour/` and `apps/test_card/`; `test-draw` how the client's
renderer draws frames (`renderers/webgl/`, `renderers/gpu/`, `gpu/`,
`gpu/webgl/`), `text/`, `apps/tour/` and `apps/test_card/`; `test-gpu`
the WebGL 2 backend and its executor (`gpu/webgl/`) and the page's
renderer on it (`renderers/webgl/`); `test-input` how the client writes
records and the page reads input and applies host requests; `test-site`,
and `zig build site -Doptimize=ReleaseSmall` with `test-site` in
ReleaseSmall, the published page, its service worker, `web/page_*.mjs`,
anything else it loads and `site_scripts`, which the Pages workflow runs
before publishing; and `test-host` the web host (`src/host.zig`,
`src/browser_host.zig`, `src/worker.zig`, `src/shared_memory.zig`), its
worker and page (`web/host_*.mjs`, `web/page_*.mjs`, `web/index.html`,
`web/input_recorder.mjs`, `web/task_thread.mjs`,
`web/shared_module.mjs`), `examples/`, `renderers/webgl/`, core and
`apps/tour/`. Run each under `timeout`; a run must leave no Chromium
behind (`pgrep -af -- --headless` finds none). When `test-draw` fails,
it prints each failing frame's numbers and writes each frame that
differs, drawn and its reference, as PPM images to a new temporary
directory, or to the one `ZUI_WEB_DRAW_FAILURES` names; CI uploads them
as the `draw-failures` artifact.

## How it works

**The client.** `zig build` writes `zig-out/web/zui-web.wasm`, which
takes a `zui_wire` stream in pieces of any size, as a socket delivers
it, decodes each frame once all of it has arrived, and draws it through
`zui_webgl.Renderer`, the GPU renderer on WebGL 2, which builds it into
a `zui_draw` scene in the client's memory and draws it through
`zui_gpu`'s GLSL ES pipelines into the canvas the page registered:
`web/client.mjs` instantiates the client with `zui_gpu_webgl`'s
executor, `webgl2Imports` from `webgl2_backend.mjs`, registers the
canvas by an id of its own and hands the id to `zuiWebAttachCanvas`,
which starts the renderer on it. A check that draws nothing gives the
client no canvas, and imports that throw
(`web/imports_drawing_nothing.mjs`). Its text is the TrueType fonts the
page hands over, in the order the tour added them, laid out through a
`zui_truetype.Text` with no default font, so the client embeds none;
once the page hands fonts over, a stream whose header carries another
fingerprint, measured with other fonts or the same fonts in another
order, is refused with `FontsDiffer` rather than drawn.
`zig build test-demo` declares every screen of the tour, as the browser
draws it, headlessly, streams its frames to that client, handed the
tour's fonts, under Node in pieces of 1 to 16,384 bytes, checks that
each of the 336 frames, 24 of each of the 14 screens, decodes to what
the tour drew, and that a client handed the fonts in the other order
refuses the stream. `zig build test-draw` draws a frame of each of the
tour's screens with the CPU reference, `zui_draw.reference`, natively
(`tools/draw_reference.zig`), and with the client in headless Chromium,
twice, on two canvases: with text, and without; and a frame of images
(`src/image_frame.zig`), which a check's build of the client
(`src/browser_draw_check.zig`) declares and makes the image of, on a
third. That build also declares the test card's seven scenes through the
card's headless harness, each held until it settles, and draws them on a
fourth canvas at 640 × 384, in the card's own fonts; the native tool
declares the same scenes and writes each region's id and rectangle from
the card's layout beside its reference, so a failing pixel is reported
with the smallest region that holds it, such as `test_card.controls`.
The reference blurs what lies beneath a backdrop blur as the page's
renderer does, along rows into half floats and then along columns, and
draws a material as its fallback; the tour's frames name no image the
client made, so their `image` commands are left out of both. The
reference also says, for each pixel, the renderer suite's tolerance for
the kinds of primitive that drew it (`zui_testing.reference_tolerances`)
and the kind drawn last, a blurred backdrop's as its tint's rectangle,
and each pixel the reference drew is compared with the page's. It reads
each canvas back in the task that drew it. Its pixels are the same on
every machine, so nothing depends on the machine's rasterizer. Any pixel
beyond its kind's tolerance fails the frame, as does a frame whose scene
or glyph atlas was full. Each kind is reported, per frame and over every
frame, as its largest difference and how many pixels lie beyond its
tolerance: through `zui_gpu`'s shaders on SwiftShader, the largest is 1
level, at a glyph, at an image and at a rectangle's interior on the test
card, and 0 at every other kind, the Harbour map's blur among them. It
also reports the bytes the renderer wrote to the GPU and the draws it
made a frame: with text, 91.8 draws on average and 187 at most, and
about 2.2 MB a frame, most of it the glyph atlas, written whole whenever
the frame added a glyph; without text, 40.5 draws and about 177 kB; the
test card, 105.5 draws on average and 112 at most.

**Input** goes back the other way. `web/input_recorder.mjs` turns a
canvas's pointer, wheel, key and text events, its size and
`devicePixelRatio` into calls the client makes records of, as
`zui_wire.Client` does: a record is written only when it holds events or
the canvas's size or scale changed, the stream's header before the
first, and the application's host counts the time between them. A
pointer carries every button held, the modifiers, a pen's tilt and
twist, a touch's contact, and whether a pen erases. The wheel's
`deltaMode` is its unit, `units`, `lines` or `pages`, which the core
scales; Control with it, as Chromium sends a touchpad's pinch, zooms. A
key is the one its `key` names, or for a digit, a mark or the keypad,
the one its `code` places, so Ctrl+2 is Ctrl+2 on any layout, and
`physical` is its `code`. The keypad's Enter is `.numpad_enter`, which
the core and the widgets act on as Enter. AltGr and the locks are
modifiers; where a layout reports AltGr with Control and Alt, it is
AltGr alone. A key that types a character also sends it as text. Data
dragged over the canvas is `drag_over`, and dropped on it
`data_dropped`: its links (`text/uri-list`), or else its text, up to 4
KiB. A file dragged in is refused, since a browser gives it no path, and
does not replace the page. The page hidden and shown is `background` and
`foreground`. The cursor each frame asks for is set on the canvas, and
its text-input session given to the hidden text field, described below.
`zig build test-input` gives the page a mouse, keys, the wheel, a touch,
a composition, edits no key made, a dragged link and text, another tab
in front and a resize through headless Chromium, runs the tour on the
records the client wrote, checks that each holds what the page was given
and that the tour moved between screens on the click and the shortcuts,
and sends the tour's frames back to the page, which must show the
pointer cursor over the rail.

**The tour in a worker.** `zig build` also writes
`zig-out/web/zui-web-tour.wasm`, the tour built for
`wasm32-freestanding` with shared memory, declared for
`zui_webgl.Renderer` (about 49 MiB of memory once `zuiSessionInit`
reserves it). It is the tour's `zui_tour.App` stepped as a
`zui_app.Session` by `PageSession` (`src/page_session.zig`), as any
application whose loop is another's: its host hands the session the
page's records and declares no loop of its own, and its renderer writes
each frame as wire bytes. `web/session_worker.mjs` takes the page's
clock and records each frame, steps the session, which declares a frame
only when one is due, and posts back the frame's wire bytes, or none,
and when to step it next. The tour's status bar and performance panel
time each frame's beginFrame, declaration and layout on the worker's
`performance.now()`, and show the page's time to draw the frame before
as its submit time. The tour's loaders, Inspections' loads and Log
Tail's producers, run on an `Io` of the worker's own, `SteppedIo`: its
clocks read the page's instant, and its tasks take turns on 16 threads,
each a worker of its own on the same memory (`web/task_thread.mjs`), one
at a time and only while the frame waits for them, so the tour draws the
same frames for the same clock and input wherever it runs. A worker can
share its memory only on a page that is cross-origin isolated, served
with `Cross-Origin-Opener-Policy: same-origin` and
`Cross-Origin-Embedder-Policy: require-corp`. `zig build test-demo` also
runs the tour in that worker under Node, on the records the client wrote
of the mouse crossing 13 of the 14 screens, all but the voyage plan,
each chosen in the command palette, and checks that each of the 312
frames, 24 a screen, is, byte for byte, the frame the tour draws
natively on the same ticks (`tools/tour_frames.zig`), that its tasks ran
alike, and that the client decodes every frame. Real timings differ from
run to run, so there both time frames on a steady stopwatch, 1 µs a
reading. The test card runs the same way in a module of its own
(`src/test_card_worker.zig`), on the same exports
(`src/session_worker.zig`) and script: it draws its seven scenes in
turn, twice, making their input itself, and each of the 14 frames must
be the one `tools/test_card_frames.zig` lays out natively, a frame that
differs named by its scene.

**The web host** is `HostOn(Platform)` (`src/host.zig`), a pushed host
whose loop is the page's event loop, with its logic apart from the
browser: `Platform` gives it the page's clock (`now`), takes the next
turn as the host schedules it (`schedule`: an animation frame, a timer
at an instant, nothing until input, or the run's end), wakes it from any
thread (`wake`), shows the canvas's cursor (`showCursor`), and runs the
event loop (`run(Turns)`, which returns, or is `noreturn` where the loop
is the browser's); a platform missing one, or of another type, is a
compile error naming it. From the page the platform hands the host the
canvas, by the id the page gave it, with its size in CSS pixels and
`devicePixelRatio` (`attachCanvas`, `resize`), its pointers, wheel,
keys, text, drags and drops, read as `browser_input` maps the browser's
events, and a lost or restored WebGL context (`loseContext`,
`restoreContext`). Each turn steps the `Io` to the page's clock when it
is a `SteppedIo`, polls and steps the application, and schedules the
next as the step's `NextFrame` asks, folded with the `SteppedIo`'s next
wake: an animation frame at once, a timer at an instant, or nothing
until input; a wake from a task during the step, or input, makes it due
at the next animation frame, or at a timer due before it. The driver
starts on the first turn after the canvas arrives, its surface is `.web`
with that id, a lost context suspends the surfaces on the next turn and
its return resumes them, and the cursor goes to the platform only when
it changes. The page's settings arrive as text,
`changeSetting(name, value)`, each named as the field of
`PageEnvironment` (theme, contrast, reduced motion and transparency,
text scale, a finite decimal above 0, locale, direction, power, window
focus and accent, a color as `#rrggbb` or `"none"`) and the
`zui.EnvironmentChange` it becomes; until the page says otherwise each
is `zui.Environment`'s default, the first record reports them all, and a
record after reports only those that changed. A locale longer than
`zui.Locale` holds keeps the whole subtags that fit. `showPage(false)`,
the page hidden, is `background` in the next record, after which the
surfaces are suspended and nothing is drawn; `showPage(true)` is
`foreground`, and the surfaces resume unless the context is lost. Input
waits in an inbox of 256 events, 1,024 bytes of text and 4 KiB of
dropped items, in CSS pixels until a poll converts them to layout units
over the application's zoom; what does not fit is dropped and counted in
the record. `zig build test` runs `zui_testing.expectPushedHostConforms`
on it over a scripted platform whose loop waits on the real clock, and
`check` compiles it for the browser as the tour target's host.

The host keeps a frame clock from the page's animation frames
(`src/animation_frame_clock.zig`, `AnimationFrameClock`), declaring
`zuiFrameClock` and `zuiPresenting`. The platform tells it of each
animation frame's timestamp, which the browser gives at the start of
each of the display's frames (`animationFrame`; the worker does so
before the turn an animation frame takes). The refresh is measured from
them, in milliseconds and smoothed: an interval of a whole number of
refreshes, as frames the page missed make, averages in as one, until 30
frames in a row, each asked for in the first half of a refresh, came the
same two or more refreshes after the last, as a display of half the rate
makes, whose interval then replaces the estimate; one shorter than 2 ms
or longer than 50 ms (a hidden or throttled page) measures nothing, and
any other, as a move to another display makes, replaces the estimate;
until two frames have been seen, `refresh_ns` is 0 and `predicted` is
null. A record's `predicted`, and the clock's, is the first animation
frame after now. `zuiPresenting` notes the frame, which the first
animation frame to begin after it shows: that frame's timestamp is
`shown.at`, the best the browser tells, since a page cannot ask when its
pixels reached the screen. Until then the clock is not `ready`, so
`zui_app` neither polls nor declares a frame, and what the turn after
would take, `.next_display_frame` or `.immediately`, is an animation
frame, one frame for each of the display's; an answer 100 ms overdue, as
a covered page's is, readies the clock for input alone. A turn that
schedules no animation frame (a timer, or input) asks the platform's
`watchAnimationFrame` for one that takes no turn, so an idle page still
hears its last frame shown and takes no turn for it. A hidden page
forgets its unanswered frame and watches for none. One `.redraw` is
appended to the next record when the canvas changes size or
`devicePixelRatio`, the page becomes visible again, or a lost context is
restored. `zui_testing.expectPushedHostConforms` passes with
`.pacing = true` on the host over the scripted platform, on displays of
60 and 144 Hz.

**The browser's host** is `Host` (`src/browser_host.zig`), `HostOn` the
imports of the dedicated worker it runs in, `web/host_worker.mjs`. The
page, through `web/host_page.mjs`'s
`runOnHost(canvas, moduleUrl, stopped)`, starts that worker and
transfers the canvas to it as an `OffscreenCanvas`; `input_recorder.mjs`
reads the canvas's events into `messageSink`, which posts the calls each
event made as one message, and the page measures the canvas's CSS size
and `devicePixelRatio` on the animation frame after a resize or a change
of scale, and sets the cursor the worker posts back.
`web/page_environment.mjs`'s `followPageEnvironment` reads the page's
settings into the same sink, once at the start and again on each change:
`prefers-color-scheme`, `prefers-contrast: more` or
`forced-colors: active` as high contrast, `prefers-reduced-motion`,
`prefers-reduced-transparency`, `navigator.language` and
`languagechange`, with that language's hour cycle and first weekday from
`Intl.Locale` ("none" where the browser does not tell them), the
document's computed `direction`, watched for changes of the root's `dir`
and `lang`, `focus` and `blur`, the `AccentColor` system color, read
from a hidden element's computed `color` ("none" where `CSS.supports`
does not know it), the text scale, the root element's computed font size
over the browser's default (a hidden element's at `font-size: medium`),
followed by a `ResizeObserver` on two hidden elements `1rem` and `1em`
wide at that size and by changes of the root's `style` and `class`,
power from `navigator.getBattery()` where the browser has it, "battery"
while it is not charging and otherwise "plugged", followed on
`chargingchange` and reported as "plugged" until the battery answers,
and `visibilitychange`. No event tells of a new accent alone, so the
page reads it again when the color scheme or forced colors change. A
browser gives no power saver or HDR headroom, no system material, custom
title bar or maximized window, and no UI font, double click, drag
threshold, long press, caret blink, wheel lines, key repeat or scroll
bar setting, so they stay at their defaults. The worker delivers the
first settings before it attaches the canvas, so the first record
carries them. The worker instantiates the module on shared memory and
calls its `zuiWebRun`, which runs the application through
`zui_app.runWith`; the host's `zuiRun` keeps its turns and calls
`zuiWebHostYield`, which throws, unwinding to the worker's event loop
without running the epilogues of the frames below, as Emscripten's main
loop does. The worker then starts the task threads, each a worker on the
same memory (`web/task_thread.mjs`), attaches the canvas, which it
registered with `zui_gpu_webgl`'s executor before the module started,
and from then on takes each turn, `zuiWebHostTurn`, from
`requestAnimationFrame` or a timer as the host schedules it
(`zuiWebHostSchedule`), a timer's turn waiting until the GPU has drawn
the last frame (`canvasIsBehind`), so that frames slower than their
timer, as a software GPU draws them, do not queue up until the browser's
animation frames stop, and hands the page's events to the module's
`zuiWeb*` exports, which take them as the client's do, with their times
moved onto the worker's clock. A wake from a task's thread is posted to
the host's worker, which asks for a turn unless one is due. A lost WebGL
context, whose default the worker prevents, suspends the surfaces, the
renderer dropping any frame drawn before; when the browser restores it,
the surfaces resume and the renderer starts its backend again on the
canvas, writing the whole glyph atlas with the next frame.
`zuiHost.framesDrawn` counts the frames presented. An application's root
names `zui_web.worker.std_options` and `zui_web.worker.os`, whose
`heap.page_allocator` is the allocator `zui_web.worker.setup` hands the
application, and exports `zuiWebRun`:

```zig
const Tour = zui_tour.App(.{ .Host = zui_web.Host, .Renderer = zui_webgl.Renderer, .Text = zui_truetype.Text, .renderer_name = "WebGL 2" });

pub const std_options = zui_web.worker.std_options;
pub const os = zui_web.worker.os;

export fn zuiWebRun() void {
    const setup = zui_web.worker.setup(.{ .task_threads = 16 }) catch |err| return zui_web.worker.fail(err);
    zui_app.runWith(Tour, setup, .{ .title = "zui tour" }) catch |err| zui_web.worker.fail(err);
}
```

The tour target, `examples/tour.zig`, does this around the tour, whose
frames it times on the worker's clock. `zig build tour` writes its page,
`web/index.html`, the published page, with its scripts and
`zui-tour.wasm` (2.7 MB in ReleaseSmall, the fonts embedded), to
`zig-out/tour`. `zig build test-host` serves it cross-origin isolated to
headless Chromium, which needs no display, and reads the worker through
the DevTools protocol: the tour must draw at least 64 colors at the
canvas's size after a resize to 1280×800 CSS pixels at a ratio of 1.25,
and, before it, draw a canvas of one CSS size at each scale as its
window moves between screens of 1, 1.5 and 2 (`--screen-info`); take at
most 3 turns in 2 s idle on the Handbook and on Settings, the heartbeat
alone, while the page sees at least 30 animation frames; show the
pointer cursor on the page's canvas with the mouse over the rail, and
change the canvas on Ctrl+PageDown; and, after `WEBGL_lose_context`
loses and restores its context ten times on Settings, draw Settings
again, at most 2% of its pixels changed, the module's memory no larger
than before the first loss. Then, through `Emulation.setEmulatedMedia`,
the worker must hear the page's first settings; an emulated dark scheme
must darken the canvas's mean luminance and a light one lighten it, each
by at least 20 of 255; more contrast must change at least 0.5% of
Settings, back within 2% when undone; a right-to-left document must
reach the worker and change at most 2% of Settings, since the tour reads
in the language it shows, English; reduced transparency and a
`navigator.language` changed to Arabic, which the tour follows but has
no messages in, so it stays in English, must reach the worker; another
tab in front must hide the page and take its focus, and the worker draw
no frame in 1.5 s, and the page brought to the front again draw Settings
as before; and on Sea state 9, which "make waves" typed into the command
palette shows and whose wall moves, reduced motion must leave the worker
at most 3 turns in 2 s. The tour target times the tour's frames on the
worker's `performance.now()` (`zui_web.worker.millisecondsNow`), since
the `SteppedIo`'s clock stands still for all of a turn, and exports what
its strip shows (`zuiTourNewestFrameMicroseconds`); `zui_web.worker`
exports the tasks started and finished (`zuiWebTasksStarted`,
`zuiWebTasksFinished`), for the checks.

The review target, `examples/review.zig`, runs
[the appearance review](../../apps/review/README.md) the same way, on
one task thread, since it starts no task. `zig build review` writes its
page, `web/review.html`, which loads `zui-review.wasm` where the
published page loads the tour, with the published page's scripts, to
`zig-out/review`. A page reads and writes no file, so the review starts
with no verdicts and keeps those given while it is open. `test-host`
serves it as it serves the tour, and the worker must draw it, in at
least 16 colors, within 30 s (`web/check_review.mjs`).

**Text input and services.** While a frame asks for text input, the host
posts its text-input session to the page as JSON (`PageTextInput`,
`src/page_text_input.zig`) whenever it changes. The page places a hidden
text field at the session's caret (`web/page_text_field.mjs`,
`HiddenTextField`), transparent rather than hidden from layout, so it
keeps the focus and the browser's IME composes in it; a frame that stops
asking takes it away and gives the canvas the focus back. The field
holds the session's surrounding text and selection, or nothing for a
concealed field, and the session's purpose, hints and Enter key choose
its `inputmode`, `enterkeyhint`, `autocapitalize`, `autocorrect`,
`spellcheck` and `autocomplete`. `web/text_changes.mjs` converts between
the page's UTF-16 offsets and the session's UTF-8 bytes.

While the field has the focus the canvas hears no keys: the field sends
each key as the canvas would, and keeps the browser from acting on those
that move the caret or delete, which the application acts on. Text comes
only from what changed in the field, so it reaches the record once. Text
typed or committed at the caret is `text`; a composition in progress is
`composition`, with its caret and the text it is shown in place of; any
other change, a deletion or a correction that no key made, is a
`text_edit` naming the session's revision. Enter without a key, or a
deletion where the field holds nothing to delete, is sent as that key. A
session that may be older than what the page has sent does not replace
the field's text, and none does during a composition.

Limits: a browser does not say which clause of a composition is being
converted, so `target` stays empty; a caret an on-screen keyboard moves
by itself is not reported; and a concealed field is not a password field
to the browser.

`zuiClipboard` copies through the page's
`navigator.clipboard.writeText`, refusing more than 64 KiB or text that
is not UTF-8, and reads through `readText`, one read at a time (another
is `Busy`): the page answers with a sink call, the text or the failure
(`denied` when the browser refuses, `unavailable` otherwise), and the
host publishes it into the read's sink, with what did not fit its 64 KiB
counted as left out. `zuiTimeZones.read` answers with a TZif file the
page builds from `Intl.DateTimeFormat`, which gives a zone's offset at
an instant and no rules: the changes from ten years before now to twenty
after, each to the second. The offset after the last of them holds from
then on, an offset held for less than two weeks can be missed, and there
are no coordinates. A zone takes about 5 ms of the page's thread, and up
to four are read at once. `zuiOpenUrl` refuses what `zui.isOpenableUrl`
refuses and hands the rest to the page, which opens it in a new tab
(`window.open(url, "_blank", "noopener")`). `test-input` gives the field
sessions and checks what it holds, that a key typed into it and an IME's
composition (`Input.imeSetComposition`, `Input.insertText`) each reach
the records once, the composition first as `composition`, and that a
deletion and a replacement without keys are edits; `test-host` clicks
Settings' Port field, checks the field is placed at its caret, that a
composition is shown in it before its text arrives, that a typed key's
and a composition's text reach the tour once each, that a deletion
without a key changes it, and, with the clipboard's permission granted
(`Browser.grantPermissions`), that what the module copies reaches the
page's clipboard and what the page copies answers the module's read. The
tour does not use the clipboard, so the tour target exports calls for
the check alone (`zuiTourCopyForCheck`, `zuiTourPasteForCheck`). Limits:
`navigator.language` is read but not mapped to a direction when the
document gives none; the browser may block a new tab opened without the
user's gesture, and allows clipboard reads only with the user's
permission.

**The published page** is the tour target's, `web/index.html`, the tour
on the web host. GitHub Pages cannot send the headers that make a page
cross-origin isolated, so the page registers a service worker of its
own, `web/isolation_service_worker.js`, which serves the page and
everything it loads again with them, and reloads once; it caches
nothing, so a returning visitor gets what the site serves now.
`zig build site` writes it to `zig-out/site`: the page, the scripts its
page and worker load, the WebGL 2 backend's executor and its layout,
`zui-tour.wasm`, which embeds the tour's fonts (2.7 MB in ReleaseSmall,
513 KB gzipped), and the fonts' licences, Tabler Icons' among them. The
Pages workflow (`.github/workflows/pages.yml`) builds it in
ReleaseSmall, checks it, and publishes it from `main`.
`zig build test-site` serves that site without the isolation headers, as
GitHub Pages does, opens it in headless Chromium, and reads the worker
through the DevTools protocol: the site must ship each font's licence,
Tabler Icons' among them, with the licence's own words; the service
worker must isolate it after one reload; the tour must draw at least 64
colors at the canvas's size, its frames timed above 0 µs; idle, it must
draw at most 3 frames and take at most 3 turns in 2 s on the Handbook,
the heartbeat alone, while the display runs on; the mouse over the rail
must show the pointer cursor the tour asks for, and Ctrl+PageDown draw
the next screen; a click on Telemetry must start its producers' tasks,
whose frames keep coming without input, the host never scheduling a turn
later than their next publication; and on Inspections every capture's
load must finish without input, the host never waiting for input while a
task is left, and the worker sleep again.
