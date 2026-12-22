## 11-polish:72-surface-kinds — Surfaces by depth, tint, strength and material

A surface is described by what it is for, and its color follows: how far
it stands from the page, what it is tinted with, and how strongly. Two
needs no role meets today, a window's chrome and a list's alternate
rows, gain roles.

**Grounding** (at `6388ef5`).

- **A flat list.** `ColorRole` (`core/src/design.zig:11`) names six
  surfaces and ten fills, each a lightness of its own in each scheme
  (`core/zui_design/palette.zig:289`). Nothing says that
  `surface_raised` is one step above `surface`, or what two steps above
  would be.
- **Chrome has no role.** The tour draws its title bar, rail and strips
  on `surface` behind a line of `outline_muted`
  (`apps/tour/src/tour.zig:540`, `:736`, `:773`, `:802`), and a
  toolbar's and a table header's parts are on `surface` too
  (`core/zui_widgets/zui_widgets.zig:2662`, `:2605`), the color of the
  content beside them.
- **A table has no alternate rows** (`:2616`).
- **`surface_sunken` serves unrelated parts:** a dropdown, the tabs'
  groove, a segmented control, a skeleton, a status bar and a keycap
  among more than a dozen (`:2348`, `:2382`, `:2431`, `:2581`, `:2664`,
  `:2688`).
- **An application's own role takes a built-in role's color**
  (`core/zui_design/palette.zig:211`), so it cannot ask for a depth or a
  tint of its own.
- **`on_surface` is checked on five surfaces** (SPEC.md §18.4,
  `core/zui_design/contrast.zig:126`).

**Plan.**

- **The kind.** A surface's depth, from sunken through the page to the
  steps above it; its tint, neutral, the accent, a status or a category;
  and its strength, a subtle container or a solid fill. Its material is
  `11-polish:73-translucent-surfaces`'s. The rules of
  `11-polish:66-colors-from-bases` take a kind and give its color and
  the text of each emphasis on it.
- **The roles are names for kinds,** in a table of SPEC.md §18.1, and
  each resolves to the color it has today.
- **Two roles join them,** under the names the spec gives them: a
  window's chrome, a step from the page for a title bar, a rail or a
  toolbar; and a list's alternate rows, less than a step. `on_surface`
  is checked on both.
- **A kind no role names.** The tokens hold a color for each depth, tint
  and strength, with the text on it, resolved with the rest, so a
  component of an application's asks for one as a plain value; one of
  its extra roles may declare a kind in place of a pair.
- **The widgets and the tour.** A table takes an option for alternate
  rows; a toolbar and a status bar are on chrome; the tour's title bar,
  rail and strips are too.

**As the spec gives it** (SPEC.md §18.1, §18.2, §18.9, §18.12, written
by `11-polish:64-appearance-in-spec`):

- **The kind** is `zui.design.SurfaceKind`, a `Depth` (`sunken`, `page`,
  `surface`, `raised`, `overlay`) or a `Tinted`, a `Tint` (`neutral`,
  the accent, a status or a `Category`) at a `Strength` (`faint`,
  `subtle`, `strong`, `solid`); text on it is an `Emphasis`, `regular`,
  `muted` or `accent`. The material is the design's, by role,
  `11-polish:73-translucent-surfaces`'.
- **The two roles** are `surface_chrome` and `surface_alternate`. Chrome
  is at the page's depth, not a step from it: a step from the content on
  `surface`, and apart from the `surface_sunken` grooves of the controls
  a toolbar holds, which a step below the page would have matched.
  Alternate rows are neutral `faint`, half a step from `surface` toward
  its text, so they show at both ends of contrast and where white stops
  the depths.
- **A kind no role names** is read as `tokens.kind(kind)` from
  `Tokens.kinds`, and an extra role declares one in `zuiKinds`, its
  three messages, and the pair-or-kind rule, in §18.12.

**Done when.**

- [x] in every scheme and at both ends of contrast, the neutral kinds
  are in the order of their depth, each a step from the next or, where
  white stops it, told apart by its rim
- [x] text of each emphasis meets its target on every kind, the two new
  roles among them, at comptime for every shipped design
- [x] every role of today resolves to the color it had
- [x] a table draws alternate rows, and the tour's rail and title bar
  are on chrome, with the audit clean; the permutations whose drawing
  changed are judged again in the review
- [x] an extra role that declares a kind takes that kind's color, and a
  kind out of range fails to compile with its message pinned
- [x] `counts` stay within 2% of the parent commit

**Waits for** `11-polish:66-colors-from-bases`.

**Spec.** §18.1, §18.2, §18.4, §18.9, §18.12, §19.2.

**Status.** Done. The owner reviewed the 16 permutations on 2026-12-18
and accepted 15. Flagged: `Table/alternate_rows` in dark, high contrast,
compact, 200% text and right to left, whose alternate rows cannot be
told from the others on black, the same image as `plain` there. Next:
alternate rows that show at high contrast, and the permutation judged
again. The same permutations, `plain` among them, clip the Size column
at the leading edge and lay the horizontal scrollbar over the last row,
which the kinds did not cause. Every other box holds. Built:
`SurfaceKind`, `Depth`, `Tinted`, `Tint`, `Strength` and `Emphasis` in
the core, `surface_chrome` and `surface_alternate`, `Tokens.kinds` and
`tokens.kind`, each kind and its text resolved by
`core/zui_design/kinds.zig`, and `zuiKinds` with its three messages
pinned. Every shipped design's every role of today, in every scheme and
at both contrasts, resolves to the color it had (`themes`' recorded
colors, the default's approved colors and every presets hash, keyed on
the roles before the kinds); its neutral kinds lie in the order of their
depth, equal only at white where the rim tells them apart, and every
emphasis meets its target on every kind (`themes`' `expectTheKinds`, and
the comptime resolve of each). A toolbar and a status bar are on chrome,
a table takes `alternate_rows`, and the tour's title bar, rail and
strips are on chrome, the tour's audit clean and every `glance`
permutation passing it. The 16 permutations whose drawing changed, none
with a stored verdict, are `zui_widgets_data.previews.Toolbar` (`roomy`
in five axes, `overflowing` in two), `StatusBar` (`short` in five,
`busy` in two) and the new `Table/alternate_rows` (two). The test card
keeps today's 36 swatches, the new two left to
`11-polish:76-card-surface-roles`. `counts` are unchanged, every
scenario +0.00% against `2d50c76`. Since: alternate rows at dark high
contrast are placed 0.055 above `surface` in OKLab lightness, not 0.02,
so on black they stand about 1.054:1 from it, where they stood about
1.017:1: the default's are `0a0c10` on a `surface` of `020305`, where
they were `040608`; every other scheme's colors are as they were, and no
recorded color or presets hash moved, since both leave out the roles the
kinds added. A test of `themes` pins, for the default and every shipped
design in light and dark, that alternate rows stand at least as far from
`surface` in WCAG 2's ratio at high contrast as at normal, and one of
`zui_design` the same for the default; every emphasis still meets its
target on them. At dark high contrast they now stand farther from
`surface` than `surface_raised` does, about 1.035:1, so SPEC.md §18.9's
"less than the step between two depths" holds there no more. Between the
dial's ends the ratio dips a little below normal's near it, 1.042:1
against 1.044:1 at 0.1. The owner accepted `Table/alternate_rows` there
on 2026-12-21. `counts` unchanged against `41105a3e`, every scenario of
core and draw +0.00%.
