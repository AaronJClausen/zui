## 11-polish:78-balanced-padding — A container's padding is balanced on its two axes

Some containers' left and right padding differs from their top and
bottom by more than looks balanced. A difference is fine; one this large
is not.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- Padding comes from the spacing tokens (`core/zui_design/`, SPEC.md
  §18.5), each part choosing its own pair of tiers in
  `zui_widgets.zig`'s `Designed` (`zuiAppearance`, from about line
  2377); nothing related the two before this item. Themes change only
  the spacing table (`Design.spacing`), never a part's tiers.

**Plan.** List each container part's horizontal and vertical padding at
each spacing, hold the larger to at most twice the smaller (the owner's
rule), and bring the parts outside it in, with the rule in SPEC.md §18.5
and a check in the audit.

**Done when.**

- [x] a test lists every container part's padding at every spacing and
  finds each within the rule
- [ ] the owner accepts the rule and the review's sheets

**Waits for** nothing.

**Spec.** §18.5.

**Status.** Built, waiting on the owner's review of the review's
`GroupBox` sheets (the settings-style panel at compact, comfortable and
roomy) and the tour's command palette (its section headings). Done:

- SPEC.md §18.5 states the rule: a part that pads both axes pads the
  larger at most twice the smaller, at every spacing and text scale.
  `zui_design.auditPaddingBalance` (a `padding_balance` finding) checks
  a component's parts in resolved tokens;
  `zui_design.unequal_container_paddings` names the tier pairs the
  shipped parts use, and `paddingIsBalanced` the test.
- Two parts were outside it in the default design. `group_box_body` (`l`
  across, `s` down) was 3:1 at compact, 2.33:1 at snug, 2.22:1 at airy
  and 2.4:1 at roomy; its vertical padding is now `m` (4, 8 and 10
  became 8, 12 and 16 at compact, comfortable and roomy; at most 1.5:1).
  `command_palette_heading` (`m` across, `xs` down) was 4:1 at compact,
  3:1 at comfortable and 2.67:1 at roomy; its vertical padding is now
  `s` (2, 4 and 6 became 4, 8 and 10; 2:1).
- Two themes' tables kept a pair of tiers outside it: libadwaita's
  comfortable `xs` is 4, not 3 (so snug and airy, which average it, hold
  `s` over `xs` within 2:1), and breeze's compact `xs` is 2, not 1.
  Their recorded token hashes in `themes/src/presets_tests.zig` moved to
  match; every other design's tokens are unchanged.
- Tests: `core/zui_widgets/padding_tests.zig` walks every part of
  `zui_widgets.DesignedParts` at every spacing step and the text scales
  0.75, 1 and 2, requires each part that pads one axis only to be named
  with its reason (a control or row whose `ControlSize` height centers
  the label, a mark in a line, text between gaps, a stack), and ties the
  unequal tier pairs to `unequal_container_paddings`;
  `themes/src/presets_tests.zig` holds every shipped design's table to
  those pairs at every step; `core/zui_design/audit_tests.zig` pins the
  finding.
- The parts that pad one axis only, buttons, fields, tabs, chips and
  rows among them, are not held to a ratio: their other axis is their
  height, which at compact leaves a 28-unit control about 2 units above
  and below its 24-unit line against 12 across, so holding them to a
  ratio would mean narrowing every control. The owner may want a rule
  for them too.
- `apps/review/src/describe.zig` gained the arm the new check needs; no
  snapshot there changed.
- Verified: `zig build check` in `core/`, `themes/` and `apps/review/`,
  `themes`' tests, the new tests in `core`, and `apps/review`'s
  `zig build test`. The tour's and `zui_widgets`' other tests, which a
  taller group box and command palette heading may move, are for the
  orchestrator's run.
