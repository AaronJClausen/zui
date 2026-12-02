## 11-polish:14-zui-design — `zui_design`: tokens from seeds and preferences

The default maker of `Tokens`: palettes from a few seeds, solved for
contrast and color vision, spaced by the user's density.

**Grounding** (at `3f4ff58`). `zui_color`
(`core/zui_color/zui_color.zig`) has OKLab and OKLCH (`:23`, `:99`),
`withLightness` (`:253`) and `lightnessScale` (`:277`), all usable at
comptime: what solving a lightness needs. It cannot be imported by
another module, so `zui_design` carries the conversions it needs or is
given them; which, the item's first slice decides by measuring the
comptime cost. The environment (`core/src/input.zig:311`) reports theme,
contrast, `text_scale` and reduced transparency, but no density or color
vision, which are the user's choices in the application, not the OS's.

**Plan.** In slices, each a commit.

1. `core/zui_design/`, the module, wired as CLAUDE.md lists:
   `Preferences.from(environment, choices)` and
   `design.resolve(preferences, *Tokens)`, with no allocation.
2. Color: tonal ramps from `Design.seeds` in OKLCH; every role in light,
   dark and high contrast; state layers for hover, press and disabled.
3. Contrast: APCA and WCAG 2 for each declared pair, at the targets of
   SPEC.md §18.4. The resolver moves a foreground's lightness, keeping
   its hue and chroma. A design resolved at comptime that cannot meet a
   target is a compile error naming the pair and the lightness that
   passes. One resolved at run time is repaired, and `resolve` returns
   what it repaired.
4. Color vision: simulated protanopia, deuteranopia, tritanopia and
   achromatopsia (Machado et al., 2009, at full severity) for every
   `zuiDistinguish` pair and every status role. A pair that collapses is
   moved apart in lightness, or, if it cannot be, reported as needing a
   cue that is not color.
5. Density: the tier table of SPEC.md §18.5, with the target floors and
   `text_scale` coupling.

**Done when.** `zui_design`'s tests in all three modes and its `check`
for `wasm32-freestanding`: a seed of every hue resolves to tokens that
meet every target in every theme and contrast; a static design that
cannot is a compile error with its message; a run-time accent of pure
yellow on white is repaired and reported; every status role pair stays
apart under every simulation; a resolve allocates nothing, and changing
one preference resolves in under 50 µs in ReleaseFast.

**Spec.** §18.3, §18.4, §18.5, §19.11.

**Decided here.** `zui_design` carries the OKLab conversions it needs
(`core/zui_design/oklab.zig`: to and from linear sRGB, gamut mapping by
chroma, and the sRGB transfer as two 256-entry tables, as `zui_color`
builds them) over `zui.design.Oklch`, rather than being handed them by
the application, which would put a color module in every resolve's
signature. Measured with a fresh cache, type-checking the module's
instantiation (now in `core/tests/instantiate.zig`) took 0.37 s with a
design resolved at comptime in dark high contrast with three extra
roles, colors and all, and 0.32 s without it (0.20 s and 0.19 s before
slice 2's colors), so a comptime resolve costs about 0.05 s of the
build. `resolve` is a free function,
`zui_design.resolve(design, preferences, &tokens)`, since `Design` is
the core's and a module cannot give it methods; SPEC.md §18.3 and §19.11
say so.

Slice 3 decided four things. First, slice 2's tone tables missed §18.4's
APCA targets at every accent hue: dark text on the dark themes' fills (L
0.70 to 0.82) reached only Lc 47 to 78, light's amber `warning` Lc 61,
and dark's `on_surface_muted` and `outline` Lc 55 and 36. The owner
chose light text on darker fills in the dark themes, and these
lightnesses changed, chroma share in brackets where it changed:

| Scheme | Role | Before | After |
|---|---|---|---|
| light | `warning`, `on_warning` | 0.78, 0.25 | 0.86, 0.18 |
| dark | `accent`, `danger`, `warning`, `success` | 0.74, 0.70, 0.82, 0.74 | 0.45 each |
| dark | `on_accent`, `on_danger`, `on_warning`, `on_success` | 0.22 to 0.24 (0.5) | 0.99 (0.05) |
| dark | `on_surface_muted`, `outline` | 0.74, 0.62 | 0.88, 0.72 |
| light high contrast | `warning`, `on_warning` | 0.80, 0.15 | 0.93, 0.10 |
| light high contrast | `on_accent_container` | 0.20 | 0.16 |
| dark high contrast | `accent`, `danger`, `warning`, `success` | 0.82, 0.78, 0.86, 0.80 | 0.30 each |
| dark high contrast | `on_accent`, `on_danger`, `on_warning`, `on_success` | 0.12 to 0.14 (0.5) | 1, neutral |
| dark high contrast | `on_surface_muted` | 0.86 | 0.94 |

