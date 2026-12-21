## 28-embed:06-streams-in-checks — Streams in the harness and in look

A test or an application's `look` draws a screen with its stream in it,
the producer called once, synchronously, with the placement the frame
gave it.

**Grounding** (at `b8259117`, a capability test of 2026-12-16 that
rebuilt a web page's animated sign-in in zui
(`zui-effect-capability-test`, `notes/zui-friction.md`)).

- `Driver` (`core/zui_testing/zui_testing.zig:111`) and the template's
  `Harness` (`examples/template/src/harness.zig:54`) make no stream.
- The template's `look` draws through a `zui_draw.CpuRenderer`
  (`examples/template/src/look.zig:36`); the application made a stream
  on it by hand, submitted once so a placement existed, drew
  synchronously and submitted again.

**Plan.** `Driver` and `Harness` take a producer function for a stream:
after a frame that places it, the function draws one frame at that
placement and the next frame shows it, with no thread; the time it is
given is the driver's clock. The template's `look` uses it, and its part
with a stream (`plugins/zui/guides/live-data.md`) is tested this way.

**Done when.**

- [x] a test of a screen with a `.cpu` stream sees the producer's pixels
  in the frame's read-back, deterministic across runs
- [x] the template's `look` draws a screen with a stream in it

**Waits for** nothing.

**Spec.** §16.9, §19.4.

**Status.** Done. `zui_testing.StreamDrawing` and `Driver.streams` (void
for a context without streams): after each frame that places a stream,
the driver finds its placement in the frame's commands, acquires a frame
of its producer, has the function draw it at the driver's clock and
finishes it, with no thread; pinned by "a driver draws a stream once
after each frame that places it, at that placement and the driver's
clock" in `core/zui_testing/tests.zig`. `zui_testing` cannot import
`zui_draw`, so the driver takes the `zui.StreamProducer` the renderer
gives, and the template's `Harness` wires it: `makeStream` makes the
stream on a `CpuRenderer` the harness keeps (made when first needed, the
size of the largest view), and `draw`, `writeLook`,
`compareWithReference` and `zig build look` all draw through it. No
template part has a stream, so `Harness.Shown` gained `.own`, a screen a
test declares, and "a screen with a stream shows what its producer drew,
the same each time" in `examples/template/src/tests.zig` draws one with
a `.cpu` stream through the look's drawing twice, finding the producer's
red and blue in the read-back and the two images equal.
`plugins/zui/guides/live-data.md` shows it in place of "the template has
no stream".
