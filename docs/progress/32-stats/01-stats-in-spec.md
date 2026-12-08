## 32-stats:01-stats-in-spec — Live frame statistics, in the spec

SPEC.md states what an application publishes of its frames, how it
leaves the process, and how the viewer finds and reads it, before any of
it is built.

**Grounding** (at `14311a04`).

- The tour measures its own frames in four of `zui_app`'s hooks
  (`apps/tour/src/root.zig:344`, `:359`, `:384`, `:393`, recorded by
  `recordPerf` at `:489`) into `Perf`, `Stopwatch` and `FrameReason`
  (`apps/tour/src/perf.zig`), and draws them in its status bar, a strip
  and a panel (`apps/tour/src/tour.zig:927`, `:1264`, `:1349`). Every
  application that wants the same writes the same.
- `zui_app` runs every phase the tour times: `beginFrame`, `zuiDeclare`,
  `endFrame`, `zuiObserve`, the submit and `zuiLoader` (`frameWindow`,
  `core/zui_app/zui_app.zig:1155`; `submit`, `:1436`). It knows why a
  frame ran (`isDue`, `:1078`), where the tour guesses (`frameReason`,
  `apps/tour/src/root.zig:475`).
- The renderer's statistics are found by name, not by a contract:
  `submitMicroseconds`, `glyphOverflows` and `layer_overflows`
  (`apps/tour/src/root.zig:242`).
- `zui_profile` reads the processor's counter at about 14 ns a zone
  (`core/zui_profile/clock.zig:10`, `core/zui_profile/config.zig`),
  calibrated once against the monotonic clock, and its viewer is started
  by `deinit` through the `Io` when it is on the `PATH`
  (`core/zui_profile/collector.zig:483`).
- A page's `Io` holds one instant for all of a frame, which is why the
  tour has a `Stopwatch` of the page's clock
  (`hosts/web/examples/tour.zig:118`).
- `zui_wire` encodes records and frames for another process, through any
  writer, and rejects a message kind it does not know
  (`core/zui_wire/zui_wire.zig:303`); no statistics travel on it.
- `zui_debug`'s inspector shows zone times in a Performance section
  (`core/zui_debug/zui_debug.zig:624`), and SPEC.md §19.7 calls it a
  performance overlay.

**Plan.** Write a section of §19, `zui_stats`, and change §3.2, §3.3,
§3.4, §19.5 and §19.7 to follow it:

- **Levels.** `-Dzui-stats=off|basic|detailed`, `off` by default in
  every mode. `basic` is what `zui_app` knows: each phase's ticks, the
  submit's from the thread that submits, the frame's reason and the next
  frame it asked for, elements, commands, texts measured, `Diagnostics`
  and each limit's need, events and those dropped, and wakes. `detailed`
  adds each `zui.TraceZone`'s time, from the profiler's readings when it
  is on and a `ZoneTimer`'s otherwise, and the renderer's statistics.
  Off, no type, field, clock read or call of it exists.
- **The renderer's statistics.** An optional
  `zuiStats(self) zui.RendererStats`, checked in
  `core/src/contracts.zig`, in place of the names found today: the
  submit's ticks, glyph atlas and layer overflows.
- **The clock.** The processor's counter where it runs at a constant
  rate, as `zui_profile`'s, shared with it rather than copied; a clock
  `zui_app.Options` replaces, for a page's or a test's. The header
  carries the calibration, so the viewer converts.
- **The ring.** Fixed slots aligned to cache lines, each with a sequence
  number written after its sample; the head on a line of its own; the
  header's version, level, process, application name, clock calibration
  and a heartbeat. The writer never waits; a reader checks the number
  before and after a slot and discards one written while it read; a gap
  is counted as lost.
- **The transport,** a host service: shared memory on Linux and Windows,
  a `SharedArrayBuffer` on the web; announcing a ring and finding the
  rings announced. A socket to another machine is listed as later.
- **The viewer and its launch.** `zui-stats` lists the rings it finds,
  attaches to one, and shows when its application has exited. A key
  combination, in `zui_app.Options` and only in builds with statistics,
  is kept from the application and opens the viewer: native hosts start
  `zui-stats --attach <pid>`, and a page opens `stats.html` with
  `noopener` in its handler of the key, which is the gesture a browser
  asks for.
- **What the application shows.** No performance readout in any app or
  module; `zui_debug`'s Performance section moves to the viewer, and
  §19.7 says so.
- **Cost.** The cost per frame at each level, as a budget the
  collection's item measures against, and the instruction counts with
  statistics off unchanged.
- **Compile errors** for each mistake: a level with a renderer whose
  `zuiStats` has the wrong shape, a key combination without statistics,
  and the like, each message pinned by a case.

Leave the web without cross-origin isolation, which
`22-web:02-single-threaded` plans and which has no `SharedArrayBuffer`,
to `32-stats:02-web-transport`, and say in the spec that its transport
is settled there.

**Done when.**

- [x] SPEC.md states each of the above, with each compile-error message
- [x] §3.2, §3.3, §3.4, §19.5 and §19.7 follow it, and ARCHITECTURE.md
  §7 lists what the code does not yet do

**Waits for** nothing.

**Spec.** §3.2, §3.3, §3.4, §19.5, §19.7, §19.12; the section on
`zui_stats`, written by this item.

**Status.** Done. SPEC.md §19.18 states each bullet of the Plan, with
the structs, the memory ordering, the host service and each
compile-error message; §3.2, §3.3, §3.4, §16.2, §16.3, §16.6, §19.5,
§19.7 and §19.12 follow it. The cost, under 0.5 µs a frame at `basic`
and 1 µs at `detailed`, is summed from known costs, not measured:
`32-stats:05-collection` judges it. The web's measurements, and its
transport without cross-origin isolation, are
`32-stats:02-web-transport`'s.
