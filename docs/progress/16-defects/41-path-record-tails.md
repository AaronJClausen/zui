## 16-defects:41-path-record-tails — a fill band's record has no unwritten bytes

`draw`'s exact-pixel tests fail in ReleaseFast on wasm32-wasi at any
seed.

**Grounding** (at `14311a04`; CI run 47958531169).
`zig build test-wasm -Doptimize=ReleaseFast` in `draw/` fails "a fill's
bands are the same when its outline is walked again for each band" and
"a fill's pieces banded once make the bands the outline walked again for
each band makes, at any room in the edge table"
(`draw/src/path_tests.zig`), which compare `std.mem.toBytes` of two
primitives and differ first at byte 63. Debug passes. `FillBand`
(`draw/src/primitives.zig`) was 8 bytes of header, 16 of bounds, 8 of
edge range, 24 reserved and the color's, so 60 of the union's 64 with
`zui.Color` and 64 of 72 with `zui.ExtendedColor`. `made.fill = .{...}`
(`draw/src/scene_builder.zig`) never wrote the union's last bytes, and
they held what the slot held before. `Glyph`, `Image` and `Shadow` fell
short of the union by the same kind of tail, but the builder writes them
over `zeroed`.

**Plan.** Give `FillBand` a `tail` after `color`, zero by default and
sized to fill the union for both color types, so no existing field
moves. Give `Glyph`, `Image` and `Shadow` the same, and assert at
compile time that every variant but `Header` is the union's size. The
tests keep comparing whole records.

**Done when.**

- [x] the four commands `test-wasm -Doptimize=ReleaseFast`, `test-wasm`,
  `test` and `test-exactness -Dtarget=x86-linux -Doptimize=ReleaseFast`
  pass in `draw/`
- [x] every field keeps its offset and no approved image changes
- [x] instructions per path build grow by less than 1%

**Waits for** nothing.

**Spec.** §20.2.

**Status.** Done 2026-12-08.

`FillBand`, `Glyph`, `Image` and `Shadow` each end in a zeroed `tail`,
and a comptime check holds every variant but `Header` to the union's
size. `bench-vector --builds-only` under Callgrind, whole process,
before and after: sparklines 257,681,891 to 258,117,410 instructions
(+0.17%), connectors 34,750,399 to 34,631,176 (-0.34%).
