## 11-polish:108-reduced-motion-words — A motion setting that says what it does

"Reduce motion: None" means full motion, and beside it "Motion: None"
means no motion at all. Each option names what the user will see.

**Where it is wrong.** At the source: `zui_appearance`'s words and the
tour's catalog. The setting itself is right.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- "Reduce motion" offers System, None, Some, Most and All
  (`apps/tour/src/locales/en.zon:584`, in the order of
  `core/src/input.zig:1015`), and "Motion", on another page, offers
  None, Smooth and Bouncy (`apps/tour/src/locales/en.zon:590`). One word
  has opposite meanings.
- The degrees are the owner's choice of 2026-12-18
  (`11-polish:90-motion-feel`) and stay: `some` ends slow motion at
  once, `most` the standard too, `all` everything.

**Plan.**

- The setting is named for what remains and its options run from most to
  least: "Animations": "All", "No slow ones", "Quick ones only", "Off".
  Following the system reads in the same words, "System (All)".
- The motion style's "None" becomes "Instant", and is disabled with its
  reason while animations are off.
- A short sample beside the two settings moves as the choice says.
- The names in the code, and in what an application has saved, do not
  change.

**To settle.** The words. Planned, those above; the others are "Reduce
motion" with "Off, Slow ones, Most, All", or one setting that merges the
style and the degree.

**Done when.**

- [x] no option of a motion setting reads "None", and a test pins each
  label to its value
- [ ] the owner can say what each option does without reading its
  description

**Waits for** `11-polish:107-settings-groups`, which puts the two side
by side.

**Spec.** §18.10, §19.17.

**Status.** Built; waiting on the owner's look. The words are as
planned.

- **Words.** `zui_appearance`'s English: "Animations" offers All, No
  slow ones, Quick ones only and Off (`none` to `all`), so following the
  system reads "System (All)"; `motion_style`'s `none` reads "Instant"
  and its label "Animation style". English values are now per setting
  (`english_values_of_setting`), since `none` meant two things. The
  tour's catalog follows: `settings_reduce_motion*` became
  `settings_animations*` with keys named for what they read (`_every`,
  `_not_slow`, `_quick_only`, `_off`, and
  `settings_motion_style_instant`), mapped by
  `catalog_value_suffixes_unlike_tag_names` beside
  `catalog_stems_unlike_setting_names`, and "Motion pace" became
  "Animation speed", as the module says. No name in code or in what an
  application saved changed.
- **Disabled.** While the resolved degree (the user's, else the
  system's) is `all`, `motion_style` and `motion_target` are disabled
  and their description ends with `Words.animations_are_off`. The degree
  is read from the state's choice, not the environment, so the row
  changes the frame the user chooses, a frame before `follow`'s change
  reaches the environment. `zui_widgets`' `choice` and `segmented` take
  no `disabled` and the slider and the dropdown do, so the style, a
  segmented control, is drawn as a disabled dropdown while animations
  are off, which changes its form; a `disabled` on `choice` would keep
  it (not added, `zui_widgets` not being this item's).
- **Sample.** A row ending the motion group, drawn by `panel` and by
  `openGroup` alike when the group lists a motion setting, so the tour's
  Appearance page and the template's settings screen have it without
  work: a track and a mark on the toggle's thumb motion, so it is the
  design's own, crossing back and forth when the track is pressed or
  when the style, the speed or the degree changes. It lands at once
  where the degree drops the thumb's pace (the choice is read from the
  state, not waited for in the environment), holds at the start and
  takes no press while animations are off, has no semantics, and asks
  for no frame at rest. Beside its label when the group's width has
  room, else under it, its track narrowed to the room.
- **Tests.** `core/zui_appearance/tests.zig`: each label pinned to its
  value and none reads "None"; "System (All)" and "System (Off)"; the
  style and the speed disabled with the reason, for the user's `all` and
  the system's, not for the others, and as the choice is made; the mark
  crossing on a press and on each setting's change and resting with no
  frame asked for; landing at once under an instant style and under
  `most`; holding still under `all`; the sample absent from a lone row
  and decorative; and its end margins equal inside the track at scales
  1, 1.25, 1.5 and 2, mirrored, at text scales 1 and 2, in windows 360
  and 1200 wide. The existing 360-unit panel test covers the group with
  the sample. `apps/tour/src/tests.zig`: the tour's labels pinned,
  "System (All)", and the style and speed disabled with the reason after
  a chosen Off.
- **Documents.** SPEC.md §18.10 and §19.17, the feature tour (`.md` and
  `.html`), `plugins/zui/guides/widgets.md` and the tour's
  STORYBOARD.md. The template quotes no old words and needed no change.
  The tour's `README.md` still says "motion, motion pace and reduce
  motion".
- **Remains.** The owner's look at the words and at the sample, in the
  tour and the review.
