## 03-contracts:05-zui-app — `zui_app`

`zui_app.contextConfig(Renderer, overrides)`, and
`run(App, init, options)` with `Runner(App)` to run it a frame at a
time: the loop of SPEC.md §6.1 with the application's `zuiDeclare` and
optional `zuiLoader`, `init` and `deinit`. A renderer that declares the
new `zui_render_thread` submits on a task of the application's `Io`, fed
by a queue of `frames_in_flight` frames; otherwise frames submit on the
UI thread, and the start report says why (the renderer, one frame in
flight, the options, or an `Io` without concurrency). `Options.notify`
gets the start report (host, capabilities, submission, lowered commands,
missing services) and then, once each, dropped input, every exceeded
limit, refusals, duplicate ids and an unbalanced tree; the default logs
them. Each mistake in the application is a compile error, pinned by six
tests, and `zui_render_thread` that is not a bool by a seventh. Tests
run the loop against an offscreen host and renderer, on threads and on a
single-threaded `Io`; `zig build check` instantiates `run` and `Runner`
on every target.

The demo runs on it, through `03-contracts:06-raylib-adapter-host`'s
host. Its application and loop went from 116 lines (`App` and `main`) to
106 (`App`, now with its lifecycle, and a three-line `main`), with a
startup measurement added; the file went from 649 to 671 lines, the new
`--measure-startup` taking about 30.

Measured on the reference machine, six runs each, from the OS creating
the process to the first frame presented (`--measure-startup`):

| Build | Fastest | Median | After the window was open |
|---|---|---|---|
| ReleaseSafe | 287.5 ms | 316 ms | 4.3–5.1 ms |
| ReleaseFast | 296.1 ms | 319 ms | 2.7–4.8 ms |

raylib opening its window and OpenGL context is all but about 5 ms of
it: `Context.init`, the first frame's layout and drawing, and presenting
it take the rest. Idle in ReleaseSafe: documents 0.0–31.3 ms of CPU over
10 s, thumbnails 31.3–46.9 ms, settings 15.6 ms, each 1 frame (the
measurement's own, now drawn and presented) and 0 wakes.

Nothing on a hot path changed, so there is nothing to count or compare.
