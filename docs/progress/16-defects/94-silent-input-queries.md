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

**Status.** Done: without `-Dzui-debug` the counts stay within 2% of the
run's start, 7155f084 (the largest +0.51%, from the corners landed
beside it). With `-Dzui-debug`, `clicked`, `pressed`, `click`,
`contextRequested`, `doubleTapped` and `manipulation` record the id
asked about (unless the previous frame showed it with a hit region) in a
256-id record in `Memory`; at the end of `endFrame`, each recorded id
whose element this frame's results show without a hit region is counted
in `Diagnostics.silent_input_queries` and named in
`Frame.silentInputQueryIds` (16 kept), which the `zui_debug` panel
prints. Ids past the record are counted in
`Diagnostics.unchecked_input_queries`. Not a failure: `ok` and `check`
ignore both. Both fields are `void`, the record and lists zero-size and
the recording an empty inline function without `-Dzui-debug`, so
`counts` should not move; the orchestrator runs it. `hovered`, `dropped`
and `draggedOver` are left out on purpose: they answer for an element
through interactive descendants. Tested with `-Dzui-debug=true` and
without (the tests skip): `core/src/tests/interaction.zig` (named, none
for a region, overflow) and `core/zui_debug/tests.zig` (the panel);
`zig build check` passes with and without. SPEC.md's input queries are
§11.3 (the item's "§9" is the text chapter): it is now in §11.3, §17.1,
§17.2 and the option table; `docs/feature-tour.*` note it under ids.
