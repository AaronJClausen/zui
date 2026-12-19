## 17-draw:18-path-builder-speed — Paths built within their budgets

The scene builder builds the six scenes of `zig build bench-vector` as
paths in 7 to 48 times their provisional budgets, and the icons in 107
(SPEC.md §20.2). This item makes the flattening and the builder's paths
cheap enough to meet them, drawing the same pixels.

**Grounding** (at `17-draw:12-reference-paths`' slice 4, Callgrind on
the path builds of `zig build bench-vector -- --scene <kind>` alone,
benchmarking mode for the times).

- **The times.** At a scale of 1, the chart builds in 2,430 µs (budget
  150), the sparklines in 4,810 µs (150), the node graph in 2,043 µs
  (250), the trail in 483 µs (10) and the shapes between elements in 273
  µs (40); `17-draw:10-vector-research`'s prototypes built the chart's
  segments in 88 µs, the node graph's in 116 µs, the trail's in 3.6 µs
  and the shapes' in 11.5 µs, without the lookups or bands.
- **The flattening is most of it.** `zui.paths.Flattening.next`
  (`core/src/paths.zig:358`) is 43% of the chart's, the node graph's and
  the shapes' instructions, 61% of the sparklines' and 75% of the
  icons': about 330 instructions a polyline point, each through
  `readVerb` (`:397`), `addPoint` (`:511`) and the queue of steps
  (`:517`), a curve's points through `nextCurvePiece` (`:455`).
- **A fill is flattened once a band.** `fillBand`
  (`draw/src/scene_builder.zig:950`), called for every band from `:941`,
  walks the whole outline from a copy of its `Flattening`, so a
  sparkline's area of 102 points is flattened 4 to 8 times.
- **The stroke walk.** `StrokeRun.piece` (`:611`), `walkLines` (`:514`)
  and `segmentPaintedArea` (`draw/src/scene.zig:155`) are 20%, 15% and
  5% of the chart's instructions.
- **A trail mixes at every point.** `StrokeRun.colorAt` (`:696`) mixes
  `colors[from]` and `colors[to]` in OKLab (`style.Color.mixOklab`,
  `core/src/style.zig:74`) at every flattened point, an amount of 0 or 1
  among them: `pow`, `log`, `exp` and `cbrt` are 70% of the trail's
  instructions.

**Plan.**

1. A fill flattened once, into the edge table, and its bands cut from
   those edges, sorted by their rows, rather than the outline walked
   again for each band.
2. No OKLab mix where a point's color is one of the path's own, at an
   amount of 0 or 1, nor where the two colors are equal.
3. A cheaper `Flattening.next`: a polyline's points without the queue of
   steps, and a curve's points by forward differences or in a batch, its
   results the same within the flattening's tolerance.
4. A leaner stroke walk: each segment's neighbours and painted area from
   what the walk already holds.
5. Each change measured with `zig build bench-vector` in benchmarking
   mode, and the reference's pixels of `draw/`'s path tests and the test
   card unchanged.

Steps 1 to 4 left the chart and the sparklines about ten times over
their budgets, about 450 instructions a segment where the budget allows
about 47, so the owner approved these further steps on 2026-12-04:

6. A straight polyline's stroke read from the points column directly,
   without the flattening's steps.
7. The clip tested once against the path's bounds, so the segments of a
   path wholly inside it skip each one's touch test.
8. Segments written in runs into storage reserved for the run, with one
   check of the capacity and the batch for each run; a path that does
   not fit is still left out whole and counted.
9. Curves flattened by forward differences or in a batch, their points
   within the flattening's tolerance of the points before, held there by
   a test; any approved image or expectation that changes goes to the
   owner, not re-approved here.

Steps 6 to 9 left the sparklines' fills the most of their build, so the
owner approved a further step on 2026-12-04:

10. A straight fill, one subpath of `line`s, read from its points into
    the edge table without the flattening's steps, its edges and bands
    the same as the flattening's walk makes, held by a test.

Two further steps, approved by the owner on 2026-12-04:

11. The check of a straight path's points against the flattening's
    reach, with their bounds, done four points at a time in one vector.
12. A straight fill's pieces counted into their bands as its outline is
    read, rather than in a pass of their own.

Step 12 left each piece's bands found twice, so the owner approved a
further step on 2026-12-04:

