## 11-polish:73-translucent-surfaces — Translucent and blurred surfaces, and their dial

A design says which of its surfaces may be translucent and blurred, a
user turns how much of that they see, and text stays readable over
whatever lies beneath.

**Grounding** (at `6388ef5`).

- **Only a scrim and a rim are translucent**
  (`core/zui_design/palette.zig:324-326`); every surface is opaque.
- **Reduced transparency is one switch,** which raises a translucent
  role's alpha to 0.85 (`:96`, `:122`) and that the tour offers as
  System, Off and On through `zui_appearance.needs`
  (`apps/tour/src/screens/settings.zig:39`).
- **Contrast ignores alpha** (`core/zui_design/contrast.zig:20`), so a
  translucent surface's text would be solved against a color that is
  never drawn.
- **A backdrop blur is an element's effect,** a radius and a tint
  (`core/src/style.zig:626-628`, `:803`), drawn as its tint alone by a
  renderer that does not blur (SPEC.md §13.3). A part's `Look` carries a
  `Decoration` and no effect (`core/src/design.zig:682`), so no part of
  `DesignSkin` can ask for one.
- **A window's material is the host's** (`core/src/host.zig:22`,
  `:42-45`), reported in `Environment.system_material`
  (`core/src/input.zig:335`), and no token names it.

**Plan.**

- **Material, a surface's fourth property:** opaque, translucent or
  blurred. A design says which kinds may be which, such as chrome and an
  overlay, with a blur's radius.
- **The dial.** `Preferences.transparency` is a number from 0, opaque,
  to 1, all the design allows. Following the system, it is 0 where the
  system asks for reduced transparency. At a contrast of 1 every surface
  is opaque.
- **Tokens.** A translucent kind's tint has the alpha the dial gives it,
  and a part's `Look` gains the backdrop blur of its surface, which
  `DesignSkin` declares. A renderer that does not blur draws the tint,
  so the tint alone must pass.
- **Solved against the worst backdrop.** Text on a translucent surface
  meets its target over the lightest and over the darkest color that may
  lie beneath it: any color of the palette within the window, and black
  and white where the window shows the system's material. The tint's
  alpha has the floor that makes that possible.
- **The window's material.** Where the host has one and the environment
  reports it, chrome shows it through.
- **The audit** measures text on a translucent surface as it is
  composited over what the frame paints beneath it.
- **The review's axis** `reduced_transparency` becomes the dial's two
  ends, its stored keys rewritten in place, and the dial is described in
  `zui_design.settings` as a range that follows the system.
- **Measured.** `counts` for a frame with no translucent surface, which
  must not change; the blur's own cost is its renderer's.

**As the spec gives it** (SPEC.md §18.3, §18.4, §18.8, §18.9, §18.12,
written by `11-polish:64-appearance-in-spec`): `zui.design.Material` is
`opaque`, `translucent` with its alpha, or `blurred` with its alpha and
radius, and `Design.materials` gives one to `chrome` and to `overlay`;
at a transparency of t and a contrast of c a translucent tint's alpha is
1 − (1 − alpha) × t × (1 − c), raised to the floor its text needs over
the worst backdrop; `Choices.transparency` is `?f32`, null 0 under the
system's reduced transparency and 1 otherwise, and
`Preferences.reduced_transparency` goes. The review's axis becomes
`transparency`, `opaque` and `translucent`, its keys rewritten in place
from `reduced_transparency=true` and `=false`. A material's alpha
outside 0 to 1, or a blur of radius 0, fails with §18.12's messages.

**Done when.**

- [x] at 0 every color is the opaque one it has today
- [x] at each of five values of the dial, text of each emphasis on each
  translucent kind meets its target composited over the lightest and
  over the darkest backdrop, for every shipped design
- [x] following a system that asks for reduced transparency it is 0, and
  at a contrast of 1 every surface is opaque
- [x] above 0, a menu, a popover and chrome declare a backdrop blur on a
  renderer that draws one, and their tint alone, listed as lowered, on
  one that does not, with the audit clean in both
- [ ] the review's verdicts load under their rewritten keys, and the
  permutations whose drawing changed are judged again
- [x] `counts` for the scenarios with no translucent surface are within
  2% of the parent commit

**Waits for** `11-polish:65-factors-and-presets`,
`11-polish:72-surface-kinds`.

**Spec.** §7.2, §13.3, §18.3, §18.4, §18.8, §18.9, §18.12.

**Status.** Built; the owner's look at the translucency in the tour is
all that is left. On 2026-12-18 the owner reviewed Fluent's 53 menu,
popover, dialog, dropdown, command palette, toolbar and status bar
permutations, drawn on the review's flat stage, where the translucency
has nothing to show through: their colors, rims, shadows and text were
accepted, and three defects filed apart from this item, a checkable menu
item's mark (`16-defects:89-menu-check-marks`), overlays opening from
the wrong corner right to left (`16-defects:84-mirrored-tour`) and the
command palette's focus ring against its corner
(`16-defects:90-concentric-focus-rings`). What remains is the tour under
Fluent, `--design fluent` or Settings, Appearance, where chrome and
overlays lie over content.

- **Built.** `core/zui_design/materials.zig` gives `surface_chrome` and
  `surface_overlay` their material's alpha, raises it to the floor their
  text needs, and moves the text drawn on them. `Look` and the widgets'
  `Style` carry the blur, which menus, popovers, dialogs, dropdown
  lists, the command palette, toolbars and status bars declare; a bar
  over the system's material draws its tint alone. The tour's own title
  bar, rail and status bar paint `surface_chrome` themselves, so they
  draw the tint with no blur.
- **The backdrops are always black and white,** stricter than the spec
  asked within the window: every scheme's palette already holds white
  and near black, an image may lie beneath, and solving against palette
  colors that themselves move is circular. SPEC.md §18.9 now says so.
- **A raised alpha is a repair,** `.material`, that never fails to
  compile; text moved for a translucent surface is not one.
- **Fluent alone is translucent,** chrome and overlays at an alpha of
  0.9 and a blur of 30, WinUI's light base acrylic. The default design
  and the rest stay opaque.
- **At 0** every recorded role of every shipped design is its recorded
  color, the scrim at the 0.85 alpha reduced transparency gave it.
- **The review.** The 46 stored keys are rewritten and load, every
  verdict and hash as it was. The scripted session finds the same 35
  accepted, 2 flagged and 9 stale as before, the 9 being those its own
  test makes stale, so no stored permutation's drawing changed and none
  needs judging again. Its images are renamed, since their names hash
  the keys. What is new to see is Fluent's overlays and bars, which no
  verdict file covers.
- **Measured.** `counts` against `main` at `a64da54a`: every scenario,
  phase and event is +0.00%, such as 438,179 instructions to declare
  4,096 boxes and 1,268,036 to end their frame.
