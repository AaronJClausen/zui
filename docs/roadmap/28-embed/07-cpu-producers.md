## 28-embed:07-cpu-producers — A producer's kit for CPU streams

A `.cpu` stream's producer gets what every producer wrote for itself:
the UI's newest state, a clock, a pool of threads, and pixels wider than
8 bits, so a stream costs the application only its drawing.

**How to take it.** This item settles open decision 8 in
`docs/roadmap/decisions.md` with the owner, then builds what was chosen.
Its first slice needs no decision: read what is cited here, measure what
the options below ask to be measured, and write the options into this
file, each with its cost, what it replaces and what it rules out. Then
stop and put them to the owner. Nothing below the first slice starts
until the owner chooses; the choice is then recorded under *Made*, the
open decision and its SPEC.md §22 entry removed, and the plan below
rewritten to what was chosen.

**Grounding** (at `7223f470`, the capability test of 2026-12-16, an
agent's rebuild in zui of a web page's animated sign-in with two WebGL
backdrops, frosted-glass pills and a glass card
(`zui-effect-capability-test`, a sibling of this repository; its
`notes/zui-friction.md` has each finding's detail and
`notes/zui-proposals.md` the agent's proposals)).

- **The producer's side** is `StreamProducer`'s `placement`, `acquire`,
  `finish` and `close` (SPEC.md §16.9.4, from `SPEC.md:5684`); a `.cpu`
  frame is rows of sRGB, straight alpha, 8 bits a channel.
  `StreamOptions.format` exists (SPEC.md:5550) and `OutputFormat` has a
  half-float case (`core/src/surface.zig:93`), but a `.cpu` frame's
  pixels are 8-bit, so the producer dithers itself.
- **From the UI to the producer** nothing goes: `zui_async.Latest`
  (`core/zui_async/zui_async.zig:50`) carries one producer's newest
  value to the frame, which swaps it in. The agent hand-rolled a
  spin-locked struct for the card's rectangle, focus and the sliders.
- **No clock:** `StreamPlacement` (SPEC.md:5643) carries bounds, clip,
  scale and pixel size, no time, so a scene paced by the wall clock, as
  the page's was, integrates its own; frozen reference images needed a
  frozen instant. `29-agents:04-time` plans time an agent controls.
- **No threads:** in Zig 0.16 `Mutex`, `Condition` and the pool moved
  behind `std.Io`, and the producer is given none. Spawning 19 to 20
  threads a stage cost about 2.2 ms a stage, so each of the app's two
  scenes wrote a futex-parked pool on `std.os.linux.futex_*`, one
  reaching `std.Io.Threaded.global_single_threaded.io()`; a preempted
  worker stalls each stage.
- **Already filed:** the defaults and stretching
  (`16-defects:97-window-sized-streams`), streams in tests
  (`28-embed:06-streams-in-checks`), a changed region
  (`19-present:05-damage`).
- **Why it is behind the shading:** with `17-draw:19-layers-and-shading`
  the effects that drove this need no stream; what remains are producers
  whose work is truly the CPU's (a simulation, a decoder, a plot).

**The options to settle** (open decision 8).

1. **When:** after `17-draw:19-layers-and-shading` is settled, scoped to
   what a CPU producer still needs then (planned); or now.
2. **The UI's state:** a `zui_async` cell the frame writes and a worker
   reads without waiting, the reverse of `Latest` (planned); or a
   parameter block declared beside `ui.stream` and carried with the
   placement.
3. **Threads:** `zui_app` gives a producer an `std.Io` and a
   `parallelRows(rows, context, function)` over one parked pool it owns
   (planned); or only an `std.Io`, with `Io.Group` fan-out documented.
   Measure: a fan-out of 20 over 1,000 rows each way, against the app's
   futex pool.
4. **Pixels:** `format = .extended` for `.cpu` streams, half floats in
   linear light, dithered once by the renderer (planned); or 8-bit only.
5. **Time:** the frame's instant in the placement, from the clock the
   driver or the agent controls (planned); or the producer's own.

**Plan.** Slice 1, the options with the measurement in (3), then the
owner's choice. After it: SPEC.md §16.9 and §19.1 written, and the work
in `28-embed` and `core/zui_async/` as this item's slices or items it
names.

**Done when.**

- [ ] open decision 8 is settled by the owner and recorded under *Made*
- [ ] SPEC.md says what was chosen, and its §22 entry is gone
- [ ] what was chosen is built, or filed as items this file names, with
  the template's stream part using it

**Waits for** nothing for slice 1; its building, by the planned option,
waits for open decision 7 (`17-draw:19-layers-and-shading`).

**Spec.** §16.9, §19.1, §22.

**Status.** Not started; next, slice 1.
