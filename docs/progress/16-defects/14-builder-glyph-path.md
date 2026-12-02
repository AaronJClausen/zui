## 16-defects:14-builder-glyph-path — A warm glyph built into a primitive in a few dozen instructions

A warm glyph costs the scene builder a few dozen instructions from its
stored quad to its written record, and the warm text wall meets its
budget.

**Grounding** (at `af17157`, under Callgrind on the 1,000-text wall,
34,497 glyphs, per glyph a frame). The wall takes 9,387,360 instructions
a frame, about 272 a glyph, and 880.9 µs in normal mode against SPEC.md
§20.2's 150 µs. The text store finds a text in about 26 a glyph, mostly
a Wyhash of each text's bytes and its comparison
(`text/glyphs/src/run_store.zig:256`, `:273`), about 300 instructions a
text. The rest is `drawGlyphQuads` (`draw/src/scene_builder.zig:604`):
the quad, `glyphQuadAt` (`text/glyphs/src/pixel_grid.zig:69`) and its
`snapToPixel` (`:17`), about 18; its coverage turned back into pixel
bounds by `pixelBounds` (`draw/src/scene_builder.zig:614`, `:762`) with
`boundsOf` and `finite`'s NaN and limit clamps (`:849`, `:827`) and
culled by `touchesAnyPixel` (`:618`, `:670`), about 65; the record
appended by `addTexturedPrimitive` (`:623`, `:708`), `openBatch`
(`:730`), `appendTo` (`:718`) and `zeroed` (`:817`), about 50, of which
about 7 are Valgrind's client requests in the counts' build alone; the
quad's texture coordinates turned back into texels with four `@round`s
(`:628`), about 25, though the atlas's integers are the same values; and
about 28 on lines Callgrind does not attribute. The budget allows about
4 ns a glyph.

**Plan.** Write each glyph's atlas rectangle from the atlas's integers,
not from its texture coordinates. Cull and bound a glyph more cheaply: a
glyph's coverage is finite and small once its run's reach has passed
`touchesAnyPixel`, so its bounds need neither the NaN nor the limit
clamps, and the clip test can be done once a run where the whole run
lies inside the clip. Append a run's records at once: open the batch and
find its texture slot once a run, check the primitives' room for the
whole run, and write each record whole rather than zeroing it first. If
the store's lookup is still a significant share once those land, find a
text more cheaply, hashing fewer bytes or keeping the last frame's run
for each command in order. The primitives stay the same bit for bit.
Measure each change with `draw/`'s `zig build counts`, then time it.

**Done when.**

- [x] `draw/`'s `zig build bench -- --check-targets`, in benchmarking
  mode, meets "1,000 texts, warm: building primitives < 150 µs"
- [x] the test card's approved images are unchanged, and
  `zig build counts` grows by no row elsewhere

**Waits for** nothing.

**Spec.** §13.6, §20.2.

**Status.** Done. The first slice built the Plan: a text's glyphs are
placed out of line, `placeGlyphs` in `draw/src/scene_builder.zig`, each
record copied from a template and given its bounds and the atlas's
integers, one vector test standing for the clamps and the clip test, and
the run store keeps each glyph's extent in layout units and finds a text
by the last pass's run at its ordinal before hashing it.

The second slice, at the owner's choice of 2026-11-29, keeps what each
text command drew: a key of everything its records are made of (its
run's id, which the store never gives another run, the atlas's resets,
the pixels per unit, the header with its clip and transform, the color
as the device lowers it, its bounds, the clip's box and the transform's
map), where its records are and what was culled. A text whose key is the
last frame's keeps its records where the last frame left them, or copies
them toward the start when a record before it has gone, and skips its
placement and the cull of its reach; its records' texture index is
written again when the atlas's has moved. It is laid out again when its
records moved further on, or when a command taken back this frame may
have written over them. Consecutive texts share one binding: a commit
whose atlas is still in the open batch's slot skips the batch's search.
Tests build each change with records kept and without, the kept records
overwritten after each frame so a copy would show, for a text's run,
bounds, color, clip, transform, the scale, an atlas started over, the
device's lowering, a moved texture or batch, records moved either way
and a command taken back.

The third slice fixed the box tree, which slice one had slowed from 21
µs to 28 µs in benchmarking mode while its instructions fell: its vector
clip test read a rectangle's bounds back before their stores were done,
a blocked store forwarding for each rectangle. A rectangle is now tested
from its unclamped box in registers, as a glyph is, and falls back to
the old tests when that cannot tell; the text key is compared where each
part lies, for the same reason. Each frame's records stay in place, so a
frame like the last copies none.

Measured with `zig build bench` on the i9-10900K in benchmarking mode
(Turbo Boost off, `performance`), fastest build, each commit timed back
to back with the others:

| Scenario | `67c0e86` | `1538c6d` | Done | Budget |
|---|---|---|---|---|
| 4,096 boxes, depth 8 | 20.8 µs | 27.1 µs | 12.6 µs | < 25 µs: met |
| 1,000 texts, warm caches | 1,212.8 µs | 184.2 µs | 102.1 µs | < 150 µs: met |

Instructions a frame under Callgrind:

| Scenario | `eff7a0e` | `2a7dc68` | `1538c6d` | Done |
|---|---|---|---|---|
| 4,096 boxes, depth 8, build | 268,997 | 249,809 | 248,574 | 169,177 |
| 1,000 texts, warm caches, build | 16,602,013 | 3,063,326 | 1,240,203 | 1,090,940 |

The text wall is 32 instructions a glyph, from 481 at `eff7a0e`; nothing
is allocated after `init`, and the kept texts add about 450 KiB to it.
