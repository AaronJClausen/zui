## 11-polish:112-padded-text — A label centered by its ink costs no element of its own

`zui_widgets.centeredText` and `textOnBaseline` pad a text by a few
pixels, and each wraps it in an element to do so. A text that carries
its own padding would need none.

**Grounding** (at `837688b9`, from `11-polish:77-alignment-pass`,
measured on 2026-12-23).

- `padded` (`core/zui_widgets/ink.zig`) opens an element with the
  padding, declares the text and closes it. `ui.text` takes a style and
  no layout, so there is no other way.
- A settled frame of the tour's screens holds 69 to 203 more elements
  for it, and takes 8% to 33% more instructions than before the pass
  (`11-polish:77-alignment-pass`, *What it costs*). In a profile of all
  the screens, the helper's own functions are a few percent.
- The elements also count against an application's `max_elements`.

**Plan.** Weigh, by `counts`, a text record that holds an inset above
and below its lines and before and after them, against a padding in the
layout the text's element already has; either way a text declared
without one must cost what it does today. Then `centeredText` and
`textOnBaseline` declare one element, and `findMisplacements` reads the
inset where it now looks for the wrapping element.

**Done when.**

- [ ] a centered label is one element, and the review's images are what
  they were
- [ ] `counts` within 2% for the texts that declare no inset, and the
  tour's frames measured again beside the table of
  `11-polish:77-alignment-pass`

**Waits for** nothing.

**Spec.** §7, §8, §18.8.

**Status.** Not started.
