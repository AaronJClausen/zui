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

- [x] a test finds all four corners showing the page behind them, at
  every corner size and shape
- [x] the picture's rectangle is the same idle, hovered and chosen
- [x] a photo of every verdict shows hover and choice
- [ ] the owner's look

**Waits for** nothing.

**Spec.** §8.3, §18.7.

**Status.** Built; waits only for the owner's look.

- **Corners.** A photo takes its radius and shape from the design's
  `image` role (`tokens.corner_radii` and `corner_shapes`), fitted to
  its size by `CornerShape.radiusIn`, in the tiles, the side card, the
  loupe and the drag ghost, which share `picture`. The ready photo, the
  placeholder and the skeleton's frame all carry it. The apron is the
  bottom band of a box as large as the photo, rounded like the photo and
  cut to the band by a clipping parent, so its lower corners are the
  photo's at any radius, which a box as short as the band could not do
  at `soft` and `bubble`. The body, its ribs, plate and dent are kept
  inside the photo's corners by a clearance computed from the radius and
  shape. The loupe and the ghost lead their corners from their child
  (`nested_corners = .{ .lead = .children }`), so they stay concentric
  with the photo at every size.
- **Rings.** A ring is a border drawn outside the picture
  (`Border.offset`), on a wrapper that takes no more space whether or
  not it has one: 2 wide in the accent for the chosen photo, 1 wide in
  the muted text color for hover, each 1 off the picture, so at most 3
  on a side where the gap allows 4 (checked at compile time against
  `tile_gap`). The picture is the same rectangle idle, hovered and
  chosen, and a verdict no longer tints the ring.
- **Verdict.** The caption carries the verdict's word (the existing
  `inspections_verdict_*` messages) in the verdict's text color beside
  the container's number, and the tile's semantics carry it as its
  value. `tileSizeOf` measures the widest number beside the widest
  verdict, and the held mark when a customs hold is listed, at the text
  scale: where they fit in 128 units the caption is one line, as before,
  and where they do not (from about 1.25 times) it is two, the number
  above the marks, and the caption and the row pitch grow with it. The
  number shrinks to fit the width alone, so at a text scale of 2 it is 4
  or 5 units smaller. `tile` takes a `TileSize` rather than reading
  `thumbnail_width`, for the item that grows the tiles to fill their
  row.
- **Tests** (`inspections_tests.zig`): the corners test sweeps every
  corner size and shape over a ready photo, a placeholder and a skeleton
  in the grid, the side card and the loupe, before and after the decodes
  land, and again at scales 1.25, 1.5 and 2; it finds, from the frame's
  commands cut by their clips, that nothing in a photo paints a point
  its outline leaves bare (a device pixel of slack off scale 1). A
  second does the same for the drag ghost, and both check the loupe's
  and the ghost's corners are concentric with the photo's. The ring test
  checks the tile's and the picture's rectangles are the same idle,
  hovered and chosen at scales 1 to 2, and the ring is outside the
  picture on every side, within half the gap, in the accent or the muted
  color. The verdict test sets each verdict, with hover and choice, at
  text scales 1, 1.5 and 2 in both directions, and finds the verdict
  beside the number, inside the tile, apart from the number, in the
  verdict's color. Mutating the apron's radius or the clearance makes
  the first fail. Verified by `zig build test` in `apps/tour/` for
  these, the two sweeps of `corners_tests.zig`, the audits and the rest
  of the inspections tests (28 pass).
- **Found.** At a scale of 1.25 to 2 the core snaps a radius to whole
  device pixels before it asks whether the corner is full, so a `bubble`
  on the 266 by 190 side card is drawn `continuous` or `chamfer` with a
  radius a pixel short of a pill, though at scale 1 it is drawn round.
  The test takes the drawn shape from the photo's own command where the
  role's radius fills the side. No difference for ARCHITECTURE.md §7.
- **Left.** The owner's look. When `17-draw:07-vocabulary` lands clips
  with rounded corners, the apron's trick and the clearance go.
