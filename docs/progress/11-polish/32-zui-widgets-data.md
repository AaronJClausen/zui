## 11-polish:32-zui-widgets-data — `zui_widgets_data`

A module of the components for data-heavy tools: D9 of the default
design's plan.

**Grounding** (at `1aa1061`, the Harbor line at `d32ad40`). Modules
cannot import one another (SPEC.md §3.3), so the module takes a
`Widgets` value as `anytype`, as `zui_reflect.inspector` does
(`core/zui_reflect/zui_reflect.zig:70`). The tour's Harbor declares only
the rows in view (`apps/tour/src/screens/harbor.zig:764-779`). The specs
are `table`, `tree`, `split_pane`, `toolbar`, `status_bar`,
`command_palette` and `property_grid` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`.

**Plan.** The module, registered at every point CLAUDE.md's row for a
module names, with `table` (sticky header, sort, selection, resizable
columns, numeric cells, only the visible rows declared), `tree`
(expansion and selection sets, arrow keys), `splitPane`, `toolbar`,
`statusBar`, `commandPalette` (filtered as typed, at the `topmost`
elevation) and `propertyGrid`, whose look `zui_reflect.inspector` takes
too. SPEC.md gains a section for the module after §19.2, its row among
§3's modules and §21's stage 11 scope; ARCHITECTURE.md's package table
names it.

**Done when.** The components' common Done when (*The design system*),
and a table of a million rows declares as fast as one of a hundred.

**Waits for** `11-polish:29-overlays`.

**Spec.** §3.3, §18, §19.

**Status.** Done, in two slices. Slice 1 (`8839c3d`) registered
`core/zui_widgets_data/` at every point a module is, importing only
`zui`, its tests a module of their own that also imports `zui_widgets`,
`zui_testing` and `zui_design`, and built `table` (only the rows in view
declared under a header that stays, sorting, selection by click and
keys, resizable columns, numeric cells, rows from a slice or a
`count()`/`row(index)` value), `tree` (expansion and selection
`KeySet`s, every key of its spec, mirrored right to left, its branch
line) and `splitPane` (dragged, by the arrows or `adjust`, thickening
after 0.15 s of hover), with their parts as tags of `zui_widgets.Part`
(`data_parts`) and `Widgets`' `icon`, `overlayLayer`, `enterOverlay`,
`leaveOverlay` and `inEnclosingLayer` made public. Slice 2 adds
`toolbar` (tertiary and icon buttons in groups, the items without room
moving into a More menu at its end and answering from it a frame later),
`statusBar` and `statusText`, `commandPalette` (over the scrim at half
its alpha, at the `topmost` elevation, through `overlayLayer` and
`enterOverlay`, so it floats above an overlay it is declared in;
filtered by a substring of the label as typed, the match in the accent's
strong text, group headings and keycaps; Up and Down wrapping, Enter or
a click choosing, Escape, the scrim and `dismiss` closing, focus back to
the opener) and `propertyGrid` (a struct's fields in rows of a muted
label in a column of 40%, at least 120, and a switch, slider, stepper,
dropdown, text field, read-only text or group; a dot beside a value
changed from its default; the struct's `zui_inspector` read for labels,
ranges and hidden fields; a field it cannot edit a compile error).
`zui_reflect.inspector` lays its rows out in the same `property_row`,
`property_label` and `property_changed` parts, with the changed dot. 13
more `Part` tags; previews for all seven; `core/tests/instantiate.zig`
declares each through three skins; three compile errors pinned. Tested
with `zui_testing.Driver`: a million-row table declares as much as a
hundred-row one; every key and state of the seven; the toolbar's spill
into its menu and back as the bar widens; the palette's filtering,
highlight, keys, choice by key and click, its three ways of closing,
focus returning, and its scrim taking a click over a dialog it opened
in; the property grid's editors, labels, hidden fields, changed dot and
group; the inspector's look; every part reaching the skin; and every
`glance` permutation and preview audited clean in every scheme and
density. Found on the way: at 200% text a property row's editor
overlapped the next row's, so rows take the `xs` tier above and below; a
toolbar sized by its items never learned it had too little room, so it
scrolls sideways and stays as wide as its parent. The tour's new
Manifest screen (`apps/tour/src/screens/manifest.zig`, its build
importing `zui_widgets_data`) has all seven over a million containers.
ARCHITECTURE.md §7 lists where the specs are not met. Verified: core
`test` in three modes and for `x86-linux`, `check` for
`wasm32-freestanding` and `powerpc-linux`; the tour's `test` in three
modes, `check` and `check` for `x86_64-windows`; the terminal's
`tour -- --dump --every-screen`; raylib's tour cycle (600 frames,
`diagnostics ok: true`) and `--measure-idle` (0.89% of one core); the
native host's tour cycle
(`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`);
the web host's `test-demo`; `test-all` and `check-all`. `counts` is
+0.00% on every scenario against the parent, none of which uses these
components.
