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

**Status.** Done 2026-12-13, plan item 15 of
`SEAM-PLAN-2026-12-13-a61d5d3a.md`: `zui_app.Text` holds the adapter and
its check, its three messages pinned under `core/`, and each app's
`Text` calls it. `zig build test-compile-errors`, `test-unit-1` and
`test-unit-2` pass in `core/`, and `zig build test` in the tour, the
test card, the review and the profile viewer.

**Changes.** The adapter is
`Text(FontSystem, Renderer, Typeface, glyphs, app_name, possessive)`:
the tour's seven typefaces differ from the other apps' three, so each
app passes its own `Typeface`, and core does not depend on
`text/glyphs`, so each passes the `zui_glyphs` module. The tour, the
test card and the profile viewer no longer have compile-error cases of
their own.
