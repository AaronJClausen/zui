## 11-polish:101-corner-system — One corner system, any shape

Corners are defined in one place: a few shapes built in, any shape an
application defines, and none at all when an application declares none,
with one set of rules for size, nesting and fit that every call site
reaches through, so the rules are simple to use and to extend.

**How to take it.** This item settles open decision 12, *One corner
system* in `docs/roadmap/decisions.md` with the owner, then builds what
was chosen. Its first slice is discovery and needs no decision: find
every case corners meet (below and any others), design the API that
covers them, measure what each option costs, and write the options into
this file, each with its cost, what it replaces and what it rules out.
The planning happens outside this repository; only the options and the
owner's choice land here and under *Made*. Nothing below the first slice
starts until the owner chooses; the plan below is then rewritten to what
was chosen.

**What the owner asked for** (2026-12-21, on reviewing
`16-defects:91-chamfer-cut-size`, `16-defects:92-concentric-corners` and
`16-defects:95-full-radius-circles`, which this item replaces):

- one system defined in one place and tested thoroughly, removing corner
  logic from every call site and from the places it does not belong;
- any corner shape: zui's own built on the system, and an application's
  own beside them, on equal terms;
- no corner shapes at all when an application declares none, paying
  nothing for them;
- the rules for size, nesting and fit found and written as one rule set,
  behaving as a consumer would expect;
- performance measured and kept.

**Grounding** (at `d06ca42c`). Today's rules are spread across the core,
the design module, the scene builder and the themes:

- `zui.CornerShape` (`core/src/style.zig:276`) is a closed enum,
  `round`, `continuous` and `chamfer`, with the shared maths beside it:
  `radiusPerGap` (`:297`), `radiusClearing` (`:307`), `drawnAt`
  (`:320`), `radiusIn` (`:331`) and `drawnAtRadii` (`:338`);
  `NestedCorners` (`:413`) asks for nesting.
- Emission applies them: `enclosingCornerRadius`
  (`core/src/emission.zig:1091`), `leadAt` (`:1119`), `cornersIn`
  (`:1205`) and `ringCornersIn` (`:1214`), recording each part's drawn
  radii in the frame.
- The design resolves sizes per shape: `zui_design.cornerRadiusIn` and
  `chamfer_cut_per_radius` (`core/zui_design/zui_design.zig:626`), which
  `themes/src/design_checks.zig` repeats; `draw/` decides a corner's
  shape again in its scene builder.
- **Cases met so far:** nested parts concentric at their 45° point
  (lists and items, containers and children, focus rings); a container
  led by its children or its own size; a part at full radius drawn as a
  circle; a chamfer's cut in proportion and held on small parts; a
  padded container clear of its children without nesting; shapes that
  differ between a part and its parent; and, from the owner's look, a
  corner's size changing with the text it holds, which it should not;
  and a parent's corner changing as its child is hovered, which
  `16-defects:98-steady-corners` mends in the interim rules and this
  item's rules keep mended.
- The interim rules of 91, 92 and 95 stay in the code until this item
  replaces them; SPEC.md §18.7 says so.

**Done when.**

- [ ] the options are written here with their measurements, and the
  owner has chosen
- [ ] corners have one home, and no call site outside it decides a
  corner's shape, size or nesting
- [ ] an application defines a corner shape of its own, drawn by every
  renderer that draws zui's, pinned by tests
- [ ] an application that declares no corner shapes pays nothing for
  them, pinned by `counts`
- [ ] the rule set is in SPEC.md §18.7, each rule pinned by a test, and
  the owner has looked at the tour and the review at every shape and
  size

**Waits for** nothing for slice 1.

**Spec.** §9.1, §13, §18.2, §18.7, §22.

**Status.** Not started; next, slice 1, discovery, planned outside this
repository.
