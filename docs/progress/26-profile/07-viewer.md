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

- [x] the viewer opens after a profiled run of the tour and shows each
  of its parts, with every screen's diagnostics ok
- [x] a trace of ten minutes opens within a second, with nothing
  allocated after `init`

**Waits for** `26-profile:05-analyzer`,
`11-polish:34-zui-widgets-views`.

**Spec.** The profiler's section of §19.

**Status.** Done. `apps/profile/`, the module `zui_profile_viewer`,
shows the findings, the timeline, a frame explained, the frame times,
the zones, the functions and the limits; `hosts/native`'s
`profile-viewer` runs it, `smoke` through every screen;
`zui-profile view` writes the reports and starts it, and
`zui_profile.deinit` starts `zui-profile view`. Measured on this machine
(i9-10900K, Hyprland at 144 Hz, ReleaseFast):

- the tour built with `-Dzui-profile=true`, run with
  `--visit-every-screen 20` (280 frames) and `zui-profile` on the
  `PATH`, started `zui-profile view` as it closed, which wrote both
  reports (3 findings) and opened the viewer on the run; the viewer with
  `--visit-every-screen 10` on that trace drew every screen with its
  diagnostics ok;
- a trace of 36,000 frames of the tour, ten minutes of frames at 60 Hz,
  recorded at 144 Hz over 242 s (`--frames 36000 --cycle 300`, 74.5 MB),
  opened in 76 to 77 ms over three runs, holding 100.7 MB, and the
  viewer allocated nothing after opening it, every screen ok.

**Changes.** `zui_profile.deinit` starts `zui-profile view` alone, which
writes the reports itself, rather than `report` and `view`. The
functions' table sorts by samples, share, own share and calls, since the
report gives a function no misses; the zones' sorts by misses as
planned.
