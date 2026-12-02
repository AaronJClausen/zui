## 11-polish:51-follow-the-system — Every preference can follow the system

Each preference the OS reports can be the system's, or fixed by the
user, and set back to the system's.

**Grounding** (at `a29dd8f`). `zui_design.Preferences.from` takes the
environment and the user's choices of density, color vision, corners,
pointer and accent alone (SPEC.md §18.3, `apps/tour/src/kit.zig:194`).
The tour's `PreferenceChoices` follows the system for contrast and text
scale by leaving them `null` (`apps/tour/src/kit.zig:180`), but its
light and dark switch pushes an environment change
(`apps/tour/src/screens/settings.zig:142`), as do its reduced motion
toggle (`:510`) and its start in dark (`apps/tour/src/tour.zig:385`), so
once used the theme no longer follows the system's. Core's motion and
the widgets read reduced motion from `ui.environment()`
(`core/src/motion.zig:67`), not from the preferences.

**Plan.** `zui_design`'s choices hold every preference the environment
reports (theme, contrast, text scale, reduced motion, reduced
transparency, the accent) as either the system's or a value of the
user's, and `Preferences.from` applies them; a field the environment
gains later (`20-input:05-system-settings`) joins it. The tour shows
"System" as the first option of each, with what the system says beside
it, and its theme switch becomes the theme's choice.

**Done when.**

- [x] a theme fixed by the user and set back to the system's follows the
  next change of the system's theme, in a `zui_testing` test
- [x] every preference in the tour has its "System" option

**Waits for** nothing.

**Spec.** §7.2, §18.3.

**Status.** Done. `zui_design.Choices` holds the theme, contrast, text
scale, reduced motion, reduced transparency and accent as optionals,
null following the system's, and `Preferences.from` fills each one left
null from the `zui.Environment` field of its name, so a field
`20-input:05-system-settings` adds joins with a line in `Choices` and
one in `Preferences`. `Preferences` gains `reduced_motion`, which no
resolve reads: core's motion and the widgets read the environment's, so
an application that fixes it sends it there too, which the doc comments
and SPEC.md §18.3 say. The tour keeps the environment the host reported,
`Tour.system_environment`, filled in `followSystem` from the record's
events in `zuiRecord` (and in the headless harnesses) before its own
changes are appended, and resolves from it; each preference in Settings
offers "System (Dark)", "System (High)", "System (125%)", "System
(#3584e4)" or "System (On)" first, and Accessibility gains *Reduce
transparency*. The theme is a choice, no longer an environment change;
the tour's start in dark, an environment change it made up, became a
kept system environment that is dark until the host reports a theme,
with the theme's choice on *System*: the tour opens dark where no host
reports one (the headless tests, the terminal's dumps, the web streams)
and follows the system everywhere else, so a light desktop now opens the
tour light. Reduced motion fixed by the user is sent to the environment
and sent again after each change the host reports; set back to *System*,
the system's kept value is sent. `hosts/native/examples/remote.zig`,
`hosts/web/tools/demo_stream.zig` and `replay_input.zig` empty the
tour's queue without calling `followSystem`, so knowingly do not track
the system's environment. Tests: three in `core/zui_design/tests.zig`
(each choice fixed over the system's, a choice set back following the
system's next change), and three `zui_testing.Driver` tests in
`apps/tour/src/tests.zig`: a theme fixed and set back follows the next
change of the system's theme, reduced motion fixed holds through the
system's changes and set back follows them, and every preference the
system reports shows its *System* option with what the system says.
