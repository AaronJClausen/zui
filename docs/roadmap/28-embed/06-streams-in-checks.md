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

- [ ] a test of a screen with a `.cpu` stream sees the producer's pixels
  in the frame's read-back, deterministic across runs
- [ ] the template's `look` draws a screen with a stream in it

**Waits for** nothing.

**Spec.** §16.9, §19.4.

**Status.** Not started.
