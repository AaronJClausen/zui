## 11-polish:78-balanced-padding — A container's padding is balanced on its two axes

Some containers' left and right padding differs from their top and
bottom by more than looks balanced. A difference is fine; one this large
is not.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- Padding comes from the spacing tokens (`core/zui_design/`, SPEC.md
  §18.5), each part choosing its own pair; nothing relates the two.

**Plan.** List each container part's horizontal and vertical padding at
each spacing, decide with the owner the largest ratio between them that
still looks balanced (a starting point: 2 to 1, or the difference no
more than one spacing step), and bring the parts outside it in, with the
rule in SPEC.md §18.5 and a check in the audit.

**Done when.**

- [ ] a test lists every container part's padding at every spacing and
  finds each within the rule
- [ ] the owner accepts the rule and the review's sheets

**Waits for** nothing.

**Spec.** §18.5.

**Status.** Not started.
