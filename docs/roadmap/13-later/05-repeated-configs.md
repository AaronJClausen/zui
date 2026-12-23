## 13-later:05-repeated-configs — Layouts and decorations copied once a frame

An element that declares the same layout or decoration as one before it
points at that copy, where today each makes its own.

**Grounding** (at `73ea1d8f`; the plan is finding 1 of
`DOD-AUDIT-2026-12-01-ed385f7.md`).

- Each element's own `Layout` and `Decoration`, 56 bytes each, are
  copied into the frame (`core/src/context.zig:2242`, `:2251`). The
  audit counted 4,098 layouts and 1,536 decorations copied in a frame of
  the box tree, for 8 distinct layouts and 1 decoration.
- The same tree on static styles, which copies neither, was declared in
  29.7 µs against 58.6.

**Measured: narrower fields.** On 2026-12-23, two prototypes stored
sides in `u16` steps of 1/64 unit, against `73ea1d8f` with
`bench-compare`, turbo off. Neither was kept.

| Prototype | Declaration | `endFrame` |
|---|---|---|
| `Decoration` 40 bytes: radii and border widths narrowed | -3.6% to -5.8% where boxes have only a background, -3.3% with a border and radii on 4,000 boxes, about -1% on the interactive boxes | no change called |
| `Layout` 48 bytes: padding narrowed | -3% to -7.4% in most scenes, none with 4,000 bordered boxes | +5.2% and +6.9% on the two box trees, up to +4% in others |

- So the bytes copied for a decoration are worth saving, and those of a
  layout are not worth converting back in every pass that reads them.
- Narrowing a decoration has a price: sides stop at about 1,023 units
  and round to 1/64, `Ui.Decoration`'s public types change under every
  widget, and 4,000 bordered boxes take 8.4% more instructions to
  declare.
- Sharing repeats saves the same copies, keeps `f32`, and leaves the
  public types alone, so it is tried first.

**Plan.**

- **Share within a frame:** the audit's 64-slot direct-mapped table, for
  layouts and for decorations. A value that matches its slot's last copy
  points at it; any other is copied as today, so no limit changes.
- **Rounding changes a copy in place.** Since
  `16-defects:93-systemic-snapping`, the layout takes a layout copied
  into the frame to be its element's alone: `ownLayoutOf` gives one
  element's padding a row of cells through it (`core/src/layout.zig`).
  With shared copies it must copy first, or that padding reaches every
  element that shares it, and `frame.layouts` still needs room for the
  copy.
- **Then, if widgets still pay for building their values,** reference
  looks baked when the design resolves. It relaxes the rule that only
  comptime makes a `Static`, which is the owner's decision.
- **Narrow a decoration only if** the copies that remain still cost
  enough to measure, and then with the owner's word on its precision.

**Done when.**

- [ ] `bench-compare` calls the declaration of the box tree, the wide
  tree and the tooltip grid faster, and no `endFrame` slower
- [ ] a scene whose every value differs is measured, and what the lookup
  costs it is stated
- [ ] `counts` within 2% elsewhere

**Waits for** `11-polish:101-corner-system`, which may change what a
decoration holds.

**Spec.** §5.1, §10.3, §20.2.

**Status.** Not planned; taken up with a need or a measured win.
