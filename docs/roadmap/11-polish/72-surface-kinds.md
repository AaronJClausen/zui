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
  (`apps/tour/src/tour.zig:644`, `:849`, `:890`, `:924`), and a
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

**Done when.**

- [ ] in every scheme and at both ends of contrast, the neutral kinds
  are in the order of their depth, each a step from the next or, where
  white stops it, told apart by its rim
- [ ] text of each emphasis meets its target on every kind, the two new
  roles among them, at comptime for every shipped design
- [ ] every role of today resolves to the color it had
- [ ] a table draws alternate rows, and the tour's rail and title bar
  are on chrome, with the audit clean; the permutations whose drawing
  changed are judged again in the review
- [ ] an extra role that declares a kind takes that kind's color, and a
  kind out of range fails to compile with its message pinned
- [ ] `counts` stay within 2% of the parent commit

**Waits for** `11-polish:66-colors-from-bases`.

**Spec.** §18.1, §18.2, §18.4, §19.2.

**Status.** Not started.