13. A fill's pieces banded once: each piece's first and last band found
    as integer rows from its ends, eight pieces at a time in one vector
    pass, kept beside the piece, and the cut edges placed by a counting
    sort that reads them, rather than each pass finding them again.

Further steps, worked from a profile of each scene, the edges, bands,
records and pixels the same:

14. An open subpath's points read eight at a time into a run on the
    stack, and its segments' records written whole from every four
    consecutive points of the run.
15. A fill's outline kept as a chain of points with each eight pieces'
    highest and lowest rows, and each band cut from the eights that
    cross it, in place of step 13's kept bands and counting sort.
16. The edges of eight cut pieces placed by a table of which of them
    cross the band, and a path's verbs counted 32 at a time through the
    last ones.
17. A fill's points kept by axis, a cut made by moving each end's row
    into the band, and a line's points clearly apart in pixels kept
    without measuring them in layout units too.
18. A trail's widths and colors at its own points read eight at a time.
19. A path's flattening, paint and columns passed by pointer, and its
    bounds tested against the clip before its area is found.
20. The eights of a fill's points that need a look at each point read
    outside the vector loop.

**Done when.**

- [ ] the chart, the sparklines, the node graph, the trail and the
  shapes between elements of `zig build bench-vector` meet their §20.2
  budgets as paths at a scale of 1 in benchmarking mode, each in one
  batch, allocating nothing after `init`; the icons' row is
  `17-draw:15-outline-icons`', since it assumes an atlas
- [ ] `draw/`'s path tests pass unchanged, and every scene of the test
  card is its approved image
- [x] `bench-compare` in core calls no slowdown for frames without paths

**Waits for** nothing: `17-draw:12-reference-paths`' slices 1 to 4 are
in.

**Spec.** §13.6.2, §20.2.

