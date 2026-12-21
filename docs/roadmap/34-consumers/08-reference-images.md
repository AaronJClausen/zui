## 34-consumers:08-reference-images — Comparing with a reference image

An agent rebuilding a design from screenshots compares what it draws
with them in a test, with no outside tool.

**Grounding** (at `b8259117`, a capability test of 2026-12-16 that
rebuilt a web page's animated sign-in in zui
(`zui-effect-capability-test`, `notes/zui-friction.md`), which compared
with ImageMagick).

- `zui_draw.png.read` reads only the 8-bit RGBA PNGs zui writes
  (`draw/src/png.zig:133`), and returns `error.UnsupportedPng` for any
  other color type (`:148`), such as Chromium's screenshots.
- `zui_testing.compareImages` compares two images by areas with
  tolerances (`core/zui_testing/image_comparison.zig:125`), for the
  approved images; an application has no step that uses it.

**Plan.**

- `png.read` reads 8-bit grey, grey with alpha, RGB, RGBA and palette
  images, interlaced or not, and 16-bit ones reduced to 8.
- A template check compares a view's `look` image with a reference PNG
  the application keeps, reporting each named area's mean and largest
  difference and writing a difference image, and the guides say when to
  use it.

**Done when.**

- [ ] `png.read` reads a PNG of each kind above, written by Chromium and
  by ImageMagick, in tests
- [ ] the template's check passes its own `look` against itself and
  fails a changed one, naming the area

**Waits for** nothing.

**Spec.** §19.4.

**Status.** Done. `png.read` reads 8-bit grey, grey with alpha, RGB,
RGBA and palette images with their transparency, grey and palette ones
of 1, 2 and 4 bits, Adam7-interlaced or not, and 16-bit ones reduced to
8 by their high byte; it is pinned by a test per kind in
`draw/src/png.zig` against ImageMagick's 8-bit RGBA reading of the same
picture, over fixtures written by ImageMagick and one screenshot written
by headless Chromium (`draw/src/testdata/png/`, 5 KB). The template's
`Harness.compareWithReference` and `expectLooksLike` compare a view's
`look` with a reference PNG the app keeps, reporting the whole view's
and each named area's mean and largest difference, and write the drawn,
reference and `compareImages` difference images into `zig-out/look`; the
template's test passes its own look against itself and names the area of
a changed one. `quality.md` says when to use it, and
`scaffold/app/agents.md` sends an agent rebuilding from screenshots
there.
