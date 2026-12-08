## 33-adaptive:06-device-lab — The device lab

A desktop window stands in for any device, and tests check an
application on all of them.

**Grounding** (at `cd746798`).

- The environment arrives as events in the frame record (SPEC.md §7.2),
  so a simulated device is a recording and needs no hardware.
- The review's axes (SPEC.md §18.8) have no device, and its audit checks
  targets, contrast and overlap but not insets, folds or movement.

**Plan.** Device profiles as data: phone, tablet, foldable, laptop,
ultrawide, short window, handheld, TV and terminal, each a size, scale,
insets, fold, pointing, distance and idiom. The review shows a component
or a screen in any of them, and steps through resizing, rotating,
folding and docking. `zui_testing` runs an application through every
profile and checks overflow, targets, what lies beneath insets or a
hinge, kept state, the steady place and the steady route. No vendor's
device is drawn or named.

**Done when.**

- [ ] each check finds a defect planted for it, and names the element
  and the profile
- [ ] the shell's own example passes in every profile
- [ ] the tests run headless in CI within its limits
- [ ] the documents say what a simulation cannot show: how it feels in
  the hand

**Waits for** `33-adaptive:05-shell`.

**Spec.** §18.8, §19.4.

**Status.** Not started.
