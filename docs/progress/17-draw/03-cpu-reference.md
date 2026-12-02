## 17-draw:03-cpu-reference — The CPU reference renderer

A renderer in Zig that executes the primitives into pixels, exactly the
same on every machine.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-27: Conformance cannot hold quality across backends.** The
  renderer suite draws 320 × 192 at a scale of 1, allows a color to
  differ by 32 in 255, and checks text by its presence
  (`core/zui_testing/renderer_conformance.zig:9`, `:620`). The web's
  pixel check compares with sokol drawn by whatever rasterizer the
  machine has, with tolerances written for Mesa's llvmpipe
  (`roadmap/decisions.md`, "A reference drawn by llvmpipe"). The test
  card's pixel hashes are planned to accept any rasterizer they do not
  know (`11-polish:41-pixel-hashes`).

It carries D-15 (*Approved images*), under *Made* in
`roadmap/decisions.md`.

**Plan.** Evaluate `17-draw:01-primitives-in-spec`'s coverage directly,
in SDR and in half floats. It is the renderer for `offscreen` surfaces,
for tests, and later for a window when no GPU starts. It is written for
exactness first; its speed is measured and improved only where a target
depends on it.

**Done when.**

- [x] it passes the renderer conformance suite
- [x] its pixels are identical in every optimize mode and on x86-64,
  aarch64, 32-bit x86 and `wasm32`, checked in CI
- [x] the test card's scenes have committed pixel snapshots from it,
  compared exactly
- [x] its time for the tour's frames is recorded

**Waits for** `17-draw:02-scene-builder`.

**Spec.** §3.1, §16.2, §20.1; the coverage as
`17-draw:01-primitives-in-spec` writes it.

**Status.** Done. The Grounding's citations hold at `4e2fb0a`: the
suite's tolerance of 32 is at
`core/zui_testing/renderer_conformance.zig:9`, its viewport at `:17`,
and its check of text by presence at `:620`.

`zui_draw.reference` executes every kind of primitive into an SDR or a
half-float target as §13.6.4 and §13.6.5 write it, in binary32 in the
order written and never fused, with `pow` as `zui.Color` mixes with
(`std.math.pow`). `zui_draw.CpuRenderer` draws `offscreen` surfaces on
it, declaring gradients, shadows, transforms, every corner shape and
extended color, its images `reference.Image`s made with no GPU, and
passes `zui_testing.expectRendererConforms` from `zig build test`; a
test shows it allocates nothing after `init` drawing frames of either
color into either target. `zui_draw.png` writes and reads the snapshots,
the same bytes for the same pixels.

A scene of one of every kind is held to five hashes, two colors into two
formats at scales of 1 to 2, and every scene of the test card, drawn at
640 × 384, is compared pixel for pixel with
`apps/test_card/snapshots/<scene>.reference.png`, about 40 KB each,
which `zig build approve` from `draw/` writes again where pixels
changed. Both pass in Debug, ReleaseSafe and ReleaseFast natively, in
Debug and ReleaseFast on `x86-linux`, on `aarch64-linux` under qemu and
on `wasm32-wasi` in Node; quantizing with +0.4 in place of +0.5 fails
every scene and hash. CI runs them on 32-bit x86, an ARM64 runner and
`wasm32`, beside the pure packages' three modes on x86-64.

Its time for the tour's frames, `zig build bench-reference` from
`draw/`, building and executing each screen offered at 1440 × 900 and a
scale of 1 in ReleaseFast, the fastest of five, measured on the
i9-10900K in its normal mode (Turbo Boost on, `powersave`), not
benchmarking mode, with three other lanes' builds running (load average
15), so indicative: 90 ms (`voyage`, 1,183 primitives) to 289 ms
(`one_declaration`, 1,837), most screens 120 to 230 ms, `break_it` 181
ms for 4,709 primitives, and 3.4 s for all 20 screens. It is written for
exactness; no target depends on its speed yet.
