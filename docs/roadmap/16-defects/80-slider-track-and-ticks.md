## 16-defects:80-slider-track-and-ticks — A slider's ticks stay in its clip, and its track meets under the thumb

On the tour's Settings, Appearance, a slider scrolled out of its list
still draws its tick marks, over the list's header, the page's header
and the window's title bar. The ticks do not take the design's corner
shape, and the filled and empty halves of the track leave a gap beside a
round thumb.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
2026-12-14).

- **The ticks float.** `sliderTicks`
  (`core/zui_widgets/zui_widgets.zig:3677`) declares each tick as a
  floating box attached to the slider, at `.z = 1`, so it is not clipped
  by the scroll container the slider is in.
- **The ticks' shape.** Each tick takes `decorationOf` its part,
  `slider_tick_filled` or `slider_tick_empty` (`:184`, read at `:1095`);
  whether its corners follow the shape role's `corner_shape` is to be
  confirmed. Open decision 4 in `docs/roadmap/decisions.md`, round parts
  in a continuous design, bears on what "following" means for a full
  radius.
- **The track stops at the thumb's box.** The filled half, the thumb and
  the empty half are three siblings in a row (`:3651-3667`), so each
  half ends where the thumb's square box begins, and a round or squircle
  thumb leaves the track's ends showing a gap beside it.

**Plan.**

- Draw the ticks inside the slider's own clip: as children laid out in
  the track, or floating with the clip of their parent, whichever the
  core offers; if a floating element cannot take its parent's clip, say
  so here and add that to the core first.
- Give the ticks the corner shape and radius of their shape role, as
  every other part of the slider takes its own.
- Run each half of the track under the thumb to its center, behind it,
  so the two halves meet and no gap shows at any thumb shape, border
  width or corner setting.

**Done when.**

- [ ] a `zui_testing` test scrolls a slider with ticks out of its list
  and finds no tick's command outside the list's clip
- [ ] the ticks' commands carry their shape role's corner shape in a
  `continuous` design and a `round` one
- [ ] the filled and empty halves overlap the thumb's rectangle at every
  value, including `min` and `max`, in a test of the commands
- [ ] the tour's Settings, Appearance, scrolled, shows no tick over the
  headers, seen in a screenshot

**Waits for** nothing.

**Spec.** §18.7, §19.2.

**Status.** Not started.
