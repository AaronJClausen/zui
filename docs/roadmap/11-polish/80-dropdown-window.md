## 11-polish:80-dropdown-window — A dropdown whose field is a window onto its options

An experiment: a style of dropdown in which the field is a window, and
opening it shows the options as one column sliding behind that window,
the selected option in it, so choosing another slides the column until
it sits there, with smooth slide and fade transitions.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `dropdown` (`core/zui_widgets/zui_widgets.zig:4270`) opens a popup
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

- [x] `Driver` tests cover opening, moving by key, wheel and drag,
  choosing, escaping, and opening near each edge of the window
- [x] the owner has chosen a treatment in the review
- [x] under reduced motion it moves at once

**Waits for** `11-polish:79-steady-dropdown-width`.

**Spec.** §19.2, §19.9.

**Status.** In progress. On 2026-12-18 the owner tried the three
treatments in the review and kept all three, since a treatment costs one
switch for each of at most five rows while the column is open and no
layout, with `drum` the default. Next, from the same review: the wheel
moves one option a notch and lands on it; a click, a key or a wheel
notch moves the column to the new option over the time and curve of the
application's motion (`11-polish:90-motion-feel`), at once with motion
off; and a released drag eases to the nearest option on the same motion
rather than snapping; then `drum` as the default, and the owner's look
again. Built so far: `DropdownOptions.style` (and
`DropdownEnumOptions.style`) is `.list` or `.window`; `.window` opens
`slidingColumn`, a reusable `zui_widgets` function over `*usize` and
labels that `11-polish:89-time-entry`'s `.columns` can call, floating
over the field with up to two rows either side (fewer, then a list,
where the screen has no room). The keys, the wheel and a drag (with
`features.gestures`) slide it, it rests on an option through
`dropdown_popup`'s motion, now `Tokens.motion.popover_enter`, Enter,
Space or a click chooses, and Escape closes. Rows fade under a veil of
the popup's surface, so the contrast audit reads their labels as
designed. The three treatments, `ColumnTreatment` `fade`, `drum` and
`band`, are the review's `zui_widgets.previews.SlidingColumn` previews
of those names; the owner picks one (or keeps the option), and the
others go. Ten `Driver` tests in `core/zui_widgets/inputs_tests.zig`
cover opening, keys, the wheel, a slow drag, a click on a row, Escape,
each edge, a three-row window, each treatment's fade, the drum's
overshoot and every treatment landing at once under reduced motion.
