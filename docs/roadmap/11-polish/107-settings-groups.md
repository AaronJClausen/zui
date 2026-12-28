## 11-polish:107-settings-groups — Settings grouped by what they change

The built-in settings are split into the look and the user's needs, so
what belongs together is on two pages. They are grouped by what a person
wants to change, and what accessibility needs sits in the group it
concerns.

**Where it is wrong.** At the source: `zui_design.settings` holds the
groups and `zui_appearance` draws them. The tour works around them.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- `SettingGroup` is `look` or `needs`
  (`core/zui_design/settings.zig:34`) over all nineteen settings
  (`:84`).
- The tour already moves the theme and the page's color beside the look
  (`apps/tour/src/screens/settings.zig:39`) and keeps the other needs on
  a page of their own.
- The owner's decision of 2026-12-03 told the look from the needs by who
  may set them: a design never sets a need, and a need wins. That rule
  stays. Only its use as the way settings are shown is replaced.

**Plan.**

| Group | Settings, in order |
|---|---|
| Presets | `design`, `density` |
| Color and theme | `theme`, `page`, `accent`, `contrast`, `transparency`, `color_adjustment`, and `17-draw:09-color-filter`'s three when they come |
| Size, spacing and shape | `spacing`, `pointer`, `corner_shape`, `corner_radius`, `border_width` |
| Text and layout | `text_size`, `text_scale`, `face`; in the tour, its zoom and layout direction |
| Animation, motion and performance | `motion_style`, `motion_target`, `reduced_motion`; in the tour, its performance section |

- `SettingGroup` becomes these five, with whether a setting is a need
  kept as a fact of its own, which resolution and the documents still
  use.
- `zui_appearance` draws a panel per group, each with its title, and the
  whole in this order.
- The tour's Settings is one page of the five groups. Its accessibility
  page goes, and it lists none of zui's settings by hand.
- SPEC.md §18.10 and §19.17 change first; then the previews, the
  template, the review's panels, the feature tour and the tour's
  storyboard.

**To settle.** One long page or an entry in the navigation for each
group: planned, one page with the groups as its index.

**Done when.**

- [x] a test finds every setting in exactly one group, in the order
  above
- [x] the tour has no accessibility page, and every setting that was on
  it is found under its group
- [x] every group fits 360 units at text scales 1 and 2
- [ ] the owner's look

**Waits for** nothing.

**Spec.** §18.3, §18.10, §19.17.

**Status.** Built; waiting on the owner's look.

- **Built.** `SettingGroup` is the five groups, `Setting`'s order is
  theirs (nothing saves or sends a setting as a number), and
  `SettingDescription.is_need` says which settings are needs.
  `zui_appearance` exports a list per group, and `look` and `needs` are
  gone, a break: an application lists a group, `all`, or its own. The
  words and a group's box id took the groups' names too
  (`Words.groups.color_and_theme`, `id.child("color_and_theme")`).
- **An application's rows in a group.** `openGroup` opens a group's box
  with its settings' rows for the application to add to, and
  `resetButton` is a panel's reset alone; a panel is made of both. The
  tour needed them for its own settings to join the groups in place of
  standing in a box beneath.
- **A group's title wraps.** "Animation, motion and performance" is 428
  units on one line at a text scale of 2, and `groupBox` keeps a title
  on one line, so `zui_appearance` draws the box itself, from the same
  parts.
- **The tour** has one Appearance page. Its index is a row of buttons
  above the scrolled groups, each bringing its group to the top, so it
  stays in reach without a second list in the navigation. Map rendering,
  which the plan did not place, went to animation, motion and
  performance, as it trades effects for cost. The tour's rows go under
  their labels in a narrow window, as zui's do.
- **Tests:** the groups and their order; needs kept through every design
  and density; the lists; the panel's boxes, titles and rows; an
  application's rows and the reset; every group's panel in 360 units at
  text scales 1 and 2; in the tour, each setting and each of its own
  inside its group's box, the index, and its rows' controls in line with
  the settings' at scales 1, 1.25, 1.5 and 2, mirrored too.
- **Remains:** the owner's look.
