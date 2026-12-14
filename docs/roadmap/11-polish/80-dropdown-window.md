## 11-polish:80-dropdown-window — A dropdown whose field is a window onto its options

An experiment: a style of dropdown in which the field is a window, and
opening it shows the options as one column sliding behind that window,
the selected option in it, so choosing another slides the column until
it sits there, with smooth slide and fade transitions.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
2026-12-14).

- `dropdown` (`core/zui_widgets/zui_widgets.zig:4058`) opens a popup
  list attached under its field; `zui_motion` and the core's springs
  (`core/src/motion.zig`) give the movement, under reduced motion
  landing at once.

**Plan.**

- A `style` on `DropdownOptions`, the list as today or `.window`.
- In `.window`, the open list is placed so the selected option lies over
  the field, the options above and below fading out with distance; the
  pointer, the wheel and the arrow keys move the column, which springs
  to rest on an option; Enter or a click chooses.
- Try two or three treatments of the slide and fade in the review, and
  let the owner choose before the style is finished; where it fails near
  a screen's edge, it opens as a list.
- Its motion takes `11-polish:90-motion-feel`'s durations when that is
  built.

**Done when.**

- [ ] `Driver` tests cover opening, moving by key, wheel and drag,
  choosing, escaping, and opening near each edge of the window
- [ ] the owner has chosen a treatment in the review
- [ ] under reduced motion it moves at once

**Waits for** `11-polish:79-steady-dropdown-width`.

**Spec.** §19.2, §19.9.

**Status.** Not started.