Second, the state layers cannot all keep a pair passing at 16% toward
its text, whatever the tables: light high contrast's `on_surface` on
`surface` falls to Lc 79 pressed, and a dark-text fill such as light's
`warning` would need an idle lightness above 0.97. So `layerShares`
solves each surface and fill's share of the layers, the largest that
keeps every pair on it passing when pressed, searched to 1/256; a share
under 0.25, which would hardly show, becomes a move as far toward white
or black, away from the text. Light's `warning` and light high
contrast's status fills and containers move that way; light's `surface`
keeps about 0.35 of the layers. Third, a chosen accent keeps its own
lightness, the owner's call, so a run-time color that fails is a real
repair. Fourth, `zui.design.Design.name` names a design in the compile
error, "the design" by default, rather than a separate comptime entry
point.

Slice 4 decided five things. First, the owner's rule for the dark themes
(light text on darker fills) leaves the three status fills no room to
differ in lightness: white text caps a fill at about L 0.54 (Lc 75) and
0.44 (Lc 90), and three fills 0.15 apart below that put `danger` at the
surface's own lightness, 0.20 on 0.21 in dark and 0.10 on 0.10 in dark
high contrast. Simulation moves a fill's lightness little: protanopia
darkens red by about 0.08 at L 0.5 and amber by 0.035, and lightens
green by 0.025; the others move a fill by 0.03 or less. So the owner
made one exception: `warning` alone takes dark text on a light amber
fill in the dark themes, as light already does. `danger` is the darker
of the two white-text fills in every scheme, since protanopia darkens
red further. The tables changed, chroma share in brackets where it
changed:

| Scheme | Role | Before | After |
|---|---|---|---|
| light | `danger`, `success` | 0.55, 0.52 | 0.34, 0.53 |
| dark | `danger`, `success` | 0.45, 0.45 | 0.32, 0.52 |
| dark | `warning`, `on_warning` | 0.45, 0.99 (0.05) | 0.87, 0.18 (0.5) |
| light high contrast | `danger`, `success` | 0.45, 0.42 | 0.23, 0.41 |
| dark high contrast | `danger`, `success` | 0.30, 0.30 | 0.23, 0.41 |
| dark high contrast | `warning`, `on_warning` | 0.30, 1 (neutral) | 0.93, 0.10 (0.4) |

With them no seed reaches a contrast failure any more: a scan of every
status hue in 10° steps and every neutral hue in 30° steps at chroma up
to 0.3 repairs no contrast pair. So `design_pair_below_target`, whose
green `danger` passed after the retune, became
`design_status_roles_collapse`, a design whose `success_hue` is red
(20°), the one kind of fatal repair a design's own hues still reach, and
SPEC.md §18.4 describes the contrast message's form instead of quoting
it. Second, `zuiDistinguish` pairs are checked, not moved, by
`zui_design.checkDistinguished(design, components)` at comptime, since
their roles are shared by every component, and a part declares a cue
that is not color as `PartAppearance.cue`, a string naming it. Two parts
are compared idle only: compared in every layer, a `danger` part and a
`success` part fail when hovered, 0.08 apart under deuteranopia in
light, because `danger` takes its layers toward its white text and
`success`, too near its text's limit for that, takes them toward black.
A state's layer is feedback on one part, which an entry of a part in two
states checks. Third, separation is measured on the colors as encoded in
sRGB, as contrast is; measured before encoding, achromatopsia's 0.20
came out at 0.199 after rounding. Fourth, `Preferences.color_vision`:
`protan` and `deutan` move `danger` to 40° and `success` to 230°, with
`warning` at 85°, which in a test widens their simulated chromatic
distance under protanopia and deuteranopia in every scheme. A move of
`warning`'s hue for `tritan` did nothing: a scan of its hue from 20° to
110° moved its tritanopia distance from `success` by at most 0.01, since
a light fill has little chroma to show. So `tritan` and `achromat` keep
the hues and hold the fills 0.20 apart instead. Fifth, a repair a chosen
color vision needs is never fatal at comptime, as a chosen accent's is
not.

**Status.** Done, in five slices. Slice 1 done: `core/zui_design/`,
wired as a module and re-exported by the root, with `Preferences`,
`Preferences.from` (the accent from `Choices` alone until
`11-polish:18-system-accent`), `Repairs` (empty until slice 3) and
`resolve`, which writes spacing from the density table, each shape
role's radius one `CornerSize` step from its design's by
`Preferences.corners` (`bubble` is 65,536 units, which emission's clamp
makes a pill), the design's corner shape, target floors of 24 and 44 (44
for both under `pointer = .touch`), an outline of 1 and a focus ring of
2, `text_padding_scale` as half of `text_scale` past 1 added to 1, text
styles at the modular scale's sizes in the design's fonts with
`text_scale` to a power from 1 at `caption` to 0.5 at `display`, and a
measure of 66 characters of half the body size. `zig build check`
type-checks `zuiCheckDesignResolve` in `core/tests/instantiate.zig`,
which resolves at run time and at comptime, in `zui.Color` and
`zui.ExtendedColor`, with extra roles.

