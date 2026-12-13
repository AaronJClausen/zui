## 16-defects:65-widget-shared-rules — The widget modules share their focus, rows and keys

The focus ring's helpers are written three times, the virtual-row
window, `actionSteps` and `keyboard_scroll_step` twice, and the roving
choice of `tabs`, `segmented` and `radioGroup` three times; no test
presses their keys.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
finding 3: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's finding 3.

**Plan.** Items 08 to 10 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, in their
order, each a commit.

**Done when.**

- [ ] tests of the choices' keys and of paging pass before and after
- [ ] each rule is written once in `zui_widgets`, behaviour unchanged
  (the owner's decision of 2026-12-13)
- [ ] `zig build test-unit-2` and `test-compile-errors` pass in `core/`,
  and the review finds no changed permutation

**Waits for** nothing.

**Spec.** §18.

**Status.** In progress: items 08 and 09 of the plan landed in the
orchestrated run of 2026-12-13 (tests pinning the keys, paging, focus
ring and scrim; `zui_widgets` holding `decorationOf`, `focusShown`,
`singleLine`, `faded`, `visibleRows`, `actionSteps`,
`keyboard_scroll_step`, `page_share` and `ItemSource`, the data and
views copies gone). Next: item 10, the roving choice and the overlay
entrance.
