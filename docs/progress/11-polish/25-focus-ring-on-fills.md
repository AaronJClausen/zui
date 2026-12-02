## 11-polish:25-focus-ring-on-fills — A focus ring that shows on a filled control

The focus ring stands apart from the control it rings and from what is
around it, also on a control filled with the accent.

**Grounding** (at `3f8357f`). `11-polish:20-appearance-audit` found the
ring of the tour header's checked `1 Hz` checkbox
(`apps/tour/src/tour.zig:285`, `widgets.checkbox`) at Lc 0 and 1:1 in
light and Lc 16 and 1.48:1 in dark, against the non-text target of Lc 45
and 3:1: the box is drawn in `accent` (`checkbox_box_checked`,
`core/zui_widgets/zui_widgets.zig:419`), and the ring, the `focus` role,
lay on that fill. `Tokens.lookIn` (`core/src/design.zig:581-587`) drew
the ring as the part's own border, `focus_ring_width` wide, inside its
fill; `focus_ring_offset` was resolved
(`core/zui_design/zui_design.zig:170`, 2 units) but nothing read it.
`zui_widgets.DesignSkin` copies that border into `Style.focus_ring`
(`core/zui_widgets/zui_widgets.zig:312`), which `decorationOf` (:1078)
draws in place of `border` while the control is focused. The audit
(`core/zui_design/audit.zig:228-236`) measures a border in the focus
color 1 unit outside and 1 unit inside its command's bounds. No
decoration drew outside its element without taking space: a shadow with
spread is an optional command, which the terminal does not draw, and one
per element, so it has no gap; a floating element cannot be sized to its
parent plus a margin (`core/src/layout.zig:471-486`); and a ring that
touches the fill cannot be recolored to clear both neighbours, since
light's accent (#2f62e9) is about Lc 70 from white and black on it only
about Lc 25.

**Plan.** Draw the ring outside a filled control, with a gap in the
surface's color, or give `focus` a color apart from `accent` in both
themes; take whichever keeps the ring Lc 45 and 3:1 from both its
neighbors in light, dark and high contrast.

**Done when.** The tour's test no longer expects a `focus_ring_contrast`
finding, in light or dark; `test-all`, `check-all`.

**Spec.** §18.2, §18.4.

**Status.** Done in one commit, with the offset ring, the owner's choice
over a floating ring sized from the last frame or a shadow. `zui.Border`
gains `offset`: above zero, the outline is drawn that far outside its
element, as the same `border` command with its bounds grown by the
offset and the width on each side and each rounded corner's radius by
the same, so the ring stays concentric, and a square corner stays
square. It takes no space and changes neither layout nor hit testing; an
offset of zero emits the command as before. This had to be in core, not
a module: nothing in the public API draws outside an element without
taking space, in every renderer, with a gap. `Tokens.lookIn` gives the
focus ring `focus_ring_offset`, so the default design's ring is 2 wide,
2 out from the part, with the surface between, as the approved spec
draws it; the audit then measures it against the gap and what lies
outside, both the surface around the control. A ring at the edge of a
clipping parent, or of an element that clips its own children, is cut
off by that clip. The ring still replaces the part's outline while
focused, so an unchecked box or a slider's thumb shows its ring and not
its outline. `zui.Decoration` grows from 52 to 56 bytes. The tour's test
no longer expects a `focus_ring_contrast` finding in light or dark; it
finds only the 32 targets of `11-polish:26-small-targets` in each.
`core/src/tests/borders.zig` pins a border without an offset, one with
an offset and rounded, clamped and square corners, and the element's own
commands left in place. Every widget still passes the audit in all four
schemes and three densities, and a new test in
`core/zui_widgets/tests.zig` focuses each control in turn, the
disclosure, every button variant, the checked and unchecked boxes and
the dropdown, and finds one ring and no `focus_ring_contrast` finding in
every scheme. It leaves out two things that focusing them found, which
were there before this item and are not the ring on a fill: the slider's
thumb, whose ring crosses the `accent` track on either side of it (Lc 0
in light and light high contrast, Lc 31 in dark), as the ring drawn
inside the thumb did; and the focused dropdown's `v`, `on_surface_muted`
on the focused layer of `surface_sunken`, Lc 65 in light and 88 in light
high contrast, below text's 75 and 90. Neither has an item yet.
`counts -- --compare` against `3f8357f`: instructions unchanged in every
scenario but `documents view` endFrame (+0.02%), the `3000 cells`
endFrames (+10 instructions) and `1000 labels, rendered` endFrame
(+0.01%). Passing: core's `test` in all three modes, `check` for
`wasm32-freestanding` and `powerpc-linux`, `test -Dtarget=x86-linux`;
`apps/tour`'s `test` in all three modes, `check` and
`check -Dtarget=x86_64-windows`; the raylib renderer's
`tour -- --hidden --frames 600 --cycle 50` (`diagnostics ok: true`) and
screenshots of Clickable Chaos, Kanban and Preferences, in which nothing
is focused, since the screenshot flag cannot focus a control; the
terminal renderer's `tour -- --dump --every-screen`; `hosts/web`'s
`test-demo`; `test-all` and `check-all`. `hosts/web`'s `test-draw` fails
on one frame, Clickable Chaos's turned cards
(`10-reach:09-turned-edges-agree`), with no focus ring in it.
