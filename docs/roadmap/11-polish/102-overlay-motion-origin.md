## 11-polish:102-overlay-motion-origin — An overlay grows from the corner it is anchored to

When motion is on, a menu, a dropdown's list, a popover or a context
menu grows into view from the corner it is anchored to, in every
placement, anchoring and reading direction.

**Grounding** (at `41105a3e`). The owner asked for it on 2026-12-21,
when accepting `16-defects:84-mirrored-tour`'s right-to-left placement.
Overlays scale in about `placed.origin` through `overlayEffects`
(`core/zui_widgets/zui_widgets.zig:6076`, `:6277`, `:6456`, `:7536`).
`placeBeside` sets the origin from the panel's attach point (`:7435`)
and `placeAtPoint` from its corner (`:7494`); `Beside.unmirrored`
reflects the anchor and the offsets but passes the origin on as it was
(`:7373`), which is the first place to check.

**Done when.**

- [x] a test finds, for every placement, alignment and reading
  direction, the scale's origin at the corner or edge point of the
  overlay that touches its anchor
- [ ] the owner's look at the overlays opening, in the tour, both ways

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Built: a menu, a popover, a tooltip and a context menu
already grew from the point of their edge that meets their anchor in
both directions, the origin being a fraction of the panel as painted,
which mirroring does not reflect, so `Beside.unmirrored` rightly keeps
it; a dropdown's list did not grow at all, and now enters through
`dropdown_popup`'s motion, sliding down and growing from its top start
corner (`declarePopup`). Two tests in
`core/zui_widgets/overlays_tests.zig` pin it: "a menu, a dropdown's
list, a popover and a tooltip grow from the point of their edge that
meets their opener, in every placement and direction" (every
`Placement`, start and centred alignment, both reading directions) and
"a context menu grows from its corner at the pointer, whichever way it
opens, in both directions"; reflecting the origin in `unmirrored` fails
both. Waiting on the owner: the menus, popovers, tooltips, context menus
and dropdown lists opening in the tour, left to right and right to left.
