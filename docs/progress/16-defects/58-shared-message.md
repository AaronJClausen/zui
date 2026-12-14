## 16-defects:58-shared-message — One failure message for every GPU backend

Four backends carry the same file, byte for byte.

**Grounding** (at `e280ab86`, from the comment audit of `draw/` and
`gpu/`: read in the code, not reproduced).

- `gpu/gl/src/message.zig`, `gpu/vulkan/src/message.zig`,
  `gpu/direct3d/src/message.zig` and `gpu/webgl/src/message.zig` are
  identical: `Message`, fixed storage for a failure's text, with `set`,
  `append`, `unused`, `commit` and `text`.
- Each backend's `failureMessage()` returns its `Message`'s text; the
  recording backend in `gpu/src/` has no message.

**Plan.** Move `Message` into `zui_gpu`, which every backend already
imports, and delete the four copies. Its doc moves with it, and it gains
a test in `gpu/src/tests.zig` of text cut off at its storage.

**Done when.**

- [ ] no backend package has a `message.zig`
- [ ] `zig build test` passes in `gpu/`, `gpu/gl/`, `gpu/vulkan/` and
  `gpu/webgl/`, and `zig build check` in `gpu/direct3d/`

**Waits for** nothing.

**Spec.** §16.8.

**Status.** Done: the four backends' `message.zig` were byte for byte
the same; `Message` is now `zui_gpu.Message` (`gpu/src/message.zig`),
the copies are deleted, and its test of text cut off at its storage is
in `gpu/src/tests.zig`. `zig build test` passes in `gpu/`, `gpu/gl/`,
`gpu/vulkan/` and `gpu/webgl/`, and `zig build check` in
`gpu/direct3d/`.
