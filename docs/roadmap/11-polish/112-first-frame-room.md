## 11-polish:112-first-frame-room — A page opens in the arrangement it keeps

A page taller than its view, and the appearance panel in a narrow
window, are laid out right in the first frame they appear, not one frame
later.

**Grounding** (from `11-polish:95-shared-column-track`, measured on
2026-12-23 with the tour's fake renderer, opening Settings from the
dashboard in five window sizes).

- `scrollArea` (`core/zui_widgets/zui_widgets.zig`) adds its scrollbar's
  gutter only once `overflowOf` finds that the last frame overflowed, so
  a page that overflows is 24 units wider in its first frame. Appearance
  shows it at 1440 × 900, Accessibility and Developer in smaller
  windows; what grows on the page narrows with it.
- `zui_appearance`'s `rowWith` chooses whether a control sits beside or
  below its label from the row's and the control's rectangles in the
  last frame, so in a window 900 wide some controls move below their
  labels in the second.
- The control columns, which moved for the same reason, no longer do.

**Plan.** Weigh, by count and by eye, a gutter kept whether or not the
bar shows (as CSS's `scrollbar-gutter: stable`), one the layout decides
once heights are known, and a first frame laid out twice only where a
page's arrangement changed. The panel takes its rows' width from the
application, as `controlColumnWith` does, so its form is known in the
first frame.

**Done when.**

- [ ] a test opens each section of the tour's Settings in each window
  size and finds every element where the next frame leaves it
- [ ] `counts` within 2% of the parent commit

**Waits for** `11-polish:95-shared-column-track`.

**Spec.** §8.3, §19.2.

**Status.** Not started.
