## 16-defects:95-full-radius-circles — A fully round part is a circle in every corner shape

In a design whose corners are `continuous`, as the default's are, a part
whose radius reaches half its shorter side is a squircle: the slider's
and scrollbar's thumbs, round icon buttons, avatars, swatches, a
slider's ticks and the other `indicator` parts. People expect a circle,
or a capsule, there; a continuous corner smooths a corner, and a part
round all the way has none left to smooth.

**Grounding** (at `2479b43d`, open decision 4, made by the owner on
2026-12-18).

- `zui_design.resolve` gives each shape role the factor's corner shape
  (`core/zui_design/zui_design.zig:302`), and `bubble` the radius
  `bubble_radius` (`:556`), clamped by the shape to half the shorter
  side, which a `continuous` corner draws as a squircle.
- `16-defects:44-square-radio-buttons` made the radio's ring and dot
  circles alone (`docs/progress/16-defects/44-square-radio-buttons.md`).

**Plan.**

- One rule where the corner is drawn: a corner whose radius, clamped, is
  half the part's shorter side is drawn `round` whatever the shape
  asked, so a square part is a circle and a long one a capsule; the
  radio's own exception goes.
- In the core's emission and the corner mathematics the renderers and
  the CPU reference share, so every renderer agrees, and
  `16-defects:92-concentric-corners` nests around it.
- SPEC.md §18.7 says it.
- The review's permutations of every part it changes are judged again.

**Done when.**

- [ ] a test finds every `indicator` part and every `bubble` part drawn
  `round` in a `continuous` and a `chamfer` design, and a part short of
  half its side keeps its shape
- [ ] the test card's scenes are their approved images, or the owner
  approves the new ones
- [ ] `counts` within 2% of the parent commit
- [ ] the owner's look at the changed permutations

**Waits for** nothing.

**Spec.** §18.2, §18.7.

**Status.** Not started.
