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
  `finish` and `close` (SPEC.md §16.9.4, from `SPEC.md:5853`); a `.cpu`
  frame is rows of sRGB, straight alpha, 8 bits a channel.
  `StreamOptions.format` exists (`SPEC.md:5709`) and `OutputFormat` has
  a half-float case, `scrgb_fp16` (`core/src/surface.zig:96`), but both
  CPU paths refuse any format but `.sdr`
  (`draw/src/pixel_streams.zig:68`,
  `renderers/gpu/src/streams.zig:192`), so the producer dithers itself.
- **From the UI to the producer** nothing goes: `zui_async.Latest`
  (`core/zui_async/zui_async.zig:50`) carries one producer's newest
  value to the frame, which swaps it in. The agent hand-rolled a
  spin-locked struct (`src/work/backdrop.zig:11` of the test). Nothing
  ties `Latest` to that direction: `draw/src/producer_link.zig:23`
  publishes each stream's placement through one, from the submitting
  thread to the producer's.
- **No clock:** `StreamPlacement` (`SPEC.md:5807`) carries bounds, clip,
  scale and pixel size, no time, so a scene paced by the wall clock, as
  the page's was, integrates its own; frozen reference images needed a
  frozen instant. A test's `StreamDrawing.drawFn` does get the driver's
  instant (`core/zui_testing/zui_testing.zig:114`), a live producer
  none. `29-agents:04-time` plans time an agent controls.
- **No threads of zui's:** in Zig 0.16 `Mutex`, `Condition` and the pool
  moved behind `std.Io`. The producer already can have an `Io`:
  `Start(App).io` (`core/zui_app/zui_app.zig:407`) is the program's, and
  the example at `zui_app.zig:431` hands it to the producer's task.
  Spawning 19 to 20 threads a stage cost about 2.2 ms a stage, so the
  app's scenes share one futex-parked pool on `std.os.linux.futex_*`
  (`parallelRows`, `src/backdrop/compositor.zig:837`), which reaches
  `std.Io.Threaded.global_single_threaded.io()` for its futex; a
  preempted worker stalls each stage.
- **Already filed:** the defaults and stretching
  (`16-defects:97-window-sized-streams`, done) and streams in tests
  (`28-embed:06-streams-in-checks`, done); a changed region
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
4. **Pixels:** `format = .scrgb_fp16` for `.cpu` streams, half floats in
   linear light, dithered once by the renderer (planned); or 8-bit only.
5. **Time:** the frame's instant in the placement, from the clock the
   driver or the agent controls (planned); or the producer's own.

**The options, measured.** Taken on 2026-12-23: Omarchy Linux, i9-10900K
(10 cores, 20 threads), Zig 0.16.0, `-OReleaseFast`, not in benchmarking
mode, other builds running throughout (load average 5 to 8), so every
figure is an indication. The programs were throwaway and are not
committed.

**1. When.**

- *After decision 7 (planned).* Until then a producer hand-rolls what
  the capability test did (a 25-line spin-locked struct, a 90-line
  pool).
- *Now.* The parts are built as items of `28-embed`.

What each part is worth once effects need no stream:

| Part | Still worth having | Why |
|---|---|---|
| UI state (2) | yes | any producer reads the UI's state: a plot its range, a simulation its pointer |
| threads (3) | yes | a simulation or a decoder fans out whatever draws the rest |
| half floats (4) | least | a decoder or a plot is 8 bits; only an HDR producer gains, and only on a scRGB surface |
| time (5) | yes | a simulation needs a clock; tests and the agent's time need it to be the frame's |

Waiting costs only time. Building now risks part 4 for no producer
anyone has, if decision 7 lets the backdrops the kit was drawn from need
no stream.

**2. The UI's state.**

*A, a cell (planned).* `zui_async.Latest` run the other way. It needs no
new code: `draw/src/producer_link.zig:23` already carries each placement
to a producer this way, the app writing, the producer calling `zuiSwap`
and `get`. What is new is a name for it, the rule about where to write,
and a paragraph in §19.1 and the live-data guide. It replaces the test's
26-line spin-locked struct.

