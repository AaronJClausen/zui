# 11-polish: Polish

Stage 11 of SPEC.md §21: `zui_motion` and exit ghosts; full text editing
with IME; `zui_color`, `zui_icons`, skins and theme packs; samples and
the template. Its items are numbered in the queue's dependency order,
and each is given its Grounding, Plan and Done when as it is taken.

**Done when (each):** `zui_testing` coverage; IME works on Windows.

**Spec.** §19.2, §19.8, §19.9.

## Items

| Item | Status |
|---|---|
| `11-polish:06-text-editing` Text editing | not started; waits on `11-polish:111-field-selection` and `12-font-system:03-runs-and-atlas` |
| `11-polish:12-developer-experience-audit` A developer-experience audit | not started |
| `11-polish:31-rich-text-reordering` Rich text and the reorderable list | not started; waits on `12-font-system:03-runs-and-atlas` and `11-polish:06-text-editing` |
| `11-polish:50-decorated-designs` Designs that need more than tokens | not started |
| `11-polish:76-card-surface-roles` The test card shows the surface kinds' roles | not started; waits on `17-draw:18-path-builder-speed` |
| `11-polish:77-alignment-pass` Every part aligned at every setting | waiting on the owner: built, and the check finds nothing in any component or tour screen; the look at 302 changed review images |
| `11-polish:80-dropdown-window` A dropdown whose field is a window onto its options | waiting on the owner: the column's motion, the wheel a notch an option and `drum` the default |
| `11-polish:82-sibling-input-sizes` Controls side by side share a width, and keep it | waiting on the owner: the controls end on one edge from the first frame |
| `11-polish:83-date-range-shapes` A chosen range of dates is one seamless shape | waiting on the owner: the defaults, the short fade and the hover in the review |
| `11-polish:85-today-marker` Today is marked so it reads as today | waiting on the owner: the default mark (a fill inside a ring, tooltip on) and the one ring, in the review's `Calendar` previews named `today_*` |
| `11-polish:87-clock-face` A clock shows the time chosen, by day or night | waiting on the owner: the twelve ticks, the band and the phase icons of `Clock`'s previews |
| `11-polish:88-daylight-by-place` Day and night by the sun at a place and a date | in progress: built on Linux and the web; Windows' time zones and the user's own place remain |
| `11-polish:91-static-maps` A map drawn from geographic data | not started; vector tiles from the application's source chosen |
| `11-polish:92-interactive-maps` A map that pans, zooms and is chosen from | not started; waits on `11-polish:91-static-maps` |
| `11-polish:95-shared-column-track` Controls share a column's width in the frame they appear | waiting on the owner: built and measured; the look at the tour's Settings |
| `11-polish:96-icon-font-everywhere` Every app draws its icons | built; waiting on the owner's look |
| `11-polish:97-hit-area-apart` A control's hit area grows without its look | waiting on the owner: built, `counts` within 2%, `bench-compare` measured (`init` 1.2% slower, kept); a look at the tour with a coarse pointer |
| `11-polish:100-brand-over-design` An application's brand over a design | waiting on the owner: open decision 10, its options measured |
| `11-polish:101-corner-system` One corner system, any shape | not started; open decision 12, its discovery planned outside this repository |
| `11-polish:104-tour-window-material` The system's material behind the whole tour | waiting on the owner's look |
| `11-polish:105-photos-fill-row` Photos grow to fill their row | not started; waits on `16-defects:106-photo-tile-corners` |
| `11-polish:106-banner-placement` A banner spans its window, or sits within it | not started |
| `11-polish:107-settings-groups` Settings grouped by what they change | not started |
| `11-polish:108-reduced-motion-words` A motion setting that says what it does | not started; waits on `11-polish:107-settings-groups` |
| `11-polish:109-color-spaces` A color picker in the user's own color space | not started; waits on `16-defects:112-color-picker-clipping` |
| `11-polish:110-adjust-every-color` A color adjustment reaches every color of the interface | not started; open decision 15 |
| `11-polish:111-field-selection` Selecting and editing in a text field | not started; waits on `16-defects:110-steady-field-text` |
| `11-polish:112-padded-text` A label centered by its ink costs no element of its own | not started |
| `11-polish:113-compact-terminal-text` Body text takes one row in a terminal | not started |

### The design system

Items 13 to 23 build SPEC.md §18: a design system that makes an
accessible, coherent app the easy path. They replace the default skin
(`11-polish:05-default-skin`, retired into
`11-polish:19-default-design`) and turn `11-polish:08-zui-themes` into
seed sets, so they come ahead of the rest of stage 11. The owner's
decisions are under *Made* in `docs/roadmap/decisions.md`.

How the pieces divide, given that modules cannot import one another
(SPEC.md §3.3):

- **The core** holds the vocabulary that every piece speaks: roles,
  tiers, the appearance contract and its check, `Design`, what an
  application or a theme pack declares, and `Tokens`, the resolved
  values. It also gains the corner shapes and nested corners, which
  emission and the renderers need.
- **`zui_design`** makes `Tokens`: palettes from seeds, contrast
  solving, color vision, density, the type scale. It also audits a frame
  and lists a component's permutations.
- **`zui_widgets`** styles its controls from `Tokens` through
  `DesignSkin`, without importing `zui_design`.
- **`apps/review/`** is the review tool, an app that can import them
  all.

**The default design's components.** Items 27 to 34 build the 57
components of the default design, steps D4 to D11 of
`docs/plans/default-ui-designs/README.md`. Each component's approved
spec is its entry in `components` of
`docs/plans/default-ui-designs/exports/zui-default-design.json`: its
`api` is the starting signature, its `parts` the appearance each part
declares in roles, tiers and shapes, and its `variants`, `states` and
`keyboard` the behavior. A value the spec names as a role, a tier, a
control height, an icon size, a shape role or an elevation is read from
`Tokens`; a literal is a named constant of the skin. Every item:

