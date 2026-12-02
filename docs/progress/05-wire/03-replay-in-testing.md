## 05-wire:03-replay-in-testing — Replay in `zui_testing`

**Done when:** a recorded demo session replays to identical commands
without starting any work. **Spec.** §6.8, §19.4.

`zui_testing.Recording(Ui)` is a relay listener that keeps each applied
record, its typed text, dropped paths and deliveries copied into memory
reserved by `init`; a record that does not fit is dropped whole and
counted. `Driver.replay(app, declare, record)` runs one frame from a
record, as `beginFrame` replays it, with no loader between frames.

Replaying the tour showed that `KeyedLoads` did not replay exactly: its
delivery held only the loads completed at a swap, but a key's `.running`
status and progress come from the loader's `toStart` and the producers
between frames, so a replay showed loading tiles as idle. Its delivery
now also carries, when relayed, the keys loading with the progress the
frame saw and the abandoned loads that finished; its `zuiInject` starts
those loads, hands back the abandoned ones, and frees what the live
loader released through `toRelease` before the frame. The live swap pays
one store per abandoned load that finishes; the rest is in
`zuiDelivery`, which runs only with a listener.

Tests: `zui_testing` records three frames of two sources and typed text
and replays them in a fresh context whose sources hold other values; a
recording drops a record too large for it whole; and `zui_async`'s
gallery session, a grid of tiles loaded by key with loads that finish a
frame later, a battery level and a log, replays to the same commands
with no load started.

The demo: in the sokol renderer's tour at `9b616d5`, declared headlessly
with real fonts and its real loaders (tiles loaded on threads,
telemetry), 30 frames on each of its ten screens recorded with
`Recording`, then replayed into a fresh context and a fresh application
whose loaders never run: 300 of 300 frames identical, compared through
`zui_wire.writeKeyFrame`'s bytes, with no wake during the replay, once
the gallery's legend is left out. That legend shows counts its loads
keep in atomics outside its sources (`started`, `completed`, `glitched`,
`abandoned`), which no record carries, so with it 29 gallery frames
differ in those numbers: the application's side of §6.8, which SPEC.md
now names. The tour's relayed records grew from 40 to 79 bytes a frame
on the wire with the keys loading.

Decided here:

- **Replay is a `Driver` method** taking one record, so a test can
  inspect each replayed frame, and `Recording` is the listener that
  keeps them; the spec's `replay(records)` is that loop.
- **A source delivers what its loader changes between frames,** when
  relayed, since a replay runs no loader; `KeyedLoads` is the one
  default source whose view the loader changes.
