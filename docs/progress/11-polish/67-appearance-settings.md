## 11-polish:67-appearance-settings — Appearance settings an application composes

`zui_appearance` draws any setting `zui_design` describes as the control
its kind deserves: alone, as a row, or as a panel of the settings an
application chooses to offer.

**Grounding** (at `0b42e75`).

- **The tour writes every row itself**
  (`apps/tour/src/screens/settings.zig`): a dropdown for the design
  (`:171`), a dropdown with "System" first for the theme (`:176`) and
  for high contrast (`:202`), a button, a popover and a color picker for
  the accent (`:192`), a segmented control for density (`:206`), a
  checkbox and a slider for the text size (`:218`), a dropdown for color
  adjustments (`:230`), and under Accessibility (`:556`) reduced motion,
  reduced transparency (`:569`), larger targets and corners (`:579`).
  `systemDropdown` (`:96`), which shows what the system says, is the
  tour's.
- **No module can draw one.** `zui_widgets` imports only `zui`, and
  `zui_widgets_data` imports `zui`, `zui_widgets` and `zui_color`
  (`core/build.zig:306-307`). Both name `zui_design` only in their
  tests, so nothing that draws a control can read a setting.
- **An editor chosen by a field's type exists:** `propertyGrid`
  (`core/zui_widgets_data/zui_widgets_data.zig:1107`) and
  `zui_reflect.inspector` (SPEC.md §19.3) give a `bool` a switch, a
  number with a range a slider and an enum a dropdown. Neither knows a
  value that follows the system while it is null, a name that reads
  "Custom", or a color offered as swatches.
- **The color picker is `zui_widgets_data`'s**
  (`core/zui_widgets_data/zui_widgets_data.zig:1226`).
- **A module's words are its own English,** such as "More"
  (`core/zui_widgets_data/zui_widgets_data.zig:2800`); the tour's come
  from its catalog.

**Plan.**

- **The module** `zui_appearance`, in `core/zui_appearance/`, importing
  `zui`, `zui_design`, `zui_widgets` and `zui_widgets_data` in the
  module graph, its tests `zui_testing` too, and entered everywhere
  CLAUDE.md's row for a module lists. `zui_appearance.of(widgets)` gives
  its components for a `Widgets(Ui, Skin)`, as `zui_widgets_data.of`
  does.
- **What an application keeps:** one `zui_appearance.State`, holding the
  user's choices, the design that what is not a factor is read from, and
  the designs and faces the application offers. Each frame it follows
  the environment, resolving the tokens when a choice or the environment
  changed, and says what the application passes on, such as reduced
  motion to the environment.
- **One setting.** `appearance.setting(ui, id, .spacing, &state)`
  declares the control the setting's description names: a segmented
  control for a choice among few, a dropdown for a choice among many, a
  slider with stops for steps, a slider for a range, swatches with a
  picker in a popover for a color, a switch. A setting that follows the
  system has "System" first, with what the system says. A name read from
  other settings shows "Custom" while they match none.
- **A row and a panel.** `appearance.row` is the setting beside its name
  and what it changes. `appearance.panel(ui, id, settings, &state)` is
  rows of the settings listed, in zui's order and groups, with a reset;
  `zui_appearance.all` lists every one. An application offers one
  setting in a toolbar, a few on a page of its own, or all of them.
- **Its words** are a struct of English that an application replaces
  whole or a field at a time, so a catalog of `zui_locale` fills it.
- **As every control:** semantics, keyboard operation and accessibility
  actions (SPEC.md §19.2), `zuiPreviews` for the review, each generic
  API in `core/tests/instantiate.zig`, and a compile error for a setting
  listed twice or a panel of none.

**As the spec gives it** (SPEC.md §3.3, §18.10, §19.17, written by
`11-polish:64-appearance-in-spec`): `State(Tokens)` holds `choices`,
`designs`, `design_labels`, `design`, `typefaces`, `words`, `tokens` and
`preferences`; `follow(environment)` returns `Followed`, whether it
resolved and the reduced motion to pass on; `chooseDesign` and `shown`
beside it; `all`, `look` and `needs` list the settings; a panel orders
and groups what it is given by `Setting` and `SettingGroup`, whatever
the list's order, and its reset writes a factor back to the preset and a
need and the page to null. Its four messages are §19.17's.

**Done when.**

- [x] every setting `zui_design.settings` describes is declared alone,
  in a row and in a panel, and changed by keyboard, in
  `zui_testing.Driver` tests that go through the descriptions at
  comptime, so a setting described later is tested with no edit here
- [x] after a change of spacing, the density and the design read
  "Custom", and choosing a name writes its factors
- [x] a setting that follows the system shows what the system says,
  takes a fixed value, and follows again
- [x] a panel of three settings declares those three and no other, and
  listing one twice fails to compile with its message pinned
- [x] the audit is clean for each component's `glance` permutations in
  every scheme; nothing is allocated after `init`; `counts` stay within
  2% of the parent commit for the scenarios that use none of it
- [x] it compiles for `wasm32-freestanding` and every target of
  `zig build check`, and `test-all` and `check-all` pass
- [x] SPEC.md §19's table of modules, the feature tour, and
  `README.md`'s import snippet and list of modules name it

**Waits for** `11-polish:65-factors-and-presets`.

**Spec.** §3.3, §18.3, §18.10, §19.2, §19.17.

**Status.** Done. `core/zui_appearance/` is the module, on `zui`,
`zui_design`, `zui_widgets` and `zui_widgets_data`, its tests on
`zui_testing` too, entered in `core/build.zig`'s graph, test shard 2 and
formatting, `core/build.zig.zon`, the root's `core_modules` and
`README.md`. `State(Tokens)` keeps the choices, the designs, the
typefaces, the words and the tokens; `follow` resolves only when the
preferences or the design change, and passes on reduced motion, the
user's when fixed and the system's, kept, when set back. `setting`,
`row` and `panel` draw each setting from its description: a segmented
control (`face` offering only the faces given a typeface), a dropdown
(at most 32 designs, the rest counted in `unlisted_designs`), a slider
with ticks, a slider with its percentage, swatches with `colorPicker` in
a popover, and a switch, "System" a segment, an option, a button or a
checkbox. 14 `zui_testing.Driver` tests go through `zui_appearance.all`
at comptime, declaring every setting alone, in a row and in a panel of
all and changing each by keyboard, and audit the `Row` and `Panel`
previews' glance permutations and each in every scheme with no finding.
Four compile-error cases pin §19.17's messages;
`core/tests/instantiate.zig`'s `zuiCheckAppearance` drives every public
function, and `zig build check` passes for the native target,
`wasm32-freestanding`, `x86_64-windows`, `aarch64-macos` and
`x86-linux`. Nothing allocates: the module takes no allocator. No source
`counts` compiles changed (its scenes import `zui`, `zui_async` and
`zui_locale`), so its counts are the parent's and were not run.

**Changes.** A setting that follows the system and is drawn as a slider,
a switch or swatches shows "System" as a checkbox before the slider or
the switch, or a button before the swatches, and moving the control
fixes the system's value. `State` also has `accent_swatches`,
`unlisted_designs`, `write`, `reset`, `factors`, `presets`,
`systemEnvironment`, `designLabel` and `designIndex`, and `Words`
`system_says`, `on`, `off`, `more_colors` and `groups`; SPEC.md §19.17
says so.
