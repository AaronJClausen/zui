## 11-polish:104-tour-window-material — The system's material behind the whole tour

The tour lies on the system's material where the host shows one, as
Windows' own settings do: one surface behind the title bar, the rail,
the page and the status bar, and a background only where something has
one of its own, such as a card.

**Grounding** (at `168c3e49`). The owner asked for it on 2026-12-22, on
seeing `zig build material`, and that day widened it from the rail,
which `apps/tour/STORYBOARD.md:152` planned, to the whole window. The
host already shows Mica for `WindowOptions.material` and reports
`Environment.system_material`, but the tour asks for none
(`hosts/native/examples/tour.zig:16`), and paints `background` on its
root and `surface_chrome` on each bar. `zui_design` resolves a
translucent chrome's text over black and white
(`core/zui_design/materials.zig:12`), but not the focus ring, which a
control on the page draws over it too. Under a custom title bar the
system's own caption and buttons show through a clear one, since
`applyMaterial` extends the frame on every side
(`hosts/native/windows/host.zig:926`).

**Plan.**

1. The window asks for `.window`, and the renderer clears to nothing
   while the material shows.
2. Each design gets a translucent chrome while it does. The root paints
   it once; the bars paint nothing.
3. `DesignSkin.on_window_material` leaves toolbars and status bars bare
   and makes cards translucent, and `cardSurface` gives a page's own
   panels the same color. Popups, fields, controls and canvases stay
   opaque.
4. The focus ring joins the roles solved over a translucent surface.
5. The host extends the frame from the bottom alone under a custom title
   bar.
6. The owner found that tint too faint, and asked for the desktop's
   colors to show as in Windows' settings. The host reports the range
   Mica may come to, `Environment.system_material_range`; the resolve
   (`Preferences.beneath_chrome`) and the audit
   (`AuditOptions.page_stands_for`) judge text over that range, and over
   black and white where there is none; and the tour's tint is nearly
   clear where the range is of the theme shown.

**Done when.**

- [x] with the material reported, the root is translucent, the bars draw
  no background and popups are opaque; without it, or with the user's
  transparency at its opaque end or high contrast, every surface is
  opaque
- [x] without the material, every screen in every design, in light and
  dark, is drawn as at `168c3e49`
- [x] every screen audits clean on it in every design, in light and
  dark, over a black and a white desktop, and so do the pages' other
  states and every section of Settings in the default design
- [x] the same over all that Mica may come to, with the clearer tint
- [ ] the owner's look, on Windows 11: `zig build tour` in
  `hosts/native/`

**Waits for** nothing.

**Spec.** §16.3, §18.9.

**Status.** Waiting on the owner: built, and seen on Windows 11, with
the first tint on every screen in dark and six in light, with the clear
one on five screens in both themes. The tint is 5% in both themes over
Mica (`all_designs_on_tinted_material` in `apps/tour/src/designs.zig`),
and 92% in light and 72% in dark over a material that may be any color
(`all_designs_on_material`), where a clearer one leaves warning and
success text short of its contrast. Mica's range is derived from its
published recipe: #1A1A1A to #2F244D in dark, #E5EFC2 to #F9F9F9 in
light, and 8 more at each end. Muted, warning and success text move in
lightness to pass on it, with room for the cards' step. Every command of
every screen but Telemetry's hashes as at `168c3e49` without the
material; Telemetry's differ from run to run there too, its lines coming
from threads. Left as they are, for the owner to say: the selected row
of the rail keeps the accent's container, where Windows draws a faint
neutral one with a bar at its edge. The guides and the feature tour say
how an application does the same.
