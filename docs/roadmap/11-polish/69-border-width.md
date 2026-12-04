## 11-polish:69-border-width — Border width as a factor

The width of every outline is a factor a design presets and a user sets,
down to none, while an edge that shows a state keeps at least 1.

**Grounding** (at `6388ef5`).

- **The token exists and is a constant.** `zui_design.outline_width` is
  1 (`core/zui_design/zui_design.zig:304`), written to
  `Tokens.outline_width` (`:201`, `core/src/design.zig:647`), which
  every part's outline is drawn at (`core/src/design.zig:739`) and every
  elevation's rim (`core/zui_widgets/zui_widgets.zig:1657`, `:1731`).
  Neither a design nor a user changes it.
- **The focus ring is 2 wide, 2 outside the part's edge**
  (`core/zui_design/zui_design.zig:306`, `:309`).
- **The widgets keep widths of their own:** a checkbox's 1.5
  (`core/zui_widgets/zui_widgets.zig:1823`), a slider thumb's 2
  (`:1828`), a text field's in error 2 (`:1834`), a divider's 1
  (`:1884`), the calendar's ring round today 1 (`:1954`), a drop zone's
  1.5 and 2 (`:1955-1956`), a selected node's 2 (`:1977`) and the
  minimap's viewport's 1.5 (`:1981`).
- **The tour writes 1** for the lines of its title bar, rail and strips
  (`apps/tour/src/tour.zig:644`, `:849`, `:890`, `:924`).
- **Which outlines show a state is already known.** `outline` has a
  contrast target and `outline_muted` has none (SPEC.md §18.4,
  `core/zui_design/contrast.zig:71`).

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

**Status.** Not started.
