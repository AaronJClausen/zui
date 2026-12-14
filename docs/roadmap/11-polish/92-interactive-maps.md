## 11-polish:92-interactive-maps — A map that pans, zooms and is chosen from

The static map, interactive: pan by drag and keys, zoom by pinch, wheel
and keys with momentum, markers and areas that are hovered, focused and
chosen, and tiles loaded as the view moves.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
2026-12-14).

- Stage 7's gestures arbitrate pan, zoom and momentum, a pinch inside a
  map among them (`docs/progress/07-gestures/`).

**Plan.** Pan and zoom on `11-polish:91-static-maps`, through the
gestures' intents, bounded by the data's zooms; tiles at the next zoom
fetched ahead and the last ones kept while new arrive; a marker's
semantics and keys; a map inside a list scrolls the list unless the map
is focused or pinched.

**Done when.**

- [ ] `Driver` tests pan, pinch, wheel and key the map, and choose a
  marker by pointer and by keyboard
- [ ] a map in a scrolling list scrolls the list on a vertical drag
- [ ] moving the view keeps tiles on screen and allocates nothing

**Waits for** `11-polish:91-static-maps`.

**Spec.** §11, §19.2; the map's own section.

**Status.** Not started.
