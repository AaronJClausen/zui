## 16-defects:07-warm-glyphs — A warm text's glyphs laid out once, not every frame

A frame whose texts have not changed finds each one's glyphs where the
last frame left them, and the scene builder meets the warm text wall's
budget.

**Grounding** (at `54dc9bd`). The scene builder lays a frame's text out
twice: `Atlas.addFrameGlyphs` (`text/glyphs/src/atlas.zig:188`), called
from `draw/src/scene_builder.zig:221`, walks every run to rasterize what
the atlas lacks, and `glyphQuads` (`text/glyphs/src/pixel_grid.zig:94`),
called from `draw/src/scene_builder.zig:572`, walks it again to place
each glyph. Each walk decodes UTF-8, asks the erased fonts for every
advance and hashes every glyph's atlas key, about 300 instructions a
warm glyph. On the 1,000-text wall, 34,497 glyphs, they are about 10.4 M
of the builder's 16.5 M instructions a frame, and building primitives
takes 1,857 µs against SPEC.md §20.2's 150 µs
(`17-draw:02-scene-builder`'s Status).

**Plan.** Keep each text's positioned glyphs, its atlas entries among
them, from one frame to the next, keyed by what decides them: the run's
bytes, its style and the pixels per unit. A warm frame then does one
lookup per text and writes its glyphs; a text that changed, or one the
atlas started over without, is laid out again. The store is reserved at
`init`; a text that does not fit is laid out as today and counted, as
SPEC.md §17.2 says. Measure with `draw/`'s `zig build counts` first, to
find what each change saves, then time it.

**Done when.**

- [ ] `draw/`'s `zig build bench -- --check-targets`, in benchmarking
  mode, meets "1,000 texts, warm: building primitives < 150 µs" (left to
  `16-defects:14-builder-glyph-path`)
- [x] the test card's approved images and the tour's draws are
  unchanged, and `zig build counts` grows by no row elsewhere

**Waits for** nothing.

**Spec.** §9.4, §13.6, §17.2, §20.2.

**Status.** Done, by the owner's decision of 2026-11-28, with the
budget's box above unticked: `16-defects:14-builder-glyph-path` carries
the text wall's budget. Proposed by lane B on 2026-11-28, with its
approach approved by the owner.

`zui_glyphs.RunStore` keeps each text's glyphs that cover a pixel, each
its pen and its atlas entry, from one frame to the next, keyed by a hash
of the run's bytes and its style's `font`, `size` and `letter_spacing`
and the pixels per unit, and checked against the bytes it keeps, so a
collision is a miss. Its `addFrameGlyphs` replaces the atlas's in the
scene builder: a text it holds costs one lookup and adds no glyph, one
it lacks is laid out once, its glyphs added to the atlas as it goes, and
one the atlas has started over without (`Atlas.resets`) is laid out
again. When the frame's glyphs do not fit, it counts its texts' glyphs
as used before the atlas decides whether to start over, so the atlas
fills and starts over as it did. Its memory is
`zui_draw.Capacities.text_store`, reserved at `init`; texts no frame
draws any more make way, once a frame, for those it does, and a text
that still does not fit is drawn as `glyphQuads` draws it and counted in
`Diagnostics.texts_not_stored`, which is not a failure. Its quads come
from `glyphQuadAt`, the arithmetic `glyphQuads` uses, so they are the
same bit for bit; the draw tests build the same primitives from a kept
text, a text laid out and a text with no room, and the approved images
and the reference's hashes are unchanged. Counted with `draw/`'s
`zig build counts` against `eff7a0e`, and timed with `zig build bench`
in normal mode (Turbo Boost on, other work on the machine), so the times
are indicative:

| Scenario | Instructions per frame, before | After | Median build, before | After |
|---|---|---|---|---|
| 1,000 texts, warm caches (34,497 glyphs) | 16,602,013 | 9,387,360, −43.5% | 1,774.5 µs | 880.9 µs |
| 4,096 boxes, depth 8 | 268,997 | 263,886, −1.9% | 16.5 µs | 16.0 µs |

What remains, about 245 instructions a glyph, is the builder's own work,
which `16-defects:14-builder-glyph-path`'s Grounding breaks down.
