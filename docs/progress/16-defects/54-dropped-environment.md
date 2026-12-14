## 16-defects:54-dropped-environment — The review drops exactly the environment it sets

The review drops the host's environment events by a hand-written list
that must equal what it sets itself.

**Grounding** (at `75d75df0`, from the comment audit of `apps/`: read in
the code, not reproduced).

- `dropHostEnvironmentTheReviewSets` (`apps/review/src/root.zig:661`)
  drops `.theme`, `.contrast`, `.text_scale`, `.reduced_motion`,
  `.reduced_transparency`, `.direction` and `.accent`.
- What the review sets is `environmentOf`
  (`apps/review/src/examination.zig:57`): `Axes.environmentChanges()`
  and `pinned_environment` (`:55`).
- The two agree today; an axis that gains an environment change would
  let the host's value through.

**Plan.** First confirm it: compare the two lists in a test. Then derive
the dropped tags from `environmentOf`'s, so the lists cannot drift.

**Done when.**

- [ ] the dropped tags are computed from what the review sets
- [ ] a test fails if they ever differ

**Waits for** nothing.

**Spec.** §17.2.

**Status.** Done: the two lists agreed;
`dropHostEnvironmentTheReviewSets` now drops the tags `environmentOf`
sets, read through `setsEnvironmentTag`, so they cannot differ, and a
test in `apps/review/src/tests.zig` pins the seven tags against every
`EnvironmentChange` tag.
