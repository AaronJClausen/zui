## 06-text-and-layout:03-static-styles — Static styles

**Plan.** `zui.static` and `Static(T)`; config references in element
storage as pointers into the frame arena or static memory; fields on the
element overriding the style's. **Done when:** the box tree's
declaration stays within its 55 µs budget with references, and declaring
an element with a static style copies no config
(`01-measure:03-instruction-counts-in-ci`). **Spec.** §10.3.

`zui.Style` (a layout and a decoration), `zui.Static(T)`, which holds a
pointer to read-only memory, and `zui.static(comptime value)`, which is
the only way to make one; `Element.style`, with `layout` and
`decoration` set on the element replacing the style's. A frame now keeps
`layout: [max_elements]*const Layout`, pointing at a copy in its arena,
a static style's, or one default layout, and
`decoration: [max_elements]?*const Decoration`, null where nothing is
drawn (a static style whose decoration draws nothing included);
`Frame.layoutOf` and the new `decorationOf` read them. Copies go through
a cursor into the arena, `next_layout` and `next_decoration`, rather
than a count, which saved the address arithmetic that otherwise made
declaration grow by up to 4%.

Tests: a styled element lays out and draws exactly as one with the same
configs copied; the frame holds the static style's own addresses; an
element's own layout or empty decoration replaces the style's, and a
static decoration that draws nothing is none; a style's direction flows
its children. `zig build check` declares a styled element on every
target. A new scenario, `4096 static-styled boxes`, is the box tree with
each element's configs in one of 32 static styles.

`zig build counts` against `342b04a`, in a local Docker container: the
box tree's declaration −2.35% (588,151 to 574,326) and `endFrame` −4.8%;
`endFrame` fewer in every scenario (−0.3% to −5.0%), declaration within
+0.7% elsewhere (depth 64, 14,405 to 14,502), the wide tree's −3.9%. The
static-styled tree declares in 445,291 instructions, 22.5% fewer than
copying, with the same `endFrame`. `zig build bench -- --check-targets`,
four runs: the static-styled tree's declaration 34.5 to 34.7 µs at best,
within the 55 µs budget; the copying box tree's 57.7 to 58.5 µs, still
over it (`06-text-and-layout:05-box-tree-declaration-budget`), and its
layout and emission 92.3 to 94.4 µs; warm text 97.5 to 102.7 µs.
`zig build bench-compare -- 342b04a` (4 rounds): the box tree's
declaration −6.1% and the wide tree's −8.3%, depth 64's `endFrame`
−4.5%; slower, warm text's `endFrame` +7.0% (91.4 to 98.4 µs, within its
120 µs budget, with 0.8% fewer instructions) and the documents view's
first frame +5.8%. Callgrind's cache simulation puts warm text's extra
time in the wider arrays: 6% more first-level read misses, from two
8-byte references an element where there were two 2-byte indices.

Tried and dropped:

- **Indices into tables of references** (`layout_index` into
  `layout_refs`): read misses back to before, but declaration +4.2% for
  the box tree and +10.6% for the wide tree, a store more per config;
- **a `decorated` flag,** writing the decoration only where one is
  drawn: warm text's misses unchanged, and the static-styled tree's
  declaration +11.6%, reading each style's decoration to set the flag.

Decided here:

- **What a reference is:** a pointer, as SPEC.md §10.3 says, also for
  the default layout, a constant in read-only memory, so a pass never
  branches on whether an element has a layout.
- **Overriding** is by kind: an element's `layout` replaces the style's
  layout whole, as does its `decoration`, so a reference is never merged
  into a copy.

The copying box tree's declaration budget was met by
`06-text-and-layout:05-box-tree-declaration-budget`.
