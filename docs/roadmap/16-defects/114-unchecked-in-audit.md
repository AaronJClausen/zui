## 16-defects:114-unchecked-in-audit — A color marked unchecked is listed, not failed

A color an application marks `.unchecked` with its reason is listed by
the audit with that reason, and fails nothing.

**Grounding** (at `330ec054`, from `11-polish:100-brand-over-design`'s
options, measured on 2026-12-23).

- A component's text `.unchecked(.rgb(0xa1a1aa), …)` and
  `on_surface_muted` pinned `.unchecked` each gave one `text_contrast`
  finding, Lc 51.6 and 50.4 against 75. `zui_design.audit` reads a
  frame's commands, and nothing in it reads a component's
  `unchecked_colors` or `zui_design.uncheckedPins`.
- The documents disagree: SPEC.md §18.2 and §18.4, and
  `plugins/zui/guides/quality.md`, say such a color is outside the
  checks; §18.8 says the audit catches it.
- SPEC.md §18.4 also says a chosen accent is kept "as it is", while the
  solver darkened it at each of 720 hues tried, by up to 0.168 in L, as
  §18.4's own solving rule says.

**Plan.** The audit is given the design's and the components'
`.unchecked` colors, and lists text in one of them with its reason apart
from the findings that fail. Weigh matching by the element that declared
the color against matching by the color alone, which would also excuse
other text of that color. Then §18.8 and §18.4 say what the code does.

**Done when.**

- [x] a test finds text in an `.unchecked` color, a part's and a pin's,
  listed with its reason and failing nothing, and the same color
  unmarked still failing
- [x] SPEC.md §18.2, §18.4 and §18.8 and the guide agree with the code

**Waits for** nothing; `34-consumers:03-evals`, which tries an agent on
`.unchecked`, waits for it.

**Spec.** §18.2, §18.4, §18.8.

**Status.** Built, and waiting for the owner's look and the gate.
`AuditOptions.unchecked` takes `UncheckedScope`s, each a component's
`unchecked_colors` or a design's pins in one theme, with the id of the
element they are drawn in, and `zui_design.auditListing` lists the text
and focus rings there with the reason and the contrast measured.
`zui_design.audit` fails none of them, and its callers are unchanged.

- **The match.** A finished frame holds an element's id, parent and
  colors, not the part or role a color came from, so a marked text and
  an unmarked one alike in color cannot be told apart from it alone.
  Color and ground together would still excuse the same color on the
  same ground anywhere. The caller names the element instead, which
  costs frames and commands nothing.
- **What it still excuses.** Inside the element named, other text in a
  marked color or on a marked surface is listed as if marked; a pin
  scoped to the whole page takes in every text of its color. A marked
  color drawn translucent or faded does not match, and still fails.
- **Over a marked color too.** The solver skips a pair with either side
  `.unchecked`, so text over a marked surface is listed as text in a
  marked color is.
- **The accent.** §18.4 now says a chosen accent is placed as it is and
  its lightness solved where its text misses. The solver is unchanged.

Five tests in `core/zui_design/audit_tests.zig` cover a part's text and
surface, a pin in its theme, the focus ring, and the rooms. The
template's `harness.audit` gives no scopes, so an app that marks a color
adds one there.
