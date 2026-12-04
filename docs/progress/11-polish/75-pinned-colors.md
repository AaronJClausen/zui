## 11-polish:75-pinned-colors — A design's own color for a role

A design gives a role a color of its own, and the rest still follows: it
is checked, its text is solved against it, and one that is meant to
break the rules says so with a reason.

**Grounding** (at `6388ef5`).

- **A design gives seeds, never a role's color**
  (`core/src/design.zig:242`).
- **A raw color is a part's,** `.unchecked(color, reason)` in an
  appearance (`:360`, `:422`), drawn as given in every state and listed
  by the audit (SPEC.md §18.2). It colors one part of one component, not
  a role every component shares.
- **An application's own role takes a built-in role's color**
  (`core/zui_design/palette.zig:211`), so a brand's own color has no way
  in but the accent.
- **A design that misses a target at comptime fails the build** with the
  lightness that passes (`core/zui_design/zui_design.zig:230`), its
  messages pinned in `core/build.zig` (`:167`).

**Plan.**

- **Pins.** `Design.pins` gives a role, built-in or the application's
  own, a color in light, in dark or in both.
- **Still solved.** A pinned surface has its text solved against it; a
  pinned text or fill is checked against its partner, and at comptime a
  pair that fails is the compile error a seed's is, naming the lightness
  that passes. The state layers derive from the pin.
- **Unchecked, with a reason.** A pin marked `.unchecked` is drawn as
  given, is not moved, and is listed by the audit with its reason, as a
  part's is.
- **The status roles** are held apart as before unless a pin of one is
  unchecked.
- **The workbench's design file** reads pins, so a pin is tried while
  the review runs.

**As the spec gives it** (SPEC.md §18.1, §18.4, §18.12, written by
`11-polish:64-appearance-in-spec`): `Design.pins` is a
`[]const zui.design.Pin`, each naming its role by name, a `ColorRole`'s
or an extra role's, since `Design` knows no application's roles, with a
`PinnedColor` in `light`, `dark` or both, `.checked` a `zui.Color` or
`.unchecked` an `Unchecked`. A pinned color never moves: its partner
does. Its four messages, a name that is no role, a role pinned twice, an
unchecked pin with no reason and a pair both of whose roles are pinned,
are §18.12's.

**Done when.**

- [ ] a pinned `surface_raised` in dark keeps `on_surface` meeting its
  target on it, and its hovered, focused and pressed layers derive from
  it
- [ ] a pin that misses its target fails to compile with its message
  pinned in `core/tests/compile_errors/`, and the same pin marked
  `.unchecked` compiles and is listed by the audit with its reason
- [ ] an extra role that is pinned draws its own color
- [ ] a design with every surface and fill pinned to a clashing color,
  each unchecked, resolves to exactly those colors
- [ ] SPEC.md §18.2 and §18.4 and the feature tour show a pin

**Waits for** `11-polish:66-colors-from-bases`.

**Spec.** §18.1, §18.2, §18.4, §18.12.

**Status.** Done. `zui.design.Pin`, `PinnedColor` and `Design.pins` in
the core; `zui_design.resolve` applies them as the surfaces and fills
are placed, before any pair is solved (`core/zui_design/pins.zig`). A
pinned `surface_raised` in dark keeps `on_surface` meeting its target on
it in every state, its layers derived from the pin, and the pin left
exactly as given (`pins_tests.zig`); the pin missing its target fails to
compile, "on_surface on surface_raised is Lc 72 in dark, needs 75;
on_surface at L 0.98 passes" (`design_pin_misses_target`), and the same
pin `.unchecked` compiles, is drawn as given in every state and is
listed by `zui_design.uncheckedPins` with its reason. A pinned `brand`
draws its own color, `on_brand` solved against it, and a pinned kind
role, `panel`, its own; every surface and fill pinned `.unchecked` to
clashing colors resolves at comptime to exactly those colors, in light
and dark and in every state. Eight compile-error cases pin the messages:
a name that is no role (with and without extra roles), a role pinned
twice, an unchecked pin with no reason, both roles of a pair pinned, a
pin whose partner moves, no lightness of the free side passing, and an
extra role pinned on a built-in role. The workbench's design file reads
pins (`apps/review/src/design_file.zig`). Every shipped design resolves
as before: `themes`' recorded colors and hashes and the review's stored
verdicts unchanged; `counts` +0.00% in every scenario against `7797290`.

**Changes.** Two messages beyond §18.12's four, both now in SPEC.md: a
pin with no lightness of its partner passing, and an extra role pinned
on a built-in role, which every component shares and so does not move
for it (the plan's "a pinned text or fill moves its partner" holds for
built-in pairs and for two extra roles). A pin that misses its target
fails with the form of a seed's miss, its partner's lightness that
passes; the both-pinned message's example reads Lc 58, the value its
case measures, where the spec had Lc 40. An `.unchecked` pin is checked
against nothing, so its partner is not moved for it either. The runtime
report of a passed-over pin is `Repairs.passed_over_pins`, a list of
role names, not a `Repair`, whose two roles a pin naming no role does
not have.
