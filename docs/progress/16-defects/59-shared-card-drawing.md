## 16-defects:59-shared-card-drawing — One test-card harness for the GPU backends

Three backends repeat the code that draws the test card and compares it
with its approved images, and the READMEs say it should be merged.

**Grounding** (at `e280ab86`, from the comment audit of `draw/` and
`gpu/`: read in the code, not reproduced).

- `gpu/gl/src/card_drawing.zig` (236 lines),
  `gpu/vulkan/src/card_drawing.zig` and
  `gpu/direct3d/src/card_drawing.zig` (240 each) differ only in
  `window_rows_count_up`, a `rows_count_up` line and `startOrSkip`.
- Their `test_card_tests.zig` (34, 27 and 27 lines) are near-copies.
- `gpu/vulkan/README.md:162` and `gpu/direct3d/README.md:117` record the
  duplication under *Limits*.
- CLAUDE.md puts a part two harnesses would repeat in
  `core/zui_testing/harness.zig`, generic over the renderer and its
  text.

**Plan.** Move the card's drawing, its handles, `Distance`, `writeTable`
and the comparison into one generic harness, in `core/zui_testing/` if
it needs only the GPU contract's types through its parameter, or in
`gpu/` beside the contract if it needs `zui_gpu`. Each backend keeps
only how it starts or skips and how its window's rows count. Remove the
*Limits* lines.

**Done when.**

- [x] no backend package has a `card_drawing.zig`, and each
  `test_card_tests.zig` holds only what differs
- [x] every scene of the test card passes in `gpu/gl/` and `gpu/vulkan/`
  (`zig build test`, `zig build conformance`), and `gpu/direct3d/`
  compiles here and passes on Windows

**Waits for** nothing.

**Spec.** §16.8.

**Status.** Done. On 2026-12-22, on Windows 11, `zig build test` (13)
and `zig build conformance` (5) in `gpu/direct3d/` pass on an NVIDIA
adapter in Debug, ReleaseSafe and ReleaseFast, and in Debug on WARP, the
largest difference 2 and no pixel beyond tolerance. The card's drawing,
handles, table writes, start or skip and comparison are one harness,
`gpu/src/test_card_drawing.zig` (`CardOn(Backend, start)` with
`expectEveryScene`), built into each backend's tests by `zui_gpu`'s
build function `testCardModule`, since it needs `zui_draw` and the test
card, which `zui_gpu` does not import. No backend has a
`card_drawing.zig`, and each `test_card_tests.zig` keeps only its start
and its checks (−538 lines). Every scene passes on OpenGL, OpenGL ES and
Vulkan, in a texture and in a Wayland window, the largest difference 2
and no pixel beyond tolerance; `gpu/direct3d/` compiles here and for
`x86_64-windows`. Whether a window's rows count up is read from
`Backend.zui_api`, as all three copies agreed, and a texture run prints
only the scenes that fail.
