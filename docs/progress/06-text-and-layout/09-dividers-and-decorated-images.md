## 06-text-and-layout:09-dividers-and-decorated-images — Dividers and decorated images

**Plan.** `Border.between_children`; image commands with `corner_radius`
and `tint`. **Done when:** snapshot tests for both. **Spec.** §10.1,
§13.1.

`Border.between_children` is the width of a divider between each two
adjacent children in the flow, emitted as a `rectangle` in the border's
color rather than a command of its own, so no renderer breaks. It is
centered in the gap, from the end of one child to the start of the next,
so alignment and scrolling move it with them, and it spans the element
across its flow inside the border's widths. Floating children take no
part. Dividers are emitted when the element's subtree ends, inside its
clip, so they paint over the children, scroll and are cut off with them,
and come before the border. `Border.widths` now defaults to zero, and a
border of zero widths emits no `border` command, so
`.border = .{ .color = line, .between_children = 1 }` draws dividers
alone. SPEC.md §10.1 now shows `Decoration` and `Border` and says so.

`Ui.Image` takes `tint` (white) and `corner_radius` (square), and the
`image` command carries both, with the same defaults so that renderers
and tests that build one with a handle alone still compile.
`zui_testing.snapshot` writes them when they are not the defaults. The
raylib and sokol renderers draw images without them until
`06-text-and-layout:13-image-tint-and-corners`.

Tests: dividers across a row with a border, sitting in the gaps inside
the border's widths, after the children and before the border; down a
column with no outline, skipping a floating child, with no `border`
command; in a clipping container, only the divider inside the clip,
between `clip_begin` and `clip_end`. An image command's default and
declared tint and corner radius, and `zui_testing`'s snapshot of both.

`zig build counts` against `5824aea`, in a local Docker container: every
declaration unchanged; every `endFrame` +15 instructions, but the
documents view's +1.36% (59,710 to 60,522), about 20 instructions in
`leave` for each of its 40 focusable rows, which leave a level of their
own and carry a decoration. Emitting the dividers inline, and comparing
the widths with `std.meta.eql`, had made it +1.86%; `emitDividers` is
never inlined, and `leave` reads the border through a pointer.
`zig build bench-compare -- 5824aea` (8 rounds): the box tree's
`endFrame` −0.8% and declaration +0.4%, the static-styled tree's −1.0%,
the documents view's `endFrame` +2.1% (−2.0% to +2.1%); called slower:
warm text's `endFrame` +2.8% (90.0 to 92.6 µs), which runs the same
instructions but 15, so code placement as
`06-text-and-layout:06-line-break-segmentation` found, and depth 64's
+4.8%, one step of its 0.1 µs resolution.
`zig build bench -- --check-targets` meets every budget: the box tree
declares in 51.0 µs and lays out and emits in 91.8 µs, warm text in 92.0
µs.