Slice 2 done: color (`core/zui_design/palette.zig`). Each seed is a
tonal ramp of its hue and chroma: the neutral, the accent (its hue and
chroma replaced by `Preferences.accent`), and danger, warning and
success at the design's hues or 27°, 75° and 150°, at chroma 0.16. Each
role is a lightness on a ramp, with a share of its chroma, in a table
for each of light, dark, light high contrast and dark high contrast;
dark's raised surfaces are lighter than its page; the seed's own
lightness is not read. Every color is brought into sRGB by reducing its
chroma, and encoded in `Ui.Color`, linear for `zui.ExtendedColor`. The
state layers move each fill 8%, 10% and 16% of the way to its `on_*`
role in OKLab when hovered, focused and pressed; text, icons and
outlines keep their idle color, and disabled, every role but the page's
surfaces and the scrim loses its chroma and keeps 38% of its alpha.
Reduced transparency raises the scrim to 85% opacity. An extra role is
colored as `builtInRoleOf` says: the partner of the built-in role its
pair names, in turn along a chain of extra roles, and `accent` and
`on_accent` alternating from the first declared around a cycle. Palettes
stay in OKLCH (`palettesFor`, `Shade`) until they are encoded, so slice
3 can move a foreground's lightness alone. Measured: in ReleaseFast a
resolve of every token with six extra roles, alternating theme and
accent, takes a median of 8.7 µs (47.6 µs in Debug), under the 50 µs of
the Done when. Before contrast is solved, `on_surface` on `surface` is
16.6:1 in light, 14.9:1 in dark, 20.1:1 in light high contrast and
20.4:1 in dark high contrast in WCAG 2, which a test holds at 4.5:1;
APCA is not measured yet. 17 tests in `core/zui_design/tests.zig`.

