# Layout that fits the room it has

Every element is a row or a column. `.direction`, `.sizing`, `.padding`,
`.child_gap` and `.child_alignment` are all of it; there are no margins.

| Sizing | Means |
|---|---|
| `.fit` | as large as its content, the default |
| `.grow` | its content's size and a share of what is left |
| `.grow_equal` | an equal share, whatever it holds |
| `.fixed(260)` | that many units |
| `.fitPreferring(240)` | at least 240 while the room allows, shrinking to its content's minimum |
| `.{ .rule = .grow, .amount = 1, .max = 480 }` | grows up to a limit |
| `ui.shareWidth(.of("form.labels"), .shared)` after `open` | as wide as the widest element naming that id, in any row, from the first frame |
| `ui.keepAsWideAs(other_id)` after `open` | at least as wide as that element |
| `ui.padWhenOverflowing(list_id, .y, kit.widgets.scrollbarRoom(ui))` after `open` | padded at its end while the list scrolls, clear of its bar |

Text wraps only when asked: `.wrap = .words`. A label that must stay one
line but may narrow is `.wrap = .ellipsis`: cut with "…" when the room
runs out. Underline or strike text with `.decoration = .underline` or
`.strike`, never with a box under it: each wrapped line gets its own, at
the font's position, and an underline breaks around descenders unless
its `skips_ink` is false. A `link` is underlined already, and wraps.

## Choose by room, in one place

```zig
if (kit.fits(600)) {
    ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = kit.tokens.space(.xl) } });
    defer ui.close();
    screen.declareList(ui, kit, .fixed(260 * kit.text_scale));
    screen.declareDetails(ui, kit);
} else if (screen.reading_details and screen.selected != null) {
    if (kit.widgets.button(ui, .of("browse.back"), "Back to the list", .{ .variant = .secondary })) screen.reading_details = false;
    screen.declareDetails(ui, kit);
} else {
    screen.declareList(ui, kit, .grow);
}
```

`kit.fits` counts the text size, so large text gets the roomier
arrangement's alternative as a small window does. Keep each screen's
choice in one `if` like this one, not spread through its parts.

## Rules that make it feel right

- **A narrow desktop window is still a desktop app.** Keep the mouse,
  the keyboard and the density; only the arrangement changes.
- **What is being used holds still.** Flipping through a list never
  moves or resizes the list. Reserve space for what comes and goes.
- **Resizing loses nothing:** scroll, selection, focus and drafts stay.
  They do when they are fields of the screen and ids do not change with
  the arrangement.
- **Decide what gives way first.** Browsing protects the list, a
  document its column of text, a canvas the canvas, a dashboard its
  first numbers.
- **Wide is not stretched.** Cap a column of text or a form, and use the
  rest for something or leave it empty.

`zui_adaptive`, which will arrange panes by these rules itself, is
planned and not built: do not import it.
