## 17-draw:09-color-filter — A color filter over everything zui draws

A user who chose a color adjustment can have it applied to every pixel
zui puts on screen, whatever drew it, or to all but what the application
marks as a scene, as well as or instead of to the theme's colors.

**Grounding** (at `31c1edc`).

- **The adjustment reaches the theme alone.**
  `Preferences.color_adjustment` moves the status roles' hues and
  lightness, and "images and custom drawing are not recolored" (SPEC.md
  §18.3, `SPEC.md:3605`; `core/zui_design/zui_design.zig:354-358`). A
  chart's series take `Tokens.categories`, which a color adjustment
  leaves as they are.
- **The matrices zui has simulate, they do not correct.**
  `machado_matrices` (`core/zui_design/color_adjustment.zig:31`) show a
  color as a dichromat sees it, for the audit. Applied to the screen
  they would remove differences, not restore them; a filter that helps
  moves what is lost into what is seen (daltonization), which is again
  one 3×3 matrix in linear light per adjustment and strength.
- **No pass touches every pixel of an SDR frame.** Every target blends
  in the sRGB encoding (§13.6.5), so a matrix in linear light cannot be
  applied to each primitive and give the same result; only the
  `scrgb_fp16` target has a present pass over the composited frame
  (SPEC.md:2097). The terminal's cells and the page's drawer
  (`renderers/webgl/web/frame_drawer.mjs`) have none.
- **Some pixels never pass through zui:** a layer the system composites
  (`28-embed:01-embedding-in-spec`), the OS's cursor and its own window
  decorations.

**Plan.**

- **The choice, three switches.** The theme's adaptation becomes a
  choice of its own beside the adjustment, `Preferences` keeping
  `color_adjustment` and gaining `adjust_theme_colors: bool = true`; the
  filter is
  `zui.ColorFilter { adjustment, strength: f32 = 1, scope: enum { off, everything, all_but_exempt } }`,
  the adjustment moving into the core's vocabulary (`zui.design`) so the
  frame can carry it and `zui_design` re-exporting it. The application
  sets it each frame, and the frame carries it, so the wire, the web
  host and an agent's picture see what the user sees.

- **What a scene declares.** An element declaring
  `.color_filter = .exempt`, such as a game's 3D view, a video or a
  photograph being edited, is left as drawn under `all_but_exempt`. Its
  shape and clip are emitted as an exempt region, and the pass blends
  filtered and unfiltered by that region's coverage, so its edge is as
  smooth as any shape's.

- **One pass, at the end.** `zui_draw` adds the pass after the frame is
  composited: decode, the matrix, encode, per pixel, in the reference
  and in each backend, the SDR target gaining a pass only while a filter
  is on. The terminal applies the matrix to each cell's colors; the page
  draws the same pass in WebGL 2.

- **Strength.** The matrices are interpolated by severity, 0 to 1, since
  most color vision differences are partial.

- **What it cannot reach is reported,** once, in `Diagnostics`: a
  system-composited layer, which `28-embed` marks as such.

- **Pictures for checks.** Read-back, `zui_testing`'s comparisons and
  the approved images take the frame before the filter, so a test does
  not depend on a user's choice.

- **The switches are needs** (SPEC.md §18.3, §18.10, written by
  `11-polish:64-appearance-in-spec`): `Choices` and `Preferences` gain
  `adjust_theme_colors`, `color_filter` (`zui.ColorFilter.Scope`) and
  `color_filter_strength`, the user's alone, and `zui_design.settings`
  describes each, an on-off, a choice among few and a range, so
  `zui_appearance` draws them and no application writes their rows.

- **The tour.** Settings gains, under "Color adjustments", "Theme
  colors" (a switch), "Whole display" (Off, Everything, Everything but
  scenes) and "Strength", from `zui_appearance`'s panel of the needs
  (`11-polish:68-tour-on-settings`), not rows the tour writes; one of
  its pages marks an element exempt, so the third choice shows.

- **Measured.** The pass's GPU time at 4K on this machine; `counts` and
  `bench-compare` with the filter off, which must show no change.

- **Beside `11-polish:110-adjust-every-color`,** which makes the theme's
  adaptation reach every resolved color and not the statuses alone: with
  `adjust_theme_colors` on, the filter must not correct again what the
  theme already moved, and open decision 15 says which of the two is the
  default.

**To settle.** The daltonization: planned, the error between a color and
its simulation at the chosen severity moved onto the channels left
(Fidaner, Lin and Ozguven), chosen by measuring how far apart the status
roles and the eight categories are under simulation after the filter,
against Viénot, Brettel and Mollon's LMS projection and others the
research finds. What `monochrome` filters, since no matrix gives color
to someone who sees none: planned, nothing beyond the theme's
adaptation, its `Whole display` choices disabled. Whether a floating
descendant of an exempt element is exempt too, which
`17-draw:08-stacking-contexts` decides with the rest of a context. When
`20-input:05-system-settings` reports a filter the OS applies itself
(Windows has one), a System choice follows it, so the two never stack.

**Done when.**

- [ ] SPEC.md §13.6 states the pass, its matrices with their sources,
  the exempt region and what is reported; §18.3 the three switches
- [ ] the reference filters each of the test card's scenes for every
  adjustment, with the same pixels on every machine and in every
  optimize mode, and every backend matches it at the renderer suite's
  four scales
- [ ] an exempt element's pixels are unchanged, and its edge blends by
  its coverage, in a test of `core/src/tests/` and of the suite
- [ ] with the filter off, no pass runs and the counts are unchanged
- [ ] the tour offers the three switches, each changed by keyboard in
  its test; the terminal's dump shows filtered cells

**Waits for** `11-polish:63-color-adjustments-and-high-contrast`,
`17-draw:05-renderers-on-draw`, `19-present:01-contract`,
`18-gpu:03-direct3d`, `18-gpu:04-opengl`, `18-gpu:05-webgl2`.

**Spec.** §13.6, §17.2, §18.3.

**Status.** Not started.
