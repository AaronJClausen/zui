## 16-defects:74-appearance-typefaces — A typeface change resolves the design again

`zui_appearance.State.follow` may miss a change to `typefaces`, so the
tokens keep the old face until something else changes.

**Grounding** (at `fe9f4c3d`, from the documentation audit of `docs/`
(2026-12-13): read in the code, not reproduced).

- `follow` (`core/zui_appearance/zui_appearance.zig:223`) returns early
  when the preferences and the design index are unchanged (lines
  234–235).
- `self.typefaces` is applied only after that return (line 239), and is
  not part of the comparison.

**Plan.** First confirm it: a test in `core/zui_appearance/tests.zig`
that sets `typefaces` after a first `follow` and checks the next
`follow` resolves again. If it does not, make a typeface change resolve
the design again, such as by remembering the typefaces last resolved.

**Done when.**

- [ ] a test changes `typefaces` alone and sees the tokens follow

**Waits for** nothing.

**Spec.** §18.

**Status.** Done: `State.follow` remembers the `typefaces` it last
resolved, by pointer, and resolves again when they change; a test in
`core/zui_appearance/tests.zig`, failing before the fix, changes
`typefaces` alone and sees the body font token follow, with no second
resolve on the next frame.
