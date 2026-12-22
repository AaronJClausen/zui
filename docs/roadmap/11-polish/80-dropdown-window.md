## 11-polish:80-dropdown-window — A dropdown whose field is a window onto its options

An experiment: a style of dropdown in which the field is a window, and
opening it shows the options as one column sliding behind that window,
the selected option in it, so choosing another slides the column until
it sits there, with smooth slide and fade transitions.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14; the line rechecked at `d785de22`).

- `dropdown` (`core/zui_widgets/zui_widgets.zig:4328`) opens a popup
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

**Status.** Built; waiting on the owner: the look of the column's motion
in the review's `SlidingColumn` previews and a `.window` dropdown. On
2026-12-18 the owner tried the three treatments in the review and kept
all three, since a treatment costs one switch for each of at most five
rows while the column is open and no layout. Built since, as that review
asked: `drum` is the default `ColumnTreatment` of `DropdownOptions`,
`DropdownEnumOptions` and `SlidingColumnOptions`; the wheel moves the
column one option a notch, however far the notch travels (a touchpad one
a half row of its travel, at most one a frame), and never leaves it
between options; a click on a row, a key or a notch slides the column to
the new option, and a drag let go between options eases to the nearest,
all through the motion of `dropdown_option`, which the design skin gives
`Tokens.motion.reorder` (an item of a list moving to its new place,
`standard` pace), its curve the treatment's, and all land at once under
reduced motion or with motion off. The column's state grows by one
`f32`, the wheel's travel since its last notch. Built before:
`DropdownOptions.style` (and `DropdownEnumOptions.style`) is `.list` or
`.window`; `.window` opens `slidingColumn`, a reusable `zui_widgets`
function over `*usize` and labels that `11-polish:89-time-entry`'s
`.columns` calls, floating over the field with up to two rows either
side (fewer, then a list, where the screen has no room). The keys, the
wheel and a drag (with `features.gestures`) slide it, Enter, Space or a
click chooses, and Escape closes. Rows fade under a veil of the popup's
surface, so the contrast audit reads their labels as designed. The three
treatments, `ColumnTreatment` `fade`, `drum` and `band`, are the
review's `zui_widgets.previews.SlidingColumn` previews of those names.
Fifteen `Driver` tests in `core/zui_widgets/inputs_tests.zig` cover
opening, keys, the wheel, a slow drag, a click on a row, Escape, each
edge, a three-row window, each treatment's fade, the drum's overshoot,
every treatment landing at once under reduced motion for a click, a key,
a notch and a drag, a notch moving one option however far it travels,
the column between options halfway through the motion and on the option
at its end for a click, a key and a notch, a released drag easing to the
nearest option, and `drum` the default.
