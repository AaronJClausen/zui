## 11-polish:19-default-design — The default design

zui's own design, and every widget styled from tokens: light, dark and
high contrast, every density, following the environment.

**Grounding** (at `3f4ff58`). `DefaultSkin(Ui)`
(`core/zui_widgets/zui_widgets.zig:216`) is two tables, a `Theme` for
light and one for dark, and reads neither `contrast` nor `text_scale`.
The tour builds a theme each frame from its palette
(`apps/tour/src/kit.zig`).

`11-polish:20-appearance-audit` found the tour's text below SPEC.md
§18.4's targets (Lc 75 and 4.5:1 for body text, Lc 60 and 3:1 from
`title` up) on every screen, 2,350 lines in all, by the palette entry
(`apps/tour/src/shared.zig:218`) each is drawn in. `muted`: dark
#9097a6, 842 lines at Lc 40 to 46 (4.4 to 6.7:1); light #596070, 210 at
Lc 63 to 70 (4.7 to 5.3:1). `faint`: dark #5c6372, 448 at Lc 19 to 21
(2.5 to 3.2:1); light #9aa1b0, 439 at Lc 39 to 51 (2.2 to 2.6:1). The
status and accent colors as text: in light `good` 82 lines at Lc 53 to
71, `accent` 31 at Lc 57 to 63, `warn` 27 at Lc 55 to 70, `bad` 23 at Lc
55 to 74 and `spectacle` 9 at Lc 64 to 67; in dark `good` 82 at Lc 57 to
64, `accent` 46 at Lc 38 to 43, `warn` 27 at Lc 61 to 67, `bad` 25 at Lc
40 to 45 and `spectacle` 23 at Lc 46 to 50. `on_accent` on `accent` in
dark, #0a0c10 on #5b8cff, 22 lines at Lc 45 to 60. One Declaration's
preview of the other theme adds 7 lines in that theme's entries, and
Light Lab's white text on its gradients 7 more, which match light's
`on_accent`. The tour's test (`apps/tour/src/tests.zig`) expects exactly
these causes until they are fixed.

**Plan.** In three slices, D1 to D3 of the plan in
`docs/plans/default-ui-designs/README.md`, whose `exports/` hold the
approved design:

1. `zui_design.default` and the vocabulary it needs: 12 new roles
   (`surface_overlay`, `on_surface_accent`, a container and its text for
   each status, `selection` and `on_selection`, `shadow` and `rim`),
   `label_strong` and headings in the strong font, the four schemes'
   tones, and in `Tokens` control heights and icon sizes per
   `ControlSize`, the focus ring's offset and a `Lift` per `Elevation`.
2. `zui_widgets.DesignSkin(Ui)`, a skin over a `*const Tokens`: each
   `Part` declares its appearance from the plan's `components` entry for
   its widget, and `zuiStyle` answers from `tokens.look`. `DefaultSkin`
   is removed, and its callers move.
3. The tour and the showcase resolve tokens on a change of preferences,
   and the tour gains a screen of density, color vision, contrast and
   text scale for the user to choose. The tour's `Palette`
   (`apps/tour/src/shared.zig:218`) gives way to tokens, each entry by
   its use, as the owner chose (`roadmap/decisions.md`): `background`,
   `surface`, `raised` and `sunken` the surfaces; `hovered` is
   `secondary_container`; `border` is `outline_muted`, or `outline`
   where it shows a state; `overlay` is `scrim`; `text` is `on_surface`;
   `muted` and `faint` are `on_surface_muted`; `accent` is the `accent`
   fill, or `on_surface_accent` as text; `on_accent` is `on_accent`;
   `good`, `warn` and `bad` are `success`, `warning` and `danger` as
   fills, and their containers' text as text; `focus` is `focus`; and
   `spectacle` is dropped, the Spectacle lane taking the accent. Its
   secondary actions, such as the header's, take the `secondary` button
   variant. The showcase's palette moves the same way.

**Done when.** `test-all`, `check-all`; every widget meets SPEC.md §18.4
in every theme, contrast and density, by `11-polish:20-appearance-audit`
when it lands and by `zui_design`'s pair checks until then; the tour's
every screen audits clean for text contrast in light and dark, and its
test expects no text contrast finding; the raylib tour's cycle prints
`diagnostics ok: true`; the terminal tour's `--dump --every-screen`
passes.

**Waits for** `11-polish:14-zui-design`, `11-polish:15-type-scale`,
`11-polish:16-corner-shapes`.

**Spec.** §16.7, §18, §19.2.

**Status.** Done, in three slices. Slice 1 is done: `zui_design.default`
resolves at comptime in every scheme with nothing repaired, and so does
each of its eight accent presets at run time. Every role in every state
of every scheme matches the approved colors in
`exports/zui-default-design.json` to the byte
(`core/zui_design/default_tests.zig`), but where the showcase that made
them drew one the resolver rightly does not: the hovered, focused and
pressed layers of `surface_sunken` in light and of every surface but
`surface` in light high contrast, where the showcase's port did not
check `on_surface` and its full layers would take it below its target;
`outline_muted` disabled, which the port left unfaded; and `danger`,
darkened by the owner's choice (`roadmap/decisions.md`). The text styles
match at text scale 1 and 1.5.

