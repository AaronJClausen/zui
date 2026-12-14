## 11-polish:81-choice-by-count — A choice of few options is a segmented control

Many settings with two to four options are dropdowns. A choice should be
a segmented control unless it has five or more options, or labels too
long for the segments to fit, or segments that would look out of balance
beside narrower controls in the same place.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `zui_appearance`'s `segments`
  (`core/zui_appearance/zui_appearance.zig:467`) already chooses between
  `segmented` and `dropdown` by an `as_dropdown` it is passed.
- The tour writes its own: `settings.zig` uses `dropdown` for the
  scenario, speed, delivery and units (`:245`, `:253`, `:381`, `:431`)
  and `segmented` for others.

**Plan.**

- **A rule, once:** a `choice` in `zui_widgets` that draws a segmented
  control for four options or fewer whose labels fit at their measured
  width, and a dropdown otherwise; whether five or six is the limit, the
  owner decides in the review. Beside siblings that are all narrower, it
  is a dropdown, unless those siblings break the rule themselves.
- **Use it** in `zui_appearance` and through the tour, the template's
  parts and the guides in `plugins/zui/`.

**Done when.**

- [ ] tests of `choice` at each count, at long labels and in a narrow
  column
- [ ] no screen of the tour shows a dropdown of four options or fewer
  that fit as segments
- [ ] the guides name `choice` where they name either control

**Waits for** `11-polish:79-steady-dropdown-width`.

**Spec.** §19.2, §19.17.

**Status.** Not started.
