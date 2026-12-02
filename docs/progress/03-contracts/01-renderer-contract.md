## 03-contracts:01-renderer-contract — The renderer contract and the generated commands

`zui.checkRenderer(Renderer)`:
`zuiSubmit(self, surface: zui.Surface, frame: anytype) !void` and
`zui_surfaces` required; `zui_commands`, `zui_extended_color` and the
payload types `ImageHandle`, `MaterialHandle`, `CustomData` and `FontId`
optional; each mistake a compile error with its message, pinned by six
compile-error tests, and `.material` without a `MaterialHandle` one
more, in the renderer and in `Config`. `Config.commands` (a
`zui.CommandSet` of `zui.OptionalCommand`) and `Config.MaterialHandle`,
and `RenderCommand` generated with `@Union`: the five base commands,
`image` and `custom` only when their payload type is set, then each
optional command declared (`gradient`, `shadow`, `backdrop_blur`,
`transform_begin`/`transform_end`, `material`), so a renderer that
declares nothing optional switches over five variants. The vocabulary of
surfaces (`zui.Surface`, `SurfaceKind`, `SurfaceKinds`), which the
renderer contract names, landed here rather than in
`03-contracts:02-host-contract`. A frame carries its record's parameters
(`Frame.params`), which a renderer needs to draw. `zig build check`
instantiates a renderer that declares every optional command and payload
type on every target.

The raylib, sokol and terminal renderers are renderers: each has a
`Renderer` whose `config()` builds the `Config` from its declarations
and whose `zuiSubmit` switches exhaustively over the commands. raylib
and sokol draw into their library's own window (`.library`); the
terminal into `.terminal`, by its size in cells, and its `switch` names
only the five base commands. Run here on Windows: raylib's demo saves
its screenshots as before (documents and thumbnail grid), sokol's draws
31 frames from 1 declared, and the terminal's `--dump` prints the
showcase.

Against `04461bd`, `zig build counts` in a local Docker container:
declaration unchanged (within 2 instructions in every scenario but new
strings, +0.46%, and depth 64, −0.66%); `endFrame` −0.2% to −4.3% (box
tree −1.7%, 4,000 children −4.3%, documents view −1.9%), from the
`image` and `custom` variants a default config no longer has. Folding
the frame's viewport and zoom into `params` kept declaration flat: a
separate field cost an instruction an element there.
`zig build bench-compare -- 04461bd` (4 rounds) called nothing slower;
4,000 children −5.0% and the documents view's first frame −6.6% faster.

What remains, and where it went:

- **Lowering.** No declaration can yet produce an optional command, so
  there is nothing to lower and `Diagnostics` lists no lowerings; each
  lands, with its lowering test, with the stage-8 item that adds the
  command's declaration (`08-effects:01-gradients-shadows-glow`,
  `08-effects:02-backdrop-blur`, `08-effects:04-transforms`,
  `08-effects:05-materials`, `08-effects:06-hdr-and-wide-gamut`).
- **The renderer suite.** "Each backend passes
  `03-contracts:03-conformance-suites`'s renderer suite" is
  `03-contracts:03-conformance-suites`'s: its plan now includes running
  `expectRendererConforms` in the three backends' CI.
