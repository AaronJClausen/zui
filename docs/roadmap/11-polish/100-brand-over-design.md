## 11-polish:100-brand-over-design — An application's brand over a design

An application that has a brand of its own (a page's exact fields, an
accent the user moves, muted text a designer approved) gets it from the
design system, by one route, and the audit still sees it.

**What is settled,** by the owner on 2026-12-26: question 3, raw sizes,
by a way the options below do not have (*The choice on raw sizes*,
below); and question 4, brand text below the target, leaves this item
for `11-polish:114-contrast-balance` (open decision 18), which rethinks
how contrast is enforced at all. Questions 1 and 2 remain.

**How to take it.** This item settles open decision 10 in
`docs/roadmap/decisions.md` with the owner, then builds what was chosen.
Its first slice needs no decision: read what is cited here, measure what
the options below ask to be measured, and write the options into this
file, each with its cost, what it replaces and what it rules out. Then
stop and put them to the owner. Nothing below the first slice starts
until the owner chooses; the choice is then recorded under *Made*, the
open decision and its SPEC.md §22 entry removed, and the plan below
rewritten to what was chosen.

**Grounding** (line numbers at `330ec054`; the capability test of
2026-12-16, an agent's rebuild in zui of a web page's animated sign-in
with two WebGL backdrops, frosted-glass pills and a glass card
(`zui-effect-capability-test`, a sibling of this repository; its
`notes/zui-friction.md` has each finding's detail and
`notes/zui-proposals.md` the agent's proposals)).

- **Restyling a widget is a whole skin.** To match the page's fields and
  sliders the agent wrote `PageSkin`, whose `zuiStyle` overrides 8 parts
  and forwards the rest to `DesignSkin`, and built a second
  `Widgets(Ui, PageSkin)` each frame, which does not mix with the kit's
  widgets. The skin contract is
  `zuiStyle(skin, part, state, environment)`
  (`core/zui_widgets/zui_widgets.zig:1002`, checked at `:1013`);
  `DesignSkin` is at `:1041`. No widget takes a style of its own.
- **The accent moves at run time.** A hue slider recolors the accent
  everywhere. `zui_design.resolve`
  (`core/zui_design/zui_design.zig:273`) solves every role; pins
  (SPEC.md §18.4) are comptime or resolve-time. The agent passed OKLCH
  colors straight into its skin and elements, so nothing the audit sees
  knows them.
- **Raw text ignores the text scale.** `text_scale` is "applied by
  skins, not by layout" (SPEC.md:980) and by role (§18.6), so every
  hand-sized `ui.text` was multiplied by hand.
- **Approved secondary text fails the audit.** The page's muted
  `#a1a1aa` and subtle `#71717a` on near-black measure 7.5:1 and 4:1 by
  WCAG but Lc 51 and 28 by APCA, against the Lc 75 that *Made* (*The
  default design's open questions*) keeps for muted text; every
  normal-contrast view failed `text_contrast` alone, and the agent kept
  the page's colors there and brightened them for high contrast.
  `.unchecked(color, reason)` (SPEC.md:6730, 6947) is meant to list a
  color with its reason rather than failing it; the agent did not find
  it, and the audit fails it all the same (below).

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

**The options, measured.** Taken on 2026-12-23 at `330ec054` on an
i9-10900K under Linux, Zig 0.16.0, ReleaseFast for `x86_64_v3` unless a
line says Debug, with the CPU's usual governor and Turbo Boost on, and
**other builds running**. So times are indications; instructions,
counted by Callgrind, do not depend on the other work. The code was
throwaway.

Four things found on the way change the options:

- **`.unchecked` text fails the audit today.** A part's text
  `.unchecked(.rgb(0xa1a1aa), …)` and `on_surface_muted` pinned
  `.unchecked` each gave one `text_contrast` finding, Lc 51.6 and 50.4
  against 75. `zui_design.audit` reads a frame's commands and nothing in
  it reads `unchecked_colors` or `uncheckedPins`. SPEC.md §18.2 and
  §18.4 and the guide `quality.md` say such a color is outside the
  checks; §18.8 says the audit catches it. The agent would have failed
  with it.
- **A chosen accent is not kept as it is.** `Factors.accent` at the
  page's L 0.718 was darkened at all 720 hues tried, by up to 0.168 in
  L: the page's `#a5ae03` becomes `#767c00`. Neither white (Lc 53) nor
  the page's near-black ink (Lc 56) reaches Lc 75 on it, so the solver
  moves the fill, as §18.4's solving rule says and its "the accent fill
  as it is" does not.
- **A run-time accent needs nothing new.** `Factors.accent` and
  `Design.pins` both take a color at run time, and the audit sees it. A
  pin, unlike a chosen accent, keeps the exact fill.
- **Extra roles stop short of a brand.** The widgets' appearance is
  declared with no extra roles, so a widget's part cannot name one. And
  an extra role paired with a surface is held to text's target:
  compiled, the free `field_edge` below was solved to white, and the
  exact accent as a mark was reported at Lc 53 against 75, though an
  icon needs only 45.

**1. The route.** The page's field and slider are widgets; its pill is
an element of the application's own.

*A. A brand is a partial design* (planned). Colors are pins on the
application's roles; the parts that differ name those roles.

```zig
const Roles = enum {
    field, on_field, field_hint, field_edge, brand, on_brand,
    pub const zuiPairs = .{ .field = .on_field, .on_field = .field, .field_hint = .field, .field_edge = .field, .brand = .on_brand, .on_brand = .brand };
};
app_design.pins = &.{
    .{ .role = "field", .dark = .{ .checked = .rgb(0x090a0d) } },
    .{ .role = "brand", .dark = .{ .checked = accent } }, // likewise the hint and the edge
};
const brand = zui_widgets.brandOf(Roles, .{
    .text_field = .{ .surface = .extra(.field), .text = .extra(.on_field), .outline = .extra(.field_edge), .height = 42, .corner_radius = 12 },
    .text_field_placeholder = .{ .text = .extra(.field_hint), .on = .text_field },
    .slider_thumb = .{ .surface = .extra(.brand), .side = 12 },
});
pub const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkinWith(Ui, Roles, brand));

const Pill = struct { // works today
    pub const Part = enum { glass, text };
    pub const zuiAppearance = zui.design.Appearance(Part, .{
        .glass = .{ .surface = .surface_overlay, .shape = .chip, .padding = .{ .x = .m, .y = .s } },
        .text = .{ .text = .on_surface_muted, .type = .label, .on = .glass },
    });
};
app_design.materials.overlay = .{ .blurred = .{ .alpha = 0.78, .radius = 16 } }; // every overlay's glass
```

*B. A style on each call.* The pill has no call to give one to.

```zig
const field_look: Widgets.PartLooks = .of(.{ .text_field = .{ .background = field, .size = .{ 0, 42 }, .corner_radius = .all(12) } });
_ = widgets.textField(ui, email_id, &email, .{ .label = "Email", .look = &field_look });
_ = widgets.slider(ui, hue_id, &hue, .{ .max = 360, .look = &slider_look });
ui.open(.{ .effects = &glass, .decoration = .{ .border = pill_edge, .corner_radius = .all(999) } });
```

*C. Skins that compose.* A skin styles only `zui_widgets.Part`s, so the
pill is again by hand.

```zig
const widgets: Widgets = .{ .skin = .{ .tokens = &tokens, .overrides = &.{ .{ .part = .text_field, .style = field_style } } } };
```

| | A, partial design | B, per call | C, composed skins |
|---|---|---|---|
| the audit sees | the drawn colors, the pairs before they are drawn, and `zuiDistinguish` pairs | the drawn colors only, one state at a time | as B |
| contrast is | solved, or repaired and reported | the application's to get right | the application's to get right |
| high contrast, light and dark | follow, unless `.unchecked` | by hand | by hand |
| the review covers | every permutation, once the review takes a brand | the calls a preview makes | nothing: the review builds its own `DesignSkin` |
| replaces | `PageSkin` and raw colors | `PageSkin` | `PageSkin` |
| rules out | one field branded and the next not, in one type | an audit of a brand before it is drawn | as B |
| harder later | a part gains values, so §18.2's "roles, never values" has an exception to hold | an options field on every widget; renaming a part breaks calls | two ways to say a part's look |

What each costs, over a frame declaring 64 text fields and 64 sliders
(217,225 instructions to declare as it is), from prototypes that were
not tuned:

| | brand unused | brand used |
|---|---|---|
| parts listed at compile time (A, or C as a comptime wrapper) | 0: the skin's type is unchanged | 121,883, as the agent's `PageSkin`, whose literals skip the tokens |
| parts in a table the skin points at (A or C at run time) | +20.5% (+44,485) | +42% |
| `look` on the text field and slider (B) | +7.9% (+17,211) | +40% |

The 0 is by construction, not counted. `Style` is 240 bytes, and copying
it again is probably most of the run-time cost. A's colors still move at
run time: only *which* parts differ is fixed. A was not counted with
roles in place of literals; expect about what the default skin pays for
a part. A also needs an extra role to say it is an outline or an icon.

*The corners* (open decision 12). All three set a raw radius today, a
fourth place that decides one. In A it is one field of a part's
declaration, which `11-polish:101-corner-system` can retype; in B and C
it is in every call or style. A's part list could be the one place that
item wants for a part's look.

**2. A color that moves.** `resolve` for the default design, 4,000 runs
a line, the accent a new hue each run:

| | instructions | fastest | median |
|---|---|---|---|
| whole, dark | 1,708,341 | 242 µs | 256 µs |
| whole, light | 1,917,187 | 271 µs | 290 µs |
| whole, dark, high contrast | 1,881,943 | 275 µs | 293 µs |
| whole, dark, the accent a run-time pin | 1,716,957 | 245 µs | 254 µs |
| the accent family alone, dark | 402,511 | 47 µs | 56 µs |
| the accent family alone, light | 483,195 | 55 µs | 70 µs |

By family, dark, each alone and written to the tokens (their sum is
about 7% over the whole, since each repeats some setup):

| Family | roles | median | its surface kinds | median |
|---|---|---|---|---|
| neutral | 134,613 | 16 µs | 125,782 | 16 µs |
| accent | 106,058 | 16 µs | 106,642 | 13 µs |
| danger, warning, success | 146,602 | 18 µs | 340,355 | 44 µs |
| the eight categories | 29,150 | 4 µs | 850,725 | 112 µs |

A frame at 144 Hz is 6,944 µs. **Both fit:** the whole takes 3.7% to
4.2% of it (5.2% at the 99th percentile), the accent alone about 1%. In
Debug the whole takes a median of 1.1 to 1.3 ms, 16% to 19%, and the
accent alone 0.26 to 0.35 ms. Neither was measured in a browser or on a
slower machine.

- *Re-solve the changed family* (planned).
  `zui_design.moveAccent(&kept, color, &tokens)`. It saves about 0.2 ms
  on a frame where the color moved, and nothing on others. It replaces
  nothing. It needs 4,320 bytes of solved colors kept beside the 3,044
  of tokens, and a second path that must equal the first. The families
  are not apart: the accent's text sits on `surface`, so `surface`'s
  hover and press move with it, as does the accent text on other kinds.
  The prototype missed the first; corrected, it wrote what `resolve`
  writes for 2,160 accents over both themes and three contrasts. It
  rules out changing a rule in one place.

- *Resolve the whole* works now, and is what `zui_appearance` does when
  a preference changes. It replaces the agent's raw OKLCH colors, and
  rules out nothing: a family path can be added behind the same call.

  ```zig
  if (widgets.slider(ui, hue_id, &app.hue, .{ .max = 360 }))
      zui_design.choose(&app.appearance.choices, app.design.factors, .accent, accentAt(app.hue));
  ```

*Keeping the exact fill* is a separate choice, since `Factors.accent`
darkens it. A run-time pin of `accent` keeps `#a5ae03`: `.checked`, it
returns a repair saying its white label is Lc 53; `.unchecked`, it
returns none. Either way the label fails the audit, so it is question
4's.

**3. Raw sizes.**

- *The core scales every `ui.text`* (planned).
  `ui.text("Reset", .{ .size = 11 })` follows the user. As prototyped it
  adds 9 instructions a text, 9.2% to declaring 1,000 labels (98,320 to
  107,329), past the 2% gate; `endFrame` is unchanged. It replaces
  `* text_scale` by hand (five places in the tour, all of the agent's).
  But a role's size is already scaled, so every style from `Tokens` must
  be marked as scaled or it doubles, and so must an application's own
  skin. The core also does not know the text scale a user chose *in the
  application*, which lives in `Choices`; it would need a
  `text_scale_choice`, as reduced motion has. `measureText` would have
  to agree. It scales headings as much as body text, where §18.6 holds
  them back, and it rules out text that must not scale unless that is
  marked.
- *Raw stays raw, with a way to ask.*
  `ui.text("Reset", tokens.textAt(11, .code))` gives a role's font at a
  size of the application's, scaled by §18.6's curve. A frame that does
  not call it pays nothing. It replaces the same hand arithmetic, but is
  still something to remember, so a check goes with it: a frame at a
  text scale of 1 and at 2, listing text whose size did not change. It
  rules out nothing, and leaves the planned option open.
- *Only the guides change.* It costs nothing, and leaves the next agent
  to multiply by hand.

*The choice on raw sizes.* A size outside the scale is named once in the
design file, as a text style of the application's own beside the roles,
with its size, family, weight and slant, and a screen asks for it as it
asks for a role: `kit.text(.badge)`. It is scaled by §18.6's curve, so
it follows the user's text size. Neither `textAt` in a screen nor
scaling in the core is taken: open decision 9 had by then ruled raw
sizes out of screens (`12-font-system:11-fonts-by-purpose`, which builds
this and its check). It was not prototyped.

**4. Brand text below Lc 75.** *(Now `11-polish:114-contrast-balance`'s;
the measurements stay here.)* The sign-in, rebuilt at this commit and
audited by `zui_design.audit` in its ten views, and focused and with a
message in the first: 228 `text_contrast` findings and no others. Every
normal-contrast view fails; the two high-contrast ones have one each.
The page's plain color stood in for its stream, over which the audit
measures nothing.

| Color | on | Lc | WCAG | findings | where |
|---|---|---|---|---|---|
| muted `#a1a1aa` | page, pill, badge, message | 50.1 to 51.6 | 6.61 to 7.72 | 103 | sub-titles, links, values |
| subtle `#71717a` | page, pill | 27.8, 28.0 | 3.96, 4.10 | 79 | placeholders, hints, separators |
| accent `#a5ae03` | pill, tile, button | 52.8 to 54.1 | 6.98 to 7.89 | 27 | 17 are icons, 10 "ENERGIZED" |
| ink `#09090b` | the accent, idle and hovered | 56.3, 59.3 | 8.20, 8.79 | 18 | "Continue with Email" |
| primary `#f4f4f5` | the light page behind | 0 | 1.06 | 1 | a message past the dark page at 200%: a fault of the page |

The 17 icons are drawn as text, so they are held to text's target; as
icons (Lc 45 and 3:1) they pass. Over its 360 hues the accent as text on
the page is Lc 49.6 to 56.9. On `#090a0d`, Lc 75 needs `#cacbd4`, Lc 60
`#b0b1ba` and Lc 45 no lighter than `#a1a1aa`.

- *`.unchecked` with its reason* (planned).
  `.{ .role = "field_hint", .dark = .{ .unchecked = .{ .color = .rgb(0x71717a), .reason = "approved by …" } } }`.
  It keeps the *Made* entry and clears any color. It must first be made
  true: the audit takes the design's and the components' `.unchecked`
  colors, and lists a finding in one of them with its reason in place of
  failing it. Matching by color would also excuse other text of that
  exact color. It costs a frame nothing. A pin has a light and a dark
  color but none for high contrast, where it holds too, though "a need
  wins over the look"; the agent brightened these colors there by hand.
  It rules out knowing how low a listed color is, unless the list says.
- *A tier the application declares,* WCAG alone or a lower Lc:
  `.{ .role = "field_hint", .dark = .{ .held_to = .{ .color = …, .tier = .wcag_aa } } }`.
  It replaces `.unchecked` for text and keeps a floor. WCAG alone passes
  the muted, the accent and the ink. **Neither tier clears the subtle
  color:** it is below WCAG 2 AA's 4.5:1, which holds for placeholders
  too (Understanding SC 1.4.3), and below the Lc 30 that APCA's own
  guidance gives as the least for any text, placeholders included ("APCA
  in a Nutshell"). So it needs `.unchecked` beside it, reopens the
  *Made* entry, and makes every later design's muted text an argument.

**Recommended.**

1. **A, with its list of parts fixed at compile time,** since it alone
   covers the pill, is solved and reviewed, and costs nothing unused. It
   parts from the plan there: parts resolved at run time cost the unused
   frame up to a fifth more in fields and sliders.
2. **Resolve the whole,** parting from the plan: it fits 144 Hz some 24
   times over, works today, and the family path buys 0.2 ms for a second
   path to keep equal. Pin the accent where the fill must be exact.
3. Settled: named in the design file (*The choice on raw sizes*).
4. Moved to `11-polish:114-contrast-balance`. Until it is settled,
   `.unchecked` is the way, once `16-defects:114-unchecked-in-audit`
   makes it true.

**What the choice changes elsewhere,** if as recommended:

- **Roadmap.** A defect to file ahead of the rest: `.unchecked` fails
  the audit, whatever is chosen. `11-polish:101-corner-system` takes the
  brand's radius. `34-consumers:03-evals` tests an agent on `.unchecked`
  and waits for the defect; `34-consumers:06-more-parts`'s branded page
  is built on this. `12-font-system:08-sizes-and-families` settles what
  the size given to `textAt` means. `17-draw:15-outline-icons` takes the
  17 icons out of the text audit. The review takes a brand and an
  application's roles.
- **SPEC.md.** §18.2 (a brand's parts, the values they may give, and
  `.unchecked`), §18.4 (a chosen accent the solver moves; `.unchecked`
  pins and contrast), §18.6 (`textAt`), §18.8 (what the audit lists, the
  text-scale check), §16.7 and §19.2 (the skin's brand), §22. §9.1 and
  §18.3 stand; the planned (3) would change §7.2 and §9.1.
- ***Made*.** *The default design's open questions* stands; a declared
  tier would reopen it. *Appearance from factors and bases* stands, and
  its "a need wins over the look" decides `.unchecked` at high contrast.
- **Guides.** `quality.md` says `.unchecked` is "not failed by the
  checks", which is false until the defect is fixed.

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

**Status.** Slice 1 is done: the options are measured and written above.
Raw sizes were settled on 2026-12-26 and contrast moved to
`11-polish:114-contrast-balance`. Next, the owner chooses the route and
how a color moves (open decision 10).