```zig
const Card = struct { rect: [4]f32, focused: bool, hue: f32 };
// the application: app.card: zui_async.Latest(Card) = .{}
_ = app.card.publish(.{ .rect = rect, .focused = focused, .hue = hue });
// the producer's thread, once a frame
app.card.zuiSwap();
const card = app.card.zuiView().get() orelse Card.initial;
```

Cost: a publish is a copy and an atomic exchange, a swap with nothing
new one atomic load (§19.1, not measured here), against the test's spin
lock, which a preempted holder stalls. It lives in the application, so
it relays, replays and crosses a process only if the application sends
it. The write belongs between frames (`zuiLoader`), not in `zuiDeclare`,
which replay would repeat; a layout result such as the card's rectangle
is then the last frame's.

*B, a parameter block beside `ui.stream`.* The element declares plain
data the placement carries.

```zig
ui.stream(.{ .handle = backdrop, .parameters = Card{ .rect = rect, .focused = focused, .hue = hue } });
const card = producer.placement().?.parametersAs(Card);   // the producer
```

Cost: `StreamPlacement` grows by the block, about 64 bytes today, in the
three buffers of its `Latest`; the block is copied into each frame (8 ×
64 = 512 bytes in each arena at `max_streams`); and a limit (a block's
largest size) with its compile error. A `void` block costs nothing. It
is a field of the frame, so a replay, the wire and an agent see what the
producer was told, a test's `StreamDrawing.drawFn` gets it with the
placement it already gets, and a producer in another process reads it
from the shared region §16.9.4 already gives it, which a cell cannot
reach.

Rules out (A): nothing. Rules out (B): pointers and large data (a height
map needs a cell anyway). Makes harder (A): a producer in another
process needs a channel the application writes; (B): the placement is in
the renderer contract and every renderer's stream tests.

**3. Threads.** A fan-out of 20 tasks over 1,000 rows, 1,000 runs after
20 of warm-up, on a program's own `std.Io.Threaded` (19 workers).
"Nothing" rows write one float; "10 µs" rows are a calibrated loop (9.99
ms serial for 1,000; ideal on 20 threads 0.5 ms). Runs 5 ms apart, so
the workers are parked, as at a producer's own rate; µs.

| Fan-out | Nothing | | 10 µs rows | |
|---|---|---|---|---|
| | median | p95 | median | p95 |
| serial | 1.5 | 1.9 | 9,995 | 11,995 |
| `Io.Group.async`, 20 chunks of 50 rows | 24.8 | 41.1 | 1,483 | 6,498 |
| `Io.Group.concurrent`, 20 chunks | 41.2 | 55.7 | 1,074 | 3,031 |
| `Io.Group.async`, 20 tasks claiming 4-row bands | 25.8 | 36.6 | 719 | 792 |
| the app's pool, 20 chunks | 13.0 | 251.7 | 1,042 | 1,102 |
| the app's pool, 4-row bands | 17.7 | 26.4 | 684 | 745 |
| 19 threads spawned each time | 2,301 | 2,580 | 2,788 | 5,716 |

Back to back, so the workers are hot: `Group.async` 15 to 36 µs, the
pool 5 to 16, spawning 2.2 to 3.3 ms; at 10 µs rows `Group` 913 to 1,061
µs and the pool 872 to 1,033. A first run agreed within 2×.

What it shows: spawning each time costs 2.2 to 3.3 ms, which is the
note's 2.2 ms. A fan-out on `Io.Group` costs 15 to 40 µs, 10 to 20 more
than the pool's 5 to 17; five stages add 0.1 ms at most to a 15 ms
frame. How rows are shared matters more than what runs them: 20 fixed
chunks load hyperthread pairs unevenly and a preempted worker stalls the
stage (p95 1.1 to 6.5 ms), where claiming bands brings the p95 to 0.75
ms on either. `Group.async` allocates a task from the `Io`'s allocator
on each call (read from `Io/Threaded.zig`, not measured), 20 a fan-out;
the pool allocates nothing after it starts.

*A, `parallelRows` over a parked pool `zui_app` owns (planned).*

```zig
start.parallelRows(rows, &job, Job.renderRows);   // the producer's thread
```

