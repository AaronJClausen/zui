# 06-text-and-layout: Text and layout

Stage 6 of SPEC.md §21: string cache and fast path, segmentation, grow
basis, aspect ratio, natural sizes, floating options, right-to-left,
wrap, static styles.

**Done when:** goldens for each; warm text within its budget; no other
budget regresses.

**Status.** Done.

**The data-oriented design audit.** `06-text-and-layout:14-layer-sort`
to `06-text-and-layout:20-text-commands-point-at-style` came after stage
7, from `DOD-AUDIT-2026-11-09-5b032b7.md`, which found the costs next to
the layout sweeps, in paths no benchmark ran until `db4ea4d` added
scenes for them: floating layers, ids on every element, and a pointer
pressing. The owner put its findings ahead of stage 8. Each is judged by
`bench-compare` against its parent, with turbo off, and by `counts`; one
that costs more elsewhere than it saves in its scene does not ship.
`06-text-and-layout:19-flat-child-lists` was retired on its profile, and
`06-text-and-layout:20-text-commands-point-at-style` when a scene that
reads the commands as a renderer does was no faster with it.

## Items

| Item | Status |
|---|---|
| `06-text-and-layout:01-single-line-fast-path` The single-line fast path | done |
| `06-text-and-layout:02-whole-string-cache` The whole-string cache | done |
| `06-text-and-layout:03-static-styles` Static styles | done |
| `06-text-and-layout:04-box-tree-layout-budget` The box tree's layout and emission within budget | done |
| `06-text-and-layout:05-box-tree-declaration-budget` The box tree's declaration within budget | done |
| `06-text-and-layout:06-line-break-segmentation` Line-break segmentation | done |
| `06-text-and-layout:07-grow-basis` A grow basis | done |
| `06-text-and-layout:08-aspect-ratio-and-natural-sizes` Aspect ratio and natural sizes | done |
| `06-text-and-layout:09-dividers-and-decorated-images` Dividers and decorated images | done |
| `06-text-and-layout:10-floating-options` Floating options | done |
| `06-text-and-layout:11-right-to-left` Right-to-left layout | done |
| `06-text-and-layout:12-wrap` Wrap | done |
| `06-text-and-layout:13-image-tint-and-corners` The backends draw images' tint and corner radius | done |
| `06-text-and-layout:14-layer-sort` The layer sort | done |
| `06-text-and-layout:15-id-rect-table` A narrow id → rect table | done |
| `06-text-and-layout:16-one-hit-test-per-press` One hit test per press | done |
| `06-text-and-layout:17-wrapped-lines-cached` Wrapped lines kept with the string cache | done |
| `06-text-and-layout:18-string-cache-keys-apart` The string cache's keys apart from its values | done |
| `06-text-and-layout:19-flat-child-lists` Flat child lists | retired |
| `06-text-and-layout:20-text-commands-point-at-style` Text commands that point at their style | retired |
