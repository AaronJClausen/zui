## 11-polish:118-icons-grow-with-text — Icons and marks grow with the text beside them

At a larger text size, an icon, a check box or an avatar keeps the
proportion to its label that it has at the regular size.

**How to take it.** Research first, then build, in one item. Slice 1
finds what people expect and chooses the mechanism; its findings are
written here before anything lands in `main`.

**Why.** The owner, on 2026-12-28, after accepting every component in
the review: icons and other contents should expand with the text size,
so they match larger text. How best to do it was left open, to be
answered by what most users would expect.

**Grounding** (at `b67c9a46`).

- **Icons follow the spacing alone.** `zui_design.resolve` sets
  `tokens.icon_sizes` from the spacing's table
  (`core/zui_design/zui_design.zig:330`) and reads neither `text_scale`
  nor the `text_size` factor. At a text scale of 2 body text of 15 units
  is 30 and the icon beside it still 20, at the comfortable spacing.
- **Marks are held back on purpose.** A control grows to hold its line,
  and `Tokens.control_height_growth` says by how much, so that a check
  box, a radio's circle, a switch, a badge and a scroll thumb do not
  grow (SPEC.md §18.5, `heightBeforeGrowth` in
  `core/zui_widgets/zui_widgets.zig`). It was chosen in
  `16-defects:45-control-height-at-large-text` to mend the heights
  alone. The growth holds a coarse pointer's share too, which marks
  should go on leaving out.
- **Some sizes are plain numbers** in `zui_widgets.zig`:
  `slider_thumb_side` 20, `error_icon_side` 12, `badge_dot_side` 8,
  `empty_state_icon_side` 48, `empty_state_illustration_side` 96. The
  modules `zui_widgets_data` and `zui_widgets_views`, the template and
  the tour may hold more.
- **One mark already follows its text:** a checked menu item's
  (`16-defects:89-menu-check-marks`), drawn at the item's text size.
- **Text does not all grow alike.** Body text takes the whole text scale
  and a heading as little as its square root; padding takes half. The
  `text_size` factor moves every role by steps of 1.125.

**The questions.**

*What people expect*

1. When text is made larger, what do Windows, macOS and iOS, Android,
   GNOME, KDE and the browsers do to icons beside text, icons alone in a
   button, check boxes and switches, avatars, pictures and charts? What
   do their guidelines ask, and what does WCAG 2.2 ask of text enlarged
   to 200%? From primary sources, each cited here.
2. Where they differ, which do users meet most, and what do people with
   low vision report as a fault? An icon left small is one; a window
   that no longer fits its content may be another.
3. Is the expectation the same for the two settings, a need of the
   system's or the user's (`text_scale`) and a taste (`text_size`)?

*What grows*

4. Sort every part that is not text into kinds: an icon in a line of
   text, an icon alone, a mark a control draws (check, radio, switch,
   thumb), a status dot or badge, an avatar, an illustration, a picture
   or a chart, a line's thickness. Which grow in full, which partly, and
   which not at all?
5. Does an icon follow the scale of the text role beside it, so that one
   by a heading grows as the heading does, or one scale for all?
6. Is there a largest size, past which an icon alone stops growing?

*By what mechanism*

7. Which serves best: `icon_sizes` resolved with the text scale; an icon
   sized from its text's style, as an `em` is; a size given as a share
   of the line's height; or a scale over the whole part? Compare what
   each asks of an application that draws its own icons, and whether it
   is right without its author knowing of it.
8. How does an application keep an icon at a fixed size where it must?
9. Icons stay sharp and centered: are sizes rounded to whole units or to
   even ones, and does `centeredText`'s centering by ink hold at each?

*What must hold*

10. At a text scale of 1 and the regular text size nothing changes:
    every command hash and approved image stays.
11. Rows, toolbars, tabs and tables still fit a narrow window at 2, in
    both directions, and marks still line up with their labels.
12. A growing mark must not add a coarse pointer's growth to its own.

**Plan.**

1. **Research** questions 1 to 3, then draw the answers to 4 to 7 side
   by side in images, at text scales 1, 1.25, 1.5 and 2 and at the
   smallest and largest text size: each control with an icon or a mark,
   a navigation list, a toolbar, a dialog, a toast and an empty state.
   Write the rule chosen and why here, those not chosen too.
2. **SPEC.md first:** §18.5 and §18.6 say what grows and by how much, in
   place of the marks' exception.
3. **Build it in the tokens and the skin,** so that every widget and
   design has it, and give the plain numbers above the same rule.
4. **The rest:** `zui_widgets_data`, `zui_widgets_views`, the themes,
   the template and the tour. A test finds a part left out: at a text
   scale of 2 it compares each icon and mark with its label's size at 1.
5. **Say it to those who build applications:** the guide that names
   `icon_sizes`, and the feature tour.

**Done when.**

- [ ] the questions are answered here, with their sources, and the rule
  is in SPEC.md
- [ ] a test finds every icon and mark of the three widget modules in
  the rule's proportion to its label at every text scale, text size and
  spacing
- [ ] at a text scale of 1 and the regular text size, the command hashes
  are unchanged
- [ ] the review's audit and the tour's sweeps find nothing cut,
  overlapping or off its center at 2, in both directions, at 360 units
- [ ] `zig build counts` stays within 2%
- [ ] the owner's look at the components at larger text

**Waits for** nothing. It meets `12-font-system:11-fonts-by-purpose`,
which lets a design name text sizes of its own: an icon beside such text
follows the same rule.

**Spec.** §18.5, §18.6, §19.2, §11.1.

**Status.** Not started. Next, slice 1, the research.
