## 12-font-system:11-fonts-by-purpose — Fonts named by what they are for

A screen says what a text is for, never which font draws it, so an
application's fonts are changed in one place, and every application made
from the template does it the same way.

**The choice.** The owner settled open decision 9 on 2026-12-26
(`docs/roadmap/decisions.md`, *Made*):

- **Families are named by purpose:** `body`, `heading` and `mono`, the
  same in every application, which may add its own, such as `quote`.
  They are not named `sans` or `serif`, which are wrong at every call
  the day the design changes. `mono` stays, since columns that line up
  are a requirement and not a look.
- **The size is a role too.** Faces look larger or smaller at one
  number, and zui sizes each to the design's x-height (SPEC.md §18.6),
  so a screen that asks for a family never gives a size.
- **A typeface the user chose takes the nearest weight.** The compiler
  checks the application's own families alone: checking every typeface
  offered would let Comic Neue, which has 400 and 700, forbid 500 and
  600 everywhere.

**Grounding** (at `17741f45`).

- The template names its fonts in `examples/template/src/design.zig`, as
  the slots `regular`, `strong`, `monospace` and `icons` of
  `Design.Fonts`, which knows no family (`core/src/design.zig:617`).
- `scaffold/app/agents.md` already says that colors, sizes and fonts
  come from `src/design.zig`, and `plugins/zui/guides/quality.md:91`
  that none is written outside it, but nothing checks either.
- The tour's screens name fonts and raw sizes themselves
  (`apps/tour/src/screens/dues_statement.zig:118`,
  `apps/tour/src/screens/telemetry.zig:728`), and agents copy what they
  see.

**What a screen writes.** The names are the item's to settle; the shape
is the owner's choice.

```zig
// Nearly all text: the design picks the family, the size and the weight.
ui.text("Overdue", kit.text(.body));

// The size of body text, in the mono family, at 500, slanted.
ui.text("0x3FA2", kit.textIn(.body, .mono, 500, .italic));
```

A swap was tried on 2026-12-26 on a prototype outside the repository:
with `body` pointed at Comic Neue, which has no italic, the build
stopped at each call that asked for one.

**Plan.**

1. `Design` takes families by purpose in place of the slots of
   `Design.Fonts`: `body`, `label` and `caption` in `body`; `title`,
   `headline` and `display` in `heading`; `code` and `numeric` in
   `mono`; `label_strong` and `body_strong` in `body` at its strong
   weight. The roles stay as they are, so the *Made* entry that keeps
   `label_strong` a role stands. `Typefaces` and `Factors.face` keep
   offering the user other typefaces.
2. The template: the declaration in `src/design.zig` with the three
   families, and `text` and `textIn` in its kit. Every new application
   gets both.
3. A check in the application's own `zig build test`, which fails a
   screen that sets a font or a raw size itself and says to use
   `kit.text` or `kit.textIn`. What it reads, the source or the frame's
   commands, is settled by trying both; a component that draws itself
   through roles passes.
4. One rule in `scaffold/app/agents.md` and the guides: `kit.text`;
   `kit.textIn` only when a text needs it; a font changed only in
   `src/design.zig`. `plugins/zui/guides/design.md` shows a swap from
   beginning to end.
5. The tour, the samples and `docs/feature-tour.md` do the same.

**Done when.**

- [ ] changing one family's files in `src/design.zig` changes every text
  of that purpose, with no other edit, in the template and the tour
- [ ] an application from `zig build new` has the three families, and
  its tests fail on a font or a raw size set in a screen, saying what to
  use instead
- [ ] no screen of the tour, the samples or the template names a font or
  a raw size
- [ ] the guides show the declaration, a call and a swap, from the
  template's code

**Waits for** `12-font-system:10-font-families`.

**Spec.** §18.6.

**Status.** Not started: decision 9 made on 2026-12-26.