Slice 3 done: contrast (`core/zui_design/contrast.zig`,
`core/zui_design/repairs.zig`). APCA-W3 0.0.98G-4g's Lc and WCAG 2's
ratio, on each color as encoded in sRGB, alpha ignored (only the scrim
is translucent, and it has no target); tests pin black on white at Lc
106.04, white on black at −107.88, #888 on white at 63.06, 21:1 and #777
on white at 4.48:1. `tierOf` gives every `on_*` role the text tier (Lc
75 and 4.5:1, Lc 90 and 7:1 under high contrast) and `outline` and
`focus` the non-text tier (Lc 45 and 3:1, Lc 60 and 4.5:1); the
surfaces, fills, `outline_muted` and `scrim` have none. `checked_pairs`
is each role and its partner once, 14 pairs, `on_surface` on all four
surfaces; an extra role is colored as a built-in role, so its pair is
one of them. `solve` moves a failing foreground's lightness away from
its background by `passingLightness`, a 14-step bisection that keeps hue
and chroma, and when no lightness passes takes it to white or black and
moves the background; it runs on the idle palette before the state
layers, which take the shares above. `resolve` returns `Repairs`, the
first 32 `Repair`s (the pair, the scheme, the target, the contrast
before, each side's lightness from and to) and a count of the dropped.
At comptime a repair that does not involve a chosen accent is a compile
error, pinned by `design_pair_below_target`:
`zui_design: demo.design's on_danger on danger is Lc 73 in light, needs 75; on_danger at L 1.00 passes`.
Measured: an accent of every hue from 0° to 330° in 30° steps, at chroma
0.05, 0.25 and 0.37, resolves with no repair in all four schemes, every
pair passing idle, hovered, focused and pressed; the tightest idle pairs
are light's status fills at Lc 77.9 to 78.4 and light high contrast's at
Lc 90.4 to 91.9. A chosen pure yellow (`0xffff00`, L 0.97) under
near-white `on_accent` in light is one repair: `on_accent` goes to white
and `accent` darkens until both pass. In ReleaseFast a resolve of every
token with six extra roles, alternating theme and accent, takes a median
of 30.7 µs (135 µs in Debug), measured while other builds shared the
machine; the layer shares cost about 14 µs of it, and APCA's powers are
`@exp(@log(x) · e)`. 25 tests in `core/zui_design/tests.zig`. Slice 4,
color vision, is next.

Slice 4 done: color vision (`core/zui_design/color_vision.zig`,
`core/zui_design/distinguish.zig`). `simulatedLinear` applies Machado,
Oliveira and Fernandes's severity-1 matrices for protanopia,
deuteranopia and tritanopia on linear sRGB, clamped into the gamut, and
achromatopsia's luminance alone; a test pins each matrix's columns,
white and black under each, and red's lightness without color at
∛0.2126. `separateStatusRoles` runs after contrast is solved: a pair of
status fills nearer than 0.15 in lightness under any simulation is
parted by moving the fill with the shorter move away from the other, as
far as its `on_*` text still passes, a 9-step bisection; a pair no move
parts is recorded as needing a cue that is not color. `Repair` gained a
`kind` (`contrast`, `color_vision`, `needs_non_color_cue`) and
`nearest`, the simulation and difference before. At comptime a
color-vision repair is a compile error unless the user chose the color
vision, pinned by `design_status_roles_collapse`:
`zui_design: demo.design's danger and success are 0.14 apart in lightness under protanopia in light high contrast, need 0.15; success at L 0.42 passes`.
`zui_design.checkDistinguished` is pinned by `distinguish_without_cue`
and `distinguish_states_without_cue`, and `core/tests/instantiate.zig`
checks a component of extra roles with it. No component in
`zui_widgets`, `themes/` or `apps/` declares `zuiDistinguish` yet.
Measured on the default tables: an accent of every hue from 0° to 330°
in 30° steps, at chroma 0.05, 0.25 and 0.37, resolves with no repair in
all four schemes, every contrast target met idle, hovered, focused and
pressed, and every status pair at least 0.15 apart. The tightest are
`danger` and `success` under tritanopia, 0.170 in light, 0.182 in dark,
and 0.167 in both high-contrast schemes; the tightest status contrast is
`on_success` on `success`, Lc 76.7 in light, 77.9 in dark and 93.1 in
high contrast. In ReleaseFast a resolve of every token with six extra
roles, alternating theme and accent, takes a median of 30.7 to 31.6 µs
in two runs with typical color vision (slice 3: 30.7 µs), 31.0 to 31.2
µs for `deutan`, and 37.7 to 38.3 µs for `achromat`, which moves fills
on every resolve (141 µs in Debug with typical color vision), under the
50 µs budget, measured while other builds shared the machine. Holding
the other fills' simulated lightness fixed for the search, and searching
to 1/512 rather than 1/4096, brought a mix of half typical and half
`achromat` resolves down from a median of 53 to 57 µs (90th percentile
75 µs) to 36 µs. 32 tests in `core/zui_design/tests.zig`. Slice 5,
density, is next.

Slice 5 done: density, and with it the item. Slice 1's resolve already
met SPEC.md §18.5, so no code changed; four tests in
`core/zui_design/tests.zig` now hold it, through `Tokens.look` on a
component of a button (`target = .pointer`), a label that draws text, a
close icon (`target = .touch`) and a panel. `Design.default_density` is
the spec's table, every tier at every density, written out cell by cell
in the test, and resolves as it is; a `Design`'s own table is still used
when given. Density is not one factor: from `compact` to `roomy`, `xs`
and `s` grow 3 and 2.5 times and `xl` and `xxl` 2 times, and to
`compact` from `comfortable` the first two halve while the last two keep
2/3 and 3/4. In every theme and contrast, at every density, at
`text_scale` 1, 1.5 and 2, in every state, the button is 24 units on
each side (44 under `Preferences.pointer = .touch`), the close icon 44
and the panel unfloored, and the focused button and icon ring in `focus`
2 units wide. The label pads by its tiers times 1, 1.25 and 1.5 at those
text scales; the button's padding and gap, the icon's and the panel's
are not scaled. Each criterion of the Done when is held by a test or a
measurement: every hue's seed meeting every target in every state of
every scheme, by "a seed of every hue meets every target"; the static
design that cannot, by the compile error `design_status_roles_collapse`;
the run-time pure yellow, by "a chosen pure yellow accent keeps its
lightness"; the status fills, by "the status fills stay apart in
lightness under every simulation"; a resolve allocating nothing, since
`resolve` takes no allocator and runs at comptime; and the time,
measured by a program outside the repository that resolves every token
with six extra roles 2,001 times, alternating theme and four accents: in
ReleaseFast, in three runs, a median of 30.3 to 31.2 µs with typical
color vision (90th percentile 31.6 to 32.0 µs), 30.6 to 30.9 µs for
`deutan` and 38.9 to 39.9 µs for `achromat` (90th percentile up to 41.5
µs), and the same within 1 µs when density and `text_scale` change on
every resolve too, under the 50 µs budget, measured while other builds
shared the machine. 36 tests in `core/zui_design/tests.zig`. The type
scale, `11-polish:15-type-scale`, reworks `writeTextStyles` and the
measure.
