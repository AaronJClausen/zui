## 16-defects:104-checkbox-check — A checked box shows a check

A checked checkbox holds a small filled shape, which reads as a radio
button. It holds a check; a filled dot is a radio button's alone.

**Where it is wrong.** At the source, `zui_widgets`.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- The mark was a filled square of 0.45 of the box with corners of 2 (the
  `.checkbox_mark` arm of `DesignSkin.zuiStyle`, `check_mark_share` and
  `check_mark_corner_radius`), so small that it looked like a dot.
- The filter chip draws the design's `check` icon (`chip`), and a radio
  is a widened ring that leaves a dot, which is right (`radio_circle`).
- `16-defects:89-menu-check-marks` gave menu items the `check` icon and
  recorded that the checkbox has none. No decision chose the square.

**Plan.**

- Draw the `check` icon through `Widgets.icon`, centered by its ink, in
  `on_accent`, sized to the box and growing by
  `16-defects:103-uncheck-transition`'s value.
- An indeterminate box, if one is added, takes a dash and not a dot.
- The approved images and the tests that read the square's side change.

**To settle.** What an application without the icon font draws: planned,
a check as a short path where the renderer draws paths and "✓"
elsewhere, as the widgets keep text fallbacks by the owner's choice of
2026-12-21. Keeping the square there costs nothing, and still looks like
a radio.

**Done when.**

- [x] a test finds a checked box drawing the check, and no filled shape
  in it, with the icon font and without
- [x] the mark stays inside the box and centered within half a pixel at
  every density and text scale
- [ ] the owner's look in the review

**Waits for** `16-defects:103-uncheck-transition`.

**Spec.** §18.2, §19.2.

**Status.** Code and tests done; the owner's look remains.

`checkbox` now draws its mark through `checkMark`, in `on_accent`, faded
by 03b's `grown` and scaled by it (a transform where the context draws
them, else the fade alone; the path's points shrink about its center).
The design's `check` icon is drawn through `iconCentered` when the skin
has the icon font. Without it the mark is a three-point stroked path
(round caps and joins, 0.14 of the mark's side) where
`Ui.RenderCommand.draws_paths` is true, so a context that only lowers
paths never gets a rectangle, and the skin's "✓" (`check_glyph`)
elsewhere. The `.checkbox_mark` part now gives an icon size (the box's
side less a tenth at each edge) and the glyph in place of a background;
no other skin in `themes/`, `apps/` or `examples/` names it. The path's
square is cut to a side that leaves a whole number of device steps on
each side in the box, so its ink centers exactly at every scale
(`sideCenteredIn`). The chip's check and the radio are unchanged, and an
indeterminate box is not built.

Tests: `inputs_tests.zig` has the checkbox's growth and fade tests
reading the mark's alpha, and two tests that sweep every spacing, text
scale (1 to 2) and device scale (1 to 2) over a context that draws
paths, one that only lowers them and one with no paths, with and without
the icon font: each finds the one check (icon glyph, path or "✓"), no
rectangle but the box, no `lowered` path and no missing icon, and the
check inside and centered within half a unit of the box (the
fixed-metrics test text measures "✓" as three letters, so that one is
checked up and down only). SPEC.md §19.2 describes the mark.

Remains: the approved images and snapshots of every screen with a
checked box change, for the orchestrator to regenerate and inspect; the
owner's look in the review, where the share (`check_mark_inset_share`,
`check_stroke_share`, `check_path_corners`) may be tuned; whether the
bundled fonts draw "✓" where a host renders the fallback has not been
looked at.
