## 11-polish:01-zui-motion — `zui_motion`

Tweens over `state(id, T)` and `dt()`, requesting frames by instant and
finishing at once under `reduced_motion`.

**Grounding.** Everything a tween needs is public on a context:
`ui.state(id, T)` (`core/src/context.zig:2691`) gives per-element state,
created zeroed and kept while the id keeps being used, and returns
zeroed scratch while reporting `.state_slots` when the table is full
(`:2694`), so a tween's state must mean "at rest" when zero; a state
type is at most 64 bytes (`core/src/state.zig:4`, `:13`). `ui.now()` and
`ui.dt()` (`core/src/context.zig:1272`, `:1278`) read the record's
clock, 0 for `dt` on the first frame. `ui.requestFrame()` and
`ui.requestFrameAt(instant)` (`:1180`, `:1185`, keeping the earliest)
feed `nextFrame` (`:1173`), and both are cleared at each `beginFrame`
(`:981`). `zui.Instant` (`core/src/record.zig:7-38`) has `addSeconds`,
`secondsSince` and `isBefore`. `ui.environment().reduced_motion`
(`core/src/input.zig:314`) arrives as an `.environment` event.
`Color.mix` (`core/src/style.zig:51`) interpolates sRGB channels. The
modules are registered at `core/build.zig:206-220` (`b.addModule`),
`:227` (`tested_modules`), `:232` (driven tests), the compile-error and
`check` imports, and `formatted_paths`; `.paths` in
`core/build.zig.zon`, and `core_modules` in the root `build.zig:35`.
`zui_testing.Driver` (`core/zui_testing/zui_testing.zig:71`) advances
`now` by `frame_interval_ns` per frame.

**Plan.** One slice, a module `zui_motion` built only on the public API,
adding nothing to the core:

- `Easing`: `linear` and cubic `ease_in`, `ease_out` and `ease_in_out`,
  each exact at 0 and 1.
- `tween(ui, id, T, target, options)`: the first target is where it
  starts; a new target starts a tween from the current value, so a
  retarget is continuous; it eases over `duration` from an instant held
  in its state, so it lands exactly at its duration, and it asks for the
  next frame while moving, for a frame at the instant a `delay` ends,
  and for none at rest.
- `spring(ui, id, T, target, options)`: a critically damped spring
  stepped exactly by `dt()`, keeping its velocity across retargets,
  landing within `rest_distance`; the frame it leaves rest it does not
  advance, since the time since the previous frame was spent at rest.
- Under `reduced_motion` both land on the target in the frame it
  changes.
- A value is `f32`, `[N]f32`, `zui.Color` (per sRGB channel, as
  `Color.mix`; `11-polish:03-zui-color` may refine it),
  `zui.ExtendedColor` (per linear channel), or a struct of them; any
  other type is a compile error, pinned by
  `core/tests/compile_errors/motion_value_not_animatable.zig`.
- Registered at every point a module is, exercised in
  `core/tests/instantiate.zig`, and documented in the README, the
  feature tour and ARCHITECTURE.md. SPEC.md §19.9 says how frames are
  asked for.

**Done when.** Core's tests in Debug, ReleaseFast, ReleaseSafe and on
`x86-linux` pass, with `zui_motion`'s own: a tween reaches its target at
its duration, asking for every frame until then and none after; the
easings' endpoints are exact; under `reduced_motion` a tween and a
spring land in one frame without asking for another, and a moving tween
lands when it turns on; a retarget starts from the value the old tween
had reached; a delayed tween asks for the instant it starts; a full
state table reports `.state_slots` and the tween returns its target;
colors and structs are tweened per channel and field; a spring never
overshoots and stops asking at rest. `check` passes natively, for
`wasm32-freestanding` and `powerpc-linux`, and `check-all` passes, so
the root re-exports `zui_motion`. No allocation and no change under
`core/src/`.

**Spec.** §19.9.

**Status.** Done: `core/zui_motion/` with `Easing`, `tween` and
`spring`, 12 tests and one compile-error case, in Debug, ReleaseFast,
ReleaseSafe and `x86-linux`; `check` natively, for `wasm32-freestanding`
and `powerpc-linux`, and `check-all`, pass. Nothing under `core/src/`
changed, so no hot path moved and instruction counts were not taken.
SPEC.md §19.9 now says a tween asks for the next frame while it moves
and for an instant only when delayed: frames during motion come at the
display's rate, which only the host knows. Exit animations are
`11-polish:02-exit-animations`.
