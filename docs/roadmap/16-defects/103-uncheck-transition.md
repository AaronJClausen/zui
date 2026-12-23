## 16-defects:103-uncheck-transition — A toggle turns off as smoothly as it turns on

A checkbox's mark grows in and vanishes at once. Every toggle moves both
ways, at the pace and in the style the user's motion settings give.

**Where it is wrong.** At the source, `zui_widgets`; the dues
statement's own toggle is a call site.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- **Checkbox:** the mark tweens in
  (`core/zui_widgets/zui_widgets.zig:3815`); unchecked, it is not
  declared and its state is reset with a duration of 0 (`:3820`). The
  box's fill changes at once, both ways (`:3796`).
- **Filter chip:** the same (`:6093`).
- **Switch:** the thumb springs both ways, and the track's color snaps
  (`:6143`).
- **Radio:** no motion either way (`:5519`).
- `apps/tour/src/screens/dues_statement.zig:288` snaps.
- `core/zui_widgets/inputs_tests.zig:533` pins the mark's instant
  removal, and SPEC.md §19.2 says only that it grows in.

**Plan.**

- One value from 0 to 1 for each toggle, animated both ways with the
  part's own motion, and the mark declared while it is above 0.
- The fill and the border mix by the same value; otherwise a leaving
  mark is drawn in `on_accent` over the plain surface and cannot be
  seen.
- The same for the chip, the radio's dot and ring, the switch's track
  and the dues toggle.
- `Tokens.motion` stays the only source of time, so the motion style and
  reduced motion apply with nothing added.

**Done when.**

- [ ] a test finds each control partway after it turns off, and at rest
  after its duration
- [ ] with reduced motion `all`, or the motion style `none`, each lands
  in one frame
- [ ] an idle control asks for no frame
- [ ] the owner's look

**Waits for** nothing.

**Spec.** §19.2, §19.9.

**Status.** Not started.
