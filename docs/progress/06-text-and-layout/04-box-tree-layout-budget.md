## 06-text-and-layout:04-box-tree-layout-budget — The box tree's layout and emission within budget

**Grounding.** At `a6d8e34` the box tree's `endFrame` took 101.2 µs
against a 100 µs budget, and no item was aimed at it. Stage 2 has
changed emission since (scale and zoom snapping, the frame's
diagnostics), so the first step is to measure it again.

**Plan.** Re-measure on the reference machine. If it is still over, take
a `01-measure:04-tracer-contract` trace of the passes and work on the
costliest, judged by `01-measure:03-instruction-counts-in-ci`'s counts
and `bench-compare`.

**Done when:** `zig build bench -- --check-targets` meets both box-tree
budgets on the reference machine, and no other scenario is slower by
`bench-compare`.

Done with `06-text-and-layout:05-box-tree-declaration-budget`, which
brought the declaration within budget. After
`06-text-and-layout:05-box-tree-declaration-budget`,
`zig build bench-compare -- afacf87` (8 rounds) calls no scenario
slower: the box tree's `endFrame` −19.0% and declaration −27.4%, warm
text −6.1%, the wide tree −7.6% and −7.9%, the documents view −9.3%,
everything else within noise.

Measured first at `afacf87` on the reference machine: `endFrame` 111.0
µs and declaration 68.5 µs, the machine running slower than at `a6d8e34`
(*Where we are* in `ROADMAP.md`). Callgrind's profile of `endFrame` gave
position 21% (82 instructions an element: its along and across
coordinates were indexed at run time, so each parent spilled them to the
stack), the two distribute passes 20%, the two fit passes 20% and
emission 12%. Landed:

- **Position by parent.** Each parent places its flow children in one
  loop specialized by the flow's axis; the per-parent placement records
  are gone. Position went from 365,000 to 232,000 instructions a frame.
- **A default layout at `layouts[none_index]`,** so `layoutOf` and
  `sizingOf` never branch.
- **Declaration:** an element without an id takes `id.internal`, one
  multiply where `mix` took two, because such ids are never looked up;
  `Sizing.Rule` is four bytes, so a layout has no padding bytes to copy;
  `content_index` is not written for a plain box; `flagsFor` is inline;
  the root is a comptime case of `appendElement`.

Against `afacf87`, `zig build counts` in a local Docker container: the
box tree's `endFrame` −14.3% (1,562,373 to 1,339,297) and declaration
−23.2% (765,869 to 588,146); every other scenario fewer in both phases
(text declarations −10% to −18%, `endFrame` −0.4% to −15%).
`zig build bench-compare -- afacf87` (8 rounds): box tree `endFrame`
−16.0% (111.0 to 93.5 µs), declaration −9.6% (68.5 to 61.9 µs), warm
text −5.8%, depth 64 −8.3%, documents view −3.8%; slower: the text
walls' declaration +3.7% (16.3 to 16.9 µs) and the wide tree's +4.4%,
with 18% and 11% fewer instructions and the same simulated cache misses
(Callgrind `--cache-sim`), which points at code placement rather than
work.

Tried and dropped:

- zeroing `size` and `min_size` at the start of `endFrame` rather than
  in declaration: declaration −8%, but `endFrame` +3% for the box and
  wide trees, the cost of touching 128 KB, so it would only move the
  time; `@memset` there was compiler_rt's, 90,000 instructions without
  libc, and `rep stosb` was slower still;
- one integer for `child_count` and `flow_child_count`: −4,000
  instructions in declaration, +40,000 in `endFrame`;
- layouts and decorations at the element's own index, with no counts:
  −2% in declaration, but the first frame of 1,000 texts +5.7%, from the
  pages the sparse layouts touch;
- `sizingOf` returning `.fit` without a load: +86,000 instructions in
  the box tree's `endFrame`; `.fit` tested before the switch in
  `distribute`: no change;
- computing the flags before the first store: no change (see
  `06-text-and-layout:05-box-tree-declaration-budget`).

**Spec.** §8.2, §20.2.
