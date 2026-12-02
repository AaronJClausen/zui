## 26-profile:07-viewer — The viewer

A zui application opens when a profiled run ends, and lets the developer
see and drill into the run.

**Grounding** (at `9647de6`). `zui_widgets_data` has tables, trees,
split panes and a property grid; `zui_widgets_views`
(`11-polish:34-zui-widgets-views`, done) has charts, a timeline, a
sparkline and a minimap (ARCHITECTURE.md §6). The tour is the model of
an application generic over host, renderer and font system
(`apps/tour/`).

**Plan.** `apps/profile/`: the findings first, as the report ranks them;
a timeline of frames and threads with zones nested as a flame chart, I/O
and waits on their threads, and marks; tables of zones and functions,
sortable by time, count and misses; a frame's detail, what
`--explain-frame` says, drawn; the distribution of frame times against
the display's budget; and the limits' high-water marks. A finding links
to its source location. `zui_profile` starts it with the trace when the
application exits, or the developer opens one with `zui-profile view`.
It never runs inside the measured application.

**Done when.**

- [ ] the viewer opens after a profiled run of the tour and shows each
  of its parts, with every screen's diagnostics ok
- [ ] a trace of ten minutes opens within a second, with nothing
  allocated after `init`

**Waits for** `26-profile:05-analyzer`,
`11-polish:34-zui-widgets-views`.

**Spec.** The profiler's section of §19.

**Status.** In progress: slice 1 done, `apps/profile/` with every part,
its model read from the trace and `report.json`, and its headless test
on the injected fixture's trace; next, slice 2: the native target
`profile-viewer`, `zui-profile view` and `zui_profile.deinit` starting
it.
