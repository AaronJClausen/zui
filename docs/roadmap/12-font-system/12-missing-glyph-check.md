## 12-font-system:12-missing-glyph-check — Characters no font has, found by the compiler

A question: can the compiler refuse a text written in the source whose
characters its font lacks, without making builds slower? If it can, zui
should.

**Grounding.** Asked by the owner on 2026-12-26, while settling open
decision 9. Such a text is drawn with missing-glyph boxes today, and is
found only by looking: the capability test of 2026-12-16 drew `✕`, `·`
and `→` only because a font loaded for other text happened to have them.
A trial on 2026-12-26, outside the repository, ran zui's own reader
(`text/truetype/src/sfnt.zig`) at comptime over Atkinson Hyperlegible
Regular, and the compiler reported that it has neither `→` nor `✕`. The
cost was not measured, and the trial raised the branch quota by hand.

**The question.** What the check costs, first alone and then at the size
of a real application:

- the time and memory `zig build check` takes for the tour, with none,
  100 and 2,000 checked strings, in ASCII and beyond it;
- what is cheapest: the character map searched for each string, a set of
  the characters each family has made once, or ASCII passed after one
  check for each family;
- whether the branch quota can be kept inside zui;
- how a call gets it. `ui.text` takes bytes at run time, so a string
  must reach the check at comptime: by a call of its own, or by the
  application's tests, which can read every text a screen drew
  (`12-font-system:11-fonts-by-purpose`'s check) and cost the compiler
  nothing;
- what it says once a family has fallbacks: a character any face of the
  chain has is not missing.

**The rule.** It is added if the tour's `zig build check` grows by no
more than the runs' own spread. If it grows by more, the check goes in
the application's tests and not in the compiler, and this item records
the measurement.

**Plan.** Slice 1 measures and writes the answer here. Slice 2 builds
what it chose, with a message that names the character, the family and
the file to change, as `12-font-system:10-font-families`' do.

**Done when.**

- [ ] the cost is measured on the tour and written here
- [ ] a text whose characters its family lacks is refused, by the
  compiler or by the application's tests, as the rule decides

**Waits for** `12-font-system:10-font-families`.

**Spec.** §9.4.

**Status.** Not started: a question to answer first.
