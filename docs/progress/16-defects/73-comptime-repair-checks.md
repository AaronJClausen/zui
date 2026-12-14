## 16-defects:73-comptime-repair-checks — A comptime design is checked at every dial

A design resolved at comptime may compile though its own seeds miss a
contrast target, whenever a dial is between its ends or a page is
chosen.

**Grounding** (at `fe9f4c3d`, from the documentation audit of `docs/`
(2026-12-13): read in the code, not reproduced).

- `failOnRepairsTheDesignNeeds` (`core/zui_design/zui_design.zig:388`)
  returns at once when `preferences.contrast` or
  `preferences.transparency` is strictly between 0 and 1, or
  `preferences.page` is set (lines 389–390).
- The feature tour says a comptime `resolve` fails to compile on a
  repair the design needs.

**Plan.** First confirm it: a compile-error case, or a comptime test,
with a design whose seeds miss a target, resolved at contrast 0.5. If it
compiles, decide which repairs the dials and a chosen page excuse, and
check the rest at every setting, with a compile-error case for each
message. If skipping is intended, say so in `resolve`'s doc comment and
the feature tour.

**Done when.**

- [ ] a test shows whether a comptime design that misses a target
  compiles at a middle dial
- [ ] the check and its documentation agree, each message pinned by a
  compile-error case

**Waits for** nothing.

**Spec.** §18.

**Status.** Done: confirmed that a comptime design whose pin misses a
target compiles at contrast 0.5, at transparency 0.5 and on a chosen
page, its miss returned as a repair; this is intended (SPEC.md §18.4),
pinned by two comptime tests in `core/zui_design/tests.zig`, and said in
`resolve`'s doc comment and the feature tour. No message changed. Four
message forms still have no compile-error case: `needs_non_color_cue`,
the contrast form where both sides move, the `.page` repair at comptime,
and the pinned form measured by separation.
