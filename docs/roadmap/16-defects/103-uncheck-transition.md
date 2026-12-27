## 16-defects:103-uncheck-transition — A toggle turns off as smoothly as it turns on

A checkbox's mark grows in and vanishes at once. Every toggle moves both
ways, at the pace and in the style the user's motion settings give.

**Where it is wrong.** At the source, `zui_widgets`; the dues
statement's own toggle is a call site.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- **Checkbox:** the mark tweens in (`checkbox` in
  `core/zui_widgets/zui_widgets.zig`); unchecked, it is not declared and
  its state is reset with a duration of 0 (its `else` branch). The box's
  fill changes at once, both ways (`.checkbox_box_checked` against
  `.checkbox_box`).
- **Filter chip:** the same (`chip_check`).
- **Switch:** the thumb springs both ways, and the track's color snaps
  (`toggle`).
- **Radio:** no motion either way (`radioGroup`).
- The `toggle` in `apps/tour/src/screens/dues_statement.zig` snaps.
- The checkbox test in `core/zui_widgets/inputs_tests.zig` pins the
  mark's instant removal, and SPEC.md §19.2 says only that it grows in.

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

- [x] a test finds each control partway after it turns off, and at rest
  after its duration
- [x] with reduced motion `all`, or the motion style `none`, each lands
  in one frame
- [x] an idle control asks for no frame
- [ ] the owner's look

**Waits for** nothing.

**Spec.** §19.2, §19.9.

**Status.** Built; the owner's look remains. The checkbox, the chip, the
radio option and the switch each animate one value from 0 to 1 both ways
(`blendedStyle` in `zui_widgets`): `motion.check` for the first three,
the thumb's spring for the switch. The mark, check or dot is declared
while the value is above 0, and the fill, border (its width too, for the
radio's ring) and, for the chip, the text color mix by it between the
two styles of the state the control is in, so hover and focus answer at
once; a style is returned as it is at 0 and at 1, so a resting control
draws exactly its designed colors. The radio's circle gained
`motion.check` in the skin. The dues statement's own switch springs its
thumb and mixes its track and thumb colors through `zui.motion.spring`
and `tokens.motion.toggle`. SPEC.md §19.2 says both ways; §19.9 did not
name the toggles. Tests in `inputs_tests.zig` find each control partway
after it turns off and at rest after, land in one frame under reduced
motion (the checkbox and the switch also under the motion style `none`),
and find `nextFrame` at `.on_event` once settled. The old checkbox
test's instant removal now asserts the shrinking; the toggle test finds
the thumb by size, not color, since its color mixes. Not run here: the
tour's tests, the widget and design sweeps, `zig build gate`, and the
native smoke.
