## 16-defects:106-photo-tile-corners — A photo's four corners and its rings are the same on every tile

An inspection photo is rounded at the top and square at the bottom, its
content shows past its box's corners, and the ring for hover or choice
comes and goes by the photo's verdict, changing the picture's size as it
does.

**Where it is wrong.** At the call site: `tile` and `containerPhoto` in
`apps/tour/src/screens/inspections.zig`. The core's clips are
rectangles, which is what the call site forgot.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- The photos are scenes drawn from boxes. The sky is rounded
  (`inspections.zig:816`), and the apron across the bottom is a square
  box (`inspections.zig:822`) that covers the two lower corners, since
  `.clip` cuts to a rectangle.
- One value holds the ring: chosen, else the verdict, else hover
  (`inspections.zig:597`). A photo with a verdict never shows hover, and
  choosing one hides its verdict.
- The ring is a filled box behind the picture, with 2 units of padding
  (`inspections.zig:617`), so the picture shrinks by 4 when it appears.
- The radii are the literals 6 and 4 and the corner's shape is not
  given, so the corner settings do nothing here.
- A real `image` command is rounded by the renderer
  (`06-text-and-layout:13-image-tint-and-corners`), so an application's
  bitmaps do not have this fault.

**Plan.**

- The radius and the shape come from the `image` role, and the pieces at
  the bottom carry the matching corners.
- Each ring is a border offset outside the picture, which takes no
  space.
- Three marks for three facts: a ring in the accent for chosen, a
  lighter ring for hover, and the verdict in its caption.
- Clips with rounded corners are asked for in `17-draw:07-vocabulary`;
  when they land, the scene takes one and its special corners go.

**Done when.**

- [ ] a test finds all four corners showing the page behind them, at
  every corner size and shape
- [ ] the picture's rectangle is the same idle, hovered and chosen
- [ ] a photo of every verdict shows hover and choice
- [ ] the owner's look

**Waits for** nothing.

**Spec.** §8.3, §18.7.

**Status.** Not started.
