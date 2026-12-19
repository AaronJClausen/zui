## 11-polish:97-hit-area-apart — A control's hit area grows without its look

Raising the target floor, as a touch pointer or larger targets do, makes
a toggle, a checkbox or a link grow to the floor, look and all, when it
is only the area the pointer may hit that should grow. An element's hit
region is separate from its drawn box: larger, centered on it, and
leaving its look and its layout alone. Several users have asked for it.

**Grounding** (at `13b952a7`, the owner's request of 2026-12-18).

- `Tokens.target_floors` (`core/src/design.zig:1057`) becomes a part's
  `min_size` (`:1181`), and the widgets size checkboxes, radios, links,
  closes and actions to it (`core/zui_widgets/zui_widgets.zig:1080`,
  `:1181`, `:1206`, `:1223`, `:1288`, `:1306`), so the floor is the
  drawn size.
- A hit is tested against the element's laid-out box; nothing lets it
  reach past what is drawn.
- In the capability test of 2026-12-16 (`zui-effect-capability-test`,
  `notes/zui-friction.md`), five 16-unit swatches 22 apart could not
  each be a 24-unit target without `overlapping_controls`, so the row
  became one control picked by `ui.pointerLocal`; text links and sliders
  reached 24 by padding the page does not draw, taken back from their
  containers.

**Plan.**

- **The hit region its own:** an element may declare a hit size, a floor
  on each axis, its region grown about its box to it without moving or
  resizing anything drawn or laid out; the widgets give their target
  floor there, not in `min_size`.
- **The wrinkles, settled in SPEC.md first:** two grown regions that
  overlap give the pointer to the nearer box; a region is cut by its
  clip, so a control at a scroll view's edge is not hit outside it; the
  layout may still keep a gap so neighbours' regions do not overlap
  much, or not, which the design's spacing says; the audit's target
  check and the accessibility bounds read the hit region.
- Hit testing stays as fast: `counts` and `bench-compare`.

**Done when.**

- [ ] with a coarse pointer, a toggle, a checkbox and a link draw at
  their fine-pointer size and are hit across the touch floor, in tests
- [ ] neighbours' overlapping regions give each pointer position to the
  nearer control, and a clip cuts a region
- [ ] the audit's target check passes on the hit regions
- [ ] `counts` within 2% and `bench-compare` calls no slowdown
- [ ] the owner's look at the tour with a coarse pointer

**Waits for** nothing.

**Spec.** §9, §18.5, §18.8, §19.2.

**Status.** Not started.
