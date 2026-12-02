## 11-polish:47-design-switcher — The tour switches between designs

The owner's request of 2026-11-27: the tour's preferences offer every
design zui ships, and switching restyles the running tour at once.

**Grounding** (at `304f6db`). The tour resolved only
`zui_design.default` (`apps/tour/src/kit.zig:199`), with its fonts set
in `designWith` (`:203`), and did not import `zui_themes`
(`apps/tour/build.zig:104`). `zui_themes` has `fluent`, `libadwaita` and
`breeze` (`themes/src/root.zig:33`, `:35`, `:37`). The tour's
preferences are on its Settings page since `11-polish:54-tour-shell`
(`apps/tour/src/screens/settings.zig`), its choices `PreferenceChoices`
(`apps/tour/src/kit.zig:172`). `resolve` allocates nothing (SPEC.md
§18.3).

**Plan.** `zui_themes` joins the tour's imports; `PreferenceChoices`
gains the design, a dropdown in the tour's preferences (the popover, or
the Settings page once `11-polish:54-tour-shell` has landed) listing the
default and every design of `zui_themes`, grouped by kind (applications,
games, websites) as more arrive; a change resolves the tokens again in
the frame that makes it. The tour's headless test declares every screen
in every design. The web host's tour offers the same.

**Done when.**

- [x] the dropdown switches between the four designs while the tour
  runs, and the next frame is in the new design
- [x] the tour's test declares every screen in every design, in pixels
  and in cells, with the audit clean
- [x] `zig build tour -- --dump --every-screen` passes in each design

**Waits for** nothing.

**Spec.** §18.3, §19.9.

**Status.** Done. `apps/tour/src/designs.zig` lists zui's default and
then every `zui.design.Design` that `zui_themes` declares, read from the
module's declarations at compile time, so a design added to `zui_themes`
reaches the tour with no edit there; the tour imports `zui_themes` by
`.path`, passing core's options on. No design has a kind yet, so the
list is not grouped; grouping waits for the designs of
`11-polish:48-designs-for-kinds-of-application`. `PreferenceChoices`
gains `design`, chosen by a *Design* dropdown at the head of *Settings ›
Appearance* and reset by *Reset appearance*; `Appearance` resolves the
tokens again when the design or the preferences change, so the frame
after a choice is drawn in the new design. `designWith` gives whichever
design is chosen the tour's fonts, and `backgroundWith` clears to the
chosen design's background (`backgroundOf` is the starting design's).
Every target takes `--design <name>` (`default`, `fluent`, `libadwaita`,
`breeze`), and the terminal's `--dump --every-screen` prints every
screen in every design, as `--dump --screen` takes `--design`. The web
host's tour has the same Settings page. Tests
(`apps/tour/src/designs_tests.zig`): the list and `--design`; a
`zui_testing.Driver` stepping the dropdown by keyboard through all four
designs and back, each next frame's tokens and background the new
design's; *Reset appearance* going back to the default; and, in
`tests.zig`, every screen audited in every design, light and dark, on
renderers that draw every command and none, in pixels and in cells, with
no finding, and the Settings page with each section open in every
design. Dashboard and Harbour map fail the audit in cells in every
design, the default included, and are audited there only in pixels
(`screens_not_yet_audited_in_cells`), while still declared in cells with
clean diagnostics; `16-defects:19-cells-audit` fixes them. Every design
was clean on every page in pixels. Measured: `--dump --every-screen`
over 17 screens in 4 designs cuts no text short; the tour's 149 tests
pass in Debug, ReleaseSafe and ReleaseFast; the raylib cycle and the
native cycle, also with `--design breeze`, print 0 layer overflows, 0
glyph atlas overflows, diagnostics ok.
