## 11-polish:93-toast-stack — Stacked toasts share one width and spread out on hover

Toasts stacked at the bottom of the window are each as wide as their own
message, so the stack's edges step in and out: a wide toast in front, a
narrow one behind it, a middling one behind that. The toasts behind only
say that more is waiting, so their own widths tell the reader nothing.

**Grounding** (at `906fd4b8`, from the owner's review of
`zui_widgets.previews.Toasts`' `stacked` permutations on 2026-12-18).

- `toasts` (`core/zui_widgets/zui_widgets.zig:6599`) declares up to
  `toasts_shown_most` toasts, each by `declareToast`, floating from the
  window's bottom center and offset upward by its depth times the
  stack's `gap`, scaled by `look.scale` to the power of its depth where
  the renderer draws transforms.
- Each toast's width is `.fitBetween(0, …)` its content, at most the
  toast's `size[0]` and the viewport less its margins.
- Hovering any toast already pauses every toast's timer (`held`); it
  changes nothing drawn.

**Plan.**

- **One width for the stack,** an option of `toasts`: the widest shown
  toast's content width, so the front and the ones behind it line up; or
  a fixed width, the toast's `size[0]` within the viewport, whatever the
  content. Which is the default is the owner's to choose on review.
- **Spread on hover.** While the pointer is over the stack, or a toast's
  action has focus, the toasts behind slide up to their full size and
  stand one above another with the stack's `gap`, each readable and each
  hit where it is drawn; they settle back when the pointer leaves, on
  the design's motion, and at once under reduced motion.
- A frame the stack does not change costs no more than today's.

**Done when.**

- [ ] stacked toasts of different message lengths draw at one width in
  both modes, pinned by a test in `core/zui_widgets/feedback_tests.zig`
- [ ] hovering the stack spreads it, every toast's message and action
  shown and hit where drawn, and leaving it settles it, by a
  `zui_testing` test of the pointer
- [ ] `Toasts`' `stacked` permutations, in both modes, approved by the
  owner in the review, and the default chosen
- [x] `counts` within 2% of the parent commit

**Waits for** nothing.

**Spec.** §19.2.

**Status.** Built: `toastsWith` and `ToastsOptions.width`
(`ToastStackWidth`: `.widest`, the default, measured in the same frame
from each shown toast's icon, message and action; or `.fixed`, the
toast's `size[0]` within the viewport), each toast fixed at the stack's
width with its action at the trailing end; `toasts` keeps its signature
and takes the defaults. Hovering a toast or the area the spread stack
covers, or focus on a toast's action, springs the stack open on the
toast's motion (at once under reduced motion): each toast behind rises
by the heights of those in front plus the stack's `gap`, at full scale,
and settles back when the pointer leaves. Pinned by three tests in
`core/zui_widgets/feedback_tests.zig` (one width in both modes; hover
spreads, every message and action drawn and hit where drawn, leaving
settles; focus spreads, reduced motion at once). The preview `Toasts`
gains `stacked_fixed_width` beside `stacked`. Waiting on the owner: the
`Toasts` `stacked` and `stacked_fixed_width` permutations in both modes,
and which width is the default (`.widest` for now). `counts` unchanged
against `41105a3e`, every scenario of core and draw +0.00%.
