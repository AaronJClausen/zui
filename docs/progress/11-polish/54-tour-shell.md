## 11-polish:54-tour-shell — Berthline's shell and its settings

**Grounding** (at `4638215`). The tour's frame is a header, a rail of
screens in lanes and the status bar of `11-polish:53-readouts`
(`apps/tour/src/tour.zig`, `fn declare`); its settings are a popover on
the top bar (`apps/tour/src/preferences_menu.zig`, `fn preferencesMenu`
in `tour.zig`); its `Kit` turns on semantics but not `chrome_regions`
(`apps/tour/src/kit.zig`, `config`).

**Plan.** `apps/tour/STORYBOARD.md` §3 and §5.12: the title bar (custom
where the host allows), the rail in three sections, the training banner,
the status bar of `11-polish:53-readouts`, the avatar menu with the role
switch, and one Settings page with Profile, Appearance, Notifications,
Units and time, Performance and Accessibility. The preferences popover
goes; the design dropdown of `11-polish:47-design-switcher`, if it has
landed, moves to Appearance. Today's screens stay reachable from the
rail until their replacements land.

**Done when.** Every setting of the popover is on the Settings page and
reached by keyboard in the tour's test; every screen fits beneath the
shell in pixels and in cells; the cycle and `--measure-idle` pass.

**Waits for** `11-polish:53-readouts`.

**Spec.** §13.4, §18.3, §19.2.

**Status.** Done. The shell: a title bar (the port switcher, a search
button opening the command palette, which Ctrl+K also opens, the port's
clock, tide and wind as readouts, simulated at 30× from 06:12 and taken
from *Spring tides*' tide and fronts without stepping a `Port`, the
alerts button and count, and the avatar's menu of Profile, the role
switch, Settings, Keyboard shortcuts, About zui and Sign out), marked as
the window's title bar with caption buttons where
`Environment.custom_title_bar` is true, which the raylib and native
targets now ask for with `.title_bar = .custom`; the training banner;
the rail in Operations, Cargo, Systems and More, which `Screen`'s order,
and so Ctrl+1 to Ctrl+0 and Ctrl+PgUp/PgDn, follows; a page header with
View options for a screen's own toggles; and the Settings page (Ctrl+,)
with Profile, Appearance, Notifications, Units and time, Performance and
Accessibility, holding every setting of the preferences popover, which
is gone. The web host's checks find pages through the command palette,
`check_worker.mjs` still walking the thirteen screens it walked before,
and the field they click through the caret the page places its text
field at. Found and left to a new item: `zui_widgets_data.treeRowId`
mixes a further part into a row's id where `usize` is under 64 bits, so
a tree's frames differ between wasm32 and a native build, and Manifest,
whose holds are a tree, cannot join `check_worker.mjs`'s walk. Tests:
the tour 35 → 37 passing, the keyboard reaching and changing every
setting, the Settings page audited clean in light and dark with each
section open, and every screen fitting beneath the shell in pixels and
in cells; the raylib cycle and the native one pass, and idle on the
Overview the raylib tour declared 19 frames in 10 s (1.1% of one core)
and the native one 1 (0.03%). `--measure-idle` now measures Harbor,
where the tour opens, which runs live: 60 frames (6.6%) on raylib, 67
(3.4%) native.

Remains: at 1100×700 five screens are wider than the stage, by the same
widths as before this item: Light Lab by 138 units in pixels and 296 in
cells, and Kanban by 36 in cells, which
`11-polish:55-schedule-and-harbour` replaces; Voyage by 120, and Cabin
Booking by 20 in cells, which `11-polish:56-captain-portal` replaces;
Log Tail by 32 in cells, which `11-polish:58-telemetry` replaces. The
tour's test checks their height there, and their width only in the
default window, until then.