**Status.** In progress. Step 1 done: a fill is flattened once, its
pieces kept at the free end of the edge table, and its bands' edges
counted and placed band by band in the outline's order, so its edges and
pixels are the same; where they do not fit beside the table's edges,
each band walks the outline again, as before. Callgrind, per build at a
scale of 1 (`bench-vector -- --builds-only`): the sparklines from 42.3 M
instructions to 24.7 M, the shapes between elements from 2.20 M to 2.01
M; the icons' build from 1,610 µs to 494 µs. Step 2 done: a trail's
point takes its own color at an amount of 0 or 1, or between equal
colors, without an OKLab mix, which for `zui.Color` gives the same color
exactly at every one of them; the trail from 3.02 M instructions to 0.81
M. Step 3 done: `Flattening.next` returns a polyline's points and a
curve's pieces as it reads them, without the queue, the same points; the
chart from 25.5 M instructions to 20.7 M, the sparklines from 25.0 M to
20.5 M, the node graph from 15.7 M to 14.8 M. Step 4 done: a stroke's
subpath is read ahead for its closing only when
`Flattening.subpathMayClose` says it may close, and a segment's painted
area and touch are found in line; the chart from 20.7 M instructions to
14.4 M, the sparklines from 20.5 M to 16.6 M, the node graph from 14.8 M
to 9.8 M, the trail from 0.66 M to 0.46 M, the shapes between elements
from 1.91 M to 1.39 M. A test holds an extended trail's colors at its
points to its own exactly, where the OKLab round trip strays by an f16
step. Step 6 done: a stroke without dashes whose path is one open
polyline, every point within reach, is read from its points, making the
records the flattening's walk makes, which a test holds; the chart from
14.4 M instructions to 11.1 M, the sparklines from 16.6 M to 14.4 M, the
trail from 0.46 M to 0.35 M. Step 7 done: such a polyline whose points,
grown by the stroke's widest reach, lie within the clip skips each
segment's touch test; the chart from 11.1 M instructions to 10.5 M, the
sparklines from 14.4 M to 14.1 M. Step 8 done: a straight polyline's
segments are written one after another into the open batch, found once,
their capacity checked against the records free when the line began and
counted when it ends; between its first and last segment, a line without
a trail whose joints are all alike and that lies within the clip keeps
its last points in one vector and writes each record whole; the chart
from 10.5 M instructions to 2.0 M, the sparklines from 14.1 M to 8.7 M,
the trail from 0.35 M to 0.18 M. Step 9 done: on a device that draws
paths, an open subpath of `line`s, `quadratic`s and `cubic`s is read
from its points as the straight polyline is, each curve's points found
eight at a time by `zui.paths.curvePoints`, which gives each the point
`curvePoint` gives bit for bit, so no point, record or pixel changes,
which tests hold; the node graph from 9.9 M instructions to 2.7 M, the
shapes between elements from 1.35 M to 0.64 M. After the four steps, per
build: the chart 2.0 M instructions, the sparklines 8.6 M, the node
graph 2.7 M, the trail 0.19 M, the shapes between elements 0.64 M. Step
10 done: a fill of one subpath of `line`s, every point within reach, is
read from its points into the edge table, the edges, bands and pixels
the same as the flattening's walk makes, which a test holds; the
sparklines from 8.6 M instructions to 6.4 M, the shapes between elements
from 0.64 M to 0.58 M. About 190 instructions a fill piece remain, of
which the bands' two passes, each finding the piece's bands again, are
about 80. Step 11 done: a straight path's points are checked against the
flattening's reach, and bounded, four at a time, which a test holds for
a point past reach or not a number in the vector's part and in the rest;
the chart from 2.02 M instructions to 1.73 M, the sparklines from 6.36 M
to 6.00 M. Step 12 tried and not kept: counting a straight fill's pieces
into the bands of the clip's rows as its outline is read gives the same
counts, but clearing a count for every band of the clip for each fill
cost more than the pass it saved, since each piece's bands are still
found once in each pass; the sparklines went from 6.00 M instructions to
6.21 M, the shapes between elements from 0.58 M to 0.72 M. Step 13 done:
a fill's pieces are banded once, eight at a time in one vector pass,
each piece's first band and the band past its last kept as two 16-bit
offsets in the edge table just below the pieces, and counted by adding
one at the first and taking one away at the end, so a band's count is a
running sum; the placing pass reads the kept offsets, and a band's
bounds are found four coordinates at a time. Where the edges and the
kept offsets do not fit beside the pieces, each band walks the outline
again, as before. A test holds the edges, bands, records and pixels to
the walk's at every room in the edge table, by both rules, with
horizontal pieces, pieces on the bands' rows and pieces past the clip.
The bands' two passes went from about 80 instructions a piece to about
55, the sparklines from 6.00 M instructions to 4.76 M, the shapes
between elements from 0.585 M to 0.580 M, the chart, the node graph and
the trail unchanged; `counts` against `525d876` is unchanged for frames
without paths. Step 14 done: an open subpath's points are read eight at
a time into a run of pixels on the stack, dropped and kept as before,
and its records written whole from every four consecutive points, which
a test holds to the walk's wherever points are dropped and at any room
for them; the chart from 1.731 M instructions to 0.696 M, the sparklines
from 4.770 M to 4.169 M, the node graph from 2.665 M to 1.313 M, the
trail from 0.184 M to 0.0886 M, the shapes between elements from 0.580 M
to 0.457 M. Step 15 done: a fill's outline is kept as a chain of points,
with each eight pieces' highest and lowest rows, and each band cuts the
eights that reach it in one vector pass, in place of step 13's kept
bands and counting sort; the chart from 0.696 M instructions to 0.696 M,
the sparklines from 4.169 M to 1.881 M, the node graph from 1.313 M to
1.315 M, the trail from 0.0886 M to 0.0875 M, the shapes between
elements from 0.457 M to 0.439 M. Step 16 done: the edges of eight cut
pieces are placed by a table of which of them cross the band, and a
path's verbs are counted 32 at a time through the last ones; the chart
from 0.696 M instructions to 0.688 M, the sparklines from 1.881 M to
1.707 M, the node graph from 1.315 M to 1.290 M, the trail from 0.0875 M
to 0.0883 M, the shapes between elements from 0.439 M to 0.424 M. Step
17 done: a fill's points are kept by axis, a cut moves each end's row
into the band, a straight path's bounds are found without a compare for
each point's reach, and a line's points clearly apart in pixels are kept
without measuring them in layout units too; a test holds a long fill's
edges, bands, records and pixels to the walk's, with points dropped,
several subpaths, a transform and little room in the edge table; the
chart from 0.688 M instructions to 0.574 M, the sparklines from 1.707 M
to 1.533 M, the node graph from 1.290 M to 1.232 M, the trail from
0.0883 M to 0.0847 M, the shapes between elements from 0.424 M to 0.410
M. Step 18 done: a trail's widths, and its colors where they are
`zui.Color`, are read eight at a time at its own points; the chart from
0.574 M instructions to 0.574 M, the sparklines from 1.533 M to 1.533 M,
the node graph from 1.232 M to 1.232 M, the trail from 0.0847 M to
0.0642 M, the shapes between elements from 0.410 M to 0.410 M. Step 19
done: a path's flattening, paint and columns are passed by pointer, not
copied at each call, and a path surely touching the clip skips finding
its area; the chart from 0.574 M instructions to 0.572 M, the sparklines
from 1.533 M to 1.532 M, the node graph from 1.232 M to 1.185 M, the
trail from 0.0642 M to 0.0639 M, the shapes between elements from 0.410
M to 0.393 M. Step 20 done: the eights of a fill's points with one
dropped, far out or transformed are read by a function of their own, so
the vector loop keeps no single points; the chart from 0.572 M
instructions to 0.572 M, the sparklines from 1.532 M to 1.503 M, the
node graph from 1.185 M to 1.186 M, the trail from 0.0639 M to 0.0639 M,
the shapes between elements from 0.393 M to 0.394 M. Tried and not kept:
a record written in two stores of a vector each, which LLVM split again,
the chart from 0.688 M to 0.802 M, and to 0.736 M out of line; the
bounds of step 17 eight points at a time rather than four, the node
graph 1.279 M to 1.317 M; each piece's slope kept beside the points
rather than divided again in each band, the sparklines 1.5029 M to
1.5035 M and the shapes 0.3938 M to 0.3947 M, though six alternated runs
at turbo timed the sparklines' build about 2.5% shorter with it; and
step 20's function called for a fill's last points too, the shapes from
0.394 M to 0.397 M. Every step's primitives and edges are byte for byte
those before step 14, in all six scenes at scales of 1, 1.25, 1.5 and 2,
and `draw/`'s `counts` are unchanged for frames without paths.

