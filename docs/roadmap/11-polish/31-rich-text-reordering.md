## 11-polish:31-rich-text-reordering — Rich text and the reorderable list

Text with structure, and lists the user rearranges: D8 of the default
design's plan.

**Grounding** (at `1aa1061`). Drag and drop is the core's:
`ui.startDrag(source, payload)` and `ui.draggedOver(target, Payload)`
(`core/src/context.zig:3297`, `:3328`), as the tour's Schedule moves a
vessel's card between its columns
(`apps/tour/src/screens/schedule.zig:735`, `:501`). The specs are
`rich_text` and `reorderable_list` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`; the
spec's emphasis, body_strong in the accent text, gives way to italic,
since the owner chose to bundle italics.

**Plan.**

1. `richText` over a Markdown subset: paragraphs at the measure, two
   heading levels, strong, emphasis in italic, links (the `link`
   widget), inline code and code blocks, quotes and lists, laid out from
   a caller's buffer without allocating; selecting its text once
   `11-polish:06-text-editing` gives selection.
2. `reorderableList`: a row dragged at the `topmost` elevation, the
   others moving aside with `motion.reorder`, and Alt+Up and Alt+Down
   moving the focused row; it returns the move for the application to
   apply.

**Done when.** The components' common Done when (*The design system*).

**Waits for** `11-polish:28-containers-and-navigation`,
`11-polish:35-italics`, `11-polish:36-motion-in-core`;
`11-polish:06-text-editing` for selection in rich text; and
`12-font-system:03-runs-and-atlas`, since rich text draws styled runs,
which the text contract is about to define (the platform audit's §8).

**Spec.** §18.6, §19.2.

**Status.** Not started; held for `12-font-system:03-runs-and-atlas` and
`11-polish:06-text-editing`.