Cost: the fastest fan-out, allocation-free; but zui becomes the owner of
threads that run the application's code, which §14.1 (1) and §15.1's "no
thread of zui's own" forbid today, so both change. It is a second pool
beside the program's `Io`: the test's two pools of 20 repeat at program
scale (up to 38 threads). Its threads and stacks are reserved at the
first stream or call, never in a frame, which is decision 11's question.
On the web, where the tour's tasks run on `SteppedIo` (`Made`, *How the
tour's tasks run in the browser's worker*), a parked pool needs a path
of its own.

*B, `Start.io` and documented `Io.Group` fan-out.* The producer already
can have the `Io` (grounding); what is written is the paragraph and,
optionally, a helper over it:

```zig
zui_async.parallelRows(io, rows, &job, Job.renderRows);  // claims 4-row bands on 20 Group tasks
```

Cost: a 25-line helper; 10 to 20 µs a stage over the pool; 20 small
allocations a stage from the program's allocator, outside zui's memory
and frames. It holds nothing in zui for decision 11: the program's
`Io.Threaded` grows its workers when first asked and keeps them. It runs
on any `Io` (an inline one runs the tasks in turn), and §15.3 already
fans out the same way.

Both replace the test's 90-line pool and its spawning. Rules out (A):
the web without a path of its own; (B): a guarantee of no allocation.
Makes harder (A): a program that tunes its own `Io.Threaded`; (B):
stages under 50 µs. If B is taken, a `fan-out` scenario in `core/bench`
of the `Group` rows is proposed, so a change of Zig's `Io` shows.

**4. Pixels.**

*A, `format = .scrgb_fp16` for `.cpu` streams (planned; the item first
wrote `.extended`, but the enum's case is `scrgb_fp16`).* A frame is
rows of 8 bytes; the renderer encodes and dithers once.

```zig
const made = try start.streams.make(.{ .producer = .cpu, .format = .scrgb_fp16, .max_pixel_size = .{ 1920, 1080 } });
// the producer writes [4]f16 linear texels, alpha straight
```

Measured on 1920×1080, 200 runs, ms; one thread, then 20 tasks on
`Io.Group` claiming 8-row bands:

| What | One thread | 20 tasks |
|---|---|---|
| a producer's dither today: f32, `std.math.pow` encode, 8×8 ordered | 141.6 | 12.8 |
| the renderer's: f16, `pow` encode | 213.6 | 15.7 |
| the renderer's: f16, 64K-entry table, float dither | 7.28 | 0.81 |
| the renderer's: f16, 64K-entry 8.8 table, integer dither | 5.04 | 0.64 |
| the producer's new work, f32 to f16 | 1.79 | 1.85 |
| copying 8.3 MB (rgba8), then 16.6 MB (rgba16f) | 0.36 | 1.21 |

The cost is the transfer function, not the dither: `pow` is about 20 ns
a channel and a table removes it. A table built from integers or at
comptime keeps the CPU reference the same on every machine. Moving the
producer's dither to the renderer puts 5 ms (one thread) or 0.6 ms (20
tasks) on whichever thread copies each finished frame: a third of a 60
Hz frame on a render thread. The GPU's dither would be a shader's, not
timed: no half-float stream texture exists to draw with
(`renderers/gpu/src/streams.zig:234` makes `rgba8_unorm` only) and
nothing in zui dithers an output today (`gpu/gl` disables `GL_DITHER`).
What the GPU path adds on the processor is the copy, 0.85 ms more a
1080p frame, and 16.6 MB against the 16 MiB `staging_bytes` default,
which leaves the scene 0.2 MB.

Memory (decision 11): a texel is 8 bytes, so the CPU renderer's pool
(`texels: [][4]u8`) holds half as many and `copied_texels` in bytes
doubles: a 1080p ring of 4 is 66 MB for 33. Replaces: the producer's
encode and dither. Rules out: a renderer without the path (it refuses
with `Unsupported`, as both do today). Makes harder: a second texture
format in every stream path and conformance suite.

