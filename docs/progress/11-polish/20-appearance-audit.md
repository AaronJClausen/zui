## 11-polish:20-appearance-audit — The appearance audit

Checks of a finished frame's commands, which catch what the declarations
cannot: custom drawing and colors declared `.unchecked`.

**Grounding** (at `3f4ff58`). A frame's commands are in paint order
(SPEC.md §13.2), so the rectangle beneath a text command is found by
walking back. The terminal tour already fails on text cut short
(`renderers/terminal/examples/tour.zig:40`). Hit regions and semantics
are kept beside the frame (SPEC.md §13.4, §13.5).

**Plan.** `zui_design.audit(Ui, frame, tokens, options) Findings`, into
room the caller gives: text contrast against what is painted beneath,
focus ring contrast, hit target size, text cut short, overlapping
controls, and each `zuiDistinguish` pair under every color vision
simulation. Each finding names its element, its check and the measured
value.

**Done when.** `zui_design`'s tests: a scene with one fault of each kind
reports exactly those; the tour's every screen audits clean, or each
finding is an item.

**Waits for** `11-polish:14-zui-design`.

**Spec.** §18.8.

**Status.** Done. `core/zui_design/audit.zig`:
`zui_design.audit(frame, options, room) Findings` checks a finished
frame into the caller's room, allocating nothing, keeping what fits and
counting the dropped, as `Repairs` does. A `Finding` names its element,
the index `Frame.inspect` takes, and its id hash, its check
(`AuditCheck`), and in `Measured` the value with its target: a contrast
with the two colors measured, a size and the floor, a line's width and
how much of it shows, the other control and the overlap. Text is
measured at the middle of each line against the topmost rectangle,
border band or gradient painted there, found by walking back through the
commands with their clips and blending translucent fills, over
`AuditOptions.page_background`; text over an image, a material or a
custom command, or inside a transform, is not measured, nor is a
disabled element's. `title` size and up takes a new tier,
`Tier.large_text` (Lc 60 and 3:1). A focus ring is a border in
`AuditOptions.focus_ring_color`, since the frame does not record focus,
measured just outside and just inside it. A target is every interactive,
enabled, visible element against the floor; text is cut short when a
line runs past its clip's side, where no enclosing clip scrolls
sideways; two controls overlap when their visible areas, inside every
clip around them, meet by more than half a unit, in one floating layer,
neither inside the other.
`auditDistinguished(tokens, components, *Findings)` checks
`zuiDistinguish` pairs in the colors `tokens.look` gives, with a chosen
accent and color vision. `AuditOptions.fromTokens` takes the page, the
focus color, the floor and the title size from tokens. An element
without an id is found by searching from the last one found, since
commands come nearly in declaration order. Eight tests in
`core/zui_design/audit_tests.zig`: one fault of each kind found exactly,
naming its element and value; a clean scene clean; room for 2 of 5
keeping the first and dropping 3; checks turned off; a translucent fill
blended; a disabled control's text skipped; large text's target;
distinguish pairs, with a cue and apart; `fromTokens`.
`core/tests/instantiate.zig` runs both audits.

The tour's test audits every screen in light and dark, settled, with Tab
pressed so a control shows its ring: 2,418 findings, none dropped in a
room of 1,024. 2,350 are text contrast in the tour's palette, which
moves to tokens in `11-polish:19-default-design`, whose Grounding and
Done when now carry them; 2 are the focus ring on the checked `1 Hz`
box, `11-polish:25-focus-ring-on-fills`; 66 are 33 targets below 24
units in each theme, `11-polish:26-small-targets`. Nothing is cut short
and no controls overlap. The test classifies each finding by check and
by the palette entry its text is drawn in, or the screen of its target,
and fails on a finding it cannot classify and on a recorded cause no
longer found. The harness had shown the light overview in dark: the tour
asks for dark when it starts, and that came after the requested theme in
the first frame, so the harness now draws a frame before it asks. In
ReleaseFast an audit of a tour screen takes 53 µs (Time Machine, 306
commands) to 680 µs (Break It, 2,546 commands), and 1.6 ms for Clickable
Chaos, whose 800 elements are mostly controls the overlap check pairs,
measured while other builds shared the machine.
