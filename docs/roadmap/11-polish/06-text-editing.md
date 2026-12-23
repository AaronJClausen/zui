## 11-polish:06-text-editing — Text editing

Multiple lines, undo, and carets asked of a shaped run. Selection, word
movement and the clipboard in a field of one line were taken out of this
item on 2026-12-23, at the owner's request, as
`11-polish:111-field-selection`, which waits for nothing here.

Multiple lines are `textArea`, as its entry in `components` of
`docs/plans/default-ui-designs/exports/zui-default-design.json` gives
it: a text field's container, padded `m` by `s`, that grows with its
lines from `min_lines` to `max_lines` and then scrolls, with a caption
counter at its bottom trailing corner. `11-polish:111-field-selection`'s
selection and commands work in it, with movement by line, by page and to
a line's ends added.

Undo and redo, in both kinds of field: what is typed without a pause is
one step, the steps are held in a fixed buffer whose oldest leave first,
and a password keeps none.

The platform plan changes its ground: composition and a text-input
session, in which the application publishes the text around the caret
and what the field is for, came with `20-input:01-contract` and are
drawn by the field, and carets and hit tests become questions asked of a
shaped run (`12-font-system:01-contract`), in place of the widths of
prefixes `11-polish:111-field-selection` uses.

**Waits for** `11-polish:111-field-selection`, and
`12-font-system:03-runs-and-atlas`, for carets asked of a run (the
platform audit's §8). What it needed of `20-input:04-hosts-adopt` has
landed.

**Status.** Not started; held for `12-font-system:03-runs-and-atlas`.
