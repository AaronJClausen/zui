## 11-polish:28-containers-and-navigation — Containers and navigation

What holds and moves between content: D5 of the default design's plan.

**Grounding** (at `68d1959`). `Tokens.elevations`
(`core/src/design.zig:545`) gives the `raised` level a card stands at,
its shadow, rim and surface role. Scrolling is the core's
(`Element.scroll`, `core/src/context.zig:218`; `scrollOffset` and
`setScrollOffset`, `:2771`, `:2777`). The specs are `card`, `divider`,
`scroll_area`, `group_box`, `tabs`, `navigation_list` and `breadcrumbs`
in `docs/plans/default-ui-designs/exports/zui-default-design.json`, with
the scrollbar's metrics in its `metrics.scrollbar`.

**Plan.** `card` (open and closed, at the `raised` elevation, optionally
interactive), `divider` (an axis, an inset, an optional label),
`scrollArea` with the design's scrollbar, thin at rest and wider while
hovered, fading when idle, `groupBox`, `tabs` over an enum (underline
and pill styles, arrow keys moving the selection), `navigationList`, the
sidebar's list, whose rows hover in `secondary_container`, and
`breadcrumbs`, which return the crumb chosen.

**Done when.** The components' common Done when (*The design system*).

**Waits for** `11-polish:19-default-design`.

**Spec.** §18, §19.2.

**Status.** Done. `Widgets(Ui, Skin)` in
`core/zui_widgets/zui_widgets.zig` gains `card` (closed with
`ui.close()`, at the `raised` elevation; an interactive one is a
focusable button that lifts to the `floating` shadow while hovered and
scales to 0.985 through `Tokens.motion.press` while pressed, where the
context draws transforms), `cardTitle` and `cardBody`; `divider` (an
axis, an inset of the `l` tier at the leading edge or both, a centered
label); `scrollArea`, closed by `end` on the `ScrollArea` it returns,
which declares the scrollbars and the edge fades over the content;
`scrollbar`, the same bar for any scroll container whose content is one
child, for the table and tree of `11-polish:32-zui-widgets-data`;
`groupBox`, closed by `end` on its `GroupBox`, which declares the
description below the box; `tabs` over any enum (`.underline`, whose
line slides through `Tokens.motion.toggle`, or `.pill`, whose raised
thumb slides in a groove); `navigationList` over
`zui_widgets.NavigationItem`s (headings, counts, rows hovered in
`secondary_container` and selected in `accent_container`); and
`breadcrumbs`, which returns the crumb chosen and folds the middle ones
into a "…" crumb past four. 29 `Part` tags, each in `Designed`'s
appearance and `DesignSkin`; the scrollbar's metrics are the skin's
named constants (thickness `(control_height.medium − 4) / 4`, 6, 8 and
10, and 4 wider while the track is hovered; least length 32 or the
target floor; inset 2; the thumb `on_surface` at 28%, 44% and 56%; the
track at 6%; fade after 0.8 s; edges 16 deep). `Style` gains `scale` and
`motion` (`zui_widgets.Motion`: none, a tween or a spring), so a skin
sets how a part moves and reduced motion lands it at once. The thumb's
hit area is the track, as wide as the pointer's target floor, so the
content gains a gutter that wide while it overflows; a focused area
scrolls with the arrows, Page Up and Down, Home and End, and takes a Tab
stop only while it overflows. Tabs and the list keep only the selected
tab or row in the Tab order; the arrows move the selection and the focus
with it (tabs wrapping and mirrored right to left), Home and End too.
`zui_widgets.previews` holds each component's `zuiPreviews` and a
`declare` showing it through any `Widgets`. Tested in
`core/zui_widgets/containers_tests.zig` with `zui_testing.Driver`: every
state and key the specs list, the semantics and actions, the motion
under reduced motion, the fades in a context that draws gradients, and
every component's `glance` permutations and each preview in every scheme
and density audited clean; `tests.zig`'s every-part test covers the new
parts. `core/tests/instantiate.zig` exercises each API through three
skins. The tour gains a Field Guide screen
(`apps/tour/src/screens/field_guide.zig`): a sidebar list, breadcrumbs,
underline and pill tabs, interactive cards, group boxes and scroll
areas. Where the specs could not be met here, `ARCHITECTURE.md` §7 says
so: no tab or navigation semantic role (tabs report `radio`, the list
`list_box` and `option`); the separator is "›" in `on_surface_muted`,
since `outline` text falls short of the text contrast target, until
`11-polish:07-zui-icons` gives the chevron; the folded crumbs show
inline until `11-polish:29-overlays` gives a menu; no card media or tab
badges (`11-polish:30-feedback-and-media`). A horizontal scrollbar is
not mirrored for right to left, and a scroll area or tabs inside a
floating layer pass its z as `layer` (the scroll area) or draw their
indicator in layer 0. Verified: core `test` in three modes, `check` for
`wasm32-freestanding` and `powerpc-linux`; the tour's `test` in three
modes and `check`, also for `x86_64-windows`; raylib's tour cycle
(`diagnostics ok: true`) and screenshots of `overview`, `harbor`,
`x_ray`, `log_tail`, `light_lab` and `field_guide`; the terminal's
`tour -- --dump --every-screen`; the native host's tour cycle
(`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`);
`test-all`, `check-all` and the web host's `test-demo`. The showcase was
skipped: it is being removed from `main`. `counts` is +0.00% on every
scenario against the parent, none of which uses these widgets.

Followed up after the owner's review. GitHub's `hosts/web: test-host`
failed with "the worker took 8 turns in 2 s on Clickable Chaos": the
click on the rail did land there (an idle screen takes at most 3 turns
in 2 s), but the runner's software rendering drew the wall 4 times a
second where the check asked for 4.5; pinned to one core here it drew 2.
`hosts/web/web/check_host.mjs` now proves the wall moves at any rate
(more turns in 4 s than the heartbeat's 5, and at least 5% of the canvas
changed; with reduced motion, idle and under 2% changed in a second),
and reaches screens by shortcut rather than rail positions, each chord
waiting until another screen shows, since a chord taken in the same
record as another changes the screen once; `check_site.mjs` finds a rail
row by walking down its column and shows Log Tail with Ctrl+5;
`hosts/web/tools/replay_input.zig` takes Harbor's row from `Kit.rail`,
and `hosts/native/examples/remote.zig` asks the tour which screen each
digit reaches (it expected Ctrl+9 to reach Time Machine). The tour's
rail is now `navigationList` in a `scrollArea`, a section for each lane
(Preferences shows under Start, after the Overview, while Ctrl+PgDn
keeps the screens' order), each row showing its shortcut.
`NavigationItem` gains `shortcut`, drawn at the row's end after the
count, and `Part` gains `navigation_list`, whose `gap` stands the rows
apart: the `xs` tier in `DesignSkin`, 2, 4 and 6 at compact, comfortable
and roomy, tested at each density in the widgets and in the tour's rail,
whose rows are targets of at least 24 at each. The Field Guide's sidebar
became underline `tabs` of its six sections, each with its own guides (3
to 5 cards), example and update to follow; Overview, Examples and
Settings sit in a pill groove beside "N guides in Section", N the cards
the section declares; the breadcrumbs follow both,
`Docs › Field guide › Section › View`. The separator stays "›": the tour
loads no icon font, and loading one would change every target and the
published page's licences.
