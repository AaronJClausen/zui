## 17-draw:07-vocabulary — A larger vocabulary

The commands can express what the components' approved designs draw.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-06: The draw vocabulary is narrow.** A clip is a rectangle; a
  gradient is linear with two stops; a border has one color; an image
  has no source rectangle; there is no opacity for a group, which is why
  overlays enter by sliding and not fading (ARCHITECTURE.md §7); there
  are no paths, so every icon is a font glyph
  (`core/src/commands.zig:61-133`). A clip inside a rotation scissors to
  its bounding box (`renderers/sokol/src/renderer.zig:419`). The web
  renderer does not draw images at all
  (`renderers/webgl/src/draw_list.zig:261`).

**Plan.** Each addition is an optional command or field with its
lowering, so no renderer breaks: opacity and blending for a group; clips
with rounded corners and under rotation; gradients with more stops and
radial ones; a source rectangle and a fit for images; and an icon drawn
from the paths of `17-draw:10-vector-research` to
`17-draw:13-gpu-paths`, so an icon need not be a font glyph.

**Done when.**

- [ ] each addition is in SPEC.md §13 with its lowering, and drawn by
  the reference and every backend
- [ ] an overlay fades in, and the rows of ARCHITECTURE.md §7 that wait
  on opacity are closed
- [ ] an icon is drawn from a path with no icon font loaded

**Waits for** `17-draw:06-effects`, `18-gpu:08-retire-sokol`,
`17-draw:08-stacking-contexts`, `17-draw:13-gpu-paths`.

**Spec.** §13.1, §13.3.

**Status.** Not started.
