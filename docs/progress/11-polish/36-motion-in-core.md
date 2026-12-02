## 11-polish:36-motion-in-core — Motion in the core

Tweens and springs the widgets can reach, with the design's motion in
its tokens, as the owner chose.

**Grounding** (at `1aa1061`). `zui_motion` holds `Easing`, `tween` and
`spring` (`core/zui_motion/zui_motion.zig:15`, `:65`, `:115`), built on
`ui.state` and `ui.dt`; `zui_widgets` cannot import it (SPEC.md §3.3).
The design's motion tokens, from press to reorder, are in
`docs/plans/default-ui-designs/exports/tokens.zig.txt`.

**Plan.** `Easing`, `TweenOptions`, `SpringOptions`, `tween` and
`spring` move to `core/src/motion.zig`, exported as `zui.motion`;
`zui_motion` re-exports them, so its callers do not change. `Tokens`
gains `motion`, each token a `TweenOptions` or `SpringOptions` and the
press scale, which `zui_design.resolve` writes from the default design.
ARCHITECTURE.md §6's motion row and SPEC.md §19.9 say where motion
lives.

**Done when.** `zui_motion`'s tests pass unchanged through the
re-export; `counts` is within 2% of the parent commit, since nothing
that does not animate calls the moved code; core's checks for a change
to `core/src/`; `test-all` and `check-all`.

**Spec.** §19.9.

**Status.** Done: `core/src/motion.zig`, exported as `zui.motion`, holds
`Easing`, `TweenOptions`, `SpringOptions`, `tween` and `spring`, moved
from `zui_motion` unchanged but for reaching `Id`, `Color`,
`ExtendedColor` and `Instant` through their core files; `zui_motion`
re-exports them, and its 12 tests and its compile-error case pass with
`tests.zig` and the message untouched. `zui.design.Motion` holds the 13
motion tokens and `press_scale`; the design owns it as `Design.motion`,
and `Tokens.motion` defaults to `.{}` (`zui.motion`'s own options and a
scale of 1), so every existing literal compiles; `zui_design.resolve`
copies it as declared, since under reduced motion the tweens and springs
land by themselves. `zui_design.default` carries the approved values.
New tests: core's `tests/motion.zig` (`zui.motion` reached directly, and
a token driving a tween), `zui_design`'s default motion reaching every
token, a custom design's motion reaching the tokens in every theme, and
`resolve` writing `motion` in the poisoned-tokens sweep;
`core/tests/instantiate.zig` springs and tweens through `zui.motion`
with the default design's tokens. `test` in Debug, ReleaseFast,
ReleaseSafe and `x86-linux`, `check` for `wasm32-freestanding` and
`powerpc-linux`, `test-all` and `check-all` pass. `counts -- --compare`
against `2ba7904`: all 175 events +0.00% (4096 boxes at depth 8: declare
438141, endFrame 1265648 instructions, unchanged), since nothing that
does not animate calls the moved code.
