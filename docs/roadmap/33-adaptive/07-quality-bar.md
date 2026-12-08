## 33-adaptive:07-quality-bar — The quality bar: two screens rebuilt

Two of the tour's screens show whether the shell is worth having, before
the components are changed for it.

**Grounding** (at `cd746798`).

- Manifests places its papers beside or beneath by a breakpoint at 1280
  units (`apps/tour/src/screens/manifests.zig:44`); Vessels is a list
  and its detail.

**Plan.** Rebuild Manifests and Vessels on the shell, with no size or
device named in their code. Show the owner each in the device lab, and
on a real phone and tablet through the web host, beside what they were.

**Done when.**

- [ ] fifty items flipped through in Manifests, by pointer and by touch,
  move the list by 0 units
- [ ] the two screens have less layout code than before, counted
- [ ] both pass the device lab in the `desktop` and `touch` profiles
- [ ] the owner judges them better than before. If not, the stage stops
  here and is reconsidered, and nothing after this item is started

**Waits for** `33-adaptive:06-device-lab`.

**Spec.** The section on `zui_adaptive`.

**Status.** Not started.
