## 32-stats:09-tour-without-readout — The tour without its readout

The tour, the inspector and every other app draw no performance readout
of their own; the tour says plainly when it could not show everything.

**Grounding** (at `7c29140`).

- The tour's status bar ends in a readout of the loop's state, the
  frame's time and frames per second, which opens a panel; Settings can
  add a strip above the status bar (`apps/tour/src/tour.zig:927`,
  `:1264`, `:1349`; `PerformanceReadout`,
  `apps/tour/src/shared.zig:137`).
- The readout's values change almost every frame, and
  `zui_widgets.readout` holds a changed value with `ui.requestFrameAt`
  (`core/zui_widgets/zui_widgets.zig:6394`), so after each burst of
  input the readout asks for a frame of its own, which it then counts.
- The readout's loop state is the one the frame before asked for, so the
  tour asleep shows "live" until something wakes it.
- Its amber button, when the last frame's `Diagnostics` are not ok,
  opens the panel (`diagnosticsWarning`, `apps/tour/src/tour.zig:977`).
- `zui_debug`'s inspector has a Performance section
  (`core/zui_debug/zui_debug.zig:624`).

**Plan.**

- Remove the tour's readout, strip, panel, `Perf`, `Stopwatch`,
  `FrameReason`, its Ctrl+I shortcut and command, the setting that
  places them, their ids, messages and tests; what the web and native
  targets set of them goes too.
- Replace the amber button with a notice that is not a control, in the
  tour's words in every language: the screen could not show everything,
  and the details are the viewer's. It requests no frame, so it shows
  from the next frame that happens.
- Remove the inspector's Performance section, its `ZoneHistory` and what
  only it reads.
- README.md, the tour's README, `docs/feature-tour.html` and
  `docs/feature-tour.md` say where statistics are seen now.

**Done when.**

- [ ] no app or module in the repository draws frame times or rates
- [ ] the tour's headless test finds the notice after a frame past a
  limit, and no frame requested by it
- [ ] the tour's smoke runs pass on the terminal and the native host

**Waits for** `32-stats:06-viewer`, `32-stats:08-web-viewer`.

**Spec.** §19.7; the section on `zui_stats`.

**Status.** Not started.
