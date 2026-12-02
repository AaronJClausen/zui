## 28-embed:05-minimap-sample — The minimap sample

A sample shows the three paths at work, and measures that a slow
producer costs the UI nothing.

**Grounding** (at `9647de6`). Samples are `examples/samples/<name>/`, on
the public APIs alone (`11-polish:10-samples`).

**Plan.** `examples/samples/minimap/`: a game's frame drawn by the
application, a minimap drawn by a producer on its own thread at a lower
rate, then by another process, then as a layer, chosen at run time, in
an element of a layout with a HUD beside it. A mode stalls the producer
to show the UI unaffected, measured with `26-profile`'s collector where
it exists.

**Done when.**

- [ ] the sample runs each path its platform has on Windows, Linux and
  the web, and reports which it took
- [ ] with the producer stalled, the UI's frame times are within the
  noise of those with no producer

**Waits for** `28-embed:03-across-processes`,
`28-embed:04-compositor-layers`, `11-polish:10-samples`.

**Spec.** The content stream's section.

**Status.** Not started.
