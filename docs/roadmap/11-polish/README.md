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
| `11-polish:06-text-editing` Text editing | not started; waits on `20-input:04-hosts-adopt` and `12-font-system:03-runs-and-atlas` |
| `11-polish:10-samples` Samples | not started; waits on `18-gpu:08-retire-sokol` |
| `11-polish:12-developer-experience-audit` A developer-experience audit | not started; waits on `18-gpu:08-retire-sokol` |
| `11-polish:31-rich-text-reordering` Rich text and the reorderable list | not started; waits on `12-font-system:03-runs-and-atlas` and `11-polish:06-text-editing` |
| `11-polish:41-pixel-hashes` The test card's pixels against the reference | not started; waits for `17-draw:05-renderers-on-draw` |
| `11-polish:43-test-card-review` The test card's review mode | not started; redone on `17-draw:03-cpu-reference` |
| `11-polish:50-decorated-designs` Designs that need more than tokens | not started |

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
