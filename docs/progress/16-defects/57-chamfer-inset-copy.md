## 16-defects:57-chamfer-inset-copy — The CPU reference takes the chamfer inset from the scene builder

The reference keeps its own copy of a constant the scene builder
exports, so the two can change apart with no error.

**Grounding** (at `e280ab86`, from the comment audit of `draw/` and
`gpu/`: read in the code, not reproduced).

- `scene_builder.chamfer_inset` is `0.58578646`
  (`draw/src/scene_builder.zig:55`), exported as
  `zui_draw.chamfer_inset` (`draw/src/root.zig:49`).
- `draw/src/reference.zig:735` declares its own
  `chamfer_inset: f32 = 0.58578646`, used at `:1132`.
- The two agree today, so every pixel test passes; nothing checks that
  they stay equal.

**Plan.** First confirm the two are meant to be the same value: both
grow a chamfered shadow's spread. If they are, the reference imports the
builder's constant and its copy goes; if they differ by design, name
each for what it is.

**Done when.**

- [ ] `draw/src/reference.zig` declares no copy of `chamfer_inset`, or
  each name says why it differs
- [ ] `zig build test-exactness` in `draw/` passes with every pixel as
  before

**Waits for** nothing.

**Spec.** §13.6.

**Status.** Done: both constants were `0.58578646` and grow a chamfered
shadow's spread; `draw/src/reference.zig` now takes
`scene_builder.chamfer_inset` and declares no copy, and
`zig build test-exactness` in `draw/` passes with every pixel as before.
