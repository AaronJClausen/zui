## 16-defects:94-silent-input-queries — Asking about input an element cannot receive is reported

`ui.clicked(id)`, `pressed`, `contextRequested(id)` and their kin answer
false forever for an element that declares nothing giving it a hit
region, with no word to the application. In a debug build, the frame
says so, naming the id.

**Grounding** (at `13b952a7`, open decision 1, made by the owner on
2026-12-18).

- An element has a hit region only when it declares interaction, focus,
  gestures, scrolling, `disabled` or pointer capture; a query about any
  other answers false.
- The services example's right-click menu failed this way until its root
  was made interactive (`46880a2`), found only by a person.

**Plan.**

- In a debug build (`zui-debug`), each query about input records the id
  it asked about; at the end of the frame, an id whose element was
  declared without a hit region is counted in `Diagnostics` and named in
  `zui_debug`'s diagnostics, once an id.
- Off, it compiles to nothing.

**Done when.**

- [ ] a test asks `clicked` and `contextRequested` of an element with no
  region and finds it named, and of one with a region and finds nothing
- [ ] `counts` unchanged without `zui-debug`

**Waits for** nothing.

**Spec.** §9, §17.2.

**Status.** Not started.
