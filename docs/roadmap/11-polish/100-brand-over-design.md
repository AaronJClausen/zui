## 11-polish:100-brand-over-design — An application's brand over a design

An application that has a brand of its own (a page's exact fields, an
accent the user moves, muted text a designer approved) gets it from the
design system, by one route, and the audit still sees it.

**How to take it.** This item settles open decision 10 in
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

- **Restyling a widget is a whole skin.** To match the page's fields and
  sliders the agent wrote `PageSkin`, whose `zuiStyle` overrides 8 parts
  and forwards the rest to `DesignSkin`, and built a second
  `Widgets(Ui, PageSkin)` each frame, which does not mix with the kit's
  widgets. The skin contract is
  `zuiStyle(skin, part, state, environment)`
  (`core/zui_widgets/zui_widgets.zig:993`, checked at `:1012`);
  `DesignSkin` is at `:1032`. No widget takes a style of its own.
- **The accent moves at run time.** A hue slider recolors the accent
  everywhere. `zui_design.resolve`
  (`core/zui_design/zui_design.zig:265`) solves every role; pins
  (SPEC.md §18.4) are comptime or resolve-time. The agent passed OKLCH
  colors straight into its skin and elements, so nothing the audit sees
  knows them.
- **Raw text ignores the text scale.** `text_scale` is "applied by
  skins, not by layout" (SPEC.md:977) and by role (§18.6), so every
  hand-sized `ui.text` was multiplied by hand.
- **Approved secondary text fails the audit.** The page's muted
  `#a1a1aa` and subtle `#71717a` on near-black measure 7.5:1 and 4:1 by
  WCAG but Lc 51 and 28 by APCA, against the Lc 75 that *Made* (*The
  default design's open questions*) keeps for muted text; every
  normal-contrast view failed `text_contrast` alone, and the agent kept
  the page's colors there and brightened them for high contrast.
  `.unchecked(color, reason)` (SPEC.md:6694) lists a color with its
  reason rather than failing it; the agent did not find it.

**The options to settle** (open decision 10).

1. **The route:** a brand is a partial design applied over the base
   (parts' styles, roles' colors, type), resolved as the base is, so one
   `Widgets` type serves both and the audit sees every color (planned);
   or a per-call style on each widget; or skins that compose
   (`DesignSkin.with(overrides)`) into the same type.
2. **A color that moves:** re-solving only the family a pin changes, in
   a budget a slider can call every frame (planned); or a run-time pin
   resolved with the rest. Measure first: `resolve`'s cost for the
   default design, and for the accent family alone.
3. **Raw sizes:** the environment's text scale applied to every
   `ui.text` size, so a raw size follows the user (planned); or raw
   sizes stay raw and the guides send hand-sized text to roles, with a
   role found for a size.
4. **Brand text below Lc 75:** `.unchecked` with its reason, the
   decision kept (planned); or a tier the application declares, WCAG
   alone or a lower Lc, which reopens the *Made* entry.

**Plan.** Slice 1, the options with the measurement in (2), then the
owner's choice. After it: SPEC.md §18.2 to §18.4 and §18.8 written, and
the work filed in `11-polish` with the review's permutations of what it
changes.

**Done when.**

- [ ] open decision 10 is settled by the owner and recorded under *Made*
- [ ] SPEC.md says what was chosen, and its §22 entry is gone
- [ ] the capability test's sign-in, rebuilt on what was chosen, needs
  no second `Widgets` type and no color the audit cannot see, or the
  items that will make it so are filed and named here

**Waits for** nothing for slice 1.

**Spec.** §9.1, §18.2, §18.3, §18.4, §18.6, §18.8, §22.

**Status.** Not started; next, slice 1.
