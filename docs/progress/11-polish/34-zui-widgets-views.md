## 11-polish:34-zui-widgets-views — `zui_widgets_views`

A module of views that show data rather than edit it: D11 of the default
design's plan.

**Grounding** (at `1aa1061`). The tour's Log Tail follows a busy log and
Harbor draws sparklines, each by hand. A chart's series take the
categorical palette of `11-polish:30-feedback-and-media`. The specs are
`code_view`, `sparkline`, `chart`, `timeline`, `node_graph` and
`minimap` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`.

**Plan.** The module, registered as a module is, with `codeView` (line
numbers, highlights, following the tail, only visible lines declared),
`sparkline`, `chart` (bars and lines, at most six series, grid and axis
labels, a tooltip per point), `timeline` (a playhead, markers, ranges),
`nodeGraph` (pan and zoom, nodes, ports and curved edges) and `minimap`.
SPEC.md and ARCHITECTURE.md gain it as `11-polish:32-zui-widgets-data`
adds its module.

**Done when.** The components' common Done when (*The design system*).

**Waits for** `11-polish:19-default-design`,
`11-polish:30-feedback-and-media`.

**Spec.** §3.3, §18, §19.

**Status.** Done, in one slice. `core/zui_widgets_views/` is registered
at every point a module is, importing only `zui` and `zui_widgets`, its
tests also `zui_testing` and `zui_design`, and `of(widgets)` gives
`Views(Ui, Skin)` with `codeView` (a slice of lines or a
`count()`/`line(index)` value, only the lines in view declared, numbers
in a gutter that stays as the lines scroll sideways, highlights, a
tinted current line, each line's level as a tag, following the tail
until a scroll up shows a "Jump to latest" chip), `sparkline` (line,
area, ringed endpoint, dashed baseline), `chart` (bars or lines of up to
six series in the accent and the categorical palette, four to six grid
lines at round values, axis labels, a legend, a tooltip with a swatch
per series under the pointer or the keyboard's point; a seventh series
or series in a slice fails to compile), `timeline` (a playhead pressed,
dragged, stepped by the arrows, Page Up and Down, Home and End, Ctrl to
the next marker, and `adjust`; ranges, markers, ticks at clock steps),
`nodeGraph` (nodes with ports in rows, horizontal cubic edges drawn in
segments, the canvas panned by drag, arrows and two fingers, zoomed by
the plus, minus and zero keys, nodes dragged, moved by the arrows and
selected by click or Enter, a node holding its pointer with a custom
recognizer in a context with gestures so it does not coast;
`GraphView.visible`, `show` and `fit`) and `minimap` (content scaled
into its frame, the view dragged, centered by a press, moved by the
arrows and `adjust`). 43 `Part` tags in `zui_widgets.views_parts` with
`DesignSkin`'s appearance; previews for all six;
`core/tests/instantiate.zig` declares each through three skins; four
compile errors pinned. Tested with `zui_testing.Driver` (28 tests): a
million-line code view declares as much as a hundred-line one; every key
and state above; the drag of a node and of the canvas with and without
gestures; every part reaching the skin; and every `glance` permutation
audited clean in every scheme and density. Found on the way: a selected
node's border in the accent met an edge in the accent, which in high
contrast is the focus color, so the audit read a focus ring without
contrast; the border is `on_surface`, as the color picker's chosen
swatch is; a sparkline's area as a gradient per column spent a frame's
256 effects on the tour's three gauges, so it is flat. The tour's new
Bridge screen (`apps/tour/src/screens/bridge.zig`, its build importing
`zui_widgets_views`) has all six. ARCHITECTURE.md §7 lists where the
specs are not met. Verified: core `test` in three modes and for
`x86-linux`, `check` for `wasm32-freestanding` and `powerpc-linux`; the
tour's `test` in three modes, `check` and `check` for `x86_64-windows`;
the terminal's `tour -- --dump --every-screen`; raylib's tour cycle (600
frames, and 1,100 to reach Bridge, `diagnostics ok: true`),
`--measure-idle` (0.78% of one core) and a screenshot of Bridge; the
native host's tour cycle (300 frames, and 700 to reach Bridge,
`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`); the
web host's `test-demo`; `test-all` and `check-all`. `counts` is +0.00%
on every scenario against the parent, none of which uses these views.
Log Tail and Harbor still draw their log and sparklines by hand; moving
them onto `codeView` and `sparkline` is not queued.
