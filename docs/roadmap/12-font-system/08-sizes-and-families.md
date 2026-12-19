## 12-font-system:08-sizes-and-families — What a text size means, and families

A size from CSS, Figma or a platform's font settings means the same in
zui, and an application names a typeface by family and weight, with
fallbacks, rather than a font file for each.

**How to take it.** This item settles open decision 9 in
`docs/roadmap/decisions.md` with the owner, then builds what was chosen.
Its first slice needs no decision: read what is cited here, measure what
the options below ask to be measured, and write the options into this
file, each with its cost, what it replaces and what it rules out. Then
stop and put them to the owner. Nothing below the first slice starts
until the owner chooses; the choice is then recorded under *Made*, the
open decision and its SPEC.md §22 entry removed, and the plan below
rewritten to what was chosen.

**Grounding** (at `7223f470`, the capability test of 2026-12-16, an
agent's rebuild in zui of a web page's animated sign-in with two WebGL
backdrops, frosted-glass pills and a glass card
(`zui-effect-capability-test`, a sibling of this repository; its
`notes/zui-friction.md` has each finding's detail and
`notes/zui-proposals.md` the agent's proposals)).

- **A size is not the em.** `TextStyle.size` is in layout units
  (`core/src/style.zig:922`) and a font is scaled so that its
  `ascent - descent` is that size (`text/glyphs/src/fonts.zig:9`,
  `scaleFor` at `:22`); CSS, Figma and every platform scale the em.
  Every size taken from the page came out about 27% small: the agent
  read each font's `hhea` box by hand (Noto Sans 1.362 em, JetBrains
  Mono 1.32, Liberation Sans 1.117) into a `Face.sizeOf(css_pixels)`.
- **The design's roles do not see it:** SPEC.md §18.6 sizes every role
  so the body face's x-height is the design's, so role sizes match
  across faces; only raw sizes, and a size an application or a host
  gives (`ui_font`'s size "in layout units", SPEC.md:985), carry the
  basis.
- **A font is one file.** A `FontId` is one face, `zui_truetype` holds
  `max_fonts = 8` (`text/truetype/src/root.zig:25`), and a design's
  `Typefaces` gives regular, strong and monospace (and italics), SPEC.md
  §18.6. The page's Inter 500 and 600 became Regular and Bold; JetBrains
  Mono 500 became Regular. *Made* keeps `label_strong` a type role
  "rather than a weight any role takes".
- **Fallback is planned** as a chain of faces for each style, with the
  system's fonts as a host service
  (`12-font-system:06-system-font-fallback`), on shaped runs
  (`12-font-system:03-runs-and-atlas`, `12-font-system:04-shaping`).

**The options to settle** (open decision 9).

1. **The basis of a size:** the em, everywhere (planned): `size` means
   what CSS's `font-size` means, the design's body size and roles
   re-derived so they look as before, every raw size in zui's code and
   samples converted, the approved images unchanged where roles drew
   them; or ascent − descent kept, with `Text.emSize(font, size)` or a
   `size_basis` field; or only documenting the basis beside `size`.
   Measure: how many raw sizes in the repository change, and whether the
   test card's images move.
2. **Families:** a `FontId` names a family, faces by weight and style
   with an ordered fallback list, in the text contract, and the font
   system's limit on faces set at comptime (planned); or faces stay
   files and `Typefaces` gains a face for each weight.
3. **Weights:** any of 100 to 900 a family has, the nearest drawn, as
   CSS does (planned), and whether a role may take a weight, which
   reopens the *Made* entry on `label_strong`; variable fonts' weight
   axis now or never.

**Plan.** Slice 1, the options with the count in (1), then the owner's
choice. After it: SPEC.md §9.1, §9.4 and §18.6 written; the change of
basis as this item's slices, since it touches every size; families filed
in `12-font-system` beside `12-font-system:06-system-font-fallback`, in
dependency order.

**Done when.**

- [ ] open decision 9 is settled by the owner and recorded under *Made*
- [ ] SPEC.md says what was chosen, and its §22 entry is gone
- [ ] a size of 14 from CSS draws Liberation Sans at the size Chromium
  does, within a pixel, in a test (by the planned option)
- [ ] families are filed as items this file names

**Waits for** nothing for slice 1.

**Spec.** §9.1, §9.4, §18.6, §22.

**Status.** Not started; next, slice 1.