- adds its widgets to `Widgets(Ui, Skin)`, with `Part` tags and
  `DesignSkin`'s appearance for each, or to its module's equivalent,
  with semantics, keyboard operation and accessibility actions, as
  SPEC.md §19.2 requires of every control;
- declares a `zuiPreviews` for each component, so `Permutations` and the
  review app see it, and exercises each generic API in
  `core/tests/instantiate.zig`;
- puts a screen, or a section of one, in the tour where a user would
  meet it;
- adds its widgets to SPEC.md §19.2's table and an entry for each group
  to the feature tour, with an example in an app's own code.

Each is **done when** `zui_testing.Driver` tests cover every state and
key its specs list; the audit is clean for each component's `glance`
permutations in every scheme and density; nothing is allocated after
`init`; `counts` stays within 2% of the parent commit for the scenarios
that use none of its widgets; and `test-all` and `check-all` pass.
`zui_widgets_data` and `zui_widgets_views` are modules, so each also
follows CLAUDE.md's row for a module, and since modules cannot import
one another (SPEC.md §3.3), each takes a `Widgets` value as `anytype`
rather than importing `zui_widgets`. The two other personalities the
design sketched, in `docs/plans/default-ui-designs/personalities/`, are
reference for `11-polish:08-zui-themes` and `11-polish:10-samples`, not
items.

### Appearance from factors and bases

Items 64 to 75, the owner's request of 2026-12-03 after a brainstorm,
recorded under *Made* in `docs/roadmap/decisions.md`. Today a design is
a fixed bundle that a user nudges, its colors are four tables, and the
tour writes every setting's control itself. These items turn that round:

- **The look is a set of factors** a user changes one at a time:
  spacing, text size, face, corner shape, corner radius, border width
  and accent. A design is a name for a whole set and a density a name
  for a spacing and a text size, and each reads "Custom" when the
  factors match none.
- **The needs are the user's or the system's,** and no design sets them:
  light or dark, contrast, color adjustment, transparency, the system's
  text scale, the pointer and reduced motion. Where the two meet, a need
  wins.
- **Every color is computed from bases:** the page's color, the accent,
  a contrast dial, a transparency dial and the color adjustment. An
  accent alone gives a whole design, and a developer who wants another
  gives the bases, a color of their own for a role, or an `.unchecked`
  one with its reason.
- **A surface is a kind,** a depth, a tint, a strength and a material,
  and the roles are names for kinds.
- **zui draws the settings.** `zui_design` describes each as data, and
  `zui_appearance` draws any of them as the control its kind deserves,
  so an application composes the ones it offers and the tour builds none
  of its own.

How the pieces divide:

- **The core** gains the factors, a surface's kind and the roles for
  chrome and alternate rows, since `zui_themes` and `zui_widgets` name
  them and import only `zui` and the modules beneath them.
- **`zui_design`** resolves from the factors, the needs and the bases,
  answers the names the factors make, and describes each setting.
- **`zui_appearance`,** a module on `zui_design`, `zui_widgets` and
  `zui_widgets_data`, draws the settings.
- **`zui_themes`** gives each design its factors and its bases.
- **The tour** declares `zui_appearance`'s panels.

`11-polish:64-appearance-in-spec` writes all of it into SPEC.md first.
`11-polish:65-factors-and-presets` and `11-polish:66-colors-from-bases`
follow it side by side, and every later item follows one or both. Each
item that changes colors holds to one rule: at today's settings every
shipped design resolves to the colors it has now, and a look that does
change is judged again in the review.

### The tour's controls, reviewed

Items 77 to 92, the owner's request of 2026-12-14 after using the tour,
recorded under *Made* in `docs/roadmap/decisions.md`, with the defects
it found, `16-defects:80-slider-track-and-ticks` to
`16-defects:85-steady-snapping`:

- **Alignment and balance** at every zoom, text size, spacing and
  direction (`11-polish:77-alignment-pass`,
  `11-polish:78-balanced-padding`), after the defects that would skew
  the measurement.
- **Choices:** a dropdown of steady width, a style whose field is a
  window onto its options, a segmented control where options are few,
  and controls side by side sharing a width
  (`11-polish:79-steady-dropdown-width` to
  `11-polish:82-sibling-input-sizes`).
- **Dates and times:** the range as one seamless shape, month and year
  pickers, today's mark, jumps, a clock by day and night and by the sun,
  and more ways to enter a time (`11-polish:83-date-range-shapes` to
  `11-polish:89-time-entry`).
- **Motion's feel:** a style, a target duration and degrees of reduced
  motion, the user's to choose (`11-polish:90-motion-feel`).
- **Maps,** static and then interactive (`11-polish:91-static-maps`,
  `11-polish:92-interactive-maps`), on paths, their data vector tiles
  from the application's source (decision 5, made on 2026-12-18).

### The tour, reviewed again

Items 105 to 111, the owner's request of 2026-12-23, recorded under
*Made* in `docs/roadmap/decisions.md`, with the defects it found,
`16-defects:98-steady-corners` to
`16-defects:113-blank-window-at-launch`: photos that fill their row, a
banner's two placements, the settings grouped by what they change with
accessibility within each group, motion's options in plain words, a
color picker for every color space, a color adjustment that reaches
every color, and selection and shortcuts in text fields. Each item says
whether its fault is the tour's or zui's.

Items that try several looks (the dropdown's window, the range's band,
today's mark) are finished only once the owner has chosen in the review.
