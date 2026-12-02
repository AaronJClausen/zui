## 04-native-host:03-app-text-contract — `zui_app` with a separate text contract

Taken ahead of the queue, since stage 10's "the demo runs unchanged on
each host" needs one loop for every application.

**Grounding.** `zui_app.checkApp` made any `Text` but the renderer a
compile error (`03-contracts:05-zui-app`), and `contextConfig` replaced
an override's `Text` with a renderer that measures. The sokol renderer's
tour measures with `zui_sokol.Text`, a separate type its renderer holds
a pointer to, so `04-native-host:01-windows-host` ran it on the Windows
host under a hand-written loop.

**Plan.** Let the application name its text contract, keeping "the
renderer measures" as the default, with exact, pinned compile errors.

**Done when:** the native hosts' `tour` step runs the sokol renderer's
tour through `zui_app.run`, `zui_app`'s tests cover both cases, and the
raylib renderer's demo builds unchanged.

What landed:

- **`App.Text`.** An application whose `Config` names `.Text = Fonts`
  declares `pub const Text = Fonts`; `zui_app` makes one (its
  `init(self) !void` and `deinit` if it declares them, else its
  defaults), gives the context a pointer, and gives it to a renderer
  whose `init` takes `(self, surface, text: *const Text)`.
  `contextConfig` keeps an override's `Text`. Four new compile errors
  are pinned: a `Ui` measuring with a type the application does not
  declare, an `App.Text` that is not the `Ui`'s, a renderer `init`
  taking the wrong text, and a `zuiRecord` of the wrong signature.
- **What running the tour unchanged needed besides:**
  `zuiRecord(app, record)`, after the host's poll, where the application
  sets its zoom (which `zui_app` could only set once, from
  `Options.zoom`) and appends events it makes itself (the tour's theme
  switch); `Start.renderer`; `sources` as a field holding the `Sources`
  or pointing to them, so a wrapper uses the sources of the application
  it wraps; and each field of the host, the renderer and the text that
  has a default holding it when their `init` is called. The Windows
  host's `Host.init` reads `forced_scale` and
  `system_material_unavailable` from itself, which under `zui_app` had
  been undefined.

The native hosts (`d6fe429`) run the tour with `examples/tour.zig` now
`zui_app.run(TourOnHost, ...)`: `TourOnHost` names the host, the
renderer and `zui_sokol.Text`, and passes each step to the tour's own
`App`; a small `SokolRenderer` opens the sokol renderer with
`initForSurface` and times each submit for the tour's strip, since the
sokol renderer's `Renderer.init` predates `zui_app` and was changing
under another item at the time. The tour visits every screen
(`--frames 300 --cycle 30`, diagnostics ok), its screenshot shows the
dark theme `zuiRecord` applied, and in ReleaseSafe on the reference
machine Layout Lab idles at 0.0, 31.3, 15.6 and 0.0 ms of CPU over 10 s
with 0 frames and 0 wakes; Welcome at 0.0 ms with its 11 heartbeat
frames. The raylib renderer's demo, tests and suites build and pass
unchanged. Nothing in the core changed, so there is nothing to count.

Decided here:

- **The text contract under `zui_app`** is the renderer by default, or
  the application's `pub const Text`, which `zui_app` owns.
- **The application's part of the record** is `zuiRecord`, after the
  host's poll: the zoom is the application's (SPEC.md §16.3), and the
  host converted this poll's events at the zoom then on screen.

What remains: the sokol renderer's `Renderer` could take `zui_app`'s
`init(self, surface, text)` itself, which would retire the native hosts'
`SokolRenderer` (`hosts/native/examples/sokol_renderer.zig`).
