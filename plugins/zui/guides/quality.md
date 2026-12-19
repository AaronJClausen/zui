# See it, check it, finish it

## Look

`zig build look -- <screen>`, then open the images in `zig-out/look` and
look at them, at least `wide`, `wide-dark`, `narrow` and
`wide-large-text`. They are drawn without a window, the same on every
machine. Passing tests do not mean it looks right. Ask of each:

1. Is the most important thing the first thing seen?
2. Do edges line up, and is space even between like things?
3. Is anything cut off, crowded, stretched or floating alone?
4. Does it still say what it is in dark, and at twice the text size?
5. Would its users know what to do next?

Fix the worst, draw again, and stop when a pass finds nothing. To see a
screen in a state, put it there in a test or in `look.zig`: the harness
clicks, types and delivers data.

## What the tests check

`zig build test` puts every screen and component in every view of
`Harness.views` and fails when text is hard to read or cut off, a
control is too small or overlaps another, a limit is exceeded, or the
app never goes idle. Do not remove a view or loosen a check to pass: the
finding names the element's place and what was measured.

Add a test for what the app is for, beside the screen it tests:

```zig
test "a search narrows the list, and one that finds nothing can be cleared" {
    var harness: Harness = undefined;
    try harness.init(.browse);
    defer harness.deinit();
    const screen = &harness.app.screens.browse;

    _ = try harness.focus(Screen.search_id);
    _ = try harness.typeText("con");
    try std.testing.expectEqual(2, screen.match_count);
    _ = try harness.typeText("crete");
    try std.testing.expectEqual(0, screen.match_count);
    try harness.settle();
    _ = try harness.click(Screen.clear_id);
    try std.testing.expectEqual(sample_items.len, screen.match_count);
}
```

## Before calling it done

- [ ] The main task works start to end with the keyboard alone.
- [ ] Every screen has its empty, loading, failed and overfull states.
- [ ] No color, font size or space is written outside `src/design.zig`.
- [ ] A narrow desktop window is still a desktop app, and resizing keeps
  scroll, selection, focus and drafts.
- [ ] Choosing the next item in a list never moves the list.
- [ ] At rest it draws no frames.
- [ ] Custom controls have a role, a name and a state.
- [ ] Destructive actions can be undone, or ask first.
- [ ] No sample content is left.
- [ ] `zig build test` and `zig build check` pass, and you looked at the
  images.

A color that must be exactly as given, such as a brand's logo, is not
failed by the checks: write it
`.unchecked(.rgb(0xff00ff), "the brand's logo")` in a component's part,
or as a pin in the design, and it is drawn as given in every state, and
listed with its reason where the audit is read. It is not measured, so
look at it yourself. Prefer a seed or a pin that is checked, and keep
`.unchecked` for what is not the app's to change. In `src/design.zig`'s
`base`:

```zig
app_design.pins = &.{
    .{ .role = "brand", .light = .{ .unchecked = .{ .color = .rgb(0xff00ff), .reason = "the brand's logo" } } },
};
```

Text in other languages is longer: if the app will be translated, use
`zui_locale` from the start, and look at it in the pseudo-locale and
right to left.
