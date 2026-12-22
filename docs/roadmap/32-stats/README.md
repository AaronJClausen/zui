# 32-stats: Live frame statistics

Stage 32 of SPEC.md §21, added at the owner's request of 2026-12-05: an
application's frame statistics, watched live in a viewer of their own,
in another process, and never drawn in the application. A build that
declares statistics writes each frame's costs, counts and diagnostics
into a ring of shared memory, and does nothing else: it draws nothing,
requests no frame and waits for no reader. The viewer, `zui-stats`,
finds the applications that publish a ring, attaches to one and draws it
on its own clock, so it stays current while the application sleeps. A
build that declares none compiles none of it.

**Done when:** the tour built with `-Dzui-stats=basic` publishes a ring
on Linux, Windows and the web, and `zui-stats` finds it unasked,
attaches, and shows each frame's phases, counts, reasons and diagnostics
within a display frame of its arrival, and "no frame for N s" while the
tour idles; a key combination that `zui_app` keeps from the application
opens the viewer on every target; the tour's instruction counts are
identical with statistics off, and its frame time with them on is within
the cost the spec states, measured by `bench-compare`; and the tour, the
inspector and every other app draw no performance readout of their own.

**Status.** In progress: `32-stats:01-stats-in-spec` is done, SPEC.md
§19.18, and `32-stats:03-ring-and-format` is built, waiting on CI.

## Items

| Item | Status |
|---|---|
| `32-stats:02-web-transport` The web's transport, measured | not started |
| `32-stats:03-ring-and-format` The ring and its format | waiting on CI: built; the nightly ThreadSanitizer job to pass with its tests |
| `32-stats:04-shared-memory` Shared memory and finding applications | not started |
| `32-stats:05-collection` Collecting in `zui_app` | not started |
| `32-stats:06-viewer` The viewer | not started |
| `32-stats:07-launch-key` The key that opens the viewer | not started |
| `32-stats:08-web-viewer` The viewer on the web | not started |
| `32-stats:09-tour-without-readout` The tour without its readout | not started |

How the pieces divide:

- **`zui_stats`,** a module on the public API in `core/zui_stats/`,
  holds the format: a sample's layout at each level, the ring's header
  with its version and clock calibration, the writer the application
  runs and the reader the viewer runs. Pure Zig, it compiles for
  `wasm32-freestanding` and makes no OS call.
- **The hosts** make and share the ring's memory, as an optional
  service: a file in `$XDG_RUNTIME_DIR` on Linux, a named file mapping
  on Windows, a `SharedArrayBuffer` on the web; and they announce it, so
  the viewer finds it.
- **`zui_app`** collects, in builds with `-Dzui-stats=basic` or
  `detailed`: it times each phase of a frame it already runs, reads the
  renderer's optional statistics, and writes one sample into the ring
  after each frame. Off, no code of it is generated.
- **The viewer,** `apps/stats/`, is an application on zui like the tour,
  generic over host, renderer and font system, drawn with `zui_perf`'s
  panel; `zui-stats` is its native target, and `stats.html` its page
  beside a site's `index.html`.

The rules every item keeps:

- **Pay only for what is declared.** With statistics off, nothing of
  them is compiled: the instruction counts are identical, and no ring,
  clock read or task exists.
- **No feedback into the application's frames.** Collecting stores
  numbers and requests no frame; the task or worker that carries samples
  further never wakes the application; nothing is drawn in the
  application.
- **The application never waits.** It writes a slot and publishes its
  sequence number; a reader that falls behind finds the gap by the
  numbers and counts what it lost.
- **The application does no arithmetic for the viewer.** It stores raw
  clock ticks; conversion, averages, percentiles and charts are the
  viewer's.
- **One format and one viewer everywhere.** Only the transport differs
  between targets, and it is the host's.

Considered and not taken: drawing the statistics in the application,
which feeds its own frames and measures itself; a second window of the
application, which shares its UI thread, renderer and `Io`, ends its
idling at no CPU, and is tiled beside it by a tiling compositor; and a
proxy that derives statistics from an existing `zui_wire` frame stream,
which sees no phase times, elements or diagnostics, and contradicts the
rule that an application shows statistics only by sending them
(`docs/roadmap/decisions.md`, *Made*).
