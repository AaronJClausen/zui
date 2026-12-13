## 16-defects:67-app-text-adapter — The apps share one Text adapter

The review, the test card and the profile viewer carry the same
`text.zig`, the tour the same check, and two of them lack the
`text_without_fingerprint` case.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
finding 5: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's finding 5.

**Plan.** Item 15 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, as one commit
or more.

**Done when.**

- [ ] `zui_app` exports the adapter, its messages pinned once under
  `core/`, and each app aliases it
- [ ] `test-compile-errors` passes in `core/`, and `zig build test` in
  each app

**Waits for** nothing.

**Spec.** §3.4.

**Status.** In progress. Opened 2026-12-13. Plan item 15 is built:
`zui_app.Text(FontSystem, Renderer, Typeface, glyphs, app_name, possessive)`
holds the adapter and its check, its three messages pinned under
`core/`; it takes the typefaces, which differ between the tour and the
other apps, and the `zui_glyphs` module as parameters, since core does
not depend on `text/glyphs`. Each app's `Text` calls it, and the apps'
`text_*` compile-error cases are gone. Next: `test-unit-2` and
`test-compile-errors` in `core/`, and each app's `zig build test`, at
the end of the orchestrated run.
