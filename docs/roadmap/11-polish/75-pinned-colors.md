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

**Spec.** §18.1, §18.2, §18.4.

**Status.** Not started.