What remains, per build at a scale of 1 against roughly 10.3 G
instructions a second: the chart 0.57 M instructions (its budget about
1.5 M), the sparklines 1.50 M (about 1.5 M), the node graph 1.19 M
(about 2.6 M), the trail 0.064 M (about 0.10 M) and the shapes between
elements 0.39 M (about 0.41 M), each at or within its budget in
instructions. The steps from 14 on run fewer instructions a second,
being vectors, so the instructions alone do not show the times met.
Median builds at turbo over 9 runs, with other work on the machine, so
only an indication: the chart 76.6 to 120.9 µs, the sparklines 147.8 to
239.3, the node graph 128.5 to 200.9, the trail 4.4 to 7.1 and the
shapes 33.1 to 56.5.

Measured at `38ee169a` in benchmarking mode, on 2026-12-18,
`bench-vector`'s median builds as paths at a scale of 1, each in one
batch, nothing allocated after `init`: the chart 102.5 µs (budget 150,
met), the sparklines 194.7 µs (150, over), the node graph 158.6 µs (250,
met), the trail 5.9 µs (10, met) and the shapes between elements 43.9 µs
(40, over); the icons 369.7 µs (15, `17-draw:15-outline-icons`'). Core
has not changed for this item since `bench-compare` against `98d89ec`
called no slowdown: every later step is in `draw/src/`. Next: the
sparklines' build from 195 µs to under 150, about a quarter, and the
shapes' from 44 µs to under 40, by time rather than instructions, since
both are at their budgets in instructions; or the owner's decision on
their budgets.

Measured at `07307e4` in benchmarking mode, before step 14,
`bench-vector`'s median builds as paths at a scale of 1, each in one
batch: the chart 122.4 µs (budget 150, met; 2,430 at the start), the
sparklines 560.9 µs (150; 4,810; 808.3 before step 13), the node graph
266.3 µs (250; 2,043), the trail 13.9 µs (10; 483) and the shapes
between elements 55.8 µs (40; 273), and the icons 380.5 µs (15,
`17-draw:15-outline-icons`'). `bench-compare` against `98d89ec` calls no
slowdown for frames without paths; the scenarios it calls faster are
`20-input:02`'s, which landed between.
