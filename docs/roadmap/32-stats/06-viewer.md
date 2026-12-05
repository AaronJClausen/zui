## 32-stats:06-viewer — The viewer

`zui-stats` finds the applications that publish a ring, attaches to one
and shows its frames live, with `zui_perf`'s panel.

**Grounding** (at `7c29140`).

- The tour's panel shows the last frame's phases, counts and reason, a
  sparkline of 120 frames, a bar of where the frame went, the limits'
  needs and the diagnostics (`apps/tour/src/tour.zig:1349`). Reading it
  found that its "last frame" heading holds totals since the start, that
  it names producer wakes twice, that the status bar's "frame time"
  leaves out the submit, that the sparkline scales to its tallest bar
  and colors by fixed times rather than the display's budget, and that
  its environment section is not about performance.
- `zui_debug`'s Performance section shows each zone's last, mean and
  peak time (`core/zui_debug/zui_debug.zig:624`).
- The profiler's viewer, `apps/profile/`, is an application on zui like
  the tour, generic over host, renderer and font system.

**Plan.**

- `apps/stats/`, an application like the tour, with its native target,
  `zui-stats`, built as CLAUDE.md's row for a target says.
- A list of the rings found, by application, process and level; attach
  to one, or to the one `--attach <pid>` names; the application's exit
  shown, with its last frames kept.
- `zui_perf`, the panel, in a module the viewer and anyone's own tools
  can use, reading a `zui_stats` reader:
  - a header: frames per second over the last second of drawing, the
    last frame's CPU time against the display's budget, and the time
    since the last frame by the viewer's clock;
  - the last frame: one bar of its phases, each in its own role's color,
    with its legend beneath it in milliseconds; why it ran and what it
    asked for next;
  - history: a chart of frame times by time rather than by frame, idle
    stretches as gaps, a line at the budget, and p50, p95 and max;
  - workload: elements, commands, texts measured, events;
  - capacity: each limit's need as a meter, and the renderer's
    overflows;
  - problems, only when there are any: limits exceeded, duplicate ids,
    refused publishes, dropped input;
  - zones, at `detailed`: each zone's last, mean and peak, as
    `zui_debug` showed them;
  - totals since the start, folded away.
- The panel's look: colors from the design's roles, thresholds as
  fractions of the budget, times in milliseconds with two decimals in
  aligned columns; its words a struct of English an application
  replaces, as `zui_appearance`'s are.

**Done when.**

- [ ] `zui-stats` lists the tour built with statistics, attaches, and
  shows each sample within a display frame of its arrival while the tour
  animates
- [ ] with the tour idle it shows the time since the last frame, and the
  tour's idle CPU, by `--measure-idle`, is unchanged by the viewer
- [ ] a lost sample and the tour's exit are each shown
- [ ] its headless test checks every section from a recorded ring

**Waits for** `32-stats:05-collection`.

**Spec.** The section on `zui_stats`.

**Status.** Not started.
