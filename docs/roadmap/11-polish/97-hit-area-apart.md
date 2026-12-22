## 11-polish:97-hit-area-apart — A control's hit area grows without its look

Raising the target floor, as a touch pointer or larger targets do, makes
a toggle, a checkbox or a link grow to the floor, look and all, when it
is only the area the pointer may hit that should grow. An element's hit
region is separate from its drawn box: larger, centered on it, and
leaving its look and its layout alone. Several users have asked for it.

**Grounding** (at `13b952a7`, the owner's request of 2026-12-18).

- `Tokens.target_floors` (`core/src/design.zig:1054`) becomes a part's
  `min_size` (`:1178`), and the widgets size checkboxes, radios, links,
  closes and actions to it (`core/zui_widgets/zui_widgets.zig:1085`,
  `:1190`, `:1215`, `:1232`, `:1297`, `:1315`, `:1316`), so the floor is
  the drawn size; lines as of `f0384ea3`.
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

- [x] with a coarse pointer, a toggle, a checkbox and a link draw at
  their fine-pointer size and are hit across the touch floor, in tests
- [x] neighbours' overlapping regions give each pointer position to the
  nearer control, and a clip cuts a region
- [x] the audit's target check passes on the hit regions
- [ ] `counts` within 2% and `bench-compare` calls no slowdown
- [ ] the owner's look at the tour with a coarse pointer

**Waits for** nothing.

**Spec.** §10.1, §11.1, §13.5, §18.5, §18.8, §19.2.

**Status.** Built; waiting on the owner. SPEC.md states the hit region
(§11.1, `Element.hit_size` in §10.1, accessible bounds in §13.5, the
floors in §18.5, the audit in §18.8, the widgets in §19.2): a region
grows evenly about its box, cut by its clip; a point on a drawn box goes
to that element as before, and the growth takes a point only inside the
element it lies in, or on none, the nearer box winning between two grown
regions, ties to the one painted last; the layout keeps no room for it.
The core keeps the box of each grown region beside it and tests it only
when a hit lands outside a box. `Look.min_size` is now `hit_size`; the
widgets' `Style.hit_size` carries it, and a check box, a radio, a
switch, a link, a chip's close and a toast's or a banner's action and
close declare it, drawn at `zui.design.pointer_floor`;
`control_height_growth` holds what a coarse pointer added too, so the
marks keep a fine pointer's size. The audit's `target_size` reads hit
regions; `overlapping_controls` keeps the drawn boxes. `counts` against
`f0384ea3`: every scenario within 2%, the most +1.19% (4096
static-styled boxes, declare), `--compare` passing. `bench-compare` in
benchmarking mode, against `f0384ea3`, with this machine's noise bands
calibrated on 2026-12-21: the declare phases 1.0% to 2.4% faster (4096
static-styled boxes, 4096 interactive boxes, 1000 new strings), the
endFrame of 4096 static-styled boxes −1.5% and not called, and
`init, default config` 1.2% slower, 63.6 µs to 64.3 µs, since `Memory`
holds each element's hit size and each region's box (`initBuffer`
unchanged). Kept, by the owner's choice of 2026-12-21: a table of hit
sizes bounded by a new limit made `init` the same and `Memory` about 80
KB smaller, but with the same instructions and simulated misses it made
most declare phases 1% to 3.5% slower over eight layouts, where
`Frame`'s other per-element arrays moved. Remains: the owner's look at
the tour with a coarse pointer.
