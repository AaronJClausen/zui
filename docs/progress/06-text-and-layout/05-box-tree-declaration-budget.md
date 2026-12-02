## 06-text-and-layout:05-box-tree-declaration-budget — The box tree's declaration within budget

**Plan.** With `06-text-and-layout:03-static-styles`'s config references
in place, cut the per-element stores of `open`, and store the flags
without reloading the element's fields, through a different `Element`
shape if the compiler cannot be led to it. **Done when:**
`zig build bench -- --check-targets` meets the declaration budget on the
reference machine, and no scenario is slower by `bench-compare`.
**Spec.** §5.1, §10.1, §20.2.

The box tree declares in 48.9 to 50.2 µs at best over five runs of
`zig build bench -- --check-targets`, against 55 µs, and lays out and
emits in 89.2 to 93.5 µs. Callgrind's profile of an `open` after
`06-text-and-layout:03-static-styles` put most of what was left in two
places that were not the stores of element storage:

- **The element's switches.** Zig writes a `bool` field of a struct
  literal as one bit and reads it as a byte, and LLVM cannot forward a
  store to a wider load, so the scene's `Element` stayed on the stack:
  every `open` stored `interactive`, `focusable`, `focus_scope` and
  `disabled` and loaded and masked them back, about 25 instructions. An
  optional is stored and loaded as bytes, and its defaults fold, so the
  four are `?bool`, null meaning false. They are written as before, and
  SPEC.md §10.1 records why. A switch set at run time still costs a
  store and a load, half of what a `bool` did. `Axes` was a two-bit enum
  with the same problem, so it is a byte.
- **Reloads through the frame.** The copied layout and decoration take
  their slot in a local before the copy, so the cursor is not loaded
  again after it.

And in element storage, `child_count` and `flow_child_count` are one
array of pairs, `child_counts`, so declaration zeroes both in one store
and counts a flow child in one addition; the passes read each half as
before. `fit` takes each element's sizing from `contentSize`, which
already read its layout, and a text element's from the default layout
without reading its reference.

`zig build counts` against `beb36f5`, in a local Docker container: the
box tree's declaration −24.1% (574,326 to 436,050) and its `endFrame`
−1.1%; the static-styled tree's declaration −31.2%, the wide tree's
−35.0% and depth 64's −15.0%; the texts' declarations −3.1% to −6.9%;
every scenario fewer in both phases.
`zig build bench-compare -- beb36f5` (6 rounds): the box tree's
declaration −15.6% (58.3 to 49.6 µs), the static-styled tree's −20.8%,
the wide tree's −11.9%, depth 64's −13.3%; warm text's `endFrame` −6.6%
(97.9 to 91.5 µs), the box tree's −2.6%; none slower. Against `342b04a`,
before `06-text-and-layout:03-static-styles` (8 rounds), warm text's
`endFrame` is +1.4%, within noise, where
`06-text-and-layout:03-static-styles` had left it +7.0%.

Tried and dropped:

- **The content kind in the flags,** saving one store an element:
  declaration −1%, but `endFrame` +1%, from masking the kind out of the
  flags in every pass;
- **`sizingOf` answering a text element without its reference,**
  everywhere: warm text's `endFrame` −0.4% and its read misses −1.2%,
  but the box tree's `endFrame` +2.5%;
- **the pair of child counts as a packed struct:** the same declaration,
  but the box tree's `endFrame` +2.9%, from extracting each half.
