## 11-polish:38-test-card — The test card

T1 of `docs/plans/test-card.md`: a small, fixed application every
backend draws, built for the checks that run it, in place of the
showcase removed in `069ab16`.

**Grounding** (at `cddd4a1`). The showcase's targets proved only that 60
frames drew with clean diagnostics, and its terminal dump that its title
printed; nothing compared its frames. The tour (`apps/tour/`) is large
and is redesigned (`11-polish:24-the-tour`), so it cannot be a
reference. A target is `examples/<app>.zig` in `renderers/raylib/`,
`renderers/terminal/` and `hosts/native/`, built in each package's
`build.zig` beside `tour`. The terminal's dump is
`renderers/terminal/examples/dump.zig`.

**Plan.** `apps/test_card/`, the package and module `zui_test_card`,
which the root re-exports: the card of the plan's *The card*, its seven
regions each with an id, at 640×384 units, which is 80×24 cells of 8×16,
in six scenes, each a pure function of its state, with no clock.
`App(.{ .Host, .Renderer, .Text, .renderer_name })` for `zui_app`, in
`zui_fonts`' typefaces; `--scene <name>`, `--frames <count>` and
`--hidden`. A `test-card` target in each of the three packages, where
the showcase's were, with its CI steps; its headless test declares every
scene on renderers that draw every optional command and none, in pixels
and in cells, with clean diagnostics and the contrast audit clean. The
package's rows in CLAUDE.md, ARCHITECTURE.md, SPEC.md §3, README.md and
`docs/development.md`, as the showcase's were.

**Done when.** The headless test passes in all three optimize modes and
compiles for `wasm32-freestanding`; each backend's
`test-card -- --frames 6` draws every scene once and prints
`diagnostics ok: true`, raylib and the native host under CI's display,
the terminal with `--dump`.

**Spec.** §3, §20.1.

**Status.** Done, in one commit. `apps/test_card/` is the package and
module `zui_test_card`, which the root re-exports: `Card(Ui)` declares
the seven regions at their fixed rectangles in 640×384 units, each with
an id (`Region.id`), in the six scenes of `Scene`, in `zui_fonts`'
typefaces, `zui_widgets` and zui's default design, light and compact.
The card makes each scene's input itself in `prepareRecord`, which
replaces the host's measurements and input with its size, a clock of 60
frames a second, an environment with reduced motion, and the pointer,
press and Tab its scene is in, and clears the focus as a scene ends, so
a scene drawn after any other is the scene held. The tooltip opens above
its anchor, the side with more room, so its first frame is placed as
every later one; the dialog is not dismissible and focuses nothing, so
it too is whole in its first frame.
`App(.{ .Host, .Renderer, .Text, .renderer_name, .host_name })` runs it
through `zui_app` with `--scene`, `--frames`, `--hidden` and
`--screenshot`, printing the tour's line. The `test-card` targets are in
`renderers/raylib/` (with screenshots), `renderers/terminal/` (with
`--dump`) and `hosts/native/`, with their CI steps; the package's own CI
legs are the pure packages'. Measured here: the headless test passes in
Debug, ReleaseSafe and ReleaseFast, and `check` compiles it for
`wasm32-freestanding`, x86-64 Windows and ARM64 macOS; it finds every
region where it belongs with its content inside it, each scene's state,
every scene drawn in turn equal command by command to the scene held,
clean diagnostics and no contrast finding, on all four fake renderers.
`test-card -- --frames 6` prints `diagnostics ok: true` on raylib
(hidden, with 0 layer and 0 glyph atlas overflows), on the native host
under Hyprland (0 and 0), and in the terminal's `--dump`. The `pressed`
scene shows the button's focus ring today, which
`11-polish:45-focus-ring-done-right` removes; T2's snapshots are taken
after it.
