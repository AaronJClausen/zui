## 11-polish:69-border-width — Border width as a factor

The width of every outline is a factor a design presets and a user sets,
down to none, while an edge that shows a state keeps at least 1.

**Grounding** (at `aafbda7`).

- **The token exists and is a constant.** `zui_design.outline_width` is
  1 (`core/zui_design/zui_design.zig:394`), written to
  `Tokens.outline_width` (`:265`, `core/src/design.zig:829`), which
  every part's outline is drawn at (`core/src/design.zig:921`) and every
  elevation's rim (`core/zui_widgets/zui_widgets.zig:1657`, `:1731`).
  Neither a design nor a user changes it, though `Factors.border_width`
  is declared (`core/src/design.zig:146`) and described in
  `zui_design.settings` (`core/zui_design/settings.zig:105`).
- **The focus ring is 2 wide, 2 outside the part's edge**
  (`core/zui_design/zui_design.zig:396`, `:399`).
- **The widgets keep widths of their own:** a checkbox's 1.5
  (`core/zui_widgets/zui_widgets.zig:1823`), a slider thumb's 2
  (`:1828`), a text field's in error 2 (`:1834`), a divider's 1
  (`:1884`), the calendar's ring round today 1 (`:1954`), a drop zone's
  1.5 and 2 (`:1955-1956`), a selected node's 2 (`:1977`) and the
  minimap's viewport's 1.5 (`:1981`).
- **The tour writes 1** for the lines of its title bar, rail and strips
  (`apps/tour/src/tour.zig:651`, `:856`, `:897`, `:931`).
- **Which outlines show a state is already known.** `outline` has a
  contrast target and `outline_muted` has none (SPEC.md §18.4,
  `core/zui_design/contrast.zig:88`).

**Plan.**

- **The factor** `border_width`, in the steps SPEC.md §18 gives it, from
  none to 2, in `Factors` and so in every design's presets, with its
  description in `zui_design.settings`.
- **Two widths in the tokens.** `Tokens.outline_width` is the factor: an
  `outline_muted` edge, a rim and a divider follow it down to none. An
  outline whose role has a contrast target is drawn at the wider of it
  and 1.
- **The focus ring** is the wider of 2 and the border and 1 more, so it
  never reads as a border. Its offset stays.
- **High contrast** draws no outline narrower than 1, whatever the
  factor.
- **The widgets' widths** become multiples of the token, each keeping
  the ratio it has at 1, and the tour's lines read the token.
- **The review** gains the factor as an axis.

**As the spec gives it** (SPEC.md §18.1, §18.7, §18.8, written by
`11-polish:64-appearance-in-spec`): `zui.design.BorderWidth` is `none`
0, `thin` 1, `medium` 1.5 and `thick` 2, `thin` today's. The tokens'
second width is `state_outline_width`, the wider of the factor and 1;
the focus ring is the wider of 2 and `state_outline_width` + 1 (2, 2,
2.5 and 3). Contrast reaches it in proportion: at a contrast of c every
outline is at least c wide, so at 1 none is narrower than 1; until
`11-polish:70-contrast-dial`, at `high` contrast. The review's axis
`border_width` is `none`, `thin` and `thick`, written into every stored
key as `border_width=thin` after `corners=`.

**Done when.**

- [ ] at a width of 1 every shipped design's commands are what they
  were: the review's hashes do not change
- [ ] at none, no `outline_muted` border, rim or divider is emitted, and
  a text field's and a checkbox's edge is 1 wide, in tests of
  `core/zui_widgets/`
- [ ] at every step the focus ring is wider than the outline it is drawn
  in place of, and at high contrast every outline is at least 1 wide
- [ ] no border's width in `core/zui_widgets/`,
  `core/zui_widgets_data/`, `core/zui_widgets_views/` or
  `apps/tour/src/tour.zig` is a number that does not come from the token
- [ ] the audit is clean for every component's `glance` permutations at
  each step, and `counts` stay within 2% of the parent commit

**Waits for** `11-polish:65-factors-and-presets`.

**Spec.** §18.1, §18.2, §18.4, §18.5, §18.7, §18.8.

**Status.** Done. `zui_design.borderWidthsOf` makes the table's widths
of `border_width`, high contrast holding `outline_width` at 1 or more,
and `resolve` writes them to `Tokens.outline_width`, the new
`Tokens.state_outline_width` and `focus_ring_width`, the offset staying
2\. `Tokens.look` draws an outline in `outline_muted` or `rim` at
`outline_width`, any other at `state_outline_width`, and gives no border
at 0. In `zui_widgets` every border width is a multiple of a token
(`*_border_in_state_outlines`, `surface_ring_in_outlines`,
`split_divider_active_in_state_outlines`), dividers and separators are
`outline_width` thick, the calendar's ring round today is its look's,
and a chart's grid, a tick, a sparkline's baseline and the gamut's edge
keep `data_guide_thickness`, 1, as lines of data; `zui_widgets_data` and
`zui_widgets_views` read those styles and needed no edit. The tour's
title bar, rail and strips read `outline_width`, its focus rings
`focus_ring_width`, the diagnostics badge `state_outline_width`. The
review's `border_width` axis is `none`, `thin` and `thick`, after
`corners`, every key in `apps/review/snapshots/session.verdicts.zon` and
the README rewritten with `border_width=thin` and every hash unchanged,
the report's image names moving with their keys; `pairs` grows by one
permutation. Tests: the table, the ring wider than the outline it
replaces at every step and every outline at least 1 at high contrast
(`zui_design`); a muted outline at the outline's width, a state outline
at the state's, none at 0 (core); at `none`, no muted edge, rim or
divider in any part and state of the design skin, a checkbox's edge 1.5
and a text field's in error 2, and at `thick` every border but a
selected radio's and swatch's ring twice `thin`'s
(`core/zui_widgets/tests.zig`); and every component's `glance`
permutations audit clean in zui's default and every `zui_themes` design
at `none`, `thin` and `thick` (`apps/review`). `counts` are unchanged,
every scenario +0.00% against `aafbda7`.

**Changes.** Which outlines show a state: the plan took them to be the
roles with a contrast target, `outline` and `focus`, but a selected
radio's ring (`accent`), a selected swatch's and node's (`on_surface`),
the calendar's today and a drop zone mark a state in roles with no
target and would vanish at none. Every outline but `outline_muted` and
`rim` is drawn at `state_outline_width`, and SPEC.md §18.7 says so. A
text field has no edge at rest in zui's default (a sunken surface, its
muted hover edge vanishing at none), so the test holds its edge in error
at 2 and a checkbox's at 1.5, its ratio kept. A selected radio's ring is
its border and 4 more, the dot it leaves, rather than 5.5 times the
token, which would fill the circle at `thick`.