*B, 8-bit only.* The producer keeps its dither. Cost: nothing new; with
a table it is 0.64 ms on 20 tasks, 5 ms on one, on the producer's own
threads. Rules out: nothing today, but one case: on a scRGB surface
(`OutputFormat.scrgb_fp16`, an HDR window) a half-float stream could
pass through with no encode and no dither, which 8 bits cannot do.

**5. Time.**

*A, the frame's instant in the placement (planned).* One `Instant`
field, set in `streamPlacementOf` (`core/src/streams.zig:96`) from
`params.expectedOnScreen()`, which it already receives.

```zig
const placement = producer.placement() orelse continue;
scene.advanceTo(placement.instant);
```

Cost: 8 bytes in the placement and its `Latest`; no new clock, no new
host call. The test driver's `drawFn` already takes `now`, so test and
live producers read the same value, and an agent's `advance`
(`29-agents:04-time`) moves a producer that reads it. What it is: the
host's monotonic instant, not the page's `Date.now()`, and the one of
the frame last shown, a frame behind the producer's own draw; a scene
that resumes where it was across a run keeps its own wall clock. An idle
UI draws no frame, so the instant stops with it; a producer's finished
frame wakes the host, which draws one.

It replaces each producer's own integration of a clock. Rules out:
nothing. Makes harder: nothing found; `ProducerLink` already publishes a
placement every frame.

*B, the producer's own.* `Io.Clock.Timestamp.now(io, .awake)`, as the
test does. Cost: none. Rules out: freezing a producer under the agent's
clock or a recorded frame.

**Recommendations.**

1. *When:* take time (5) and the documented directions of 2 and 3 now,
   and leave half floats (4) behind decision 7, the one part whose worth
   depends on it; part from the planned "all after".
2. *State:* `Latest` in reverse, written between frames and documented,
   the parameter block left until a producer in another process needs
   it, because the cell is built and the block changes the renderer
   contract; as planned, but with no new code.
3. *Threads:* `Start.io` and a `zui_async.parallelRows` over `Io.Group`
   claiming bands, because it costs 10 to 20 µs a stage more than a pool
   of zui's own and keeps §14.1, §15.1 and the web as they are; part
   from the planned pool.
4. *Pixels:* 8-bit only for now, because half floats move 5 ms a frame
   to the renderer, double stream memory and add a texture format, for
   the part decision 7 makes least needed; reopen with the first HDR
   producer, as a pass-through on a scRGB surface; part from the plan.
5. *Time:* the planned instant in the placement, since it costs a field
   and is what tests, replays and the agent's clock need.

**What the choice changes elsewhere.**

- SPEC.md: §16.9.3 (`StreamPlacement` gains `instant`, and a block if 2
  is B), §16.9.4 (a paragraph on the producer's kit: `Io`, the cell, the
  fan-out), §16.9.1 if 4 is A, §19.1 (`Latest` used in reverse; a
  `parallelRows` row if 3 is B), §14.1 (1) and §15.1 if 3 is A, its §22
  entry removed.
- `decisions.md`: a *Made* row for 8 and its *Open* entry removed; it
  touches *Open* 7 (what remains a stream), *Open* 11 (a pool's threads,
  the doubled texels and staging) and *Made*'s "How the tour's tasks run
  in the browser's worker".
- Roadmap: `17-draw:19-layers-and-shading` (its Grounding names the two
  pools of the test), `28-embed:08-memory-on-demand` (half-float texels,
  a pool), `28-embed:03-across-processes` (a block in the shared
  region), `29-agents:04-time` (a producer reading the clock the agent
  controls), `28-embed:05-minimap-sample` (a producer to take the kit),
  and this item's last box: the template has no stream part, so "the
  template's stream part using it" needs a part filed first.
- The live-data guide in `plugins/zui/guides/` when the kit is built.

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
waited for open decision 7, made on 2026-12-24
(`17-draw:19-layers-and-shading`).

**Spec.** §16.9, §19.1, §22.

**Status.** Slice 1 is done: the options are written above, measured (a
fan-out of 20 over 1,000 rows three ways; dithering 1920×1080 half
floats), with a recommendation for each. Next is the owner's choice,
then the plan below rewritten to it.
