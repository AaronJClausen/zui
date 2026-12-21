## 11-polish:102-overlay-motion-origin — An overlay grows from the corner it is anchored to

When motion is on, a menu, a dropdown's list, a popover or a context
menu grows into view from the corner it is anchored to, in every
placement, anchoring and reading direction.

**Grounding** (at `d06ca42c`). The owner asked for it on 2026-12-21,
when accepting `16-defects:84-mirrored-tour`'s right-to-left placement.
Overlays scale in about `placed.origin` through `overlayEffects`
(`core/zui_widgets/zui_widgets.zig:6076`, `:6277`, `:6456`, `:7536`).
`placeBeside` sets the origin from the panel's attach point (`:7435`)
and `placeAtPoint` from its corner (`:7492`); `Beside.unmirrored`
reflects the anchor and the offsets but passes the origin on as it was
(`:7373`), which is the first place to check.

**Done when.**

- [ ] a test finds, for every placement, alignment and reading
  direction, the scale's origin at the corner or edge point of the
  overlay that touches its anchor
- [ ] the owner's look at the overlays opening, in the tour, both ways

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Not started.
