## 11-polish:68-tour-on-settings — The tour's settings on `zui_appearance`

The tour's Appearance and Accessibility sections declare
`zui_appearance`'s panels, and the tour keeps only the settings that are
its own.

**Grounding** (at `6388ef5`).

- **Both sections are written row by row**
  (`apps/tour/src/screens/settings.zig:164`, `:556`), with the tour's
  own `systemDropdown` (`:96`).
- **The tour copies the choices.** `Kit.PreferenceChoices`
  (`apps/tour/src/kit.zig:182`) repeats every field of
  `zui_design.Choices` and adds the design, and `Kit.Appearance`
  (`:160`) resolves the tokens when either changed.
- **The list of designs, and the fonts of each face, are the tour's**
  (`apps/tour/src/designs.zig:24`, `apps/tour/src/kit.zig:240`), and
  `--design` names one (`apps/tour/src/root.zig:162`).
- **Three rows are the tour's own:** layout direction, map rendering and
  zoom, in the Appearance section.
- **The storyboard draws the page** (`apps/tour/STORYBOARD.md:656`,
  `:677`), and the web host's tour has it too.

**Plan.**

- **Appearance** declares a panel of the look and of light or dark, and
  **Accessibility** a panel of the other needs, each listing every
  setting of its group that `zui_design` describes, so a setting
  described later reaches the tour with no edit there. Layout direction,
  map rendering and zoom stay rows of the tour's.
- **`PreferenceChoices` and `Appearance` give way** to one
  `zui_appearance.State`. `designs.zig` stays as the designs the tour
  offers and what `--design` names, given to the state, and the fonts of
  each face are given to it once.
- **The words** come from the tour's catalog, its keys kept where a row
  keeps its meaning.
- **The storyboard and the tour's README** show the page as it is drawn.

**As the spec gives it** (SPEC.md §18.10, §19.17, written by
`11-polish:64-appearance-in-spec`): the tour's `zui_appearance.State`
takes `designs.all`'s designs as `designs` and their labels as
`design_labels`, and the tour's fonts of each face as one
`zui.design.Typefaces` in place of `fontsOfFace`; the two panels are
`zui_appearance.look` with `theme` and `page`, and the rest of
`zui_appearance.needs`. "Larger targets" becomes the `pointer` setting,
`.coarse` its larger targets, and the corners row the `corner_radius`
setting. The tour's words fill `zui_appearance.Words`.

**Done when.**

- [ ] `apps/tour/src/screens/settings.zig` declares no control of its
  own for a setting `zui_design` describes, and `apps/tour/src/kit.zig`
  holds no copy of `Choices`
- [ ] the tour's test changes every setting described by keyboard, going
  through the descriptions at comptime, in pixels and in cells
- [ ] choosing Professional shows its factors in their rows; changing
  the corner radius then makes Design read "Custom" and leaves Density;
  changing the spacing makes Density read "Custom"
- [ ] every screen is audited clean in every design, in light and in
  dark, as before, and `--design` still names each
- [ ] `zig build smoke` passes in `renderers/terminal/` and
  `hosts/native/`, and `hosts/web/`'s checks pass

**Waits for** `11-polish:67-appearance-settings`.

**Spec.** §18.3, §18.10, §19.17.

**Status.** Done. The tour keeps one `zui_appearance.State`,
`Tour.appearance`: `designs.all`'s designs and labels, the tour's fonts
of each face as one `zui.design.Typefaces` given once, and its tokens,
followed each frame from the host's environment with the text scale held
to 0.5–2, reduced motion passed on. `Kit.PreferenceChoices`,
`Kit.Appearance`, `preferencesOf`, `backgroundWith` and `designWith` are
gone; `--design` and the terminal's `--dump --design` call
`chooseDesign`, and the dues statement resolves its six views from the
state. `theme` is in `needs` in `zui_design.settings`, so the tour
builds its Appearance list itself: `zui_appearance.look`, then `theme`,
and `page` once `zui_design` describes it, with no edit; Accessibility
lists every other need. The Appearance panel titles its `needs` box
"Light or dark"; the tour's own layout direction, map rendering and zoom
follow in a Display box. `systemDropdown` and every per-row control are
gone: "Larger targets" is the `pointer` setting's `.coarse`, the corners
row `corner_radius`, the text size row `text_scale`. The words come from
the catalog, a setting's label from `settings_<stem>`, its description
and each value from `<stem>_description` and `<stem>_<value>`, the old
rows' keys kept as stems. New tests: every setting `zui_design`
describes is reached by Tab and changed by keyboard in pixels and in
cells; choosing Professional shows its factors in their rows, a corner
radius then makes Design read "Custom" and keeps Density, a spacing
makes Density "Custom"; the two lists hold every setting once. The
audits of every screen in every design, light and dark, pass, as do
`zig build test` in `apps/tour/`, `smoke` in `renderers/terminal/` and
`hosts/native/`, `hosts/web/`'s six checks and `zig build gate`. A known
difference: where no host reports a theme (headless tests, the
terminal's dump), the tour draws dark while the theme's "System"
segment, read from `ui.environment()`, says "System (Light)".
