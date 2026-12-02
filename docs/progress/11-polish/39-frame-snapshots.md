## 11-polish:39-frame-snapshots — Frame snapshots

T2 of `docs/plans/test-card.md`: each scene's frame as committed text,
compared exactly on every OS.

**Grounding** (at `2610626`). `Frame.commands()`
(`core/src/context.zig:600`) is every command a frame draws.
`zui_truetype.Text.zuiFingerprint` (`text/truetype/src/root.zig:56`)
names the fonts and the placement. stb_truetype's math is zui's own Zig
(`text/truetype/src/stb_truetype.c:19`–`28`), not each OS's libm.

**Plan.** In `zui_testing`, `writeSnapshot(frame, writer)`: a header of
the viewport, the placement, the fonts' fingerprint and the hash of each
glyph's coverage drawn, then one line per command, positions to 1/64
unit; and a comparison that reports the first lines that differ, with
the region whose rectangle holds them. The card's headless test, in
`zui_truetype`'s text, compares each scene in pixels and in cells with
`apps/test_card/snapshots/<scene>.<placement>.txt`; `--approve` writes
them. Its compile errors and tests as `zui_testing`'s are.

**Done when.** The snapshots are the same in all three optimize modes on
Linux, Windows and macOS (CI's pure-Zig legs and the Windows leg of
`text/truetype/`), and moving one region by a unit fails the test naming
that region.

**Waits for** `11-polish:38-test-card`.

**Spec.** §19.4, §20.1.

**Status.** Done. `zui_testing`'s `snapshot` writes every length to the
nearest 1/64 unit, and
`writeFrameSnapshot(writer, frame, names, header)` heads it with the
frame's viewport and pixels a unit and the placement
(`SnapshotPlacement.of`), the fonts' fingerprint and the glyph coverage
(a count and one hash) the caller gives as values, since `zui_testing`
imports no font system.
`expectSnapshotMatches(expected, actual, regions)` prints the first four
lines that differ, each named by the smallest region (a name and a
`Rect`) holding its command, or the one holding its center, and how many
differ; `snapshotDifferences` yields each. Its misuse,
`SnapshotPlacement.of` of anything but a placement, is a compile-error
case. The card's test holds each scene from a card of its own, on the
renderer that draws every optional command, in pixels and in cells of
8×16, and compares it with
`apps/test_card/snapshots/<scene>.{pixels,cells}.txt`, embedded through
`snapshots/approved.zig` so the freestanding build compiles them; its
glyph line hashes a `zui_glyphs.Atlas(.rg8)` filled as a renderer fills
it. `zig build approve` in `apps/test_card/` writes every snapshot
(about 180 lines a scene); the plan's `--approve` is this step. Measured
here: the snapshots match in Debug, ReleaseSafe and ReleaseFast on
x86-64 Linux, and on `-Dtarget=x86-linux` too, so that target is not
skipped; one unit of space above the `geometry` region fails the test
with `` the snapshot differs from line 121, in the `geometry` region ``
and 18 differing lines. CI's `apps/test_card: snapshots` job runs the
card's tests on Windows and macOS, and they passed there at `ac99650`.
