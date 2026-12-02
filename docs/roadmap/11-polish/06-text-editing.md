## 11-polish:06-text-editing — Text editing

Selection, word movement, the clipboard through the host, multiple
lines, and IME composition with the IME area in `HostRequests`.

Multiple lines include `textArea`, as its entry in `components` of
`docs/plans/default-ui-designs/exports/zui-default-design.json` gives
it: a text field's container, padded `m` by `s`, that grows with its
lines from `min_lines` to `max_lines` and then scrolls, with a caption
counter at its bottom trailing corner; and the text field's `selection`
part, `selection` behind `on_selection` text.

The platform plan changes its ground: composition and a text-input
session, in which the application publishes the text around the caret
and what the field is for, come with `20-input:01-contract` in place of
the IME area in `HostRequests`, and carets and hit tests become
questions asked of a shaped run (`12-font-system:01-contract`).

**Waits for** `20-input:04-hosts-adopt`, for composition and the
text-input session on every host, and
`12-font-system:03-runs-and-atlas`, for carets asked of a run (the
platform audit's §8).

**Status.** Not started; held for `20-input:04-hosts-adopt` and
`12-font-system:03-runs-and-atlas`.
