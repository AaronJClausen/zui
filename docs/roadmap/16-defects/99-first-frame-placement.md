## 16-defects:99-first-frame-placement — An overlay opens where it will stay

A popover, menu, tooltip or dropdown list appears in one place and jumps
to another a frame later, cutting its entrance short, each time it
opens. It is right in the first frame it is drawn.

**Where it is wrong.** At the source: a widget places a panel whose size
only the layout knows.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- `placeBeside` reads the panel's rectangle from the previous frame
  (`core/zui_widgets/zui_widgets.zig:7667`), which no panel has in the
  frame it opens. `sideThatFits` then takes whichever of the first two
  sides has more room, even where the side asked for would fit
  (`core/zui_widgets/zui_widgets.zig:7758`), and alignment, sliding and
  clamping are left out; the next frame does all of it.
- `placeAtPoint`, a context menu's, guesses by halves of the viewport in
  the same way (`core/zui_widgets/zui_widgets.zig:7815`).
- `entrance` (`core/zui_widgets/zui_widgets.zig:7872`) scales and slides
  a panel from the side it opens on. A change of side turns the slide
  and moves the scale's origin partway, which is the interruption seen.
- The layout has what is needed: `placeFloating`
  (`core/src/layout.zig:890`) knows the panel's size, its target's and
  the viewport's in the same frame.
- `11-polish:103-overlay-fallback-placement` set the order of fallbacks,
  which stays; its tests check where an overlay settles, not its first
  frame.
- SPEC.md §7.3 already plans the core flipping and sliding a popup by
  `adjust`, for `21-windowing:02-popup-surfaces`.

**Plan.**

- `Floating` takes an ordered list of sides, a margin and whether it may
  slide, and `placeFloating` chooses by the order of SPEC.md §19.2. It
  is the part of `adjust` that needs no window system, brought forward
  from `21-windowing:02-popup-surfaces` and written into SPEC.md §8.4
  first.
- The entrance's direction and origin follow the side the layout chose,
  resolved in emission.
- `placeBeside` and `placeAtPoint` are deleted for it, and every overlay
  moves: dropdown, tooltip, menus, popover, date and time pickers, a
  toolbar's overflow, breadcrumbs, the appearance pickers and the
  chart's tooltip.
- Not taken: hiding the first frame, which adds a frame to every opening
  and is still wrong on a resize; and declaring the frame twice, which
  doubles its work and can handle a click twice.

**Done when.**

- [ ] a test finds each overlay's side and place in its first frame
  equal to its settled ones, at each edge of the stage, in both
  directions and at text scales 1 and 2
- [ ] a test finds an entrance running from start to end without a
  change of direction
- [ ] no widget reads `rectOf` to place a floating panel
- [ ] `counts` within 2%, and frames with no floating element unchanged
- [ ] the owner's look

**Waits for** nothing.

**Spec.** §6.7, §7.3, §8.4, §19.2.

**Status.** Not started.
