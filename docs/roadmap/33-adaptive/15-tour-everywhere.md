## 33-adaptive:15-tour-everywhere — The tour on every device

The whole tour, and a new application, are good on every device without
code for each.

**Grounding** (at `cd746798`).

- By now the tour's screens for `browse`, `document`, `canvas` and
  `dashboard` are on the shell; the rest, and the template, are not.

**Plan.** Move the remaining screens and the template project to the
shell; remove every breakpoint the tour holds. A guide in `docs/` shows
an application declared once and what it becomes on each device, when to
choose each strategy, and how to take over by hand.

**Done when.**

- [ ] every screen passes every profile of the device lab
- [ ] no screen of the tour names a window size or a device
- [ ] the template adapts with no code beyond its destinations and panes

**Waits for** `33-adaptive:09-steady-route`,
`33-adaptive:11-short-windows`, `33-adaptive:13-open-beside`,
`33-adaptive:14-folds`.

**Spec.** §19; the section on `zui_adaptive`.

**Status.** Not started.
