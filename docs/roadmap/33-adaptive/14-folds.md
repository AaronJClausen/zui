## 33-adaptive:14-folds — Folds and postures

A foldable's hinge parts two panes, never a control.

**Grounding** (at `cd746798`).

- `33-adaptive:02-device-facts` reports the fold; browsers report it
  through the Viewport Segments and Device Posture APIs where they have
  them, and Android with `24-mobile:01-android`.

**Plan.** Arrangements for a fold down the middle, as a book, and across
it, as a laptop, with content above and controls below; dialogs and
sheets kept to one side. Folding and unfolding keep the user's place.

**Done when.**

- [ ] no control, text or sheet crosses the hinge in any of the lab's
  foldable profiles
- [ ] folding and unfolding keep scroll offsets, focus and drafts
- [ ] the item says whether it was tried on a real foldable

**Waits for** `33-adaptive:08-adaptive-components`.

**Spec.** §7.2; the section on `zui_adaptive`.

**Status.** Not started.
