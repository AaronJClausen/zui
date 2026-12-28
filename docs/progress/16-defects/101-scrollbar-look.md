## 16-defects:101-scrollbar-look — A scrollbar as wide as its thumb

The track is far wider than the thumb and lights up with it, and the bar
is gone before the eye finds it. The thumb alone is drawn, over the
content's edge, whose strip takes the pointer whether or not the thumb
shows; a finger's thumb turns into a handle to drag; and the bar stays
twice as long.

**Where it is wrong.** At the source, `scrollbar` and `scrollArea` in
`zui_widgets`, so every caller follows.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- The track is as wide as the pointer's target floor
  (`core/zui_widgets/zui_widgets.zig:1171`), 24 units and 44 for a
  coarse pointer. The thumb is 6, 8 or 10 by density (`:1741`) and 4
  wider while hovered or dragged, so at the regular density the track is
  three times the resting thumb and twice the hovered one.
- The track takes the hovered state with the thumb (`:5053`).
- It fades after `scrollbar_idle_seconds`, 0.8 (`:1994`).
- These are `11-polish:28-containers-and-navigation`'s values, in
  SPEC.md §19.2 and in
  `docs/plans/default-ui-designs/exports/zui-default-design.json`; the
  owner's review replaces them.

**Plan.** Chosen by the owner on 2026-12-27, over three rounds of a
trial application.

- **The strip.** 24 units over the content's edge take the pointer from
  the first frame, drawn or not, so the bar takes no space. A click
  pages, a held press pages on, and the thumb is dragged from anywhere
  across the strip; jumping to the click is an option.
- **The thumb alone is drawn,** no track: thin at rest, wider and darker
  in use. It stays 1.6 s before it fades.
- **Touch.** The thumb itself turns into a grab handle after two flicks,
  one element animated there and back, at once under reduced motion:
  small, in the bar's own gray, with an up and a down chevron, its
  target at least 44. The rule and its count are options.
- **A position label,** an option: above by default for a finger, beside
  by default for a mouse.
- **Ticks,** an option, which may take clicks.
- This one bar is every scroll area's, so there is no `narrow` look.
- A code view takes the room beside its lines from what the bar draws,
  `scrollbarRoom`, not from the strip's width.
- SPEC.md §18.5 and §19.2 and the design's export change with it.

**To settle.** Nothing here. What becomes of a control beneath the strip
is `11-polish:116-controls-under-scrollbar`; until then the strip wins.

**Done when.**

- [x] a test finds no track drawn and the thumb 4 units at rest and 8
  hovered and dragged, at every density
- [x] a test finds the thumb shown at 1.5 s and gone after its fade
- [x] a test finds the undrawn strip paging at a click, never pressing
  the row beneath, and the undrawn thumb dragged from anywhere across it
- [x] a test finds a finger's thumb turned into the handle and back
  through sizes between the two, and through none with reduced motion,
  its target 44 by 44
- [x] tests find the label inside the view at both ends and placed by
  the input, and ticks reached by a click, those drawn together in turn
- [x] a test finds a code view's lines ending where its bar is drawn
- [x] the owner's acceptance

**Waits for** nothing.

**Spec.** §18.5, §19.2.

**Status.** Built, in `core/zui_widgets/zui_widgets.zig`
(`ScrollbarOptions`, which `ScrollAreaOptions.scrollbar` takes too),
with its tests in `containers_tests.zig`. The owner accepted the trial
on 2026-12-27 with the settings it showed, asking for one change: a
finger's label that has no room above goes beside the handle, not below
it, where the hand would hide it. An application keeps the bar in sight
with `.shown = .always`.

*Chosen by the agents,* and in the trial the owner accepted but for the
last two:

- A finger's swipe along the strip scrolls the content; only the handle
  is dragged by a finger.
- A finger's tap on the strip pages even while no bar is drawn. The
  constant `finger_taps_page_while_bar_is_hidden` decides it, should it
  be the mouse's alone.
- A press held on the strip pages until the thumb is under the pointer.
- The strip wins over a control beneath it, a list's "+" button being
  the trial's, with no warning and no nudge.
- The label is off by default, and once turned on shows only while the
  thumb is dragged. Ticks are off by default, take clicks only when
  asked, and fade with the bar.
- One bar everywhere, the `narrow` look dropped.
- A finger's thumb is 4 units, as a mouse's at rest, where the trial
  drew 3; keyboard focus keeps the bar shown only where its ring shows,
  so a click in the area no longer keeps it.
- The up chevron is the design's `chevron_down` half turned, since
  `zui.design.Icon` has none; a context that draws no transforms shows
  the arrows instead.

*Measured.* `counts` of this and the twelve items built beside it,
against the tree before them: every scene within 1.07%, the most in the
smallest, 758 instructions where it ran 750.

*Controls beneath a strip,* for
`11-polish:116-controls-under-scrollbar`, found in the tour at 1440 ×
900, 1100 × 700 and 900 × 600. The first number is the control's width,
the second how much of it is covered. At 1440 × 900 there are none. No
panel, dialog or selection was opened, so what those hold is not listed.

| Where | Control | Width | Covered |
|---|---|---|---|
| the rail, every page | a page's row | 216 | 14 |
| Dashboard | Copy summary | 123 | 24 |
| Dashboard | the tide's chart | 398 | 10 |
| Handbook, 900 wide | a procedure's row | 310 | 24 |
| Settings, Developer | a switch, a button | 40, 110 | 8 |
| Settings, Simulation, 900 wide | Restart scenario, Scenario, Speed | 100, 132, 110 | 8 |
| Request a berth | Dangerous goods, Contact | 444 | 12 |
| Request a berth | Submit request | 127 | 12 |
| Request a berth, 900 wide | a radio, the tugs' slider, a stepper's + | 52, 128, 36 | 11, 7, 7 |
| Voyage plan | the speed chart | 301 | 24 |

Along the bottom, a table's sideways strip covers 24 of the height of
its last row in view, 44, in Vessels at both smaller sizes and in
Manifests at 900 × 600. There the containers' table is itself only 29
tall, so 5 units of its rows can be pressed; the table's strip was as
wide before this item, and the height is the page's
(`16-defects:102-scroll-areas`). The review scrolls only the scroll
area's own preview, which holds no control. Of zui's widgets, a table
still keeps 24 units beside its rows, so only that last row is covered,
and a code view's lines take no input.