Slice 2 is done: `zui_widgets.DesignSkin(Ui)`, and
`DesignSkinWith(Ui, ExtraRoles)`, style every part from the tokens they
point at, through one component whose `zuiAppearance` declares each
part's roles, tiers and shapes from the plan's `components`; sizes come
from the tokens' control heights, and the spec's literals (a 2-unit
caret, a 4-unit track, a 20-unit thumb, a checkbox of 16, 18 and 20 by
density) are constants of the skin. A button takes the spec's five
variants, each a `Part` of its own. `Style` gains the corner's shape and
a popup's shadow, which the dropdown's list draws at the `floating`
elevation. Every widget passes the audit, text and focus ring contrast,
target floors and overlap, in all four schemes and all three densities
(`core/zui_widgets/tests.zig`). `DefaultSkin` is gone: the tour resolves
its widgets' tokens when the environment's preferences change, and One
Declaration one set per view; the showcase and the native host's
examples resolve the default design in dark, as their palettes are.
Where the spec could not be kept: the slider's thumb is ringed in
`outline`, not `accent`, since light high contrast draws `accent` and
`focus` alike, so a focused thumb would look idle; the focus ring is not
yet offset from the part (`11-polish:25-focus-ring-on-fills`; offset
since that item); button sizes, and the toggle, the text area, the
progress bar and the image, which `zui_widgets` does not have yet, wait
for their items. The tour's test now also audits focus rings in the
tokens' color, and no longer finds dark's `on_accent` in light, which
One Declaration's dark button drew. `hosts/web`'s `test-draw` fails on
one frame (`10-reach:08-ring-edges-agree`); every other check listed for
the packages it touches passes.

Slice 3 is done: the tour and the showcase draw every color from the
tokens they resolve, and neither has a palette. The tour's `Palette`
gave way to `Colors`, each role's color at rest, which the `Shell` holds
beside the tokens, each entry by its use as the owner chose; an
`Emphasis` (neutral, accent, success, warning, danger) gives a status
its fill, its container, the text on the container and its text on a
surface, so a chip, a pill or a legend takes the container and its text
rather than a mix of the fill. The Spectacle lane takes the accent, and
where four categories had taken the spectacles' violet (Gesture Arena's
lasso, the frame reasons, Time Machine's balls) they take danger or
warning. A selected row is drawn in `selection`, its quiet columns in
`on_selection`; tooltips in `surface_inverse`; Harbor's own primary
button takes the tokens' hovered and pressed layers of `accent`; Light
Lab's gradient holds each end no lighter than `accent`, so `on_accent`
reads on it, and its frosted panes name themselves on a tag in
`surface_inverse`. The header's buttons, Gesture Arena's zoom, One
Declaration's environment bar and Log Tail's Pause and Clear take the
`secondary` variant. One Declaration's views resolve their own tokens
and draw from them. A preferences screen,
`apps/tour/src/screens/preferences.zig`, chooses density, color vision,
contrast and text size over what the environment reports, held in the
tour as `PreferenceChoices`; `Appearance.follow` resolves again only
when the combined preferences change, and the screen shows the
preferences, control heights, status colors and widgets they give. The
showcase resolves the default design in dark, compact in cells, and
draws from it, with an audit of its text in its test.

The tour's test expects no text contrast finding in light or dark: from
2,350 to none. What it still finds, in each theme: the focus ring on the
checked `1 Hz` box (`11-polish:25-focus-ring-on-fills`, gone since that
item) and 32 targets below 24 units on Harbor X-ray (14), One
Declaration (10), Log Tail (4), Settings Form (3) and Photo Culling (1)
(`11-polish:26-small-targets`); 33 before, the same screens. A new test
resolves the preferences screen's choices, compact, protan, high
contrast and 150% text, over a normal environment, and audits it clean;
the showcase's text audits clean with and without its dialog. Passing:
`apps/tour` and `apps/showcase` `test` in all three modes, `check` and
`check -Dtarget=x86_64-windows`; the terminal renderer's `test`, `check`
for Linux, Windows and macOS, `showcase -- --dump` and
`tour -- --dump --every-screen`; the raylib renderer's `test`, `check`,
`conformance`, the tour's cycle (600 frames, `diagnostics ok: true`),
the showcase (60 frames, `diagnostics ok: true`) and
`tour -- --measure-idle` (7.6 ms of CPU over 10 s, one frame); and
`hosts/web`'s `test-demo` in Debug and ReleaseSafe. `test-draw` now
compares a frame of all fifteen screens, not the first thirteen. It
failed on Harbor X-ray's ring edges before
(`10-reach:08-ring-edges-agree`); that frame matched in this run, on the
NVIDIA GPU. It fails on Clickable Chaos, which it did not compare
before: 758 pixels at one sample per pixel, by at most 137, and 481 at
four without text, at the edges of the turned cards. The preferences
screen matches.
