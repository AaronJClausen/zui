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

## Rebuilding a design from screenshots

When the app rebuilds a design you have as screenshots, keep each one in
the app, at the size of a view in `Harness.views`, and compare the view
with it in a test, naming the areas to judge by the ids of their
elements:

```zig
const areas = [_]Harness.ReferenceArea{
    .{ .name = "page", .id = .of("settings") },
    .{ .name = "appearance", .id = .of("settings.appearance") },
};
```

`try harness.expectLooksLike(view, @embedFile("references/settings-wide.png"), &areas, "settings-wide", 4);`
fails when an area differs from the screenshot by more than 4 levels of
255 on average, and names the area that differs most;
`harness.compareWithReference` returns each area's mean and largest
difference instead. Either writes `settings-wide.drawn.png`,
`.reference.png` and `.diff.png` into `zig-out/look`: in the difference,
red pixels are off by more than 2 levels. Text drawn by another program
never matches pixel for pixel, so judge by the mean of an area and look
at the difference, and lower the limit as the rebuild gets closer. PNGs
of any kind are read, Chromium's screenshots among them.

## What the tests check

`zig build test` puts every screen and component in every view of
`Harness.views` and fails when text is hard to read or cut off, a
control is too small or overlaps another, a limit is exceeded, or the
app never goes idle. Do not remove a view or loosen a check to pass: the
finding names the element's place and what was measured.

`zui_design.auditAlignment` records parts out of line as a
`misalignment`: draw a lone label with `zui_widgets.centeredText`, and
text beside other text with `textOnBaseline`, never with a nudge.

Text over a photo, a content stream or a material is measured only
against the colors it declares it stands for: give the picture or stream
`.stands_for`, a `zui.ColorRange` of its darkest and lightest color
(`.only(color)` for one), and a decoration with a material
`.material_stands_for`. Text over one that declares none is not
measured, and a check with no findings does not say it was.
`harness.audit` keeps only findings; `zui_design.auditListingUnmeasured`
on `harness.last_frame` also lists each text and focus ring left
unmeasured, to declare or to look at yourself.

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

A color that must be exactly as given, such as a brand's logo, is
written `.unchecked(.rgb(0xff00ff), "the brand's logo")` in a
component's part, or as a pin in the design, and is drawn as given in
every state. The build does not check it. The audit fails text in it or
over it until it is told where the color is drawn: in
`AuditOptions.unchecked`, give `.ofComponent(BrandBadge, badge_id)` or
`.ofPins(design, .light, page_id)`, with the id of the smallest element
that holds it. `zui_design.audit` then passes over that text, and
`zui_design.auditListing` lists it with its reason and its contrast, so
look at it yourself. `harness.audit` takes its options in
`src/harness.zig`: add the scope there. Prefer a seed or a pin that is
checked, and keep `.unchecked` for what is not the app's to change. As a
pin, in `src/design.zig`'s `base`, give the role's `.light` (and
`.dark`) `.{ .unchecked = .{ .color = …, .reason = … } }` in
`app_design.pins`.

Text in other languages is longer: if the app will be translated, use
`zui_locale` from the start, and look at it in the pseudo-locale and
right to left.
