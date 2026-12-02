## 11-polish:13-design-vocabulary — The design vocabulary and the appearance contract

`zui.design`: the roles, tiers and contract a component declares its
look in, so that every look can be checked before it is drawn.

**Grounding** (at `3f4ff58`). A look today is the skin contract's:
`zuiStyle(part, state, environment) Style`
(`core/zui_widgets/zui_widgets.zig:196`), over `Part`, a closed enum of
the parts `zui_widgets` draws (`:103`), so a component of the
application's own cannot join it. `Style(Ui)` (`:165`) holds raw colors
and numbers; no declaration says which text sits on which background, so
contrast cannot be checked without drawing. `zui.Color`, `CornerRadius`
(`core/src/style.zig:253`) and `Decoration` (`core/src/style.zig:679`)
are core vocabulary already; modules cannot import one another (SPEC.md
§3.3), so the roles that `zui_widgets`, `zui_design` and `zui_themes`
all name must be the core's too.

**Plan.**

1. `core/src/design.zig`, exported as `zui.design`: `ColorRole`,
   `Space`, `TypeRole`, `ShapeRole`, `CornerSize`, `Target`; `Design`,
   what an application or a theme pack declares;
   `Tokens(Ui, ExtraRoles)`, the resolved values;
   `tokens.look(Component, part, state)`, a part's decoration, padding,
   gap, text style and minimum size in one state.
2. The appearance contract, checked in `core/src/contracts.zig`: a
   component declares `Part` and `zuiAppearance`, and may declare
   `zuiDistinguish`. A part's text or icon names the part it sits `.on`;
   a raw color is `.unchecked(color, reason)`.
3. The compile errors SPEC.md §18.2 quotes, one case each in
   `core/tests/compile_errors/`.
4. `core/tests/instantiate.zig` instantiates `Tokens` and `look` for a
   component with parts and one with extra roles.

**Done when.** Core's tests in all three modes, `check` for
`wasm32-freestanding` and `powerpc-linux`; every message of §18.2
pinned; a component with no `zuiAppearance` costs nothing: the
instruction counts do not move.

**Spec.** §18.1, §18.2.

**Status.** Done:

- `core/src/design.zig`, `zui.design`: the roles and tiers of SPEC.md
  §18.1 and `Density`; `Design`, with the density table of §18.5 and the
  type scale's 1.2 and 15 as defaults, its fonts the integer values of
  the application's `FontId`; `Tokens(Ui, ExtraRoles)`, a color per role
  in each `WidgetState`, filled by a resolver, with `space` and `look`,
  which takes its part and state at run time, switching to a look made
  at comptime for each; `Appearance(Part, parts)` and
  `AppearanceWith(Part, ExtraRoles, parts)` for parts that name the
  application's own roles as `.extra(.brand)`. `zui.CornerShape` is a
  plain enum in `core/src/style.zig`.
- An extra role declares its pair in its enum's `zuiPairs`. A part's
  colors are a `ColorChoice`, a union whose void tags are the
  `ColorRole`s, so `.accent`, `.extra(.brand)` and `.unchecked(…)` all
  take a result type: `parts` is a struct with a field per part, not
  `anytype`, since a decl literal has none in an anonymous literal.
- The contract, `checkAppearance` and `checkExtraRoles` in
  `core/src/contracts.zig`, runs when `look` first reads a component and
  when `Tokens` is made. Its 22 messages each have a compile-error case.
- 12 tests in `core/src/tests/design.zig`; `core/tests/instantiate.zig`
  looks at a component of built-in roles and one of extra roles. Core's
  tests in Debug, ReleaseFast and ReleaseSafe; `check` natively, for
  `wasm32-freestanding` and `powerpc-linux`; `test-all` and `check-all`.
- Instruction counts against `42c0b0a`: all 175 rows identical (4096
  boxes at depth 8 still declare in 436,605).
- SPEC.md §18: a state was named `.normal`, which `zui.WidgetState`
  calls `.idle`; `Appearance`'s `parts` is typed; every message is
  quoted, as a `Chip` in `demo.zig` prints.

For `11-polish:14-zui-design`: `Design` has no seed for an extra role,
so the resolver picks its ramp; a part's outline is paired with its own
surface unless it names `.on`. For `11-polish:16-corner-shapes`: `look`
does not yet answer the shape role's `CornerShape`, which
`Decoration.corner_shape` will carry.
