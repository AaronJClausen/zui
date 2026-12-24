## 17-draw:21-layers — Layers: a subtree drawn aside, filtered and composited

A subtree fades, blurs or blends as one thing.

**Grounding** (at `8044e91d`; open decision 7, settled on 2026-12-24
(`17-draw:19-layers-and-shading`), whose *The options, measured* has the
times). There is no opacity for a group, so overlays slide in and never
fade (ARCHITECTURE.md §7). A backdrop blur is already a batch boundary
with passes of its own.

**Plan.** `Effects.layer` with an opacity, a blur and a blend mode
(normal, `plus_lighter`, screen, multiply). The element's subtree is
drawn into a texture, filtered and composited; a backdrop blur is the
same over what lies beneath. zui picks the texture's scale from the
blur, since a wide blur at full size costs 30 to 40 times what it does
at a quarter. A layer starts a stacking context. Layers have a limit in
number and memory: a half-float one of 2560×1600 at full size is 33 MB,
so an application that uses none should hold none, as open decision 11
settles. Past the limit an element is drawn without its layer and
reported.

**Done when.**

- [ ] opacity, blur and each blend mode are in SPEC.md with their
  mathematics, and drawn by the reference and every backend
- [ ] an overlay fades in, and the rows of ARCHITECTURE.md §7 that wait
  on opacity are closed
- [ ] a frame with no layer costs what it did, by `counts`
- [ ] a quarter-scale blurred layer of 2560×1600 takes under 0.2 ms on
  the RTX 2060 SUPER

**Waits for** `18-gpu:12-slang-proof`.

**Spec.** §9.1, §8.4, §13.1, §13.3, §13.6, §16.8, §17.

**Status.** Not started.
