# 11-polish: Polish

Stage 11 of SPEC.md §21: `zui_motion` and exit ghosts; full text editing
with IME; `zui_color`, `zui_icons`, skins and theme packs; samples and
the template. Its items are numbered in the queue's dependency order,
and each is given its Grounding, Plan and Done when as it is taken.

**Done when (each):** `zui_testing` coverage; IME works on Windows.

**Spec.** §19.2, §19.8, §19.9.

## Items

| Item | Status |
|---|---|
| `11-polish:01-zui-motion` `zui_motion` | done |
| `11-polish:02-exit-animations` Exit animations | done |
| `11-polish:03-zui-color` `zui_color` | done |
| `11-polish:04-skin-contract` The skin contract | done |
| `11-polish:05-default-skin` The default skin | retired: merged into `11-polish:19-default-design` |
| `11-polish:06-text-editing` Text editing | not started; waits on `20-input:04-hosts-adopt` and `12-font-system:03-runs-and-atlas` |
| `11-polish:07-zui-icons` `zui_icons` | done |
| `11-polish:08-zui-themes` `zui_themes` | done |
| `11-polish:09-template-project` The template project | done |
| `11-polish:10-samples` Samples | not started; waits on `18-gpu:08-retire-sokol` |
| `11-polish:11-profiling-guide` A profiling guide | done |
| `11-polish:12-developer-experience-audit` A developer-experience audit | not started; waits on `18-gpu:08-retire-sokol` |
| `11-polish:13-design-vocabulary` The design vocabulary and the appearance contract | done |
| `11-polish:14-zui-design` `zui_design`: tokens from seeds and preferences | done |
| `11-polish:15-type-scale` The type scale | done |
| `11-polish:16-corner-shapes` Corner shapes | done |
| `11-polish:17-nested-corners` Nested corners | done |
| `11-polish:18-system-accent` The system's accent color | done |
| `11-polish:19-default-design` The default design | done |
| `11-polish:20-appearance-audit` The appearance audit | done |
| `11-polish:21-permutations` Every permutation of a component | done |
| `11-polish:22-appearance-review` The appearance review | done |
| `11-polish:23-design-workbench` The design workbench | done |
| `11-polish:24-the-tour` The tour, redone | done |
| `11-polish:25-focus-ring-on-fills` A focus ring that shows on a filled control | done |
| `11-polish:26-small-targets` Targets of at least 24 units in the tour | done |
| `11-polish:27-essential-inputs` Essential inputs | done |
| `11-polish:28-containers-and-navigation` Containers and navigation | done |
| `11-polish:29-overlays` Overlays | done |
| `11-polish:30-feedback-and-media` Feedback and media | done |
| `11-polish:31-rich-text-and-reordering` Rich text and the reorderable list | not started; waits on `12-font-system:03-runs-and-atlas` and `11-polish:06-text-editing` |
| `11-polish:32-zui-widgets-data` `zui_widgets_data` | done |
| `11-polish:33-pickers` Pickers | done |
| `11-polish:34-zui-widgets-views` `zui_widgets_views` | done |
| `11-polish:35-italics` Italics | done |
| `11-polish:36-motion-in-core` Motion in the core | done |
| `11-polish:37-tour-preferences-menu` The tour's preferences in a menu on the top bar | done |
| `11-polish:38-test-card` The test card | done |
| `11-polish:39-frame-snapshots` Frame snapshots | done |
| `11-polish:40-terminal-snapshots` Terminal snapshots | done |
| `11-polish:41-pixel-hashes` The test card's pixels against the reference | not started; waits for `17-draw:05-renderers-on-zui-draw` |
| `11-polish:42-scripted-input` Scripted input on the test card | done |
| `11-polish:43-test-card-review` The test card's review mode | not started; redone on `17-draw:03-cpu-reference` |
| `11-polish:44-test-card-on-the-web` The test card in the web checks | retired: folded into `18-gpu:05-webgl2` |
| `11-polish:45-focus-ring-done-right` A focus ring that sits evenly, above its neighbours, only for navigation without a pointer | done |
| `11-polish:46-dropdown-above-its-overlay` A dropdown's list above the overlay it opens in | done |
| `11-polish:47-design-switcher` The tour switches between designs | done: every screen in every design, audited in pixels and cells, and dumped in cells |
| `11-polish:48-designs-for-kinds-of-application` Six designs from tokens | done: six designs, each in the tour and clean in the review, with the Table, Link and NumberStepper fixed |
| `11-polish:49-more-designs-from-tokens` More designs from tokens | done: nine designs, none moved to `11-polish:50-decorated-designs` |
| `11-polish:50-decorated-designs` Designs that need more than tokens | not started |
| `11-polish:51-follow-the-system` Every preference can follow the system | done |
| `11-polish:52-port-model` The port the tour simulates | done |
| `11-polish:53-readouts` Readouts that keep their width, and the status bar | done |
| `11-polish:54-tour-shell` Berthline's shell and its settings | done |
| `11-polish:55-schedule-and-harbour` The schedule and the harbour map on the port | done |
| `11-polish:56-captain-portal` The captain portal | done |
| `11-polish:57-operations-pages` Dashboard, vessels, manifests, inspections and cargo flow | done |
| `11-polish:58-telemetry` Telemetry and the grid's balance | done |
| `11-polish:59-incidents-and-stress` Incidents, stress scenarios and the watch window | done |
| `11-polish:60-rules-that-spread` Port rules that spread, the handbook, About zui and the easter egg | done |
| `11-polish:61-tour-host-services` Copy, Export and Import through the host | done |
| `11-polish:62-port-model-gaps` Damage claims, reefer set points and the yard's flows in the port model | done |
| `11-polish:63-color-adjustments-and-high-contrast` Color adjustments and high contrast, named as choices | done |

### The design system

Items 13 to 23 build SPEC.md §18: a design system that makes an
accessible, coherent app the easy path. They replace the default skin
(`11-polish:05-default-skin`, retired into
`11-polish:19-default-design`) and turn `11-polish:08-zui-themes` into
seed sets, so they come ahead of the rest of stage 11. The owner's
decisions are under *Made* in `roadmap/decisions.md`.

How the pieces divide, given that modules cannot import one another
(SPEC.md §3.3):

- **The core** holds the vocabulary that every piece speaks: roles,
  tiers, the appearance contract and its check, `Design`, what an
  application or a theme pack declares, and `Tokens`, the resolved
  values. It also gains the corner shapes and nested corners, which
  emission and the renderers need.
- **`zui_design`** makes `Tokens`: palettes from seeds, contrast
  solving, color vision, density, the type scale. It also audits a frame
  and lists a component's permutations.
- **`zui_widgets`** styles its controls from `Tokens` through
  `DesignSkin`, without importing `zui_design`.
- **`apps/review/`** is the review tool, an app that can import them
  all.

**The default design's components.** Items 27 to 34 build the 57
components of the default design, steps D4 to D11 of
`docs/plans/default-ui-designs/README.md`. Each component's approved
spec is its entry in `components` of
`docs/plans/default-ui-designs/exports/zui-default-design.json`: its
`api` is the starting signature, its `parts` the appearance each part
declares in roles, tiers and shapes, and its `variants`, `states` and
`keyboard` the behavior. A value the spec names as a role, a tier, a
control height, an icon size, a shape role or an elevation is read from
`Tokens`; a literal is a named constant of the skin. Every item:

- adds its widgets to `Widgets(Ui, Skin)`, with `Part` tags and
  `DesignSkin`'s appearance for each, or to its module's equivalent,
  with semantics, keyboard operation and accessibility actions, as
  SPEC.md §19.2 requires of every control;
- declares a `zuiPreviews` for each component, so `Permutations` and the
  review app see it, and exercises each generic API in
  `core/tests/instantiate.zig`;
- puts a screen, or a section of one, in the tour where a user would
  meet it;
- adds its widgets to SPEC.md §19.2's table and an entry for each group
  to the feature tour, with an example in an app's own code.

Each is **done when** `zui_testing.Driver` tests cover every state and
key its specs list; the audit is clean for each component's `glance`
permutations in every scheme and density; nothing is allocated after
`init`; `counts` stays within 2% of the parent commit for the scenarios
that use none of its widgets; and `test-all` and `check-all` pass.
`zui_widgets_data` and `zui_widgets_views` are modules, so each also
follows CLAUDE.md's row for a module, and since modules cannot import
one another (SPEC.md §3.3), each takes a `Widgets` value as `anytype`
rather than importing `zui_widgets`. The two other personalities the
design sketched, in `docs/plans/default-ui-designs/personalities/`, are
reference for `11-polish:08-zui-themes` and `11-polish:10-samples`, not
items.

---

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

## 11-polish:02-exit-animations — Exit animations

`Element.exit` and the ghost buffer.

**Grounding.**

- SPEC.md declares the feature and the code has none of it: §5 lists
  `exit_ghost_commands: u32 = 0`, §10.1 `Element.exit_seconds: f32 = 0`,
  §19.9 says an element with `exit_seconds` "keeps emitting its last
  commands, taking no space and receiving no hits", and §17.2 names
  ghost commands among the limits.
  `grep -rn 'exit_ghost\|exit_seconds' core/src` is empty.
- `Limits` is `core/src/context.zig:90`, and `Limit` is
  `std.meta.FieldEnum(Limits)` (`:129`), so a new limit is a new
  `Diagnostics.needed` entry by itself. `Diagnostics` (`:131`) is held
  at 96 bytes: one byte more moved every array of `Frame` after it
  (`:137`, `:486`), and its fields already sum to 96, so a limit of 4
  bytes makes it 104.
- `Element` is `ElementWith` (`:186`); `chrome` (`:232`) is ignored
  without its feature so that a widget can declare it for every context.
  `ElementFlags` (`:253`) is a `packed struct(u16)` whose 16 bits are
  all taken, so an exiting element cannot be marked by a flag.
- `appendElement` is `inline` (`:1431`), so a field left at its default
  costs nothing; `chrome` and `semantics` are gathered there into lists
  beside the frame, in `FrameSlot` (`:771`), not in `Frame`, since a
  field added to `Frame` reorders its arrays. A scroll container without
  an id panics in safe builds and does not scroll (`:1665`), since its
  offset is stored by id.
- Emission (`core/src/emission.zig:52`) has one copy of its walk per
  frame kind (`:56-61`, `:63`), because any change to the walk moved
  `endFrame` by up to 5%. The walk visits each element in declaration
  order (`:94`), skips one that draws nothing (`:104`), opens a level
  for one that clips, has a border, floats, is a region or transforms
  (`enter`, `:279`), and pushes its border and `clip_end` on `leave`
  (`:539`), so before the layers are sorted (`:120`) an element's
  subtree is one contiguous run of commands. Hit regions and `rectOf`'s
  results are written only in `enter` (`:328`, `:331`).
  `reopenTransforms` (`:372`) begins the transforms around an element
  again on another layer.
- A text command's `content` points into its frame's `text_bytes`, which
  the next `beginFrame` on that slot overwrites; with
  `frames_in_flight = 1` that is the very next frame.
- `beginFrame` clears `frame_requested` and `requested_deadline`
  (`core/src/context.zig:981`), and `nextFrame` (`:1173`) reads them
  after `endFrame`, so `endFrame` can ask for the next frame itself.
  `Environment.reduced_motion` is `core/src/input.zig:314`.
- `zui_motion` (`core/zui_motion/zui_motion.zig`) animates an element
  only while it is declared; nothing keeps drawing one that is not.

**Plan.** One slice, in the core, all of it behind
`comptime limits.exit_ghost_commands != 0`:

- **The API** is `Element.exit: ?Exit`, in place of SPEC.md's
  `exit_seconds`, so that an element also chooses how its ghost leaves:
  `Exit = struct { seconds: f32, fade: ExitFade = .linear }`, and
  `ExitFade = enum { none, linear, ease_in, ease_out, ease_in_out }`,
  the eased ones cubic and exact at 0 and 1 as `zui_motion.Easing`'s
  are. `.none` holds the ghost unchanged for its seconds and then drops
  it. `exit` is ignored when `exit_ghost_commands` is 0, as `chrome` is
  without its feature, so a widget declares it for every context; no
  compile error. It needs an id, as a scroll container does: without one
  it panics in safe builds and is ignored in release, since an internal
  id changes when a sibling before it is added and the element would
  seem to exit. A `seconds` of 0, a negative or a NaN keeps no ghost.
- **What a ghost holds:** every command its element's subtree emitted in
  the last frame it was declared, in emission order (backgrounds,
  borders, dividers, text lines, images, customs, effects, its own clips
  and transforms), with each command's `z`. They are preceded by the
  transforms around it, begun again as `reopenTransforms` does, and by a
  `clip_begin` of the clip in effect around it, and followed by their
  ends, so the ghost is cut off and placed as it was. Text bytes are
  copied with it. An element inside another that exits in the same frame
  is drawn only as part of the outer ghost.
- **How it changes:** as its `fade` says. Over `seconds` from the `now`
  of the last frame its element was declared, a fading ghost multiplies
  the alpha of every color in its commands (fills, borders, text, tints,
  gradient stops, shadow colors, a material's fallback) by
  `1 - curve(t)`; customs, a material's handle, clips and transforms are
  unchanged. A `.none` ghost is copied into the frame as it is, with no
  alpha pass; a `.linear` one computes `1 - t` once per frame and runs
  no easing; an eased one evaluates its cubic once per frame. The fade
  is chosen by a switch per ghost per frame, not per command, so a
  context that never eases pays one branch per ghost and no comptime set
  of curves is declared. Overlapping commands of one ghost fade
  separately, so its text shows its background through it as both fade.
  SPEC.md §19.9 gains these sentences.
- **Knowing an element exited:** each candidate (an element declared
  with an `exit` of positive seconds and an id) is listed in `FrameSlot`
  as it is declared, in declaration order, beside its `Exit`, as chrome
  is. The walk compares each element's index with the next candidate's,
  as it does the next effect's (`emission.zig:98-102`), and a candidate
  opens a level, so its `leave` copies the run of commands its subtree
  emitted into the context's snapshot store. At the end of the next
  frame, each snapshot whose id that frame's `lookup` does not find
  becomes a ghost. Cost when on: one index comparison per element in the
  walk, a copy of each candidate's commands per frame, one `lookup` per
  snapshot and per ghost. Cost when off: none; the comparison, the level
  and the store are `comptime`-removed.
- **The stores:** two of `exit_ghost_commands` commands each, in
  `Memory`, alternating by frame: one is written with this frame's
  snapshots and then the live ghosts (carried and newly exited, oldest
  first), while the other holds the last frame's. Each keeps its text in
  `max_text_bytes` of its own. Nothing is allocated; with the limit at 0
  they are zero-sized.
- **Where ghosts are drawn:** after the walk and before the layers are
  sorted, each live ghost's commands are pushed into the frame at their
  own `z`, through `switchLayer`, so each lands in its last layer, over
  everything declared in that layer this frame, a newer ghost over an
  older one. They take no space, since layout never sees them, and no
  hits, since no region or result is written for them: `rectOf` of their
  id is null. They count against `max_render_commands`, and their text
  is copied into the frame's `text_bytes` and counts against
  `max_text_bytes`, so a frame a renderer holds never points into a
  store that is rewritten. A ghost does not follow a container that
  scrolls or moves after it exited, and is unaffected when its ancestors
  also exit: it keeps the clip and transforms it had, as the box around
  the clip in the innermost transform's units.
- **Frames:** while a fading ghost lives `endFrame` calls
  `requestFrame`, since it changes every frame; a `.none` ghost asks
  only for a frame at the instant it ends, with `requestFrameAt`. A
  ghost whose time is up, or whose id is declared again, is dropped
  before it is drawn; the frame after the last one is dropped asks for
  nothing. Under `reduced_motion` no snapshot is kept and every ghost is
  dropped at once.
- **Limits:** a snapshot or ghost whose commands or text do not fit its
  store is not kept, and the frame records `.exit_ghost_commands` in
  `diagnostics.exceeded`, the commands it needed in `needed`, and its id
  in `first_dropped_id`, as §17.2 says. The rest are kept. A subtree
  that lost commands to `max_render_commands` keeps no snapshot, since
  its clips might not end.
- **Kept free when off:** `Diagnostics` grows with a new limit whatever
  its value, so before anything else the `Limits` field was added alone
  and counts were compared with `dfe65ed`. The rest is gated on the
  limit, so the walk and `appendElement` compile as before, and every
  instruction count of `zig build counts -- --compare` must be
  identical.
- Tests in `core/src/tests/exit_animations.zig`, the API in
  `core/tests/instantiate.zig` with ghosts on, the feature tour, and
  SPEC.md §5, §10.1, §17.1 and §19.9.

**Decisions.** Made by the owner when `11-polish:02-exit-animations` was
taken:

- An element chooses how its ghost leaves, and pays only for that
  choice: `.none` runs no alpha code, `.linear` no easing. A runtime
  switch per ghost was kept over a comptime set of fades, since it costs
  one branch per ghost per frame.
- Ghost text has no limit of its own: each store keeps it in
  `max_text_bytes`, and text that does not fit is reported as
  `.exit_ghost_commands`. A second limit would have made `Diagnostics`
  97 bytes.
- `exit` without an id panics in safe builds and is ignored in release.
- `Diagnostics.first_refusing_source` became a `[*:0]const u8`, so
  `Diagnostics` stays at 96 bytes with the new limit. With the field
  added and `Diagnostics` at 104 bytes, every declaration executed 2 to
  4 instructions more (4096 boxes declare 436,605 → 436,607), the 3000
  cells' 53 more and 1000 new strings' 101 fewer, from the frame's reset
  of a larger `Diagnostics`.

**Done when.** Core's tests pass in Debug, ReleaseFast, ReleaseSafe and
on `x86-linux`, with the exit animations' own: an element that stops
being declared keeps drawing for its `seconds` and then not, unchanged
with `.none` and at each curve's alpha with a fade; it takes no space
and no hits and `rectOf` does not find it; its text survives the frame
it came from being reused, with `frames_in_flight = 1`; it keeps its
layer and the clip and transforms around it; a nested candidate is drawn
once; it is dropped when declared again; every frame is asked for while
a ghost fades and none after; `reduced_motion` drops it at once; a full
store keeps what fits and reports the limit; `exit` is ignored with the
limit at 0. `check` passes natively, for `wasm32-freestanding` and
`powerpc-linux`; `test-all` and `check-all` pass; and every instruction
count of `zig build counts -- --compare` against `dfe65ed` is identical.

**Spec.** §5, §10.1, §17.1, §17.2, §19.9.

**Status.** Done:

- `Element.exit`, `zui.Exit` and `zui.ExitFade` (`core/src/exit.zig`),
  behind `limits.exit_ghost_commands`. Candidates are listed beside the
  frame; emission keeps each one's commands as a snapshot when its
  subtree ends, and after the walk draws every ghost still leaving at
  the end of its layer. 13 tests in
  `core/src/tests/exit_animations.zig`, in Debug, ReleaseFast,
  ReleaseSafe and `x86-linux`; `check` natively, for
  `wasm32-freestanding` and `powerpc-linux`; `test-all` and `check-all`.
- `Diagnostics.first_refusing_source` is a `[*:0]const u8`, so
  `Diagnostics` stays at 96 bytes with the new limit.
- `01-measure:03-instruction-counts-in-ci`, measured here against
  `dfe65ed` with the limit at 0: all 35 instruction counts are identical
  (4096 boxes declare 436,605 and `endFrame` 1,264,648). Simulated
  misses moved in 20 rows, every one within 2% but four: 4096
  interactive boxes' `endFrame` branch misses 19,844 → 20,868 (+5.2%),
  the documents view's declaration I1 misses 25 → 27 and its
  `endFrame`'s 32 → 31, and the 3000 cells' `endFrame` I1 misses 0 → 5.
  The same rows moved by the same amounts with only the limit and the
  smaller `Diagnostics` in place, so they come from the reservation's
  new layout, not from the ghosts' code. Timings were not taken; with
  counts identical none were needed.
- SPEC.md §10.1 names the field `exit: ?Exit` in place of
  `exit_seconds`, since an element also chooses its fade; §19.9 says
  what a ghost holds, where it is drawn, how it fades and which frames
  it asks for; §17.1 lists `exit` without an id; §5 says the ghosts'
  text is kept in `max_text_bytes`.

## 11-polish:03-zui-color — `zui_color`

OKLab, OKLCH and HSL, mixing and palettes, at comptime.

**Grounding.** `zui.Color` (`core/src/style.zig:30`) is four
sRGB-encoded bytes with straight alpha, written `.rgb(0x3366ff)`
(`:41`); `Color.mix` (`:51`) interpolates the encoded channels, and
`Color.mixOklab` (`:74`) goes through an OKLab of the core's own, which
is private (`:178`) with its transfer functions (`:218`, `:223`), so a
gradient's `colorAt` can mix in it without a module. `zui.ExtendedColor`
(`:105`) is linear scRGB in `f16`, with `fromColor` and `toColor`
(`:129`, `:135`), so OKLab reaches it without a transfer function and
without clamping. Nothing public converts to OKLCH or HSL, makes a
palette, or maps a color outside sRGB back into it except by clamping
each channel (`:223`), which shifts its hue. `std.math.cbrt`,
`std.math.pow` and `std.math.atan2` all run at comptime, but every call
there counts against the branch quota, and `pow` makes hundreds, so a
handful of conversions would end a comptime block at the default quota
of 1000. A module is registered as `zui_motion` was: its `b.addModule`
(`core/build.zig:214`), `tested_modules` (`:227`), the compile-error and
`check` imports, `formatted_paths` (`:393`), `.paths` in
`core/build.zig.zon`, `core_modules` in the root `build.zig:35`, and the
README's import snippet and *Packages* table.

**Plan.** One slice, a module `zui_color` on the public API alone,
adding nothing to the core:

- `Oklab`, `Oklch` and `Hsl`, with `f32` fields named in full and a
  straight `alpha`, each converting to and from `zui.Color`; `Oklab` and
  `Oklch` also to and from `zui.ExtendedColor`, unclamped, and to and
  from each other; `Oklab` from and to linear sRGB with Björn Ottosson's
  matrices; `Hsl` as CSS Color 4 defines it, over encoded channels.
- `toColor` brings a color outside sRGB in by reducing its OKLCH chroma,
  by bisection, keeping its lightness and hue, rather than clipping.
- `mix` in OKLab and `mixOklch`, whose hue takes the shorter arc and
  whose grey end takes the other end's hue; alpha mixes linearly.
- Palettes: `ramp(steps, from, to)`, both ends included; `withLightness`
  and `shiftLightness` for a skin's hovered and pressed shades;
  `lightnessScale(steps, color, darkest, lightest)`, a tonal scale.
  Fewer than two steps is a compile error, pinned by
  `core/tests/compile_errors/color_ramp_too_few_steps.zig` and
  `color_lightness_scale_too_few_steps.zig`.
- At comptime, the sRGB transfer function is two tables of 256 built
  once, and a conversion raises the branch quota itself, so a block of
  hundreds of conversions needs no `@setEvalBranchQuota` of its own.
- Registered at every point a module is, and documented in the README
  and the feature tour; ARCHITECTURE.md's module list and §6 row follow.

**Done when.** Core's tests in Debug, ReleaseFast, ReleaseSafe and on
`x86-linux` pass, with `zui_color`'s own: sRGB's white, black, mid grey
and primaries land within 0.0005 of their published OKLab values, and
the primaries on their OKLCH chroma and hue; a grid of sRGB colors comes
back from OKLab, OKLCH and HSL within one 8-bit step; HSL matches CSS's
examples and wraps any hue; an `ExtendedColor` brighter than white goes
through OKLab unclamped; a mix's ends are its colors exactly and black
to white is `#636363`, as `Color.mixOklab`; OKLCH's hue takes the
shorter arc; a color outside sRGB keeps its lightness and hue and lands
on the gamut's edge; a ramp and a lightness scale are evenly spaced,
keep their ends and hue, and are the same at comptime as at run time; a
comptime block converts a hundred colors at the default quota; and both
compile-error cases. `check` passes natively, for `wasm32-freestanding`
and `powerpc-linux`, and `check-all` passes, so the root re-exports
`zui_color`. No allocation and no change under `core/src/`.

**Spec.** §19.8.

**Status.** Done: `core/zui_color/` with `Oklab`, `Oklch`, `Hsl`, `mix`,
`mixOklch`, `ramp`, `withLightness`, `shiftLightness` and
`lightnessScale`, 11 tests and two compile-error cases, in Debug,
ReleaseFast, ReleaseSafe and `x86-linux`; `check` natively, for
`wasm32-freestanding` and `powerpc-linux`, and `check-all`, pass. A
conversion costs a few hundred comptime branches; each raises the quota
to 200,000, so a hundred shades in one comptime block need nothing more.
Nothing under `core/src/` changed, so no hot path moved and instruction
counts were not taken. `core/tests/instantiate.zig` does not yet name
`zui_color`, so `check` type-checks it only through its tests, on the
host.

## 11-polish:04-skin-contract — The skin contract

`Widgets(Ui, Skin)` and `zuiStyle`, so a theme pack restyles every
widget without forking it.

**Grounding** (at `f77934b`). `zui_widgets` is `Widgets(UiType)`
(`core/zui_widgets/zui_widgets.zig:99`), a struct of two values,
`theme: Theme` and `dark_theme: ?Theme` (`:105-109`). `Theme`
(`:111-147`) is one flat struct of a text style, fifteen colors, a
`std.EnumArray(zui.WidgetState, zui.Color)` for control backgrounds, ten
metrics, the popup's layer and three indicator strings, shared by every
widget. `activeTheme` (`:159-162`) picks `dark_theme` while
`ui.environment().theme` is dark. Each widget reads the fields it wants
and decides per state in its own code: the checkbox's outline turns
`accent` while hovered or pressed (`:268`), the slider's thumb `accent`
while pressed and `disabled_text_color` while disabled (`:412-416`), the
disclosure draws a background only while hovered or pressed (`:198`), a
dropdown's option `option_highlight` or `selected_option` (`:699-702`).
The focus ring is `focusRingOr` (`:763-766`), a 2-unit border of
`theme.focus_ring` drawn in place of the element's border while
`ui.focused(id)`, which is also true while the element is hovered or
pressed, so it is not one of `widgetState`'s states
(`core/src/context.zig:2619-2625` checks disabled, pressed, hovered,
focused, in that order). Some metrics are fixed in the widgets: the
check mark's radius 2 and size `0.45 * checkbox_size` (`:281-286`), the
popup's padding and offset of 4 (`:678`, `:686`) and its options'
padding `horizontal_padding - 4` (`:708`). Text is styled by `textStyle`
(`:741-750`) in three tones, normal, muted and disabled;
`environment().text_scale` is read by no widget.

The callers: the tour builds a `Widgets.Theme` each frame from its
palette and the clamped `text_scale` (`apps/tour/src/kit.zig:141-169`)
and sets it as both themes (`:195`); its classic screen gets a theme of
one text style (`apps/tour/src/tour.zig:101`). The showcase holds
`zui_widgets.Widgets(Ui)` (`apps/showcase/zui_showcase.zig:68`),
restyles metrics for cells (`:302-311`), and reads
`widgets.theme.control` directly for a hover target (`:162`).
`zui_reflect` reads `widgets.activeTheme(ui).horizontal_padding`, `.gap`
and `.control_height` (`core/zui_reflect/zui_reflect.zig:141`, `:153`).
The rest name `Widgets(Ui)` and take its defaults:
`core/tests/instantiate.zig:136` (with `.dark_theme = .{}`),
`core/zui_reflect/tests.zig:20`, `core/zui_widgets/tests.zig:19`, `:437`
(which also read `widgets.theme.slider_thumb_size` and `.gap` at `:129`,
`:150`, `:159`, `:250`, `:293`, and test `dark_theme` at `:370-377`),
`hosts/native/examples/accessible.zig:18`, `title_bar.zig:23`,
`many_windows.zig:27`, `services.zig:29`,
`hosts/native/windows/conformance.zig:1011`, and the compile-error cases
`core/tests/compile_errors/widgets_slider_on_bool.zig:11` and
`reflect_*.zig:12`. `core/bench/` does not use `zui_widgets`
(`core/bench/scenes.zig:441` declares its documents view by hand), so no
instruction count moves.

SPEC.md §19.2 (`:2402-2405`) names the contract
`zuiStyle(widget, state) Style` and says every control "draws the skin's
focus ring"; §11.1 (`:1267-1269`) says skins index `WidgetState` with
`std.EnumArray`; §7.2 (`:638`) says `text_scale` is applied by skins;
§16 has no section for the skin. `ARCHITECTURE.md:122` lists the role
and `:304` the difference this item closes.

**Plan.** One commit.

1. **The contract, in `zui_widgets`.** `zui_widgets.Part`, an enum of
   every element a widget styles; `zui_widgets.Style(Ui)`, what a skin
   returns for one part in one state; and the check: a skin is a struct
   type declaring
   `zuiStyle(*const Skin, Part, zui.WidgetState, *const zui.Environment) Style(Ui)`
   and no other `zui`-prefixed declaration. `Widgets(Ui, Skin)` checks
   it once and holds `skin: Skin`; `widgets.style(ui, part, state)` asks
   the skin, for callers that match a widget's look.
2. **Every widget styled through the skin**, including the focus ring,
   which is the style's `focus_ring`, drawn while focused. The metrics
   fixed in the widgets today become the skin's.
3. **`DefaultSkin(Ui)`**: today's `Theme` and `dark_theme`, answering
   `zuiStyle` from them, so every caller keeps its look;
   `11-polish:05-default-skin` replaces its data.
4. **Callers** move to `Widgets(Ui, zui_widgets.DefaultSkin(Ui))`, and
   the three that read the theme to `widgets.style` or `widgets.skin`.
5. **Tests:** a second skin of data only, in
   `core/zui_widgets/tests.zig`, restyles every widget; a recording skin
   shows every part and every state reaches `zuiStyle`; `Widgets` over a
   skin of no fields is as large as the skin. Compile-error cases
   `skin_*` for each mistake; `core/tests/instantiate.zig` instantiates
   `Widgets` with both skins.
6. **Documents:** SPEC.md §16.7 (the skin contract) and §19.2;
   `ARCHITECTURE.md` §7's row removed.

**Done when.** Core's tests in Debug, ReleaseFast and ReleaseSafe, and
`check` natively, for `wasm32-freestanding` and for `powerpc-linux`;
`test-all` and `check-all`; each `skin_*` case fails with its message;
the tour's and the showcase's tests in all three modes and their `check`
for `x86_64-windows`; the raylib tour's cycle prints
`diagnostics ok: true` and its `gallery` screenshot is the same before
and after; the terminal tour's `--dump --every-screen` passes; the
data-only skin's test restyles every widget without a change to
`zui_widgets`.

**Spec.** §7.2, §11.1, §16.1, §16.7, §18, §19.2.

**Status.** Done in one commit. `zui_widgets` has the contract: `Part`,
23 elements a widget draws (a checked box and the selected option are
parts of their own), `Style(Ui)`, and `expectSkin`, which
`Widgets(Ui, Skin)` runs once: a skin is a struct declaring
`zuiStyle(*const Skin, Part, zui.WidgetState, *const zui.Environment) Style(Ui)`
and no other `zui`-prefixed declaration. Every widget, and its focus
ring (`Style.focus_ring`, drawn in place of the border while focused),
is styled through the skin; the metrics the widgets fixed (the check
mark's size and radius, the popup's padding and offset, the options'
padding) are the skin's. `Widgets` holds `skin: Skin` and no default,
since Zig cannot give a field a default that only some skins can build,
so a caller writes `.{ .skin = .{} }`; `widgets.style(ui, part, state)`
serves `zui_reflect` and the showcase's hover target. `DefaultSkin(Ui)`
is the former `Theme` and `dark_theme`, answering `zuiStyle` from them,
for `11-polish:05-default-skin` to grow. Every caller names
`Widgets(Ui, zui_widgets.DefaultSkin(Ui))`. A control declared disabled
is styled disabled from that frame, where `widgetState` reports it a
frame later. Measured: core's tests pass in all three modes with four
new `skin_*` compile-error cases; a skin of data alone restyles every
widget (every rectangle, border and text command takes its colors, every
control its height), a recording skin is asked for all 23 parts and all
five states, and `Widgets` over a skin of no fields is 0 bytes and over
`DefaultSkin` exactly its size. The raylib tour's `gallery` screenshot
differs from one taken before the change only in the frame-time strip at
the bottom (rows 836-875), as two screenshots before the change also
differ, so the widgets draw the same pixels; its 600-frame cycle prints
`diagnostics ok: true`; the terminal tour's `--dump --every-screen`
passes. `core/bench/` does not use `zui_widgets`, so instruction counts
do not move.

## 11-polish:05-default-skin — The default skin

Light, dark and high contrast, following the environment.

**Status.** Retired before it started, by the owner's decision to build
the design system (SPEC.md §18): its light, dark and high-contrast skin
is `11-polish:19-default-design`'s, made from tokens instead of tables.

## 11-polish:06-text-editing — Text editing

Selection, word movement, the clipboard through the host, multiple
lines, and IME composition with the IME area in `HostRequests`.

Multiple lines include `textArea`, as its entry in `components` of
`docs/plans/default-ui-designs/exports/zui-default-design.json` gives
it: a text field's container, padded `m` by `s`, that grows with its
lines from `min_lines` to `max_lines` and then scrolls, with a caption
counter at its bottom trailing corner; and the text field's `selection`
part, `selection` behind `on_selection` text.

The platform plan changes its ground: composition and a text-input
session, in which the application publishes the text around the caret
and what the field is for, come with `20-input:01-contract` in place of
the IME area in `HostRequests`, and carets and hit tests become
questions asked of a shaped run (`12-font-system:01-contract`).

**Waits for** `20-input:04-hosts-adopt`, for composition and the
text-input session on every host, and
`12-font-system:03-runs-and-atlas`, for carets asked of a run (the
platform audit's §8).

**Status.** Not started; held for `20-input:04-hosts-adopt` and
`12-font-system:03-runs-and-atlas`.

## 11-polish:07-zui-icons — `zui_icons`

The default design's components need, at `icon_sizes` of each
`ControlSize`: a chevron down and right (dropdown, disclosure), a check
(checkbox, menu items, the selected option), close (chip, dialog,
toast), search, an alert (a field's error, the banner), the four status
glyphs (info, success, warning, danger), arrows up and down (a table's
sort), a broken image (`asyncImage`'s failure) and a spinner's arc.
`11-polish:27-essential-inputs` and `11-polish:30-feedback-and-media`
wait for them. The owner chose Tabler Icons (MIT), drawn as text.

**Grounding** (at `68d1959`). `zui_fonts` embeds five faces and their
licences (`text/fonts/zui_fonts.zig:14` to `:36`). A design names its
fonts as the integers of the application's `FontId` in `Design.Fonts`
(`core/src/design.zig:191`), and `Tokens` carries `icon_sizes` per
`ControlSize` (`:540`) but no icon; `zui_design.resolve`
(`core/zui_design/zui_design.zig:147`) writes the tokens. `zui_widgets`
cannot import a module of icons (SPEC.md §3.3), so what a component
draws must reach it through `zui.design`. `Diagnostics`
(`core/src/context.zig:144`) is held at 96 bytes and has no count of a
missing icon.

**Plan.**

1. A subset of Tabler Icons 3.52.0 (`@tabler/icons-webfont`), at most 64
   glyphs, TrueType, joins `zui_fonts` as `tabler_icons`, with its MIT
   licence as `licences.tabler_icons`, both in `.paths`.
2. `zui.design.Icon`, the components' icons; `zui.design.IconSet`, each
   one's codepoint; `Design.icons: ?IconSet` and
   `Design.Fonts.icons: ?u32`, given together. `Tokens` carries the font
   and the codepoints, written by `zui_design.resolve`, and
   `Tokens.icon(name)` gives an `IconGlyph`, or null without an icon
   font. Resolved at comptime, a design with one of the two and not the
   other fails to compile, pinned by compile-error tests.
   `zui_design.default` gives no icons, as it gives no fonts, so
   `zui_design` stays free of `zui_icons`.
3. `zui_icons` (`core/zui_icons/`): `Name`, an enum of the subset whose
   values are its codepoints, `codepoint`, `utf8`, and `tabler`, the
   `IconSet` an application puts in its design with its own font id;
   registered wherever a module is.
4. A sample in `examples/samples/icons/` finds every `Name`'s glyph in
   `zui_fonts.tabler_icons` through `zui_truetype`, the one package that
   may import the font, the codepoints and the font system together.

Counting a missing icon in `Diagnostics` needs a component that draws
one, so it is `11-polish:27-essential-inputs`'s.

**Done when.** Every `Name` has a glyph in the bundled font;
`zui_icons`' tests round-trip `utf8` and check `tabler`; `zui_design`'s
tests resolve the icons into `Tokens` at run time and at comptime and
give none for a design with half of them; the compile-error cases;
`core/tests/instantiate.zig` resolves and draws one; core's checks for a
change to `core/src/`; the text packages' `test` and `check`; `counts`
within 2% of the parent; `test-all` and `check-all`.

**Waits for** `11-polish:19-default-design`.

**Spec.** §18.1, §19.8.

**Status.** Done: `zui_fonts` bundles `TablerIcons-Subset.ttf`, 51
glyphs and 11,628 bytes, TrueType, cut from `@tabler/icons-webfont`
3.52.0's `dist/fonts/tabler-icons.ttf` by
`pyftsubset --unicodes=<each codepoint> --no-hinting --layout-features=''`
(the command is in `zui_fonts.tabler_icons`' doc comment), with
`TablerIcons-LICENSE.txt`, Tabler's MIT licence, as
`licences.tabler_icons`; both are in `.paths`, and its test checks the
TrueType tag and the licence. The published page copies only the tour's
fonts' licences, and the tour loads no icons, so `site_scripts` is
unchanged. `zui.design` gains `Icon` (the 14 components' icons),
`IconSet` and `IconGlyph`; `Design.icons: ?IconSet` and
`Design.Fonts.icons: ?u32`; and `Tokens.icon_font`,
`Tokens.icon_codepoints` and `Tokens.icon(name) ?IconGlyph`, null
without an icon font. `zui_design.resolve` passes them through when the
design gives both and writes no icons otherwise; resolved at comptime, a
design with one and not the other fails to compile, pinned by
`design_icon_font_without_icons` and `design_icons_without_font`.
`zui_design.default` gives no icons, as it gives no fonts, so
`zui_design` names no codepoint and stays free of `zui_icons`. A missing
icon is null at run time because tokens are resolved at run time;
counting it in `Diagnostics` would change `core/src/context.zig` with no
component drawing an icon yet, so it is item 27's, as its Plan and
ARCHITECTURE.md §7 say. `zui_icons` (`core/zui_icons/`) holds `Name`, an
`enum(u21)` of the 51 whose values are their codepoints, `codepoint`,
`utf8` (an inline switch, comptime-known for a comptime name) and
`tabler`; danger is `alert_octagon` rather than `circle_x`, so the four
status glyphs differ in shape and not only in color, as a circled cross
would beside the circled check. It is registered in `core/build.zig`
(module, test shard, compile-error and `check` imports,
`formatted_paths`), `core/build.zig.zon`, the root's `core_modules` and
`README.md`. `examples/samples/icons/` finds every `Name`'s glyph in
`zui_fonts.tabler_icons` through `zui_truetype` and draws one through
`Tokens.icon`; `examples/` now depends on `zui_fonts` and
`zui_truetype`. `zui_icons`' tests round-trip `utf8` and check `tabler`;
`zui_design`'s resolve the icons at run time and at comptime, and none
for a design with half of them; `core/tests/instantiate.zig` resolves
and draws one. `counts` against the parent: every scenario +0.00%.
Passed: core's `test` in three modes and on `x86-linux`, and `check` for
`wasm32-freestanding` and `powerpc-linux`; `text/fonts`' `test` in three
modes and `check`; `text/truetype`'s `test`; `examples/`' `test` in
three modes and `check`; `test-all` and `check-all`. No icon is drawn in
the tour yet.

## 11-polish:08-zui-themes — `zui_themes`

The design languages of Windows (Fluent), GNOME (libadwaita) and KDE
(Breeze), in `themes/`, each one a `zui.design.Design`: its seeds, type
roles, density defaults, shape roles and corner family, following the
system's accent (`11-polish:18-system-accent`). A design is data in the
core's vocabulary, so `zui_themes` still imports only `zui`; its tests
check each design with `zui_design` at comptime, in light, dark and high
contrast, as every design is checked. macOS's is set aside as
`14-macos:03-macos-skin`.

**Waits for** `11-polish:19-default-design`, whose design is the
template each language starts from.

Each language changes seeds, shapes, type and density, never a tone,
which the resolver keeps for every design (`roadmap/decisions.md`). The
plan's personalities, `quiet-instrument` and `crisp-technical`
(`docs/plans/default-ui-designs/personalities/`), show how far that
reaches from `zui_design.default`.

**Grounding** (at `68d1959`). `zui.design.Design`
(`core/src/design.zig:126`) holds `name`, `seeds` (`Seeds`, `:139`: the
accent and neutral as `Oklch` and three optional status hues), `type`,
`shapes` (each `ShapeRole` a `CornerSize`), `corner_shape`, `density`
(defaulting to `default_density`, `:203`) and `motion` (`Motion`,
`:227`). `zui_design.resolve` (`core/zui_design/zui_design.zig:147`)
reads only each seed's hue and chroma, takes every role's lightness from
its own tones, and at comptime fails the build on any repair the
design's own seeds need (`:153`, `:176`). A shape role's radius is the
resolver's for its `CornerSize` and density (`cornerRadiusOf`, `:289`:
`sharp` 4, or 2 at compact; `smooth` 8; `soft` 16; `bubble` a pill), so
a language's radii are rounded to those five. `Preferences.from` (`:80`)
takes the system's accent from `zui.Environment.accent`, which
`rampSeeds` (`core/zui_design/palette.zig:99`) and `idlePalette`
(`:116`, `:124`) put in place of the accent seed, the fill as it is.
`palettesFor` (`core/zui_design/zui_design.zig:312`) gives each role's
idle shade before encoding, which is where a tone is compared.
`zui_design.default` (`core/zui_design/default.zig`) is the template,
and `core/zui_design/default_tests.zig` checks it at comptime in the
four schemes; it calls no `checkDistinguished`, and `zui_widgets`
declares no `zuiDistinguish`, so neither do these tests. A size in a
design follows its font's ascent less descent, as the default's Atkinson
Hyperlegible at 16 with an x-height of 6.4 does (496 of 950 + 290
units). `themes/` was a skeleton: `themes/build.zig` with one test of
the `zui_themes` module on `zui`, and `themes/src/root.zig` a smoke
test.

**Plan.** In one commit: `themes/src/fluent.zig`,
`themes/src/libadwaita.zig` and `themes/src/breeze.zig`, each a
`pub const` `Design` with every value's source in its doc comment,
exported from `themes/src/root.zig`; a second test module,
`themes/src/tests.zig`, on `zui`, `zui_design`, `zui_color` and the
`zui_themes` module, so the module itself still imports only `zui`; its
shared checks in `themes/src/design_checks.zig` and one test file beside
each design.

**Done when.** Each design resolves at comptime in light, dark and both
high contrasts at every density with nothing repaired; every checked
pair meets its target in its idle tokens; each role's idle lightness and
alpha equal the default's in every scheme; each seed equals
`zui_color`'s conversion of its published sRGB color; the system's
accent replaces the seed; the shapes, spacing, type and motion reach the
tokens. `themes/`'s `test` passes in three modes and its `check`;
`test-all` and `check-all` pass.

**Spec.** §16.7, §18.

**Status.** Done. `zui_themes.fluent`, `.libadwaita` and `.breeze`
(`themes/src/fluent.zig`, `libadwaita.zig`, `breeze.zig`) are plain
`Design`s importing only `zui`, each value sourced in its doc comment:
learn.microsoft.com's Windows pages (the type ramp, geometry, spacing,
timing and easing) for Fluent; libadwaita's `_colors.scss`,
`_palette.scss`, `_common.scss` and `widgets/_labels.scss`, its CSS
variables and `org.gnome.desktop.interface`'s default font for
libadwaita; Breeze's `BreezeLight.colors` and `BreezeDark.colors`,
`breezemetrics.h` and `breeze.kcfg`, Kirigami's `units.cpp` and
`Heading.qml`, and plasma-integration's `kfontsettingsdata.cpp` for
Breeze. The seeds are the published sRGB colors in OKLCH, which the
tests compare with `zui_color`'s conversion to 0.0005 and 0.05°. Each
resolves at comptime in the four schemes at the three densities with
nothing repaired, meets every checked pair's target in its idle tokens,
keeps the default's lightness and alpha for every role in every scheme,
takes the system's accent in place of its seed in light and dark, and
carries its spacing, radii, corner shape, type and motion into its
tokens (`themes/src/design_checks.zig`, `themes/src/*_tests.zig`, on
`zui_design` and `zui_color` in a test module of their own). The
language had to give way twice. Fluent's success hue is WinUI's 143
moved to 148, where the default's tones keep it apart from danger under
tritanopia: at 143, 144 and 146 the resolve fails the build, danger and
success 0.14 apart in lightness where 0.15 is needed. A radius is one of
the five `CornerSize`s, so libadwaita's 9-unit buttons draw at 8 and its
12- and 15-unit cards and popovers at 16, and Breeze's 5 at 4. Segoe
UI's and Noto Sans' x-heights were taken from the fonts' published
metrics, which no documentation site lists, and were not measured here;
Adwaita Sans' was read from its font file in gnome's adwaita-fonts.
`themes/`'s `test` in Debug, ReleaseFast and ReleaseSafe, its `check`
and `fmt-check`, and the root's `test-all` and `check-all` pass. Counts
were not run: no hot path changes. The root does not re-export
`zui_themes`, so an application names `themes/` by path.

## 11-polish:09-template-project — The template project

In `examples/template/`.

**Grounding** (at `cddd4a1`). `zui_app.run`
(`core/zui_app/zui_app.zig:403`) runs an `App` naming `Host`, `Renderer`
and `Text`, taking a renderer `init(self, surface, text)` (`:1116`,
checked at `:1229`); `zui_sokol.Renderer` has only `init(text)` and
`initForSurface(text, surface)` (`renderers/sokol/src/renderer.zig:135`,
`:147`), so an app on it wraps it, as
`hosts/native/examples/accessible.zig` does. `zui_design.resolve`
(`core/zui_design/zui_design.zig:149`) and `Preferences.from` (`:80`)
give the tokens `zui_widgets.DesignSkin` reads; `zui_testing.Driver`
(`core/zui_testing/zui_testing.zig:71`, `click` at `:151`) runs whole
frames headless. The root re-exports `zui_app`, `zui_design`,
`zui_widgets`, `zui_testing` and `zui_fonts`, and reaches `zui_host`,
`zui_sokol` and `zui_truetype` through `zui.builder.dependency`
(`build.zig`, `build.zig.zon`).

**Plan.** A package of its own naming the root by path, which is no
cycle, since the root lists it in `packages` but does not depend on it;
copied out, `zig fetch --save git+https://github.com/AaronJClausen/zui`
replaces that entry. `Counter(Ui)` holds the app, generic over the
context so the window and the test declare the same UI: a title, a
count, a button that adds one and one that resets it, in the default
design resolved again only when the preferences change, set in the
bundled Atkinson Hyperlegible regular and bold. `main.zig` runs it on
`zui_app` over `zui_host` and the sokol renderer, with `--frames <n>`.
Steps `run`, `test`, `check`, `fmt`, `fmt-check`; `check` on an OS
without a native host builds the test alone. A README covers copying it
out, building, swapping to raylib, and the limits.

**Done when.** `test` passes in three modes and `check` natively and for
`x86_64-windows`; `run -- --frames 120` closes its own window; the test
clicks the button and sees the count drawn; the root's `test-all` and
`check-all` run it; a copy outside the repository on a fetched zui
builds, tests and runs from its README alone.

**Status.** Done. `examples/template/` holds `src/counter.zig`,
`src/main.zig`, `src/tests.zig`, `build.zig`, `build.zig.zon` and a
README. Its test passes in Debug, ReleaseSafe and ReleaseFast; `check`
passes natively and for `x86_64-windows` and `aarch64-macos`;
`run -- --frames 120` exits 0 on Wayland; a copy outside the repository
on a tarball of zui, renamed, builds, tests and runs, and with the
README's swap to `zui_raylib` too. Every app on `zui_host` and
`zui_sokol` needs the 20-line `SokolRenderer` adapter, for
`11-polish:12-developer-experience-audit`. CI's `template` job tests it
in Debug and ReleaseSafe, checks it natively and for `x86_64-windows`
and `aarch64-macos`, and draws 120 frames of it under a headless Weston;
`.github/scripts/affected_packages.py` reaches it through the root,
whose `.path` dependencies are now in its closure. From an empty cache,
configuring it fetches sokol and stb, as `examples/` does, since it
needs their modules to declare the app.

## 11-polish:10-samples — Samples

A settings screen with `zui_reflect` and ZON, a data feed, a
multi-window tool, a remote session.

One sample can show one app in two designs: the plan's personalities,
`quiet-instrument` and `crisp-technical`
(`docs/plans/default-ui-designs/personalities/`), each a `Design`
fragment with its preferences and skin choices.

**Waits for** `11-polish:09-template-project`, and
`18-gpu:08-retire-sokol`, the end of the platform plan's wave 2, so that
a sample names the renderers and hosts that will remain.

**Status.** Not started; held for `18-gpu:08-retire-sokol`.

## 11-polish:11-profiling-guide — A profiling guide

Over `01-measure:04-tracer-contract`'s tracer.

**Grounding.** `docs/benchmarking.md`'s `## Profiling` section was one
paragraph on Tracy and a list of ways to keep noise out. The tracer
contract is `core/src/trace.zig:3` (`TraceZone`) and
`core/src/contracts.zig:380` (`checkTracer`); `zui_tracy` is
`core/zui_tracy/zui_tracy.zig`, with Tracy 0.14.1 pinned in
`core/build.zig.zon:8`; `ZoneTimer` is
`core/zui_debug/zui_debug.zig:32`; the tour's `--measure-idle` is
`apps/tour/src/root.zig:330`.

**Plan.** Grow `docs/benchmarking.md`'s `## Profiling` into a guide for
an application's author, with the consumer's own `build.zig` lines and
Zig for: Tracy through `zui_tracy`, and the zones zui emits; the
application's own zones; a tracer of one's own; `zui_debug`'s inspector
and `ZoneTimer`; reading `Diagnostics` and `NextFrame`; and measuring a
change. Compile every snippet in a consumer project of its own.

**Done when:** the guide covers those six parts, each snippet matches
the current API and compiles in a consumer project, the Tracy version
and the zone list are read from the code, and no API is described that
does not exist.

**Spec.** §16.5, §19.7, §19.10.

**Status.** Done: `docs/benchmarking.md`'s `## Profiling` is a guide in
six parts. Every Zig snippet was compiled and run in a consumer project
naming the repository by path, without Tracy and with
`-Dzui-tracy=true -Dtarget=x86_64-linux-gnu`, except the `zui_raylib`
dependency line, which copies `renderers/raylib/README.md`. `zui_tracy`
has no API for an application's own zones, so the guide declares Tracy's
C API, gated on `zui_tracy.enabled`; a public zone API in `zui_tracy`
would spare that. `tracy-capture`'s and `tracy-csvexport`'s flags are
from Tracy's documentation, not run here, since neither is installed.

## 11-polish:12-developer-experience-audit — A developer-experience audit

A new user builds each sample from the docs alone, and every place they
get stuck becomes an item.

**Waits for** `11-polish:09-template-project`, `11-polish:10-samples`
and `18-gpu:08-retire-sokol`.

**Status.** Not started; held for `18-gpu:08-retire-sokol`.

## 11-polish:13-design-vocabulary — The design vocabulary and the appearance contract

`zui.design`: the roles, tiers and contract a component declares its
look in, so that every look can be checked before it is drawn.

**Grounding** (at `3f4ff58`). A look today is the skin contract's:
`zuiStyle(part, state, environment) Style`
(`core/zui_widgets/zui_widgets.zig:196`), over `Part`, a closed enum of
the parts `zui_widgets` draws (`:103`), so a component of the
application's own cannot join it. `Style(Ui)` (`:165`) holds raw colors
and numbers; no declaration says which text sits on which background, so
contrast cannot be checked without drawing. `zui.Color`, `CornerRadius`
(`core/src/style.zig:253`) and `Decoration` (`core/src/style.zig:679`)
are core vocabulary already; modules cannot import one another (SPEC.md
§3.3), so the roles that `zui_widgets`, `zui_design` and `zui_themes`
all name must be the core's too.

**Plan.**

1. `core/src/design.zig`, exported as `zui.design`: `ColorRole`,
   `Space`, `TypeRole`, `ShapeRole`, `CornerSize`, `Target`; `Design`,
   what an application or a theme pack declares;
   `Tokens(Ui, ExtraRoles)`, the resolved values;
   `tokens.look(Component, part, state)`, a part's decoration, padding,
   gap, text style and minimum size in one state.
2. The appearance contract, checked in `core/src/contracts.zig`: a
   component declares `Part` and `zuiAppearance`, and may declare
   `zuiDistinguish`. A part's text or icon names the part it sits `.on`;
   a raw color is `.unchecked(color, reason)`.
3. The compile errors SPEC.md §18.2 quotes, one case each in
   `core/tests/compile_errors/`.
4. `core/tests/instantiate.zig` instantiates `Tokens` and `look` for a
   component with parts and one with extra roles.

**Done when.** Core's tests in all three modes, `check` for
`wasm32-freestanding` and `powerpc-linux`; every message of §18.2
pinned; a component with no `zuiAppearance` costs nothing: the
instruction counts do not move.

**Spec.** §18.1, §18.2.

**Status.** Done:

- `core/src/design.zig`, `zui.design`: the roles and tiers of SPEC.md
  §18.1 and `Density`; `Design`, with the density table of §18.5 and the
  type scale's 1.2 and 15 as defaults, its fonts the integer values of
  the application's `FontId`; `Tokens(Ui, ExtraRoles)`, a color per role
  in each `WidgetState`, filled by a resolver, with `space` and `look`,
  which takes its part and state at run time, switching to a look made
  at comptime for each; `Appearance(Part, parts)` and
  `AppearanceWith(Part, ExtraRoles, parts)` for parts that name the
  application's own roles as `.extra(.brand)`. `zui.CornerShape` is a
  plain enum in `core/src/style.zig`.
- An extra role declares its pair in its enum's `zuiPairs`. A part's
  colors are a `ColorChoice`, a union whose void tags are the
  `ColorRole`s, so `.accent`, `.extra(.brand)` and `.unchecked(…)` all
  take a result type: `parts` is a struct with a field per part, not
  `anytype`, since a decl literal has none in an anonymous literal.
- The contract, `checkAppearance` and `checkExtraRoles` in
  `core/src/contracts.zig`, runs when `look` first reads a component and
  when `Tokens` is made. Its 22 messages each have a compile-error case.
- 12 tests in `core/src/tests/design.zig`; `core/tests/instantiate.zig`
  looks at a component of built-in roles and one of extra roles. Core's
  tests in Debug, ReleaseFast and ReleaseSafe; `check` natively, for
  `wasm32-freestanding` and `powerpc-linux`; `test-all` and `check-all`.
- Instruction counts against `42c0b0a`: all 175 rows identical (4096
  boxes at depth 8 still declare in 436,605).
- SPEC.md §18: a state was named `.normal`, which `zui.WidgetState`
  calls `.idle`; `Appearance`'s `parts` is typed; every message is
  quoted, as a `Chip` in `demo.zig` prints.

For `11-polish:14-zui-design`: `Design` has no seed for an extra role,
so the resolver picks its ramp; a part's outline is paired with its own
surface unless it names `.on`. For `11-polish:16-corner-shapes`: `look`
does not yet answer the shape role's `CornerShape`, which
`Decoration.corner_shape` will carry.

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

## 11-polish:15-type-scale — The type scale

Type roles that look right: sizes from a modular scale set by the face's
x-height, line heights on the grid, tracking by size, and `text_scale`
applied by role.

**Grounding** (at `3f4ff58`). `zui_glyphs.FontMetrics`
(`text/glyphs/src/fonts.zig:12`) holds `ascent`, `descent` and
`line_gap`, but no x-height or cap height, which stb_truetype reads from
a face's OS/2 table. Letter spacing reaches measurement and drawing
already (`MeasureKey`, SPEC.md §9.1). No widget reads `text_scale`
(`11-polish:04-skin-contract`'s Grounding).

**Plan.**

1. `FontMetrics.x_height` and `cap_height`, from `zui_truetype`, with a
   documented estimate for a face without an OS/2 table.
2. In `zui_design`, the type roles of SPEC.md §18.6 from `Design.type`:
   the scale's ratio, the body size, a font for each of regular, strong
   and monospace, and the body face's metrics.
3. Each role's line height snapped to the 4-unit grid, its tracking by
   size, `text_scale` applied less to larger roles, and the body text's
   measure in `Tokens`.

**Done when.** `zui_design`'s tests: two bundled faces of different
x-heights give body text whose x-heights differ by at most 0.5 units; at
`text_scale = 2`, body doubles and display grows by at most 1.5×; every
role's line height is a multiple of 4; the text packages' tests and
`check` pass.

**Spec.** §9.1, §18.6.

**Status.** Done. `zui_glyphs.FontMetrics` gained `x_height` and
`cap_height`, in font units, without defaults, and
`zui_glyphs.expectFontsConform` holds them above the baseline, the
x-height no higher than the cap height and that no higher than the
ascent (`BoxFonts` gives 500 and 700). `zui_truetype.Face` reads them
from the OS/2 table's `sxHeight` and `sCapHeight` (offsets 86 and 88,
version 2 on), finding the table in the font's directory itself, since
stb_truetype's `stbtt__find_table` is internal. A face whose table is
older or missing takes them from the tops of its `x` and `H` glyphs
(`stbtt_GetGlyphBox`), and a face without those from 0.55 and 0.75 of
its ascent. Measured, and checked against the tables read by a short
Python script outside the repository: Atkinson Hyperlegible Regular and
Bold are 496 and 668 of 1,240 units from ascent to descent (x-height
0.40 of the size), Liberation Mono 1,082 and 1,349 of 2,320 (0.466);
with the OS/2 version set to 1 in a copy, both faces' glyph tops are
within 3% of the tables'. Three tests in `text/truetype/src/face.zig`.

In core, `zui.design.FaceMetrics` (ascent, descent, x-height and cap
height, `.of(any value with them)`, `xHeightPerSize`) and
`Design.TypeScale.faces`, a face for each of regular, strong and
monospace, which the application fills from its font system, since
`zui_design` cannot import `zui_glyphs`; `TypeScale.x_height` became 6,
Atkinson Hyperlegible's at 15, rather than optional. `zui_design` sizes
body text in each font whose face is given so its x-height is the
design's (`bodySizeIn`), and in a font not given at `body_size`;
`body_strong` takes the strong font and face, `code` and `numeric` the
monospace ones. A role's line height is `lineHeightFor` its size, 1.5
times it at 14 and below falling to 1.15 at 40, rounded to the 4-unit
grid; its letter spacing `trackingFor`, +1% at 12 and below, none at 16
and −2% at 32 and above. The measure stays 66 characters of half the
body size, now of the body face's size. `text_scale`'s power is 1 up to
`body` and falls to 0.5 at `display`; slice 1's fell from `caption`, so
body text grew only 2^0.83 = 1.78 times at `text_scale = 2`, against the
Done when, and SPEC.md §18.6 now says so. Tests in
`core/zui_design/tests.zig` (42): Atkinson and Liberation Mono as body
faces, 0.40 and 0.47 x-height per size, set body text at x-height 6 and
6, 0 apart where at size 15 they would be 1.0 apart, and code in
Liberation Mono beside Atkinson body matches its x-height; at
`text_scale = 2` the roles up to body double, and title, headline and
display grow 1.83, 1.68 and 1.41 times; every role's line height at text
scales 1 to 3 is a multiple of 4 and within 2 of its leading; tracking
is 0.12 at 12, 0 at 16, −0.24 at 24 and −0.64 at 32.
`zuiCheckDesignResolve` in `core/tests/instantiate.zig` resolves with a
face given through `FaceMetrics.of`. `numeric` is body in monospace,
whose figures are tabular already; `Ui.TextStyle` has no way to ask a
proportional face for tabular figures.

## 11-polish:16-corner-shapes — Corner shapes

Round, continuous and chamfered corners, drawn by the renderers that
declare them and lowered to round by the rest.

**Grounding** (at `3f4ff58`). `CornerRadius` is four floats
(`core/src/style.zig:253`); every command that carries one is round
(`core/src/commands.zig:77`, `:83`). The sokol renderer clamps each
corner to half the shorter side (`renderers/sokol/src/renderer.zig:842`,
`:851`), so a radius of a pill drawn there is already clamped; emission
does not clamp. Lowering reports what it replaced in
`diagnostics.lowered` (`core/src/context.zig:158`).

**Plan.**

1. `Decoration.corner_shape`, over `zui.CornerShape` (`round`,
   `continuous`, `chamfer`; `core/src/style.zig`), which
   `11-polish:13-design-vocabulary` added as a plain enum since `Design`
   and `Tokens` hold it, and `Config.corner_shapes`, the shapes the
   renderer draws. A command carries its shape only when that set holds
   more than `round`, so the commands of an application that declares
   none are unchanged.
2. Emission clamps each corner to half the shorter side, and draws a
   shape the renderer does not declare as round, reporting it lowered.
3. The sokol and WebGL renderers draw all three, traced into the
   outlines they already draw every rounded shape and effect with
   (`corner_segments` per corner, the WebGL one triangle for triangle as
   the sokol one), not as signed distances: neither renderer has a
   distance shader to give them; the raylib and terminal renderers
   declare only `round`.
4. The renderer suite draws each declared shape and reads a pixel inside
   the chamfer's cut and outside a round corner's arc.

**Done when.** Core's tests and counts (within CI's 2% gate with no
shapes declared); `test-all`; the sokol and WebGL renderers pass the
suite with every shape; `test-draw` in `hosts/web/` passes.

**Spec.** §4, §10.1, §13.1, §13.3, §18.7.

**Status.** Done:

- `Decoration.corner_shape` and `Image.corner_shape`;
  `zui.CornerShapeSet`, a renderer's `zui_corner_shapes`, checked and
  always with `round`, carried by `zui_app.contextConfig` into
  `Config.corner_shapes`. Each payload with corners has a
  `corner_shape`, `void` unless the set holds more than `round`;
  `zui.cornerShapeOf` reads either. Two compile errors pin a set without
  `round`.

- Emission clamps each radius to half the snapped bounds' shorter side,
  and draws a shape the renderer lacks round, listing it in
  `Diagnostics.lowered_corner_shapes`, a field of its own (a set of
  shapes, not `CommandSet`, which holds commands); `Diagnostics` stays
  96 bytes. Square corners skip both, by one test of the radii's bits.

- `Tokens.look` sets the part's shape role's shape with its radius.

- The sokol and WebGL renderers declare every shape and trace them in
  one `Outline`: a continuous corner is the superellipse |x|⁴ + |y|⁴ =
  r⁴, the circle's points with each coordinate's square root; a chamfer
  is its cut's two ends, moved by (2 − √2) × an inset so a border's
  inner edge stays at 45°. No shader rounds a corner itself.

- The renderer suite draws a box of each shape in a scene of its own and
  reads pixels near each's top-left and bottom-right corners that tell
  the three apart, a shape the renderer lacks checked as round; a
  renderer that draws every corner round fails it. sokol passes it in
  every target; WebGL's laid-out fans are checked by test. Six scenes
  overflowed the suite's frame time on `x86-linux`, now in `u64`.

- `hosts/web`'s `DemoUi` and `PageRenderer` carry the WebGL renderer's
  shapes, as they carry its commands; `test-draw` and `test-demo` pass.

- Instruction counts against `f6051f4`, with no shapes declared, each
  growth the clamp and shape test on corners, or the new byte a declared
  decoration stores:

  | Row | Growth |
  |---|---|
  | 3000 cells, tooltip first / last, endFrame | +0.76% / +0.78% |
  | documents view, endFrame | +0.38% |
  | 4096 boxes, depth 8, declare | +0.35% |
  | 4000 children of one parent, endFrame | +0.12% |
  | 4096 interactive boxes, declare / pressed / clicked | +0.12% to +0.14% |
  | 4096 boxes, depth 8, endFrame; static-styled, endFrame | +0.08% |
  | 4096 interactive boxes, endFrame (all three) | +0.05% |
  | 1000 labels, rendered, endFrame | +0.01% |

  Without the square-corner test the cells rows grew 4.1% and 4.2%. The
  owner accepted this growth over compiling the clamp and the report out
  of a context that declares only `round` (`roadmap/decisions.md`), and
  the *Done when* now asks for counts within CI's 2% gate.

## 11-polish:17-nested-corners — Nested corners

A child's corners that follow its parent's at the child's own inset,
resolved where both boxes are known.

**Grounding** (at `3f4ff58`). The sokol renderer already insets a
border's inner edge by the concentric rule: its inner radius is the
outer one less the larger of the two adjacent border widths
(`renderers/sokol/src/renderer.zig:844-847`). Emission knows an
element's bounds and its parent's as it walks the tree in pre-order
(`core/src/emission.zig:388`, `cornerRadiusOf`), so a parent's resolved
radius is known before its children are emitted.

**Plan.**

1. `Decoration.nested_corners: ?NestedCorners`, behind
   `Features.nested_corners`.
2. At emission, each corner's radius is the parent's, less the child's
   distance from that corner of the parent along the farther axis, by
   the family's rule of SPEC.md §18.7. A parent that is itself nested
   resolves first.
3. Below `NestedCorners.minimum`, the corner keeps the minimum. A corner
   farther from the parent's than the parent's radius takes the minimum
   too.

**Done when.** Core's tests: a card of radius 16 and padding 6 gives its
filling child radius 10; a child that touches only the card's top edge
follows only the top corners; a chamfer nests by `(2 − √2)·d`; a
three-deep nesting resolves; counts are unchanged with the feature off.

**Spec.** §4, §10.1, §18.7.

**Status.** Done:

- `zui.NestedCorners { minimum = 0 }` and `Features.nested_corners`.
  `Decoration.nested_corners` is `?NestedCorners` with the feature on.
  Off, it is a one-tag enum of no bytes, so `zui.Decoration` stays 52
  bytes, which a test asserts, and `Ui.Decoration` is `zui.Decoration`.
  `DecorationWith` takes the feature as its third parameter.
- The parent is the nearest ancestor with a decoration, so a row or
  column that only lays children out is passed over. An element with no
  decorated ancestor sits in the window's square corners and takes
  `minimum`. The family is the child's own `corner_shape`.
- Emission keeps the drawn radius of each decorated element as it enters
  it, already clamped to the snapped bounds, in `drawn_corner_radii`.
  That array is in the context's one reservation and has `max_elements`
  entries with the feature on and none with it off. A nested element
  walks up `Frame.parent` to its decorated ancestor and reads that
  radius, which the pre-order walk has already written. The background,
  material, shadow, gradient, blur and border all read the resolved
  radius, and the existing clamp and lowering then apply.
- A declaration in a context without the feature fails with
  `"zui: Decoration.nested_corners needs Config.features.nested_corners = true"`.
  A field's coercion can raise no `@compileError`, so the message is the
  name of the field's zero-size type, and it appears inside Zig's own
  "does not support struct initialization syntax" error. Its case,
  `nested_corners_without_feature`, matches it with the `/?/` wildcard,
  since the matcher compares line endings.
- Core's tests (`core/src/tests/corners.zig`) cover:
  - radius 16 and padding 6 give 10;
  - a child touching only the top edge gets 10 at the top and its
    `minimum` 2 at the bottom;
  - a chamfer gets 16 − (2 − √2)·6;
  - three levels with an undecorated wrapper give 16, 12, 8;
  - `minimum` applies below it, past the parent's radius, and with no
    decorated ancestor;
  - a border and a shadow follow too. `core/tests/instantiate.zig` nests
    one in a context with every command and materials.
- Instruction counts against `6accded`, with the feature off: every one
  of the 175 rows, misses included, +0.00%.
- Known issue for `11-polish:19-default-design`: with the feature on,
  `Ui.Decoration` is the context's own type, as it is with materials, so
  a `zui.Decoration` such as `tokens.look(...).decoration` cannot be
  assigned to it without being copied field by field (SPEC.md §18.7's
  example shows the copy).

## 11-polish:18-system-accent — The system's accent color

`Environment.accent`, reported by each host, so a design follows the
user's accent.

**Grounding** (at `f31e1ef`). The Linux host's portal settings carry
`accent-color` as `(ddd)`, and the host passes it over: its reader takes
only `u` values (`hosts/native/linux/desktop_bus.zig:299-313`), as its
test shows (`:366-399`). Windows reports its accent through `UISettings`
and `DwmGetColorizationColor`; the web host can read the page's
`AccentColor` system color.

**Plan.** `Environment.accent: ?Color` and its `EnvironmentChange`; the
Windows, Linux and web hosts report it; the host suite checks that a
change reaches the environment; `zui_design.Preferences` takes it as the
accent seed unless the application overrides it.

**Done when.** Core's tests; each host's tests and suite; the Linux host
reports the portal's accent; the Windows host's is waiting on CI if it
cannot be run here.

**Spec.** §7.2, §18.3.

**Status.** Done:

- `zui.Environment.accent: ?zui.Color`, null where the system has none,
  and `EnvironmentChange.accent`, which `Context` applies as every other
  field (`core/src/input.zig`); `core/zui_wire/tests.zig` round-trips
  it. SPEC.md §7.2 and §18.3 already named it.
- The host suite: `expectPostedEvents`, which `expectHostConforms` and
  `expectSteppedHostConforms` run, posts an accent change of `#1f7a5c`
  after the move and expects it in order. A harness that cannot deliver
  one returns false from `post`, as the raylib harness does.
  `expectPushedHostConforms` posts no events, so the web host's accent
  is held by its own tests and `test-host`.
- Linux: the portal's `accent-color` `(ddd)` is read (`dbus.Reader`
  gained `double`) into `DesktopSettings.accent`, an out-of-range
  channel as null, and reported through `ReportedEnvironment` on Wayland
  and X11 alike, so the first record carries 9 environment changes
  beside focus. Tests: the portal's answer and a change, unset
  `(-1, -1, -1)` and a channel of 2 as null (`desktop_bus.zig`); set,
  repeated (nothing sent), changed and unset on Wayland, set and unset
  on X11; both harnesses post the suite's accent through
  `onDesktopReport`. 88 of 89 conformance tests pass on each backend
  (the opt-in shown window skips), in Debug and ReleaseSafe.
- Windows: `DwmGetColorizationColor`'s color, opaque, at the first
  record and again on `WM_DWMCOLORIZATIONCOLORCHANGED`, null when it
  fails; `Host.forced_accent` stands in for the user's in tests. The
  harness posts the suite's accent by setting it and sending the
  message, and a test checks the first record, a change and a repeat
  that sends nothing. Run natively on Windows 11 on 2026-11-23, at
  `556822f`: `hosts/native/`'s `zig build test --summary all` passes 78
  of 78 tests in Debug and ReleaseSafe, among them the host suite on
  both windows and "the accent is reported at the first poll, and again
  when the colorization changes", and `check` passes for
  `x86_64-windows` and `aarch64-windows`.
- Web: `page_environment.mjs` reads the `AccentColor` system color from
  a hidden element's computed `color` as `#rrggbb` (`"none"` where
  `CSS.supports` does not know it) at the start, and again when the
  color scheme or forced colors change, since no event tells of the
  accent alone. `PageEnvironment.accent` parses it; native tests cover a
  change, an unset accent and five malformed values. `test-host` checks
  the page read a color (headless Chromium gives `#0075ff`) and that it
  reached the worker in its first settings.
- `zui_design.Preferences.from` takes `choices.accent` orelse
  `environment.accent`; two tests at the end of
  `core/zui_design/tests.zig`.
- Instruction counts against `f31e1ef`: every one of the 35 instruction
  rows +0.00%.
- Known flake, not this item's: `x11_conformance`'s INCR clipboard test
  failed 1 of 7 ReleaseSafe runs here while other builds loaded the
  machine (the text read back wrong), and passed 3 of 3 on `f31e1ef`;
  the change touches no clipboard code.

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

## 11-polish:20-appearance-audit — The appearance audit

Checks of a finished frame's commands, which catch what the declarations
cannot: custom drawing and colors declared `.unchecked`.

**Grounding** (at `3f4ff58`). A frame's commands are in paint order
(SPEC.md §13.2), so the rectangle beneath a text command is found by
walking back. The terminal tour already fails on text cut short
(`renderers/terminal/examples/tour.zig:40`). Hit regions and semantics
are kept beside the frame (SPEC.md §13.4, §13.5).

**Plan.** `zui_design.audit(Ui, frame, tokens, options) Findings`, into
room the caller gives: text contrast against what is painted beneath,
focus ring contrast, hit target size, text cut short, overlapping
controls, and each `zuiDistinguish` pair under every color vision
simulation. Each finding names its element, its check and the measured
value.

**Done when.** `zui_design`'s tests: a scene with one fault of each kind
reports exactly those; the tour's every screen audits clean, or each
finding is an item.

**Waits for** `11-polish:14-zui-design`.

**Spec.** §18.8.

**Status.** Done. `core/zui_design/audit.zig`:
`zui_design.audit(frame, options, room) Findings` checks a finished
frame into the caller's room, allocating nothing, keeping what fits and
counting the dropped, as `Repairs` does. A `Finding` names its element,
the index `Frame.inspect` takes, and its id hash, its check
(`AuditCheck`), and in `Measured` the value with its target: a contrast
with the two colors measured, a size and the floor, a line's width and
how much of it shows, the other control and the overlap. Text is
measured at the middle of each line against the topmost rectangle,
border band or gradient painted there, found by walking back through the
commands with their clips and blending translucent fills, over
`AuditOptions.page_background`; text over an image, a material or a
custom command, or inside a transform, is not measured, nor is a
disabled element's. `title` size and up takes a new tier,
`Tier.large_text` (Lc 60 and 3:1). A focus ring is a border in
`AuditOptions.focus_ring_color`, since the frame does not record focus,
measured just outside and just inside it. A target is every interactive,
enabled, visible element against the floor; text is cut short when a
line runs past its clip's side, where no enclosing clip scrolls
sideways; two controls overlap when their visible areas, inside every
clip around them, meet by more than half a unit, in one floating layer,
neither inside the other.
`auditDistinguished(tokens, components, *Findings)` checks
`zuiDistinguish` pairs in the colors `tokens.look` gives, with a chosen
accent and color vision. `AuditOptions.fromTokens` takes the page, the
focus color, the floor and the title size from tokens. An element
without an id is found by searching from the last one found, since
commands come nearly in declaration order. Eight tests in
`core/zui_design/audit_tests.zig`: one fault of each kind found exactly,
naming its element and value; a clean scene clean; room for 2 of 5
keeping the first and dropping 3; checks turned off; a translucent fill
blended; a disabled control's text skipped; large text's target;
distinguish pairs, with a cue and apart; `fromTokens`.
`core/tests/instantiate.zig` runs both audits.

The tour's test audits every screen in light and dark, settled, with Tab
pressed so a control shows its ring: 2,418 findings, none dropped in a
room of 1,024. 2,350 are text contrast in the tour's palette, which
moves to tokens in `11-polish:19-default-design`, whose Grounding and
Done when now carry them; 2 are the focus ring on the checked `1 Hz`
box, `11-polish:25-focus-ring-on-fills`; 66 are 33 targets below 24
units in each theme, `11-polish:26-small-targets`. Nothing is cut short
and no controls overlap. The test classifies each finding by check and
by the palette entry its text is drawn in, or the screen of its target,
and fails on a finding it cannot classify and on a recorded cause no
longer found. The harness had shown the light overview in dark: the tour
asks for dark when it starts, and that came after the requested theme in
the first frame, so the harness now draws a frame before it asks. In
ReleaseFast an audit of a tour screen takes 53 µs (Time Machine, 306
commands) to 680 µs (Break It, 2,546 commands), and 1.6 ms for Clickable
Chaos, whose 800 elements are mostly controls the overlap check pairs,
measured while other builds shared the machine.

## 11-polish:21-permutations — Every permutation of a component

The axes a component is seen under, at the levels a person can review,
each permutation with a stable key and a hash of its commands.

**Grounding** (at `3f4ff58`). `zui_testing.Driver`
(`core/zui_testing/zui_testing.zig:71`) runs complete frames headlessly,
and its snapshot writes one line per command (`:441`). The tour already
declares every screen on renderers that draw every optional command and
none (`apps/tour/src/tests.zig`).

**Plan.** In `zui_design`: `Axes`, the axes of SPEC.md §18.8;
`Permutations(level)`, at `glance`, `sweep`, `pairs` (a covering array
built at comptime) and `full`; the `zuiPreviews` contract for a
component's content fixtures; and `PermutationKey` with a command hash
that is identical in Debug and release builds.

**Done when.** `zui_design`'s tests: every pair of axis values appears
in `pairs`; the same declaration hashes the same on every target `check`
builds; a change of one color changes only the hashes of permutations
that draw it.

**Waits for** `11-polish:13-design-vocabulary`.

**Spec.** §18.8.

**Status.** Done. `core/zui_design/permutations.zig`: `Axes`, one value
of each of SPEC.md §18.8's axes but the content, the user's defaults
unless set, with `preferences(base)` for `resolve` and
`environmentChanges()`, the five changes that set theme, contrast, text
scale, reduced transparency and direction, for a frame's events; the
`WidgetState` is `axes.state`, for `tokens.look`. `TextScale` names 1,
1.5 and 2 as `100%`, `150%` and `200%`. `Permutations(Component, level)`
gives `count`, `at(index)`, `preview(permutation)`, `previewName` and
`key`, the content axis from the component's `zuiPreviews`. `glance` is
the defaults, dark, dark at high contrast, compact at 200% and all of
them right to left, with each further preview at the defaults and at
every extreme: 5, and 9 with three previews. `sweep` is the defaults and
then each axis's other values: 19, and 21 with three previews. `pairs`
is a covering array of strength 2, made at comptime by a greedy
construction (each row from the first pair still uncovered, every other
axis given the value covering most new pairs): 27 for a component with
no previews, 28 with three and 27 with two, against a floor of 25, the
two five-value axes' product; SPEC.md §18.8's range for it now starts at
25, and its glance row says what glance is. `full` decodes an index into
every axis, 10,800 permutations without previews and 32,400 with three.
`zuiPreviews` is checked by `zui.checkPreviews` in
`core/src/contracts.zig`, a struct literal of named previews of one
type, pinned by `previews_of_two_types`. `PermutationKey` formats as
`component/preview/theme=dark,contrast=high,…`, every axis in order, and
parses back, refusing a malformed key, an unknown axis or value, a
repeated axis and a missing one. `hashCommands` hashes each command's
fields in order with Wyhash, integers little-endian at whole-byte
widths, floats by their bits with `-0` as `0` and every NaN as one,
enums and union tags by name, text by length and bytes, and refuses at
compile time any pointer but text; it runs at comptime. Nine tests in
`core/zui_design/permutations_tests.zig`: every pair of axis values in
`pairs` for three components; glance, sweep and full; keys; axes as
preferences; a fixed declaration hashing to one constant, which passes
natively, on `x86-linux`, in all three modes, and on big-endian
`powerpc-linux` under `qemu-ppc-static` (all 60 of `zui_design`'s tests
pass there); `-0` and NaN; and a swatch that draws `danger` only when
pressed, whose sweep permutations change hash when `danger` changes
exactly where the state is `pressed`. `core/tests/instantiate.zig`
hashes `zuiCheckFrame`'s frame, whose commands carry images and custom
data, and round-trips a key of a component with previews. In ReleaseFast
a hash takes about 35 ns a command (6 µs for 171 commands, three runs,
while other builds shared the machine).

## 11-polish:22-appearance-review — The appearance review

A person steps through the permutations, answers yes or no with an
optional remark, and gets a report of what needs work.

**Grounding** (at `3f4ff58`). The tour is one app over any host,
renderer and font system (`apps/tour/src/tour.zig`), run natively and in
a browser; the raylib renderer takes screenshots
(`renderers/raylib/examples/tour.zig`).

**Plan.**

1. `apps/review/`, the module `zui_review`: an app over the
   application's components that shows each permutation of a level with
   its axis values and the audit's findings; **Y**, **N** and **R** (a
   remark, with a region dragged over the part it is about); arrows
   step, `[` and `]` move between axes.
2. Verdicts in a ZON file in the application's repository, keyed by
   `PermutationKey` and holding the command hash; a verdict whose hash
   no longer matches is stale and asked again.
3. The report, in Markdown and as an HTML page with an image of each
   permutation, grouped by component, then by the axis that brings the
   trouble, with the token or part to change where it can be told.
4. A build step that fails on a permutation that is stale, flagged, or
   failing the audit, for CI.

**Done when.** The review app's headless test steps a scripted session
of verdicts, writes them, changes one token, and finds exactly the
permutations it touched stale; the report of that session is pinned as a
golden; the raylib and web builds open it.

**Waits for** `11-polish:20-appearance-audit`,
`11-polish:21-permutations`.

**Spec.** §18.8.

**Status.** Done. `apps/review/`, the module `zui_review`:
`App(.{ .Host, .Renderer, .Text, .renderer_name })` over
`Config.components`, by default every `zui_widgets` and
`zui_widgets_data` preview (44 components, 378 permutations at
`glance`), at `Config.level`. `Catalog` lays the components'
permutations end to end. `Examination` declares each alone on a 560×400
stage, in a context of its own for `ExaminedRenderer`, which draws every
optional command on the pixel grid, so a hash does not depend on the
renderer that shows it: styled by the design resolved for its axes, in
their environment with reduced motion, for three frames after three
empty ones that clear what the permutation before left; it hashes the
last with `hashCommands` and audits it with `audit`, keeping each
finding with the color roles its two colors are drawn in.
`PermutationSkin` styles every part in the permutation's `WidgetState`.
The window shows the permutation under the cursor on its own stage, in
its environment, with its axes, verdict and findings, the review's own
text in the default look and left to right. `Session` holds the keys:
**Y**, **N**, **R** with a region dragged over the stage, Left and
Right, `[` and `]` choosing the component or an axis, Up and Down to the
nearest permutation with that axis's next value; Y and N move on to the
next permutation stale or unanswered. `Verdicts` keeps them sorted by
key in room given at `init`, reads the ZON file through
`std.zig.Tokenizer` without allocating, keeping the verdicts before a
problem and naming its line and column, and counts verdicts past the
room, keys too long and remarks cut. The report, `writeMarkdown` and
`writeHtml`, groups by component and then by the axes away from the
defaults, lists a permutation unless it is accepted and its defaults
find the same, each with its image, `images/<key hash>.png`, and names
the roles to change; `writeCheck` lists each permutation stale,
unanswered, flagged or failing the audit. The module reads and writes no
file: `renderers/raylib/`'s `review` target reads and writes
`--verdicts`, writes `--report` and saves `--images` by screenshot (378
in about a minute), and `hosts/web/`'s `review` writes the review's
page, `web/review.html`, whose verdicts last while it is open.
`zig build check-verdicts -- <file>`, from `apps/review/`, examines
zui's widgets against a verdict file and fails on any that needs work;
`tools/check_verdicts.zig` is the step an application copies. CI tests
`apps/review/` as a pure package, its snapshots on Windows and macOS,
and opens the review in the raylib display job; `test-host` opens it in
headless Chromium.

Eight tests in `apps/review/src/tests.zig`. The scripted session runs
through the review's own `zuiRecord`, `zuiDeclare` and `zuiObserve` on a
renderer that draws nothing, over Button, Chip, Divider and a fine print
in a fixed gray: it accepts 44 permutations, flags one and remarks on
another over a region dragged on the stage, writes the verdict file and
reads it back to the same bytes, then changes `shapes.chip` to `smooth`
and finds stale exactly the Chip's 9 permutations, each one whose hash
moved; the verdict file and the report in Markdown and HTML equal
`snapshots/` in Debug, ReleaseSafe and ReleaseFast, and `writeCheck`
fails it. Others: a stale permutation asked and accepted; the brackets
and arrows; a remark typed and dropped; every permutation hashing the
same when examined twice; verdicts past the room and a long remark cut
at a character; a malformed file's verdicts kept and its problem placed;
the flags. The `test` step also runs `check-verdicts` on an empty
verdict file, which must fail, and three compile errors. Examining all
378 permutations, 2,268 frames, took 24 ms in ReleaseFast and 164 ms in
Debug (`check-verdicts`' run, while other builds shared the machine). Of
zui's widgets only the table fails the audit, its text cut short at
compact and 200% in 4 permutations. Images come from raylib by
screenshot until `17-draw:03-cpu-reference`; a permutation's state does
not draw what a widget draws only while focused or hovered; and SPEC.md
§19.11 still gives the verdict file and report to `zui_design`;
ARCHITECTURE.md §7 records each.

## 11-polish:23-design-workbench — The design workbench

One component, live, in a grid of its glance permutations, restyled as
its design file is saved, with a badge on the moment a check fails.

**Grounding** (at `c63c895`). Editing a theme file restyles a running
window within 4 ms through the host's file watch (stage 5);
`zui_debug`'s inspector reloads its theme the same way
(`core/zui_debug/zui_debug.zig:537`, `loadTheme`). A host offers the
watch as `zuiFileWatch`, which `zui_app.ServicesOf(Host).has_file_watch`
guards (`core/zui_app/zui_app.zig:203`); raylib's host has none.

**Plan.** A mode of the review app: the glance permutations of the
component under work, the design read from a watched ZON file, the audit
run on every frame that changes, and `zig build --watch` for code.

**Done when.** Saving a design file restyles every permutation in the
grid within 50 ms of the save on this machine; a change that fails a
check shows its badge in the same frame.

**Waits for** `11-polish:22-appearance-review`.

**Spec.** §18.8.

**Status.** Done. `zui_review`'s workbench,
`Options.workbench_component` (`--workbench <name>`, a component's type
name or its last part): the component's glance permutations in a grid,
each examined as the review examines it, hashed and audited, and drawn
by `zui_draw`'s CPU reference into an image of its own at the scale the
grid shows it, through scene builders of its own, eight drawing at once
on the app's `Io` while the examination goes on; the target shows them
as images. A badge on each permutation the audit finds fault with names
the checks, in the frame that shows the restyle. A design file is ZON
that sets any field of `zui.design.Design` but its name, each struct and
table in part, over `Config.design`; `readDesign` reads it through
`std.zig.Tokenizer`, allocating nothing, and a file that is not one
keeps the last good design, the workbench showing its line, column and
what was expected. The module reads no file: `App.loadDesign(bytes)`
restyles, and `designCheckDue` says when to look, once after each change
on a host with a file watch, which the review starts on the design
file's directory, and every frame, at most 10 ms apart, on one without.
Raylib's `review` target reads `--design <path>` when its modification
time moves, uploads the images as textures, and
`--measure-restyle <count>` saves the file by renaming a new one into
place, alternating two neutrals, each restyling every permutation, and
prints how long each save took to reach the end of the frame that showed
it. On this machine, with `--workbench Button` (19 permutations) in a
hidden window: in Debug, median 19.9 ms and slowest 20.6 ms over 40
saves (20.5 and 23.2 over 100), the restyle itself at most 13.1 ms; in
ReleaseFast, median 9.7 ms and slowest 10.1 ms, the restyle 2.4 ms. Each
look waits up to the 10 ms between frames, so the measurement includes
the most of it. Drawn at full size, one image at a time, a restyle took
150 ms in ReleaseFast. The tests drive the workbench through a host
whose file watch the test publishes into: a save of the design file
restyles every permutation (each image changes) and wakes the loop; a
design that sets 90-unit body text fails `text_contrast` and
`text_cut_short` in some permutations and the next frame badges exactly
those; a malformed file keeps the images and names line 2, column 27;
`readDesign` sets nested fields, tables and optionals and names what it
expected.

## 11-polish:24-the-tour — The tour, redone

Taken out of the queue at the owner's request.

**Grounding.** The tour had twelve screens, one per feature
(`apps/tour/src/screens/` at f6051f4), which the owner found too wacky
to show zui in its best light, and a Classic screen that declared
`zui_showcase`.

**Plan.** Replace every screen with four lanes: an overview; Harbor, an
operations console that uses every feature with restraint, and its
X-ray, the same console with nodes that explain each feature with live
proof; field cases, each a real problem solved plainly; and spectacles,
each one claim proved live. Use what zui does today, and leave what it
cannot do yet to later items.

**Done when:** every screen declares within its limits and fits the
default window in pixels and in cells; the tour's cycle, the terminal's
`--every-screen` dump, `test-demo`, `test-draw`, `test-input` and
`test-site` pass; and the tour idles on its first screen.

**Spec.** §6.6, §6.8, §8, §11, §13.5, §14, §17.2, §18, §19.

**Status.** Done: fourteen screens in four lanes, described in
`apps/tour/README.md`. On raylib the overview idles at 0.055% of one
core with 1 frame in 10 s, and on the Linux host at 0.046%. Not shown
yet: HDR white in the Light Lab, since the tour's `Ui` declares
`zui.Color`; wheel zoom in the Gesture Arena, since `Manipulation` does
not say a wheel moved it; custom semantic actions on Kanban's cards,
which zui lacks. Break It keeps its render-command load below the limit
until the emitter keeps room for open clips (ARCHITECTURE.md §7). Since
`11-polish:16-corner-shapes`, cards and Harbor's panels declare
continuous corners, which the raylib and terminal tours draw round and
report; Harbor's X-ray has a fourteenth node for them, and the Light Lab
shows all three shapes. The tour's palette moves to `zui_design`'s
tokens in `11-polish:19-default-design`.

## 11-polish:25-focus-ring-on-fills — A focus ring that shows on a filled control

The focus ring stands apart from the control it rings and from what is
around it, also on a control filled with the accent.

**Grounding** (at `3f8357f`). `11-polish:20-appearance-audit` found the
ring of the tour header's checked `1 Hz` checkbox
(`apps/tour/src/tour.zig:285`, `widgets.checkbox`) at Lc 0 and 1:1 in
light and Lc 16 and 1.48:1 in dark, against the non-text target of Lc 45
and 3:1: the box is drawn in `accent` (`checkbox_box_checked`,
`core/zui_widgets/zui_widgets.zig:419`), and the ring, the `focus` role,
lay on that fill. `Tokens.lookIn` (`core/src/design.zig:581-587`) drew
the ring as the part's own border, `focus_ring_width` wide, inside its
fill; `focus_ring_offset` was resolved
(`core/zui_design/zui_design.zig:170`, 2 units) but nothing read it.
`zui_widgets.DesignSkin` copies that border into `Style.focus_ring`
(`core/zui_widgets/zui_widgets.zig:312`), which `decorationOf` (:1078)
draws in place of `border` while the control is focused. The audit
(`core/zui_design/audit.zig:228-236`) measures a border in the focus
color 1 unit outside and 1 unit inside its command's bounds. No
decoration drew outside its element without taking space: a shadow with
spread is an optional command, which the terminal does not draw, and one
per element, so it has no gap; a floating element cannot be sized to its
parent plus a margin (`core/src/layout.zig:471-486`); and a ring that
touches the fill cannot be recolored to clear both neighbours, since
light's accent (#2f62e9) is about Lc 70 from white and black on it only
about Lc 25.

**Plan.** Draw the ring outside a filled control, with a gap in the
surface's color, or give `focus` a color apart from `accent` in both
themes; take whichever keeps the ring Lc 45 and 3:1 from both its
neighbors in light, dark and high contrast.

**Done when.** The tour's test no longer expects a `focus_ring_contrast`
finding, in light or dark; `test-all`, `check-all`.

**Spec.** §18.2, §18.4.

**Status.** Done in one commit, with the offset ring, the owner's choice
over a floating ring sized from the last frame or a shadow. `zui.Border`
gains `offset`: above zero, the outline is drawn that far outside its
element, as the same `border` command with its bounds grown by the
offset and the width on each side and each rounded corner's radius by
the same, so the ring stays concentric, and a square corner stays
square. It takes no space and changes neither layout nor hit testing; an
offset of zero emits the command as before. This had to be in core, not
a module: nothing in the public API draws outside an element without
taking space, in every renderer, with a gap. `Tokens.lookIn` gives the
focus ring `focus_ring_offset`, so the default design's ring is 2 wide,
2 out from the part, with the surface between, as the approved spec
draws it; the audit then measures it against the gap and what lies
outside, both the surface around the control. A ring at the edge of a
clipping parent, or of an element that clips its own children, is cut
off by that clip. The ring still replaces the part's outline while
focused, so an unchecked box or a slider's thumb shows its ring and not
its outline. `zui.Decoration` grows from 52 to 56 bytes. The tour's test
no longer expects a `focus_ring_contrast` finding in light or dark; it
finds only the 32 targets of `11-polish:26-small-targets` in each.
`core/src/tests/borders.zig` pins a border without an offset, one with
an offset and rounded, clamped and square corners, and the element's own
commands left in place. Every widget still passes the audit in all four
schemes and three densities, and a new test in
`core/zui_widgets/tests.zig` focuses each control in turn, the
disclosure, every button variant, the checked and unchecked boxes and
the dropdown, and finds one ring and no `focus_ring_contrast` finding in
every scheme. It leaves out two things that focusing them found, which
were there before this item and are not the ring on a fill: the slider's
thumb, whose ring crosses the `accent` track on either side of it (Lc 0
in light and light high contrast, Lc 31 in dark), as the ring drawn
inside the thumb did; and the focused dropdown's `v`, `on_surface_muted`
on the focused layer of `surface_sunken`, Lc 65 in light and 88 in light
high contrast, below text's 75 and 90. Neither has an item yet.
`counts -- --compare` against `3f8357f`: instructions unchanged in every
scenario but `documents view` endFrame (+0.02%), the `3000 cells`
endFrames (+10 instructions) and `1000 labels, rendered` endFrame
(+0.01%). Passing: core's `test` in all three modes, `check` for
`wasm32-freestanding` and `powerpc-linux`, `test -Dtarget=x86-linux`;
`apps/tour`'s `test` in all three modes, `check` and
`check -Dtarget=x86_64-windows`; the raylib renderer's
`tour -- --hidden --frames 600 --cycle 50` (`diagnostics ok: true`) and
screenshots of Clickable Chaos, Kanban and Preferences, in which nothing
is focused, since the screenshot flag cannot focus a control; the
terminal renderer's `tour -- --dump --every-screen`; `hosts/web`'s
`test-demo`; `test-all` and `check-all`. `hosts/web`'s `test-draw` fails
on one frame, Clickable Chaos's turned cards
(`10-reach:09-turned-edges-agree`), with no focus ring in it.

## 11-polish:26-small-targets — Targets of at least 24 units in the tour

Every control the tour declares can be hit at the floor of SPEC.md
§18.5.

**Grounding** (at `b3399bb`). The tour's audit test finds 32 interactive
elements under the 24-unit floor, in light and in dark alike: X-ray's
fourteen numbered markers, `1` to `14`, 14 to 20 units wide and 18 tall
(`apps/tour/src/screens/harbor.zig:1204`); Photo Cull's scroll track, 10
units wide (`apps/tour/src/screens/photo_cull.zig:617`); Log Tail's
level chips, `DEBUG`, `INFO`, `WARN` and `ERROR`, 23 tall
(`apps/tour/src/screens/log_tail.zig:331`); Settings Form's text scale
choices, `100%`, `150%` and `200%`, 21 tall
(`apps/tour/src/screens/settings_form.zig:365`); and One Declaration's
`Autopay` and `Email receipts` toggles, 18 tall in four of its variants
and 13 in the compact one
(`apps/tour/src/screens/one_declaration.zig:236`). Its `Pay $786.00`
button, 22 tall at `8a8507e`, takes the tokens' control height since
`11-polish:19-default-design` and passes. The audit measures an
interactive element's own rectangle and compares overlaps only within
one floating layer, skipping an element's descendants
(`core/zui_design/audit.zig:372`, `:434`), so a transparent interactive
parent padded around a drawn child counts at the parent's size.

**Plan.** Raise each to the floor, by its height or by padding a hit
area around what it draws, so the look need not grow.

**Done when.** The tour's test no longer expects a `target_size`
finding, in light or dark; `test-all`, `check-all`.

**Spec.** §18.5.

**Status.** Done. Every target in the tour is at least the tokens'
pointer floor, `target_floors.get(.pointer)`, 24 units with a mouse.
Where growing the drawn element would change the design, a transparent
interactive parent is padded around it: X-ray's numbered nodes are a
24-unit hit area around the 18-unit dot, which keeps its size and
position, and the feature card attaches to the dot, so it opens where it
did; Photo Cull's scroll track is a 24-unit hit area that runs to the
panel's edge, taking the panel's right padding and the gap before it, so
the 10-unit track draws where it did and the grid is 6 units narrower,
still six columns in the default window. Where the element was within a
few units of the floor, it grows: Log Tail's level chips by 1 unit,
Settings Form's text scale choices by 3, and One Declaration's toggle
rows to 24 in the four variants where they were 18 and the compact one
where they were 13, the gap between the two toggles giving back what
they grew, so the tracks keep their spacing and each invoice is 6 units
taller (18 in compact). Raylib screenshots of `x_ray`, `photo_cull`,
`log_tail`, `settings_form` and `one_declaration` before and after:
X-ray and Photo Culling draw the same, the others differ only by those
heights; the 150% variant of One Declaration, pushed down 6 units by the
taller row above it, now scrolls its card's last 6 units of padding. The
tour's audit test expects a clean audit in light and dark, from 32
target findings in each; its expected-cause list is gone. No overlap
finding appeared: X-ray's nodes each float on a layer of their own.
Passing: `apps/tour` `test` in all three modes, `check` and
`check -Dtarget=x86_64-windows`; the raylib tour's cycle (600 frames,
`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`); the
terminal's `tour -- --dump --every-screen`; `hosts/web`'s `test-demo`
and `test-draw` on the NVIDIA GPU, every frame matching; `test-all` and
`check-all`.

## 11-polish:27-essential-inputs — Essential inputs

The inputs a consumer app reaches for first, and the rest of the
existing widgets' specs: D4 of the default design's plan.

**Grounding** (at `cddd4a1`). `zui_widgets` declares `label`,
`mutedLabel`, `labeledRow`, `disclosure`, `button`, `checkbox`, `lasso`,
`slider`, `textField` and `dropdown` in `Widgets(Ui, Skin)`
(`core/zui_widgets/zui_widgets.zig:848`), styled by `DesignSkin`
(`:321`) through one component, `Designed` (`:567`), whose `Part`s map
from `zui_widgets.Part` (`:103`). A button takes a `ButtonVariant`
(`:798`) but no size or icon. Its specs are the entries `radio_group`,
`segmented_control`, `number_stepper`, `search_field`, `icon_button`,
`link`, `chip` and `toggle` of `components` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`, and,
for the existing widgets, `button`, `text_field`, `label`,
`labeled_row`, `slider`, `dropdown` and `disclosure`.

**Plan.**

1. New widgets: `radioGroup` and `segmented` over an enum,
   `numberStepper` over any integer or float, `searchField` with its
   shortcut hint, `iconButton` with a required accessible label, `link`,
   which returns true when activated and leaves opening the URL to the
   application's `open_url` service, `chip` (selectable or closable) and
   `toggle`.
2. The existing widgets' remaining spec: `button`'s `size` (a
   `ControlSize`) and `leading_icon`; `textField`'s `label`, `help`,
   `error`, `leading_icon` and `trailing`; `label`'s type role and tone
   (`default`, `muted`, `accent`); `labeledRow`'s description and its
   divider, rows on one card; the slider's value bubble while dragging
   and its ticks; the dropdown's check on the selected option; the
   disclosure's chevron, turning with `motion.disclosure`.
3. Motion from `Tokens.motion`: the press scale, the toggle's spring,
   the checkbox's check.
4. Icons from `Tokens.icon`: a component asked for an icon under a
   design without an icon font draws none and counts it in
   `Diagnostics`.

**Done when.** The components' common Done when (*The design system*).

**Waits for** `11-polish:19-default-design`, `11-polish:07-zui-icons`,
`11-polish:36-motion-in-core`.

**Spec.** §18, §19.2.

**Status.** Done, in one commit rather than two slices, since the new
widgets' parts and the existing ones' share the every-part test.
`Widgets(Ui, Skin)` in `core/zui_widgets/zui_widgets.zig` gains
`radioGroup` and `segmented` over any enum (the arrow keys move the
choice and the focus with it, only the chosen option in the Tab order;
the segmented thumb slides through `Tokens.motion.toggle`, a separator
between two unselected segments), `numberStepper` over any integer or
float (− and + buttons disabled at each limit, Up and Down, typed digits
replacing the value, a sideways drag of the value scrubbing a step per 4
units), `searchField` (its search icon, its shortcut while empty and
unfocused, a clear button while it has text; Escape clears it and a
second Escape leaves it), `iconButton` (a required accessible label;
`tertiary`, `filled` and `tonal`), `link` (true when followed, its URL
in its semantics, the underline at 40% until hovered), `chip`
(selectable, its check growing in through `motion.check`, or closable by
its button, Delete, Backspace or `dismiss`) and `toggle` (the thumb
springing through `motion.toggle`, widening by 4 while pressed). The
existing widgets gain the rest of their specs: `button`'s `size` (a
`ControlSize`, read from the new `control_small`, `control_medium` and
`control_large` parts, a fitted button at least twice as wide as tall)
and `leading_icon`, and its press to `motion.press_scale`; `textField`'s
`show_label`, `help`, `error_message` (a 2-unit `danger` outline),
`leading_icon` and `trailing`; `labelWith`, a type role and a tone
(`default`, `muted`, `accent`); `labeledRowWith`, a description and an
inset divider above the row; the slider's value bubble while dragged and
its ticks; the dropdown's check on the selected option; the disclosure's
chevron turning through `motion.disclosure` where the context draws
transforms; the checkbox's mark growing in through `motion.check`. 59
`Part` tags, each in `Designed`'s appearance and `DesignSkin`. A skin
draws icons through an optional `zuiIcon`, which `DesignSkin` answers
from `Tokens.icon` (a wrong signature is a compile error,
`skin_wrong_icon_signature`); a widget's own chevrons and close buttons
fall back to the skin's glyph, and any other icon asked for under a
design without an icon font is not drawn and is counted in the core's
new `Diagnostics.missing_icons` (through `ui.countMissingIcon()`, a byte
that keeps `Diagnostics` at 96 bytes, not a failure). `requestFocus`
takes `.none`, leaving no element focused, for the search field's second
Escape. Found on the way: the slider's focus ring now rounds the whole
slider, since round its thumb it crossed the accent track; the
dropdown's chevron and the stepper's unit turn `on_surface` while
focused or pressed, where muted text fell short of its contrast; a
checkbox drawn without a label is at least the pointer's target floor
wide. `zui_widgets.previews` gains `inputs`, each input's `zuiPreviews`
(`all` is now `containers ++ inputs`). Tested in
`core/zui_widgets/inputs_tests.zig` with `zui_testing.Driver`: every
state and key the specs list, the semantics and actions, each motion and
its landing at once under reduced motion, icons drawn from an icon font
and counted without one, and every input's `glance` permutations and
each preview in every scheme and density audited clean; `tests.zig`'s
every-part test covers the new parts, and `core/tests/instantiate.zig`
exercises each API through three skins. The tour gains a Cabin Booking
screen (`apps/tour/src/screens/cabin_booking.zig`, in the Field case
lane, after One Declaration in Ctrl+PgDn's order so no shortcut digit
moves): search and filter chips, closable place tags, a segmented
control, a radio group, a ticked budget slider, a link, steppers and
switches in settings rows on one card, an email field with help and an
error, a dropdown, a disclosure of price details and buttons of each
size. `ARCHITECTURE.md` §7 lists where the specs could not be met here:
no icon font in the tour, no spin button role or hidden cursor, the
stepper's "-" and "+", and the rest. Verified: core `test` in three
modes, `check` for `wasm32-freestanding` and `powerpc-linux`, `test` for
`x86-linux`; the tour's `test` in three modes and `check`, also for
`x86_64-windows`; raylib's tour cycle (`diagnostics ok: true`), its
screenshots of `overview`, `harbor`, `x_ray`, `log_tail`, `light_lab`,
`field_guide` and `cabin_booking`, and `--measure-idle`; the terminal's
`tour -- --dump --every-screen`; the native host's tour cycle
(`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`);
`test-all`, `check-all` and the web host's `test-demo` and `test-host`.
`counts` is +0.00% in instructions on every scenario against the parent,
none of which uses these widgets.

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

## 11-polish:29-overlays — Overlays

What floats over the page: D6 of the default design's plan.

**Grounding** (at `a77804a`). The dropdown's list (`declarePopup`,
`core/zui_widgets/zui_widgets.zig:2176`; its part's look at `:567`) is
the pattern: a backdrop attached to the root, a `floating` element
attached to its anchor, a `focus_scope`, and the `dismiss` action read
by `ui.dismissed` (`core/src/context.zig:2614`), at the `floating`
elevation. The specs are `tooltip`, `menu`, `popover`, `dialog` and
`toast` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`, with
the tooltip's delay, the toast's seconds and each overlay's greatest
width in its `metrics`.

**Plan.** `tooltip` after the hover delay, or at once on keyboard focus;
`menu` and its items (shortcuts, icons, checked and danger items), also
as a context menu at the pointer; `popover` placed below, above or
beside its anchor and flipped to stay on screen; `dialog` over the
`scrim`, at the `modal` elevation, trapping focus and returning it to
its opener; `toast`, queued, with an action, dismissed after its
seconds. Each enters and exits with `Tokens.motion`, and at once under
reduced motion.

**Done when.** The components' common Done when (*The design system*),
and focus returns to an overlay's opener when it closes.

**Waits for** `11-polish:28-containers-and-navigation`,
`11-polish:36-motion-in-core`.

**Spec.** §18, §19.2.

**Status.** Done, in one commit rather than two slices, since the
overlays share their placement, their entrance and the every-part test.
`Widgets(Ui, Skin)` in `core/zui_widgets/zui_widgets.zig` gains
`tooltip` (after 0.5 s of hover, at once within 0.3 s of another closing
and on focus not given by a press, Escape hiding it; no pointer taken;
an `iconButton` shows its label as one), `menu` and `contextMenu`, which
return a `Menu` whose `item`, `separator`, `section` and `end` declare
it (shortcuts, an icon or a check in a leading column, the danger
colors, disabled items; Up and Down wrapping past the disabled ones,
Home, End and a letter jumping to the next item it starts; Enter, Space
or a click choosing and closing; the context menu at the pointer on a
right click or a long press, at the region's center on the menu key,
flipped to fit), `popover` (below, above or beside its anchor at the
reading direction's start or end, flipped where the window has no room
and moved along the other axis to stay inside it; `pinned` keeps no
backdrop or focus scope, for `11-polish:37-tour-preferences-menu`),
`dialog` (over the `scrim` at the `modal` elevation, focusing
`initial_focus` or its close button, keeping Tab inside, `actions`
opening its trailing row; a sheet along the bottom below 600 units;
`dismissible = false` for one that must be answered) and `toasts` over a
`ToastQueue` in storage the application owns (up to three shown, the
newest in front and the older ones tucked behind, 4% smaller each where
the context draws transforms; 5 s from when each shows, paused while
hovered or its action focused; the action returns the toast's `tag`; a
full queue refuses a push). Menus, popovers and dialogs close on Escape,
a click outside and `dismiss`, and give focus back to their opener,
through the core's new `focusedId`. Each enters by sliding and growing
through `Tokens.motion`'s `popover_enter`, `dialog_enter` or
`toast_enter`, and leaves as an exit ghost through the matching exit
(`Style.exit`, from the skin), declared once more in the frame it closes
so its fade starts there; both land at once under reduced motion. A
tooltip waiting on its delay and a toast on its seconds ask only for a
frame at the deadline. Breadcrumbs past four fold their middle crumbs
into a menu. `zui.SemanticRole` gains `menu`, `menu_item`, `tooltip` and
`status`, which the Windows bridge maps to UIA's menu, menu item,
tooltip and text controls. 24 `Part` tags, each in `Designed`'s
appearance and `DesignSkin`; the greatest widths (240, 320, 360, 480,
420), the menu's least width (200), the delays and the toast's seconds
are the skin's and the module's named constants.
`zui_widgets.previews.overlays` holds each overlay's `zuiPreviews`
(`all` is `containers ++ inputs ++ overlays`). Tested in
`core/zui_widgets/overlays_tests.zig` with `zui_testing.Driver`: every
state and key the specs list, the semantics and actions, the motion and
its landing under reduced motion, the exit ghost, the timers and the
frames an idle application asks for, focus returning to each opener, the
popover flipping at each edge of the window, and every overlay's
`glance` permutations and each preview in every scheme and density
audited clean; `tests.zig`'s every-part test covers the new parts
through `EveryOverlay`, and `core/tests/instantiate.zig` exercises each
API through three skins. Found on the way: a toast's action draws its
focus ring in `on_surface_inverse`, since the `focus` ring falls short
on the inverse surface, and a tooltip's shortcut is drawn at full
`on_surface_inverse`, since 70% falls short in the light theme. The
tour's Field Guide gains a Display popover, a More menu of the section's
actions and a context menu on each guide, with toasts for what they did;
Cabin Booking asks in a dialog before it books, answers with a toast
that can undo it, and shows tooltips on its icon buttons and Save.
`ARCHITECTURE.md` §7 lists where the specs could not be met here: no
submenus, no keyboard-only focus, no live region in the Windows bridge,
no fade on entering, and the rest. Verified: core `test` in three modes,
`check` for `wasm32-freestanding` and `powerpc-linux`, `test` for
`x86-linux`; the tour's `test` in three modes and `check`, also for
`x86_64-windows`; raylib's tour cycle (`diagnostics ok: true`), its
screenshots of `overview`, `harbor`, `x_ray`, `log_tail`, `light_lab`,
`field_guide` and `cabin_booking` (and, with the overlays opened for the
shot, the menu, the dialog and the toasts), and `--measure-idle` (0.8%
of one core); the terminal's `tour -- --dump --every-screen`; the native
host's tour cycle
(`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`) and
its `check` for `x86_64-windows` and `aarch64-windows`; `test-all`,
`check-all` and the web host's `test-demo`, `test-host` and `test-draw`.
`counts` is +0.00% in instructions on every scenario against the parent,
none of which uses these widgets.

## 11-polish:30-feedback-and-media — Feedback and media

What tells the user how things stand, and the images that show who and
what: D7 of the default design's plan.

**Grounding** (at `1aa1061`). The status containers and their text,
`danger_container` to `on_success_container`, are roles since slice 1 of
`11-polish:19-default-design` (`core/src/design.zig:10`). An avatar
without an image takes `accent_container` at a hue hashed from the name,
from the eight accent presets, and a chart's series take the presets
too: neither is a role, and `zui_widgets` cannot resolve a palette. The
specs are `banner`, `badge`, `spinner`, `skeleton`, `empty_state`,
`avatar`, `progress_bar` and `async_image` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`.

**Plan.**

1. `Tokens` gains a categorical palette: for each of the eight accent
   presets in `accents` of the JSON, its fill, its container and their
   text, resolved and checked by `zui_design.resolve` as the built-in
   roles are.
2. `banner` and `badge` in each tone, `spinner` (still under reduced
   motion, its arc shown), `skeleton` (lines, a block, a circle;
   shimmering unless motion is reduced), `emptyState`, `avatar` with its
   initials, presence and stacks, `progressBar` (determinate, and
   indeterminate sliding, or pulsing under reduced motion), and
   `asyncImage`, which takes its source as `anytype` with a status, so
   `zui_widgets` need not import `zui_async`.

**Done when.** The components' common Done when (*The design system*),
and every categorical color meets its text's target in every scheme.

**Waits for** `11-polish:19-default-design`, `11-polish:07-zui-icons`,
`11-polish:36-motion-in-core`.

**Spec.** §18.4, §19.2.

**Status.** Done, in one commit. `zui.design.Category` names eight hues
and `Category.of(name)` picks one by FNV-1a of a name;
`Design.categories` gives each a hue and chroma (the default design's
eight accent presets), and `zui_design.resolve` writes
`Tokens.categories`, a fill, a container and the text on each, from the
accent's tones on each hue (`palette.shadeOnSeed`,
`core/zui_design/categories.zig`), moving a text that misses its target
through `contrast.moveUntilMet`, split out of `contrast.solve`, and
reporting the move in `Repairs` with its category. The pinned values are
in `default_expected.zig`, and `default_tests.zig` checks every
category's text against its target in every scheme, text apart from its
fill under every simulated color vision, the palette unmoved by a chosen
accent or color vision, and 48 seeds of other hues and chromas, none of
which needs a repair. `Widgets(Ui, Skin)` gains `banner`, `badge` and
`badgeCount`, `spinner`, `skeleton`, `progressBar` (eased to its value,
or indeterminate), `emptyState`, `avatar`, `avatarStack` and
`asyncImage`, whose source is `anytype` with a status, so the module
does not import `zui_async`, with three compile errors pinned for a
source of another shape. 50 `Part` tags, each in `Designed`'s appearance
and `DesignSkin`; the sizes, periods and shares are the skin's and the
module's named constants. `zui_widgets.previews.feedback` and
`previews.media` hold the previews. Tested in
`core/zui_widgets/feedback_tests.zig` with `zui_testing.Driver`: each
banner tone, its action by click, Enter and Space, its dismissal by its
close button, Escape and `dismiss`; each badge tone, the dot and "99+";
the spinner, skeleton and indeterminate bar moving and asking for
frames, and holding still under reduced motion; the bar easing and
clamping its value; the empty state's action; an avatar's initials in
its category's colors, its image, its presence dot at the trailing
corner in both reading directions; the stack's overlap, rings and count;
the async image loading, fading in, failing, through a value's
`status()` and in a context without images; and every `glance`
permutation and each preview audited clean in every scheme and density,
and an avatar of every category in every scheme. `tests.zig`'s
every-part test covers the new parts through `EveryFeedback`, and
`core/tests/instantiate.zig` exercises each API through three skins.
Found on the way: an avatar's presence dot was mirrored twice in a
right-to-left layout, since the core already mirrors a floating anchor,
and an async image never faded in, since its tween was only started once
it was ready. The tour's Kanban counts each list in a badge, shows each
card's owner as an avatar and the team as a stack, an empty list as an
empty state and a full list as a banner; Photo Culling shows a decoding
photo's progress in a progress bar and a waiting one as a skeleton.
ARCHITECTURE.md §7 lists where the specs are not met. Verified: core
`test` in three modes, `check` for `wasm32-freestanding` and
`powerpc-linux`, `test` for `x86-linux`; the tour's `test` in three
modes and `check` for `x86_64-windows`; raylib's tour cycle
(`diagnostics ok: true`), its screenshots of `kanban` and `photo_cull`,
`--measure-idle` (0.7% of one core) and its test card; the terminal's
`tour -- --dump --every-screen` and test card; the native host's tour
cycle
(`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`);
`test-all`, `check-all` and the web host's `test-demo`, `test-host` and
`test-draw`. `counts` is +0.00% on every scenario against the parent,
none of which uses these widgets.

## 11-polish:31-rich-text-and-reordering — Rich text and the reorderable list

Text with structure, and lists the user rearranges: D8 of the default
design's plan.

**Grounding** (at `1aa1061`). Drag and drop is the core's:
`ui.startDrag(source, payload)` and `ui.draggedOver(target, Payload)`
(`core/src/context.zig:2545`, `:2580`), as the tour's Kanban moves cards
(`apps/tour/src/screens/kanban.zig:420`). The specs are `rich_text` and
`reorderable_list` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`; the
spec's emphasis, body_strong in the accent text, gives way to italic,
since the owner chose to bundle italics.

**Plan.**

1. `richText` over a Markdown subset: paragraphs at the measure, two
   heading levels, strong, emphasis in italic, links (the `link`
   widget), inline code and code blocks, quotes and lists, laid out from
   a caller's buffer without allocating; selecting its text once
   `11-polish:06-text-editing` gives selection.
2. `reorderableList`: a row dragged at the `topmost` elevation, the
   others moving aside with `motion.reorder`, and Alt+Up and Alt+Down
   moving the focused row; it returns the move for the application to
   apply.

**Done when.** The components' common Done when (*The design system*).

**Waits for** `11-polish:28-containers-and-navigation`,
`11-polish:35-italics`, `11-polish:36-motion-in-core`;
`11-polish:06-text-editing` for selection in rich text; and
`12-font-system:03-runs-and-atlas`, since rich text draws styled runs,
which the text contract is about to define (the platform audit's §8).

**Spec.** §18.6, §19.2.

**Status.** Not started; held for `12-font-system:03-runs-and-atlas` and
`11-polish:06-text-editing`.

## 11-polish:32-zui-widgets-data — `zui_widgets_data`

A module of the components for data-heavy tools: D9 of the default
design's plan.

**Grounding** (at `1aa1061`, the Harbor line at `d32ad40`). Modules
cannot import one another (SPEC.md §3.3), so the module takes a
`Widgets` value as `anytype`, as `zui_reflect.inspector` does
(`core/zui_reflect/zui_reflect.zig:70`). The tour's Harbor declares only
the rows in view (`apps/tour/src/screens/harbor.zig:764-779`). The specs
are `table`, `tree`, `split_pane`, `toolbar`, `status_bar`,
`command_palette` and `property_grid` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`.

**Plan.** The module, registered at every point CLAUDE.md's row for a
module names, with `table` (sticky header, sort, selection, resizable
columns, numeric cells, only the visible rows declared), `tree`
(expansion and selection sets, arrow keys), `splitPane`, `toolbar`,
`statusBar`, `commandPalette` (filtered as typed, at the `topmost`
elevation) and `propertyGrid`, whose look `zui_reflect.inspector` takes
too. SPEC.md gains a section for the module after §19.2, its row among
§3's modules and §21's stage 11 scope; ARCHITECTURE.md's package table
names it.

**Done when.** The components' common Done when (*The design system*),
and a table of a million rows declares as fast as one of a hundred.

**Waits for** `11-polish:29-overlays`.

**Spec.** §3.3, §18, §19.

**Status.** Done, in two slices. Slice 1 (`8839c3d`) registered
`core/zui_widgets_data/` at every point a module is, importing only
`zui`, its tests a module of their own that also imports `zui_widgets`,
`zui_testing` and `zui_design`, and built `table` (only the rows in view
declared under a header that stays, sorting, selection by click and
keys, resizable columns, numeric cells, rows from a slice or a
`count()`/`row(index)` value), `tree` (expansion and selection
`KeySet`s, every key of its spec, mirrored right to left, its branch
line) and `splitPane` (dragged, by the arrows or `adjust`, thickening
after 0.15 s of hover), with their parts as tags of `zui_widgets.Part`
(`data_parts`) and `Widgets`' `icon`, `overlayLayer`, `enterOverlay`,
`leaveOverlay` and `inEnclosingLayer` made public. Slice 2 adds
`toolbar` (tertiary and icon buttons in groups, the items without room
moving into a More menu at its end and answering from it a frame later),
`statusBar` and `statusText`, `commandPalette` (over the scrim at half
its alpha, at the `topmost` elevation, through `overlayLayer` and
`enterOverlay`, so it floats above an overlay it is declared in;
filtered by a substring of the label as typed, the match in the accent's
strong text, group headings and keycaps; Up and Down wrapping, Enter or
a click choosing, Escape, the scrim and `dismiss` closing, focus back to
the opener) and `propertyGrid` (a struct's fields in rows of a muted
label in a column of 40%, at least 120, and a switch, slider, stepper,
dropdown, text field, read-only text or group; a dot beside a value
changed from its default; the struct's `zui_inspector` read for labels,
ranges and hidden fields; a field it cannot edit a compile error).
`zui_reflect.inspector` lays its rows out in the same `property_row`,
`property_label` and `property_changed` parts, with the changed dot. 13
more `Part` tags; previews for all seven; `core/tests/instantiate.zig`
declares each through three skins; three compile errors pinned. Tested
with `zui_testing.Driver`: a million-row table declares as much as a
hundred-row one; every key and state of the seven; the toolbar's spill
into its menu and back as the bar widens; the palette's filtering,
highlight, keys, choice by key and click, its three ways of closing,
focus returning, and its scrim taking a click over a dialog it opened
in; the property grid's editors, labels, hidden fields, changed dot and
group; the inspector's look; every part reaching the skin; and every
`glance` permutation and preview audited clean in every scheme and
density. Found on the way: at 200% text a property row's editor
overlapped the next row's, so rows take the `xs` tier above and below; a
toolbar sized by its items never learned it had too little room, so it
scrolls sideways and stays as wide as its parent. The tour's new
Manifest screen (`apps/tour/src/screens/manifest.zig`, its build
importing `zui_widgets_data`) has all seven over a million containers.
ARCHITECTURE.md §7 lists where the specs are not met. Verified: core
`test` in three modes and for `x86-linux`, `check` for
`wasm32-freestanding` and `powerpc-linux`; the tour's `test` in three
modes, `check` and `check` for `x86_64-windows`; the terminal's
`tour -- --dump --every-screen`; raylib's tour cycle (600 frames,
`diagnostics ok: true`) and `--measure-idle` (0.89% of one core); the
native host's tour cycle
(`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`);
the web host's `test-demo`; `test-all` and `check-all`. `counts` is
+0.00% on every scenario against the parent, none of which uses these
components.

## 11-polish:33-pickers — Pickers

Choosing a color, a date, a time or a file: D10 of the default design's
plan.

**Grounding** (at `1aa1061`). Dropped files arrive as an event
(`files_dropped`, `core/src/input.zig:239`), and dragged payloads
through `ui.draggedOver`. Formatting dates for a locale is out of scope
(ARCHITECTURE.md §6), so the pickers take their month and weekday names
from the application. The specs are `color_picker`, `calendar`,
`date_picker`, `time_picker` and `drop_zone` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`.

**Plan.** In `zui_widgets_data`: `colorPicker` (a field of lightness and
chroma, a hue strip, alpha, swatches), `calendar` and `datePicker` over
a plain date the module defines, with ranges, `timePicker` stepped by
minutes, and `dropZone`, which accepts files and payloads by type.

**Done when.** The components' common Done when (*The design system*).

**Waits for** `11-polish:32-zui-widgets-data`.

**Spec.** §18, §19.

**Status.** Done, in one slice. `zui_widgets_data` imports `zui_color`
(its row in `ZuiModules`; the graph stays acyclic) and defines `Date`
(days counted as Howard Hinnant's civil algorithms count them, weekday,
`addDays`, `addMonths`, ISO 8601 text), `DateRange`, `Time`, `DateNames`
(English by default, the first weekday and the buttons' labels the
application's) and `Drop(Payload)`. It adds `colorPicker` (a field of
lightness up and chroma across in OKLCh, 12 columns by 4 rows of
gradients, with a line along sRGB's edge; a hue strip and an opacity
strip over a checkerboard, each 12 tall and taking the pointer across
its target floor; swatches; hex and OKLCh fields; a grey keeps its hue;
a `*zui.Color` or a `*zui.ExtendedColor`), `calendar` (six weeks under
the weekdays' names, today ringed, every key of a date grid, mirrored
right to left, ranges chosen by two choices either way round and banded,
`earliest` and `latest`), `datePicker` (an ISO 8601 field and the
calendar in a popover, opened by its button or Alt+Down, closed by a
choice), `timePicker` (hour and minute segments stepped by Up and Down
and `step_minutes`, typed digits, Left and Right between them, and a
list of the day's times declaring only those in view, the nearest
scrolled to) and `dropZone` (files through `accept`'s extensions and
media families, a refused drop shown in the danger color for 1.5 s, a
`Payload` dragged over and released, and a link returning `.browse`). 24
more `Part` tags in `data_parts`, styled by `DesignSkin`; previews for
all five; `core/tests/instantiate.zig` declares each through three skins
and a dragged payload in a context of its own; two compile errors pinned
(`widgets_data_drop_zone_payload_without_gestures`,
`widgets_data_color_picker_not_a_color`). 28 `zui_testing.Driver` tests
cover the dates' arithmetic, `accepts`, every key, click, drag, action
and state of the five, and every part reaching the skin, including a
payload dragged over the zone; every `glance` permutation and preview
audits clean in every scheme and density. Found on the way: a selected
swatch ringed in the focus color read to the audit as a focus ring
against its neighbour, so it is ringed in `on_surface` and the swatches
are spaced by `s`; the time segments were narrower than the target
floor, so each is at least that wide. The tour's new Voyage screen
(`apps/tour/src/screens/voyage.zig`) plans a voyage with all five.
ARCHITECTURE.md §7's row for the data components lists where the specs
are not met. `counts` against `a3eed25`: every scenario +0.00%.
Verified: core `test` in three modes and for `x86-linux`; `check`
native, `wasm32-freestanding` and `powerpc-linux`; the tour's `test` in
three modes, `check` and `check -Dtarget=x86_64-windows`; the terminal's
`tour -- --dump --every-screen`; raylib's
`tour -- --hidden --frames 600 --cycle 50` (`diagnostics ok: true`) and
`--measure-idle` (0 wakes); `hosts/native`'s
`tour -- --frames 300 --cycle 30` (0 layer overflows, 0 glyph atlas
overflows, `diagnostics ok: true`); `hosts/web`'s `test-demo` in Debug
and ReleaseSafe; `test-all`, `check-all`, `fmt` and `fmt-md`.

## 11-polish:34-zui-widgets-views — `zui_widgets_views`

A module of views that show data rather than edit it: D11 of the default
design's plan.

**Grounding** (at `1aa1061`). The tour's Log Tail follows a busy log and
Harbor draws sparklines, each by hand. A chart's series take the
categorical palette of `11-polish:30-feedback-and-media`. The specs are
`code_view`, `sparkline`, `chart`, `timeline`, `node_graph` and
`minimap` in
`docs/plans/default-ui-designs/exports/zui-default-design.json`.

**Plan.** The module, registered as a module is, with `codeView` (line
numbers, highlights, following the tail, only visible lines declared),
`sparkline`, `chart` (bars and lines, at most six series, grid and axis
labels, a tooltip per point), `timeline` (a playhead, markers, ranges),
`nodeGraph` (pan and zoom, nodes, ports and curved edges) and `minimap`.
SPEC.md and ARCHITECTURE.md gain it as `11-polish:32-zui-widgets-data`
adds its module.

**Done when.** The components' common Done when (*The design system*).

**Waits for** `11-polish:19-default-design`,
`11-polish:30-feedback-and-media`.

**Spec.** §3.3, §18, §19.

**Status.** Done, in one slice. `core/zui_widgets_views/` is registered
at every point a module is, importing only `zui` and `zui_widgets`, its
tests also `zui_testing` and `zui_design`, and `of(widgets)` gives
`Views(Ui, Skin)` with `codeView` (a slice of lines or a
`count()`/`line(index)` value, only the lines in view declared, numbers
in a gutter that stays as the lines scroll sideways, highlights, a
tinted current line, each line's level as a tag, following the tail
until a scroll up shows a "Jump to latest" chip), `sparkline` (line,
area, ringed endpoint, dashed baseline), `chart` (bars or lines of up to
six series in the accent and the categorical palette, four to six grid
lines at round values, axis labels, a legend, a tooltip with a swatch
per series under the pointer or the keyboard's point; a seventh series
or series in a slice fails to compile), `timeline` (a playhead pressed,
dragged, stepped by the arrows, Page Up and Down, Home and End, Ctrl to
the next marker, and `adjust`; ranges, markers, ticks at clock steps),
`nodeGraph` (nodes with ports in rows, horizontal cubic edges drawn in
segments, the canvas panned by drag, arrows and two fingers, zoomed by
the plus, minus and zero keys, nodes dragged, moved by the arrows and
selected by click or Enter, a node holding its pointer with a custom
recognizer in a context with gestures so it does not coast;
`GraphView.visible`, `show` and `fit`) and `minimap` (content scaled
into its frame, the view dragged, centered by a press, moved by the
arrows and `adjust`). 43 `Part` tags in `zui_widgets.views_parts` with
`DesignSkin`'s appearance; previews for all six;
`core/tests/instantiate.zig` declares each through three skins; four
compile errors pinned. Tested with `zui_testing.Driver` (28 tests): a
million-line code view declares as much as a hundred-line one; every key
and state above; the drag of a node and of the canvas with and without
gestures; every part reaching the skin; and every `glance` permutation
audited clean in every scheme and density. Found on the way: a selected
node's border in the accent met an edge in the accent, which in high
contrast is the focus color, so the audit read a focus ring without
contrast; the border is `on_surface`, as the color picker's chosen
swatch is; a sparkline's area as a gradient per column spent a frame's
256 effects on the tour's three gauges, so it is flat. The tour's new
Bridge screen (`apps/tour/src/screens/bridge.zig`, its build importing
`zui_widgets_views`) has all six. ARCHITECTURE.md §7 lists where the
specs are not met. Verified: core `test` in three modes and for
`x86-linux`, `check` for `wasm32-freestanding` and `powerpc-linux`; the
tour's `test` in three modes, `check` and `check` for `x86_64-windows`;
the terminal's `tour -- --dump --every-screen`; raylib's tour cycle (600
frames, and 1,100 to reach Bridge, `diagnostics ok: true`),
`--measure-idle` (0.78% of one core) and a screenshot of Bridge; the
native host's tour cycle (300 frames, and 700 to reach Bridge,
`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`); the
web host's `test-demo`; `test-all` and `check-all`. `counts` is +0.00%
on every scenario against the parent, none of which uses these views.
Log Tail and Harbor still draw their log and sparklines by hand; moving
them onto `codeView` and `sparkline` is not queued.

## 11-polish:35-italics — Italics

Italic text, which the owner chose to bundle rather than draw emphasis
as weight.

**Grounding** (at `b3399bb`). `zui_fonts` embeds Atkinson Hyperlegible
Regular and Bold and Liberation Mono (`text/fonts/zui_fonts.zig:14`,
`:18`, `:22`), under the OFL and Liberation's licence. A design names
three fonts, `regular`, `strong` and `monospace`, in `Design.Fonts` and
`Design.Faces` (`core/src/design.zig:176`, `:168`).

**Plan.** Atkinson Hyperlegible Italic and Bold Italic join `zui_fonts`,
under the same OFL, in `.paths`; `Design.Fonts` and `Design.Faces` gain
`italic` and `strong_italic`, each the upright font when not given; the
resolver sizes them by their faces as the others; `Tokens` gives each
type role's italic, so a part that draws emphasis takes its role's
italic; the tour and the showcase load them.

**Done when.** `zui_fonts`' test finds both, with their licence;
`zui_design`'s tests resolve an italic for every type role, the upright
one when none is given; the text packages' `test` and `check`, and
`test-all` and `check-all`.

**Spec.** §18.6.

**Status.** Done: `zui_fonts` bundles Atkinson Hyperlegible Italic and
Bold Italic (version 1.006, from `googlefonts/atkinson-hyperlegible`,
whose `OFL.txt` is the one already bundled) as
`atkinson_hyperlegible_italic` and `atkinson_hyperlegible_bold_italic`,
both in `.paths`; its new test finds each one's full name in its name
table and the Braille Institute in its licence. `Design.Fonts` gains
`italic` and `strong_italic`, `?u32` and null by default, and
`Design.Faces` the same two faces, a null face taking its upright's.
`Tokens` gives each type role its italic as a whole `TextStyle`, in
`italic_text_styles`, rather than an italic font alone, since an italic
with a face of its own is sized differently from its upright;
`zui_design.resolve` writes it beside `text_styles`, in `italic` for a
role in the regular font, `strong_italic` for one in the strong font,
and monospace for `code` and `numeric`, sized by the italic's face.
`zui_design`'s new tests resolve every role's italic as its upright
style when the design gives none, with faces and without, and in its
font's italic at the upright's x-height when the design gives both; the
poisoned-tokens test covers `italic_text_styles`, and
`core/tests/instantiate.zig` resolves an italic at run time and at
comptime. The tour adds both italics after Liberation Mono and names
them in `designWith`, and `hosts/web/build.zig`'s `tour_fonts` lists
them in that order; the tour's font test counts `Typeface`'s cases. The
showcase loads no fonts of its own, drawing in font 0, so it takes no
italics and its italics are its upright styles, which differs from the
Plan's "the tour and the showcase load them". `counts` against the
parent: every scenario +0.00%. Passed: the text packages' `test` in
three modes and `check`; core's `test` in three modes, on `x86-linux`,
and `check` for `wasm32-freestanding` and `powerpc-linux`; the tour's
and the showcase's `test` in three modes and `check`, also for
`x86_64-windows`; the terminal's `tour -- --dump --every-screen`;
`hosts/web`'s `test`, `check`, `test-demo` and `test-draw` (on NVIDIA);
`test-all` and `check-all`. Drawing emphasis is
`11-polish:31-rich-text-and-reordering`'s.

## 11-polish:36-motion-in-core — Motion in the core

Tweens and springs the widgets can reach, with the design's motion in
its tokens, as the owner chose.

**Grounding** (at `1aa1061`). `zui_motion` holds `Easing`, `tween` and
`spring` (`core/zui_motion/zui_motion.zig:15`, `:65`, `:115`), built on
`ui.state` and `ui.dt`; `zui_widgets` cannot import it (SPEC.md §3.3).
The design's motion tokens, from press to reorder, are in
`docs/plans/default-ui-designs/exports/tokens.zig.txt`.

**Plan.** `Easing`, `TweenOptions`, `SpringOptions`, `tween` and
`spring` move to `core/src/motion.zig`, exported as `zui.motion`;
`zui_motion` re-exports them, so its callers do not change. `Tokens`
gains `motion`, each token a `TweenOptions` or `SpringOptions` and the
press scale, which `zui_design.resolve` writes from the default design.
ARCHITECTURE.md §6's motion row and SPEC.md §19.9 say where motion
lives.

**Done when.** `zui_motion`'s tests pass unchanged through the
re-export; `counts` is within 2% of the parent commit, since nothing
that does not animate calls the moved code; core's checks for a change
to `core/src/`; `test-all` and `check-all`.

**Spec.** §19.9.

**Status.** Done: `core/src/motion.zig`, exported as `zui.motion`, holds
`Easing`, `TweenOptions`, `SpringOptions`, `tween` and `spring`, moved
from `zui_motion` unchanged but for reaching `Id`, `Color`,
`ExtendedColor` and `Instant` through their core files; `zui_motion`
re-exports them, and its 12 tests and its compile-error case pass with
`tests.zig` and the message untouched. `zui.design.Motion` holds the 13
motion tokens and `press_scale`; the design owns it as `Design.motion`,
and `Tokens.motion` defaults to `.{}` (`zui.motion`'s own options and a
scale of 1), so every existing literal compiles; `zui_design.resolve`
copies it as declared, since under reduced motion the tweens and springs
land by themselves. `zui_design.default` carries the approved values.
New tests: core's `tests/motion.zig` (`zui.motion` reached directly, and
a token driving a tween), `zui_design`'s default motion reaching every
token, a custom design's motion reaching the tokens in every theme, and
`resolve` writing `motion` in the poisoned-tokens sweep;
`core/tests/instantiate.zig` springs and tweens through `zui.motion`
with the default design's tokens. `test` in Debug, ReleaseFast,
ReleaseSafe and `x86-linux`, `check` for `wasm32-freestanding` and
`powerpc-linux`, `test-all` and `check-all` pass. `counts -- --compare`
against `2ba7904`: all 175 events +0.00% (4096 boxes at depth 8: declare
438141, endFrame 1265648 instructions, unchanged), since nothing that
does not animate calls the moved code.

## 11-polish:37-tour-preferences-menu — The tour's preferences in a menu on the top bar

The owner's request of 2026-11-23: the Preferences screen becomes a menu
that drops down from the tour's top bar and can be pinned open, holding
every setting the tour offers in one place: the preferences
(`apps/tour/src/screens/preferences.zig`: density, color vision and the
rest), the header's controls (zoom, the light and dark switch, live
mode, the 1 Hz tick, the inspector), and the toggles each screen keeps
of its own. What the tokens resolved to stays on a screen of its own and
does not go in the menu.

**Grounding** (at `a0747c6`). The header (`header`,
`apps/tour/src/tour.zig:258`) declares the zoom's three buttons
(`:287`), a Light or Dark button that pushes an environment change, and
the `Live`, `1 Hz` and `Inspector` checkboxes (`:295`), each with its id
in `ids`; `handleShortcuts` (`:235`) answers Ctrl+= and Ctrl+-, Ctrl+L
and Ctrl+I whatever has focus. The Preferences screen
(`apps/tour/src/screens/preferences.zig:21`) declares two cards:
`choices` (`:29`), dropdowns for density, color vision and contrast, the
system text checkbox, the text size slider over the screen's own
`text_scale` and Reset, writing `Shell.preference_choices`
(`kit.PreferenceChoices`, `apps/tour/src/kit.zig:179`); and `resolved`
(`:83`), what the tokens came to. The screen is the `.preferences` case
of `Screen` and the `preferences` field of `Screens`
(`apps/tour/src/tour.zig:68`), titled in `kit.info`
(`apps/tour/src/kit.zig:135`); `hosts/web`'s `test-draw`, raylib's
screenshot list and the terminal's `--every-screen` name it by that
case. `popover` (`core/zui_widgets/zui_widgets.zig:4315`) holds any
controls, toggled by its anchor; unpinned it lays a backdrop and is a
focus scope (`:4351`), closing on Escape (`dismissed`,
`core/src/context.zig:2614`), a click outside or `dismiss` and giving
focus back to its anchor, and `pinned` (`:4286`) drops both, so the page
beside it takes the pointer and Tab moves in and out of it. It does not
move focus into itself as it opens, and Tab from outside a focus scope
never enters it (`nextFocus`, `core/src/interaction.zig:277`). Its panel
is at most 360 wide (`:1028`) at the popup layer, 100, below the 790 to
810 Harbor X-ray's nodes, outlines and cards float at
(`apps/tour/src/screens/harbor.zig:1211`). `menu` (`:4077`) holds only
items that close it when chosen. The toggles screens keep of their own:
Harbor X-ray's outlines and timeline (`xrayBar`, `:1124`), Log Tail's
following, the Field Guide's compact cards and counts, the Quiet
Machine's game loop, the Gesture Arena's lasso, the Light Lab's moving
scene and glow, and the Clickable Chaos wave's pause and layout
outlines.

**Plan.**

1. **A popover, not a menu.** `menu` closes on every choice and holds
   only items; the settings are dropdowns, a slider, a segmented control
   and checkboxes, so the menu is a `popover` anchored below a
   **Preferences** button that takes the header's controls' place at the
   top bar's end, also opened by Ctrl+,. Pinned is the popover's
   `pinned`, not a panel docked at the right: a docked panel would
   narrow the stage, so every screen would lay out again as it is pinned
   and the change being watched would move; floating keeps the screen
   where it was, and the page beside it still takes the pointer and Tab.
   A **Keep open** switch at the menu's top pins it; its button or
   Ctrl+, closes it.
2. **What it holds,** in sections: *View* (the zoom's buttons, and a
   segmented Light or Dark that pushes the environment change), *Your
   preferences* (the Preferences screen's choices, moved with the
   slider's `text_scale` into the menu's state,
   `apps/tour/src/preferences_menu.zig`), *Frames* (`Live`, `1 Hz`,
   `Inspector`), and the open screen's section. The settings scroll
   inside the menu where the window is too short for them. The ids stay
   the header's, so `ids.zoom_in` is still the zoom's button.
3. **Each screen's section** is a hook: a screen's state declares
   `declareMenuToggles(self, ui, shell)` and the menu declares it under
   the screen's title while that screen is open, as `afterFrame` and
   `init` are found; Harbor X-ray, which shares Harbor's state, has
   `declareXrayMenuToggles`, as it has `declareXray`. The screens keep
   their toggles where they are too, where each explains itself, as the
   Field Guide keeps its compact cards in its Display popover and its
   settings: both write the same state. Harbor X-ray's floating layers
   move under the popup layer (90 to 94), keeping their order, so a menu
   or a dropdown is drawn over its nodes.
4. **The keyboard.** Opening the menu focuses its first control, the
   switch, since `popover` does not and Tab would not enter its scope.
   Unpinned, Tab and Shift+Tab move through every setting and stay in
   the menu, and Escape closes it and gives focus back to the button;
   pinned, Tab runs on from its last setting to the page. Up and Down
   are not taken to move between settings, since the slider, the
   segmented control and the dropdowns answer the arrows themselves:
   each control takes its own. The header's shortcuts stay in
   `handleShortcuts`.
5. **The Tokens screen.** What the tokens resolved to stays on the
   `.preferences` screen, retitled Tokens, so every list that names the
   screen by its case still holds.

**Done when.** The tour's headless test (`apps/tour/src/tests.zig`)
opens the menu, pinned and not, on every screen a renderer is offered,
on renderers that draw every optional command and none, in pixels and in
cells, in the default window and a small one: the frame's diagnostics
are clean, the menu lies inside the window and every element in it
inside the menu (so a terminal shows it within its cells); the contrast
audit is clean over every screen with the menu open, pinned and not, in
light and dark; a `zui_testing.Driver` test opens it from its button by
Enter, Tabs to every setting without leaving it, changes the text size,
the density, the zoom and live mode by keyboard, and closes it by Escape
with focus back on the button, and another pins it, shows another screen
and its toggle by clicks beside it, Tabs out of it to the rail, keeps
the shortcuts working and closes it by Ctrl+,; each screen's toggles
show only while that screen is open. The terminal's `--every-screen`
cuts nothing short; raylib's and the native host's cycles are clean; the
web host's `test-demo` and `test-draw` pass.

**Waits for** `11-polish:29-overlays`.

**Spec.** §18, §19.2.

**Status.** Done. The top bar holds one **Preferences** button (or
Ctrl+,) opening a `popover` of every setting the tour offers: the zoom
and a segmented Light or Dark, the density, color vision, contrast and
text size moved from the Preferences screen
(`apps/tour/src/preferences_menu.zig`), `Live`, `1 Hz` and `Inspector`,
and the open screen's own toggles through its `declareMenuToggles`
(Harbor X-ray, Log Tail, Field Guide, Quiet Machine, Gesture Arena,
Light Lab, Clickable Chaos). **Keep open** pins it beside the screen.
The settings scroll in a `scrollArea` sized to the room below the button
(from the button's place in the frame it opens, so the area does not
start out overflowing and take a Tab stop it then drops); the zoom's
step buttons are 28 wide and the contrast choice reads *System*, since
*Follow the system* and two square buttons beside a label did not fit
the popover's 320-unit column, which the new test caught. The
Preferences screen is retitled Tokens and shows what the tokens resolved
to; its case and field are unchanged. Harbor X-ray's nodes, outlines and
cards float at 90 to 94, under the popup layer. Five tests in
`apps/tour/src/tests.zig`, which now imports `zui_testing`. Verified:
the tour's `test` in three modes and `check`, also for `x86_64-windows`;
raylib's tour cycle (`diagnostics ok: true`), its screenshots of
`overview`, `harbor`, `x_ray`, `log_tail`, `light_lab` and `preferences`
and, with the menu opened for the shot, Quiet Machine and Harbor X-ray
unpinned and Light Lab pinned, and `--measure-idle` (0.98% of one core,
20 frames in 10 s); the terminal's `tour -- --dump --every-screen`; the
native host's tour cycle; the web host's `test-demo` (Debug and
ReleaseSafe) and `test-draw`.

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

## 11-polish:39-frame-snapshots — Frame snapshots

T2 of `docs/plans/test-card.md`: each scene's frame as committed text,
compared exactly on every OS.

**Grounding** (at `2610626`). `Frame.commands()`
(`core/src/context.zig:600`) is every command a frame draws.
`zui_truetype.Text.zuiFingerprint` (`text/truetype/src/root.zig:56`)
names the fonts and the placement. stb_truetype's math is zui's own Zig
(`text/truetype/src/stb_truetype.c:19`–`28`), not each OS's libm.

**Plan.** In `zui_testing`, `writeSnapshot(frame, writer)`: a header of
the viewport, the placement, the fonts' fingerprint and the hash of each
glyph's coverage drawn, then one line per command, positions to 1/64
unit; and a comparison that reports the first lines that differ, with
the region whose rectangle holds them. The card's headless test, in
`zui_truetype`'s text, compares each scene in pixels and in cells with
`apps/test_card/snapshots/<scene>.<placement>.txt`; `--approve` writes
them. Its compile errors and tests as `zui_testing`'s are.

**Done when.** The snapshots are the same in all three optimize modes on
Linux, Windows and macOS (CI's pure-Zig legs and the Windows leg of
`text/truetype/`), and moving one region by a unit fails the test naming
that region.

**Waits for** `11-polish:38-test-card`.

**Spec.** §19.4, §20.1.

**Status.** Done. `zui_testing`'s `snapshot` writes every length to the
nearest 1/64 unit, and
`writeFrameSnapshot(writer, frame, names, header)` heads it with the
frame's viewport and pixels a unit and the placement
(`SnapshotPlacement.of`), the fonts' fingerprint and the glyph coverage
(a count and one hash) the caller gives as values, since `zui_testing`
imports no font system.
`expectSnapshotMatches(expected, actual, regions)` prints the first four
lines that differ, each named by the smallest region (a name and a
`Rect`) holding its command, or the one holding its center, and how many
differ; `snapshotDifferences` yields each. Its misuse,
`SnapshotPlacement.of` of anything but a placement, is a compile-error
case. The card's test holds each scene from a card of its own, on the
renderer that draws every optional command, in pixels and in cells of
8×16, and compares it with
`apps/test_card/snapshots/<scene>.{pixels,cells}.txt`, embedded through
`snapshots/approved.zig` so the freestanding build compiles them; its
glyph line hashes a `zui_glyphs.Atlas(.rg8)` filled as a renderer fills
it. `zig build approve` in `apps/test_card/` writes every snapshot
(about 180 lines a scene); the plan's `--approve` is this step. Measured
here: the snapshots match in Debug, ReleaseSafe and ReleaseFast on
x86-64 Linux, and on `-Dtarget=x86-linux` too, so that target is not
skipped; one unit of space above the `geometry` region fails the test
with `` the snapshot differs from line 121, in the `geometry` region ``
and 18 differing lines. CI's `apps/test_card: snapshots` job runs the
card's tests on Windows and macOS, and they passed there at `ac99650`.

## 11-polish:40-terminal-snapshots — Terminal snapshots

T3 of `docs/plans/test-card.md`: the terminal's cells of each scene,
committed and compared exactly.

**Grounding** (at `96cea1f`). `renderers/terminal/examples/dump.zig`
draws frames into cells without a terminal and prints their glyphs
(`Cells`); `renderers/terminal/examples/test_card.zig`'s `--dump` drew
every scene on one card, and CI checked it only for clean diagnostics
(`.github/workflows/ci.yml:295`).

**Plan.** `test-card -- --dump --check` compares every scene's cells,
glyphs and colors, with `apps/test_card/snapshots/<scene>.terminal.txt`,
printing the cells that differ and their region; `--approve` writes
them. Its CI step on Linux, Windows and macOS.

**Done when.** The check passes on all three OSes, and changing one
cell's color in the card fails it naming the cell and region.

**Waits for** `11-polish:39-frame-snapshots`.

**Spec.** §20.1.

**Status.** Done, in one commit. `zui_terminal.writeSnapshot` writes a
`CellBuffer` as text: its glyphs framed in `|`, a row a line, then each
row's backgrounds and the foregrounds of its glyphs as runs of columns
(a blank's foreground is not drawn, so not kept; a cell has no
attributes). `readSnapshot` reads it back, `cellsLookAlike` compares two
cells as a terminal shows them, and `writeSnapshotDifferences` names
each differing cell's column, row, region and colors, all in
`renderers/terminal/src/snapshot.zig` with its tests. The test card's
`--dump --check` draws each scene from a card and context of its own,
held for `settling_frames`, and compares it with
`apps/test_card/snapshots/<scene>.terminal.txt`, read at run time from
the directory the build step passes in `--snapshots` when `--check` or
`--approve` is given; `--dump --approve` writes them, and
`matchesApprovedSnapshot` checks one scene, for
`11-polish:42-scripted-input`. The six snapshots are 4.6 to 5.1 KB each.
Here the check passes in all six scenes with clean diagnostics, and the
blue of the eighth grey of the `swatches` ramp raised by one fails it in
every scene, naming columns 41 and 42 of row 5 in `swatches`, `#777777`
approved and `#777778` drawn. CI's terminal job runs `--dump --check` on
Linux, Windows and macOS, and it passed on all three at `ac99650`.

## 11-polish:41-pixel-hashes — The test card's pixels against the reference

T4 of `docs/plans/test-card.md`, redone on the CPU reference: each
scene's pixels compared with the reference's, so nothing is approved for
each rasterizer. It was *Pixel hashes per rasterizer*, each scene's
pixels hashed per rasterizer, with the approved image rebuilt from its
commit on a mismatch; D-15 (*Approved images*, `roadmap/decisions.md`)
replaces that plan, since the reference's pixels are exact on every
machine.

**Grounding** (at `cddd4a1`; confirmed at `b04c6c0`, and changed by
`17-draw:04-conformance-on-the-reference`). GPUs and llvmpipe round
blends differently, so `hosts/web/web/check_draw.mjs:30` and `:36`
allowed 2 levels a channel and 5; that allowance is gone, and
`test-draw` compares with the CPU reference. `ReadBack`
(`core/zui_testing/harness.zig:26`) reads a renderer's frame back, at
`renderer_viewport`'s size alone. `zui_testing.reference_tolerances`
(`core/zui_testing/reference_comparison.zig`) is the tolerance for each
kind of primitive, and `zui_draw.reference.markKinds` says what drew
each pixel. `test-draw` writes failing frames to
`ZUI_WEB_DRAW_FAILURES`, which CI uploads.

**Plan.** The approved image of each scene is the one
`17-draw:03-cpu-reference` draws and commits,
`apps/test_card/snapshots/<scene>.reference.png`, compared exactly with
the reference's own drawing. Each renderer's `test-card -- --check`
reads its frame back, has the reference draw the same frame with
`zui_draw.reference.markKinds`, or reads the approved image and a kind
map written beside it by `zig build approve`, and compares each pixel
within `zui_testing.reference_tolerances` for the kinds that drew it, at
the scales of `zui_testing.reference_scales`, as the renderer suite
does. On a mismatch: the drawn image, the approved one and a diff image,
to `ZUI_TEST_CARD_FAILURES`, with each differing region named, its kind,
count, largest difference and bounds; CI uploads them. No table of
rasterizers, no reference cache and no worktree builds of an approved
commit: a new GPU or Mesa needs no approval.

**Done when.** Every renderer's `test-card -- --check` passes against
the reference's images within `reference_tolerances`, here and in CI; a
one-pixel change to the reference's corner fails its exact check; a
change to a GPU renderer's corner past the tolerance fails naming a
rectangle's edge and writes the three images.

**Waits for** `11-polish:39-frame-snapshots`,
`17-draw:03-cpu-reference`, `17-draw:04-conformance-on-the-reference`,
and, for the GPU renderers to pass, `17-draw:05-renderers-on-zui-draw`.

**Spec.** §20.1.

**Status.** Not started. `17-draw:04-conformance-on-the-reference` built
what it compares with: the per-kind tolerances and scales in
`zui_testing`, the reference's kind map in `zui_draw`, and `test-draw`
on the reference. What remains is the test card's `--check` in each
renderer and host target, a kind map for each approved image or the
reference drawn beside the renderer, the diff images, and CI. Until
`17-draw:05-renderers-on-zui-draw`, the GPU renderers differ from the
reference by far more than the tolerances at edges, borders, gradients
and shadows (`17-draw:04`'s Status), so this item waits for it.

## 11-polish:42-scripted-input — Scripted input on the test card

T5 of `docs/plans/test-card.md`: input through each host's own event
path, its effects checked on the card.

**Grounding** (at `cddd4a1`). raylib's `Host.script`
(`renderers/raylib/src/root.zig:187`) feeds sampled state; the terminal
host decodes bytes into events; the native hosts' checks have driven a
real right click (`68d1959`).

**Plan.** A script the card runs with `--script`: hover the button,
press and release it, Tab through the controls, open the dialog and
close it with Escape, drag the slider, type into the field, checking
after each step the value its region prints and the scene's snapshot.
Driven by raylib's `Host.script`, the terminal's bytes, and the native
hosts where they can synthesize input; a host that cannot says so.

**Done when.** The script passes on raylib, the terminal and one native
host, and a widget that ignores its press fails it at that step.

**Waits for** `11-polish:39-frame-snapshots`.

**Spec.** §19.4, §20.1.

**Status.** Done. `zui_test_card.script.steps` is the script, 16 steps
of data: hover, press and release the button, click the page, Tab to the
anchor, open the dialog with Enter and close it with Escape, Tab through
the button, checkbox (unchecked with Space), slider and text field, drag
the slider past its end, click into the field and type ` ok`.
`script.Run` hands out one action a frame and, once a step settles,
checks the values the `controls` region prints, the focus, and, for the
eight steps that land in a scene, the frame command by command against a
reference card in a context of its own drawing that scene with the
step's values; a failing step names itself, what it expected and what it
found, and `zui_test_card.run` exits with `error.ScriptFailed`. In a
scripted run the card keeps the host's input at its own clock, and the
anchor opens the dialog, which Escape, Cancel or Confirm closes; no
scene's snapshot changed. A target's `Config.ScriptDriver` delivers the
input: raylib through `Host.script`, one sample a frame
(`zig build test-card -- --hidden --script` passes); the terminal as SGR
mouse reports and key and text bytes through `InputDecoder`, in
`--dump --script` and in the interactive host (both pass, the latter
under `script`); `zui_host` on Linux through its listeners' handlers,
`onPointerEnter`, `onPointerButton` and `onKey` at evdev codes from its
keymap, on Wayland (Hyprland) and on X11 (Xwayland), both passing, with
no virtual pointer or keyboard asked of the compositor. The Windows host
says it cannot run the script and quits without failing (ARCHITECTURE.md
§7). The headless test runs the script on the four fake renderers, and
with `Card.button_ignores_press` it fails at step 2, "press the button".
It follows `20-input:02-core-and-modules-adopt` when that changes the
record its steps are made of; raylib's `Host.script` leaves with
`17-draw:05-renderers-on-zui-draw`, after which the script runs on the
terminal and the native hosts.

## 11-polish:43-test-card-review — The test card's review mode

T6 of `docs/plans/test-card.md`: approving a scene by looking at it, in
the card itself.

**Grounding** (at `cddd4a1`). Until this item, `--approve` writes the
snapshots, dumps and hashes, and the images go to
`ZUI_TEST_CARD_FAILURES` for any viewer.

**Plan,** redone on the reference (D-15). `--review` shows each scene
that differs: the frame the reference draws now and the approved image
it drew before, side by side, the diff over them, and the snapshot's
text diff; a key approves it, rewriting the scene's reference image and
snapshots. Approval is of the reference's drawing alone, since every
other renderer is compared with it by `11-polish:41-pixel-hashes`. Built
on the card's own renderer and host, so it runs wherever the card does.

**Done when.** Changing a region, reviewing and approving it leaves
every check green, the files changed only for that scene.

**Waits for** `11-polish:41-pixel-hashes`, `17-draw:03-cpu-reference`.

**Spec.** §20.1.

**Status.** Not started; held for `11-polish:41-pixel-hashes`.

## 11-polish:44-test-card-on-the-web — The test card in the web checks

T7 of `docs/plans/test-card.md`: the card in the two web checks that
already compare the browser with native drawing, storing nothing.

**Grounding** (at `cddd4a1`). `hosts/web: test-demo` runs the tour in a
worker under Node and checks every frame is the one
`tools/tour_frames.zig` draws natively (`web/check_worker.mjs`, wired at
`hosts/web/build.zig:110`). `test-draw` draws the frames
`tools/demo_stream.zig` streams, one per screen (`compared_frames`,
`hosts/web/build.zig:205`), with the sokol renderer
(`tools/draw_reference.zig`) and in headless Chromium, and compares them
in `web/check_draw.mjs`. `hosts/web/` names `apps/tour/` by path.

**Plan.** `hosts/web/` names `apps/test_card/` by path. A worker that
declares the card's scenes for `zui_webgl.Renderer`, checked by
`test-demo` against the scenes drawn natively, frame for frame; and the
card's scenes in `test-draw`'s stream, after the tour's, compared as the
tour's are, a failing pixel named by the card's region that holds it.
Both compile for `wasm32-freestanding` in `check`. `hosts/web/README.md`
and `docs/development.md` say what each check now covers.

**Done when.** `test-demo` and `test-draw` pass with the card's scenes,
here and in CI; moving a region in the WebAssembly build alone fails
`test-demo` naming that scene, and a WebGL change to one region's corner
fails `test-draw` naming that region.

**Waits for** `11-polish:39-frame-snapshots`.

**Spec.** §20.1.

**Status.** Retired: folded into `18-gpu:05-webgl2`, where the page's
drawer is checked against the CPU reference and the test card's scenes
are among what it draws (D-15, D-16; the platform audit's §8). The
WebAssembly half, the card laid out by the worker as natively, goes with
`test-demo` into `18-gpu:05-webgl2` as well.

## 11-polish:45-focus-ring-done-right — A focus ring that sits evenly, above its neighbours, only for navigation without a pointer

The owner's report of 2026-11-23: the focus ring is lopsided on some
controls, a later sibling's hover draws over it, its corners do not
follow its offset, and it shows after a click as well as after Tab.

**Grounding** (at `a77804a`). A control's ring is its border with
`focus_ring_offset` (`Tokens.lookIn`, `core/src/design.zig:682-685`),
copied by `zui_widgets.DesignSkin` into `Style.focus_ring` and drawn in
place of `border` while focused (`decorationOf`,
`core/zui_widgets/zui_widgets.zig:3530`). Emission draws it in
`closeSubtree` (`core/src/emission.zig:858-880`):

1. **Snapping.** The ring's bounds are the element's unsnapped bounds
   grown by `offset + width` (`outsetBorderBounds`, `:883`), and only
   then snapped to whole pixels (`snap`, `:270`, which rounds each edge
   on its own), while the control's fill is its own bounds snapped. At a
   fractional position, or a scale where the offset or the width is a
   fraction of a pixel (2 units at 1.25× is 2.5 pixels), each edge of
   the ring rounds apart from the fill's edge beside it, so the gap is a
   pixel wider on one side than the other. The widths themselves are
   never snapped. Other places outset or inset a snapped rectangle in
   units the same way and may show it too: shadows' and glows' bounds
   (`:677-739`), dividers (`emitDividers`), the corner radii clamped to
   snapped bounds (`:617`, `:873`), the scrollbar's inset thumb and the
   slider's ring round the whole slider in `zui_widgets`.
2. **Order.** The ring is pushed at the end of its element's subtree, in
   its element's layer (`level.z`), so a sibling declared after it draws
   its hover fill, or anything else, over the part of the ring outside
   the control. Nothing draws the ring after its neighbours.
3. **Corners.** `outsetBorderRadius` (`:895`) grows each radius by
   `offset + max(width)` and keeps a square corner square, but the ring
   is drawn only when the offset is positive (`drawn_outside`, `:868`):
   a negative offset, a ring inside the control, is ignored and drawn on
   the control's edge, with the control's own radius. The corner shape
   (`cornersIn`) is not adjusted for the outset either, so a squircle's
   ring is a squircle of the larger box, not the curve parallel to the
   control's.
4. **When it shows.** `widgetState` (`core/src/context.zig:2696`) is
   `.focused` whenever the element has focus and is not pressed or
   hovered, however focus came: a click focuses a control and shows its
   ring, and hovering a focused control hides it. The core keeps no
   record of whether the user is navigating with a pointer or without
   one. `11-polish:29-overlays`' tooltip guesses it: it shows at once
   when its anchor gains focus without a press
   (`core/zui_widgets/zui_widgets.zig:3891`), and this item's rule
   replaces that guess.

**Plan.**

1. Snap first, then grow: the ring's rectangle is the control's snapped
   rectangle grown, on every side alike, by the offset and the width
   each rounded to whole pixels (at least one pixel of width), and its
   radii follow from those whole-pixel amounts. Audit every other place
   that grows or shrinks a snapped rectangle by units (the list above)
   and make each round its amount, not its edges, with a test at a
   fractional position and at 1.25× and 1.5×.
2. The ring above its neighbours: emission keeps the focused element's
   ring aside and draws it after the rest of the layer that holds its
   element (still inside that element's clip and transform, so a
   scrolled-away control's ring is cut off with it, and a floating layer
   above still covers it). At most one ring a frame, so it costs one
   kept command.
3. Corners for any offset: a positive offset grows each radius by the
   offset and the width, a negative one shrinks it, to no less than 0,
   and a ring inside the control is drawn inside it; the corner shape
   draws the curve parallel to the control's, as
   `11-polish:17-nested-corners` does for nested boxes.
4. Focus visible: the core keeps whether the focus is to be shown, from
   the record's events. It turns on at the first input that navigates
   without a pointer, whatever device sends it: the keyboard's (Tab and
   Shift+Tab, the arrows, Home, End, Page Up and Down where they move
   focus), a gamepad's or a remote's directional pad, a rotary control
   that steps focus, a switch device, and an accessibility action that
   moves focus (a screen reader, voice control). The rule is the kind of
   input, not the device: a new source of navigation events turns it on
   without changing the rule. As in browsers, it turns on too at any key
   pressed while a control has focus, but a modifier alone or a key
   pressed with Ctrl, Alt or the system key held, so Space on a clicked
   button shows its ring. It turns off at a pointer's release (a click
   or a tap), not its press; a press cancelled by Escape leaves it on.
   Hover and the wheel do not change it. A control that takes typed text
   shows its ring however it was focused, as a text field, a search
   field, a number stepper's entry and an editable dropdown do.
   `widgetState` answers `.focused` only while the focus is shown, and a
   focused control keeps its ring while hovered or pressed, the state's
   fill and the ring drawn together. A query, `ui.focusVisible()`, lets
   a custom control follow the same rule. The tooltip shows at once on
   focus only while the focus is shown.

**Done when.** A test at fractional positions and at 1, 1.25, 1.5 and 2
times scale finds the gap between ring and fill equal on all four sides,
and each other outset the audit found as even; a sibling declared after
a focused control and hovered draws under its ring; a ring at offsets
−2, 0 and 2 has corners parallel to its control's, for round and
squircle corners; `zui_testing.Driver` tests show the ring after Tab and
after a gamepad move, after an accessibility action and after Space on a
clicked button (not after Ctrl+S), hide it after a click's release, keep
it after a press cancelled by Escape and while hovering, and show it on
a text field focused by a click; the audit is clean for every
component's `glance` permutations; `counts` within 2% of the parent
commit; the tour looks the same but for the ring.

**Waits for** `11-polish:29-overlays`, which changes the same widgets
and returns focus to an overlay's opener.

**Spec.** §7, §11.2, §13.2, §18, §19.2.

**Status.** Done, in four slices. Slice 1: emission snaps the control
first and grows the ring from it by its offset and widths rounded to
whole pixels, a width to at least one (`wholePixels`,
`lineWidthsInWholePixels` in `core/src/emission.zig`); the audit found
the same flaw in dividers, shadows' offset and spread and the
scrollbar's thumb, each now rounding its amount (`Ui.pixelsPerUnit()`
for the widget); the corner radii were already clamped to snapped
bounds. Slice 2: the focused element's border is kept aside
(`Ui.KeptRing`) and drawn after the rest of its layer, inside the clip
and transforms it was declared in. Slice 3: a negative offset draws the
ring inside its control, and each corner follows the control's at the
ring's distance, a chamfer's cut by (2 − √2) of it. Slice 4:
`ui.focusVisible()`, kept from the record's events by the browsers'
rule; `widgetState` answers `.focused` only while it is on; Escape
cancels a press, whose release then keeps it; the widgets draw a ring
only while it is on, but the text field, search field and number
stepper, which show it however focused; the tooltip shows at once on
focus only while it is on; `zui_testing.Driver` gains `scale`,
`pressDirection` and `tabTo`. Tests: `core/src/tests/focus_ring.zig`
(fractional positions at 1, 1.25, 1.5 and 2 times; a hovered later
sibling under the ring; clip and transform; offsets −2, 0 and 2, round,
continuous and chamfered), the scrollbar's in `containers_tests.zig`,
and *When the focus ring shows* in `inputs_tests.zig` (Tab, a gamepad's
move, an accessibility action, Space but not Ctrl+S, a click's release,
a press Escape cancels, hover and the wheel, a text field focused by a
click); the `glance` audit stays clean. counts, each slice against its
parent: at most +0.07%, +1.02% (4096 interactive boxes, endFrame),
+0.02% and +0.07%. The tour's cycles print `diagnostics ok: true` on
raylib and on the native host, and its screenshots match those taken at
`a0747c6` but for timings.

## 11-polish:46-dropdown-above-its-overlay — A dropdown's list above the overlay it opens in

A bug the owner found: a dropdown opened inside a popover or menu draws
its list under the triggers of the dropdowns declared after it.

**Grounding** (at `bc12c78`). The tour's preferences menu is a popover
(`apps/tour/src/tour.zig:327`) holding three dropdowns one after another
(`apps/tour/src/preferences_menu.zig:32`, `:36`, `:44`). A popover
floats its panel at `look.layer + 1`
(`core/zui_widgets/zui_widgets.zig`, `popover`), `popup_layer + 1`,
since `lifted` gives every floating part `popup_layer`
(`const popup_layer = 100`). A dropdown's `declarePopup` floats its
backdrop at `list.layer`, 100, and its list at `list.layer + 1`, 101:
the list ties with the panel it opened in, so the triggers declared
after it in that panel paint over it, and the backdrop lies under the
panel, so a click on another trigger reaches the trigger rather than
closing the list. A layer is a fixed number, not one above the element
the overlay opens from.

The dialog's close button (`dialogClose`) mirrors its own position under
right-to-left layout, as the avatar's presence dot did until
`11-polish:30-feedback-and-media` found the core already flips a
floating element's anchors, so the button is likely mirrored twice and
lands back on the left; the owner asked for it to be fixed with this.

**Plan.** An overlay that opens from inside another floats above it: its
backdrop and its surface take layers above the layer of the floating
element its anchor is in, whether by a widget-level rule in
`zui_widgets` or by a floating option of the core (one relative to the
enclosing layer), chosen by what the tests show, and SPEC.md changed if
the core gains it. Every overlay that can open inside another (dropdown,
menu, popover, tooltip) follows the same rule. The dialog's close button
takes its place once, through the core's flip, in both directions.

**Done when.** A `zui_testing.Driver` test opens a dropdown inside a
popover above a second dropdown and finds the list's commands painted
after the second trigger's, and a click on the second trigger closes the
list; the tour's preferences menu shows it on raylib (a screenshot); the
dialog's close button sits at the trailing corner in both directions,
tested; the test card's snapshots, approved again only if a layer number
changed, and `counts` within 2%.

**Waits for** nothing.

**Spec.** §8.4, §19.2.

**Status.** Done, in one commit, in `zui_widgets` alone, since the
public API was enough: the core's `z` stays the frame's. A menu, a
context menu, a popover and a dialog make their surface's layer the
enclosing overlay's (a `ui.state` slot under a fixed id) from their
opening until their `end`, which restores the one before, so the handles
`Menu`, `Popover` and `Dialog` carry it. A dropdown's list, a menu, a
popover, a tooltip, a dialog and a slider's bubble declared inside take
the layers above it where their skin's are not already higher
(`overlayLayer`), their backdrop or scrim with them, so the list paints
after the triggers declared after it and a click on one of them reaches
the backdrop and closes the list without opening the other, as a click
outside does. The parts floating within a control, a toggle's thumb, a
slider's ticks, the tabs' indicator, a spinner's arc, a skeleton's
highlight and an avatar's presence dot, count their layer from the
enclosing surface's (`inEnclosingLayer`): a toggle's thumb in a popover
painted in layer 1, beneath the panel at 101, as the tour's "Keep open"
switch did. An overlay at the page keeps its skin's layers, so the test
card's snapshots are unchanged. The dialog's close button anchors at its
top right with its offset inward and lets the core's mirroring place it,
as the avatar's dot does: it had been mirrored twice and sat at the left
in both directions. Tested in `core/zui_widgets/overlays_tests.zig` with
`zui_testing.Driver`, each failing before the fix: the dropdown in a
popover above a second one, the list painted after the second trigger
and closed by a click on it; a menu, a context menu, a popover, a
tooltip, a dialog and a slider's bubble inside a popover each above its
panel, and each but the tooltip and the bubble closed by a click on a
trigger beneath; the controls' floating parts in a popover never beneath
it; the close button at the right left to right and at the left right to
left. The tour is unchanged; a throwaway Driver test on the tour itself
found the density dropdown's list painted after the color vision trigger
and closed by a click on it. The raylib tour cannot open its preferences
menu from the command line, so no screenshot shows it. `counts` was not
run, since `core/src/` is unchanged. A scroll area's `layer` option is
still the application's to set inside an overlay, as the tour's
preferences menu sets it.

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

## 11-polish:48-designs-for-kinds-of-application — Six designs from tokens

Six designs that each push a different part of the design vocabulary,
made from seeds, type and shape alone.

**Grounding** (at `9647de6`). A design is data, a `zui.design.Design` of
seeds, type, corners, density and motion (SPEC.md §18; `themes/src/`),
checked by `themes/src/design_checks.zig`. Every widget must meet §18.4
in every theme, contrast and density (SPEC.md §21, stage 11's *Done
when*), so each design is a cost kept for good. The bundled typefaces
are Atkinson Hyperlegible, Liberation Mono and Tabler Icons
(`text/fonts/zui_fonts.zig:14` to `:42`).

**Plan.** In `themes/`, each with its tests: **professional** (compact,
neutral, a restrained accent), **tooling** (compact, square corners,
monospace for data), **colourful** (high chroma, several accents across
roles), **for children** (roomy, round corners, large targets, a
friendly face), **nerdy** (monospace throughout, terminal-like tones),
and **social** (round avatars and chips, a bright accent). A typeface a
design needs is bundled in `text/fonts/` under a licence that allows it.
Each joins the tour's switcher and `apps/review`.

**Done when.**

- [x] each design passes `design_checks.zig` and the audit in light,
  dark, high contrast, every color vision and every density
- [x] each is in the tour's switcher, and the review passes every
  component's `glance` permutations in it

**Waits for** `11-polish:47-design-switcher`.

**Spec.** §18, §19.9.

**Status.** Done. `themes/src/` adds `professional`, `tooling`,
`colourful`, `for_children`, `nerdy` and `social`, each a file with its
choices and their reasons in its doc comment and a `<name>_tests.zig`:
it resolves at comptime with nothing repaired in every scheme and
density, meets every contrast target in every scheme, density and color
vision with no contrast repair, keeps its status fills apart for every
color vision (`expectTheStatusRolesApartForEveryColorVision`, new in
`design_checks.zig`, which the three desktop languages now pass too),
keeps the default's tones and follows the system's accent. Each also
tests its own claim: professional's comfortable column is the default's
compact and its accent's chroma under 0.1; tooling's corners are square
but the indicator's and its data is in monospace at body size;
colourful's seven hued categories are at chroma 0.24, 40 degrees apart,
their fills at least 0.1 apart in OKLab in light and dark; for children
spaces wider than the default at every density and sets every text role
larger, in Comic Neue; nerdy is monospace throughout on one green, its
success moved to cyan; social draws controls, chips, images and
indicators as pills at every density. What a design asks of the
application beyond its `zui.design.Design` is a `zui_themes.Profile`
(`themes/src/profile.zig`, in `zui_themes.profiles` under the design's
name): its `Kind` (`desktop`, `application`, `website`, `game`) and the
`Face` its text is set in (`application`, `monospace`, `comic_neue`),
which the application maps to its fonts; `Design` is unchanged. Comic
Neue Regular and Bold 2.003 (OFL 1.1, from google/fonts at 23bf052, 113
KB together) join `text/fonts/`. The tour lists the designs by kind, the
default first, then the desktops, then the applications, labelled from
their names (`For children`); the dropdown has no group headings, which
wait for a dropdown with sections. `designWith` maps each design's face
to the tour's typefaces, which gain `comic_neue` and `comic_neue_bold`.
For children's comfortable spacing stops short of the default's roomy:
at the default's roomy, Clickable chaos's sliders were squeezed to 20
units in its 300-unit card.

The review's new test examines every `zui_widgets`, `zui_widgets_data`
and `zui_widgets_views` permutation at `glance` (474) in zui's default
and every `zui_themes` design, in zui's real fonts, and finds nothing.
It found three faults in the widgets, in the default too, which are
fixed in the widgets: a **table** whose columns were wider together than
it, as at compact density and 200% text, squeezed its rows past its edge
and cut the cells there short, so it now scrolls sideways under its
header (an element `<table>.columns` and a horizontal scrollbar); a
**link** shorter than the pointer's floor, as "Help" at a body of 14 or
less, was hit across only its text, so it now takes the floor in both
directions, its text and underline centred at their own width; and a
**number stepper**, the property grid's editor for an unbounded number,
held its height at its control height while its value grew taller under
large text, so the value overlapped the next row's control, and it now
grows to its value. Each has a regression test in its module that fails
on the old widget. Measured: `zig build counts` compares 195 counts with
`d552051`'s, every one +0.00%; the themes' 34 tests, the tour's 149 and
the review's 13 pass in Debug, the themes' and the tour's also in
ReleaseSafe and ReleaseFast; `--dump --every-screen` over 17 screens in
10 designs cuts no text short.

## 11-polish:49-more-designs-from-tokens — More designs from tokens

The rest of the owner's list of 2026-11-27 that seeds, type and shape
can express.

**Grounding** (at `9647de6`). As
`11-polish:48-designs-for-kinds-of-application`'s.

**Plan.** As `11-polish:48-designs-for-kinds-of-application`'s, for:
**angular**, **fun**, **maximalist**, **boring**, **hobby** and
**niche** for applications and websites; **futuristic**, **dystopian**
and **alien** for games, as far as color, type and shape carry them. A
design that turns out to need drawing the vocabulary lacks moves to
`11-polish:50-decorated-designs`.

**Done when.** As `11-polish:48-designs-for-kinds-of-application`'s, for
each.

**Waits for** `11-polish:48-designs-for-kinds-of-application`.

**Spec.** §18, §19.9.

**Status.** Done. `themes/src/` adds nine designs, each a file with its
choices and their reasons in its doc comment and a `<name>_tests.zig`
that resolves it at comptime with nothing repaired, meets every contrast
target in every scheme, density and color vision with no contrast
repair, keeps the default's tones, follows the system's accent and tests
its own claim. For applications: **angular** (every corner chamfered,
none square, chips and indicators cut to hexagons and diamonds; a hot
vermilion #E4572E on a grey with no chroma; a perfect-fourth scale of
1.333; linear tweens), **boring** (an accent of chroma 0.028 on a grey;
a flat 1.125 scale; the default's shapes and spacing; every tween
landing at once and stiff springs) and **hobby** (walnut #8A5A2B on
linen, one warm family; earth-toned categories at a chroma of 0.1 or
less; unhurried tweens). For websites: **fun** (orange #FF7A1A on a pale
sky 203 degrees away; a 1.333 scale; controls pressed to 90%, the most
of any design, on loose springs), **maximalist** (an ultraviolet accent
at a chroma of 0.28 on a rose-lilac neutral of 0.019; eight vivid
categories 45 degrees apart; a 1.5 scale whose display is over five
times its body; every spacing tier at least the default's; pill controls
on sharp cards, shapes that do not agree) and **niche** (chartreuse
#9ACD00 on mauve; danger, warning and success moved to 350, 55 and 185,
each 20 degrees or more from the resolver's and 40 from the accent; 14
on a 1.5 scale; square boxes beside round tags and pictures). For games:
**futuristic** (electric cyan #00A8E8 on a cold white of one cool family
in every scheme; continuous corners; no tween over 200 ms and stiffer
springs than the default's), **dystopian** (sulfur #A39A3B on concrete,
both of chroma 0.12 or less; monospace throughout; square or sharp
corners but the indicators'; every tween at least 1.5 times the
default's and eased in, every spring at most half as stiff) and
**alien** (acid green #7DDF3A on a violet neutral 171 degrees away;
danger, warning and success moved to 350, 45 and 190; continuous corners
soft or pill on every role; swaying tweens eased at both ends and a
pressed control that swells to 103%). The bundled faces serve them all:
no font is added, and `Face` and the tour's `fontsOfFace` are unchanged,
as dystopian is `monospace`. `design_checks.zig` gains `hueDistance`,
`tweensOf` and `springsOf`, which colourful's test and the new ones
share. The tour lists them by kind, the applications', then the
websites', then the games' (`designs.zig` is unchanged and its test
names them), and each passes the tour's every-screen audit and the
review's `glance` test. Nothing moves to
`11-polish:50-decorated-designs`: each of the nine is a look that
colors, type and corners carry as far as the owner's list needs, but
what only drawing can add stays that item's: a game's HUD glow, an
alien's ornament, a dystopian's grime. Measured: the themes' 76 tests
and the tour's 149 and the review's 13 pass in Debug, and
`--dump --every-screen` cuts no text short in any of the 19 designs.

## 11-polish:50-decorated-designs — Designs that need more than tokens

Designs whose look is in their drawing: bevels, textures, ornaments and
pixels.

**Grounding** (at `9647de6`). A border has one color, an image has no
source rectangle, and there are no paths (`17-draw:07-vocabulary`'s
Grounding, `core/src/commands.zig:61-133`); `17-draw:07-vocabulary` adds
image source rectangles, more gradients and paths, not a border's color
per side. A design cannot name images of its own (SPEC.md §18).

**Plan.** What the designs need, each as an optional command or field
with its lowering: a border's color per side, for bevels; images cut in
nine by a source rectangle, for frames; a repeated texture, for paper,
stone or grime; and snapping to a coarse pixel grid with nearest
sampling, for pixel art. A design may then carry images and a typeface
of its own. Then the designs: **retro**, **pixelated**, **fantasy**,
**ancient times**, **cartoon**, **dirty**, **wild nature**, **cute** for
games; **flourished**, **showy** and **over the top** for applications;
a **classic bevelled** design and a **glossy** one in the manner of the
desktop of the late 1990s and early 2000s, drawn from scratch with no
vendor's assets; and **the unstyled web page** and **the 1990s message
board** for websites. Each typeface and image is original or under a
licence that allows it, with its licence beside it. None of
`11-polish:49-more-designs-from-tokens`'s nine moved here, so this item
has the designs of its own list alone; the looks its nine stop short of,
for it to add to them, are a game's HUD glow and panels (futuristic), a
creature's ornament and an organic texture (alien) and grime and worn
paint (dystopian).

**Done when.**

- [ ] each addition is in SPEC.md with its lowering, drawn by the
  reference and every backend
- [ ] each design passes the checks and the review as
  `11-polish:48-designs-for-kinds-of-application`'s do, and is in the
  tour's switcher

**Waits for** `11-polish:49-more-designs-from-tokens`,
`17-draw:07-vocabulary`.

**Spec.** §13.1, §13.3, §18.

**Status.** Not started.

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

## 11-polish:52-port-model — The port the tour simulates

The model every page of the rebuilt tour reads: the Port of Saltmere's
tide, weather, vessels, berths, tugs, cranes, reefers and grid, stepped
by simulated time, deterministic, with no zui in it.

**Grounding** (at `34442b3`). Each screen makes up its own world: Harbor
publishes invented fleet metrics (`apps/tour/src/screens/harbor.zig:8`),
Kanban keeps its own cards, Log Tail its own lines, and Time Machine a
world of balls that is a pure function of its input log
(`apps/tour/src/screens/time_machine.zig`). Nothing one screen does is
seen by another. The tour compiles for `wasm32-freestanding`
(`apps/tour/src/freestanding.zig`), so the model may use no threads,
files or OS calls. `apps/tour/STORYBOARD.md` §2 is the model's design.

**Plan.** `apps/tour/src/port/`, importing only `std`: the tide, a
12.4-hour cycle; weather fronts; a traffic generator whose deep-draft
arrivals bunch around high water; vessels with length, draft, cargo,
position, heading, phase and ETA; six berths; tugs and pilots; cranes;
reefer stacks and a shore-power grid whose controller defers reefers
when crane load passes the soft cap; the port's rules (under-keel
clearance, wind limits, tugs by wind, grid cap); commands (accept,
queue, clear to approach, hold, release for discharge, customs hold,
reassign a crane, report a delay); and the events and telemetry the
pages read. `Port.step` advances by simulated seconds from a seed, a
scenario and the commands given, into storage fixed at `init`, and
`checksum` hashes the state. Four scenarios: *Spring tides*, *Night
gale* with its recorded allision at berth 4, *Peak season* and *Quiet
Sunday*. Its tests are `apps/tour/src/port/tests.zig`, imported from the
tour's.

**Done when.**

- [ ] a scenario stepped twice from one seed and one list of commands
  ends at the same checksum, in all three optimize modes and in the
  tour's `wasm32-freestanding` check
- [ ] in *Spring tides*, most deep-draft arrivals fall within the tide
  windows around high water, and the grid's load, once over its soft
  cap, is brought back under it by deferring reefers
- [ ] *Night gale* stepped as recorded reaches contact at berth 4, and
  the same run with two tugs does not
- [ ] nothing is allocated after `init`, and a command or vessel past
  the model's capacity is refused and counted

**Waits for** nothing.

**Spec.** §6.8, §17.2.

**Status.** Done. `apps/tour/src/port/` (`port.zig`, `tide.zig`,
`weather.zig`, `scenarios.zig`) is the model, `Port(Capacity)`, with no
allocator: every count is fixed by its `Capacity`, and a vessel, a
command or an incident past it is refused and counted. It keeps only
integers, its tide drawn from a sine table made at compile time, and
draws its randomness at fixed widths, so a day of *Spring tides* ends at
the checksum `0xae34f586afb83463` in all three optimize modes, natively
and on `x86-linux`; two draws of the width of `usize` had first made the
32-bit run differ. Events and telemetry are rings each reader keeps its
own place in, counting what it missed. With `Rules.automatic_planning`,
the model accepts, queues, clears and releases vessels itself, so the
port lives with no one at the board; the captain portal's vessel waits
for its master's request. In *Spring tides*, at least 80% of deep-draft
arrivals are within 90 minutes of a high water, and the grid is over its
soft cap for at most six ticks running; *Night gale* reaches contact at
berth 4 at 31 knots once a tug is cast off at 03:08, and not when both
are kept or under the rule of two tugs above 25 knots. The tour's `test`
runs `src/port/tests.zig`, and its `check` compiles the model for
`wasm32-freestanding` through `src/port/freestanding_check.zig`. Nothing
of the tour reads it yet: `11-polish:55-schedule-and-harbour` does.

## 11-polish:53-readouts — Readouts that keep their width, and the status bar

Live values that never move what is around them, and the tour's
performance strip replaced by a readout in a status bar.

**Grounding** (at `34442b3`). The tour's strip
(`apps/tour/src/tour.zig:449`) prints each `stat` (`:602`) in
proportional type into a box sized by its text, in rows whose siblings
follow it, so a value that grows a digit moves every stat after it, and
"on input (sleeping)" becoming "in 0.43 s" shifts its whole row. A text
can be measured while declaring (`ui.measureText`,
`core/src/context.zig:1278`), and the `numeric` role sets tabular
figures (SPEC.md §18.6). `zui_widgets_data` has a `statusBar`
(`core/zui_widgets_data/zui_widgets_data.zig:910`).

**Plan.** `zui_widgets.readout`: a value in the `numeric` role, in a
slot as wide as the widest text its options name, aligned to its end,
with a static unit after it, clamped to the slot, and changing at most
every `hold_seconds` (a quarter of a second by default) while the frames
between keep its last text; its `zuiPreviews`, its row in SPEC.md §19.2
and the feature tour. The tour's strip gives way to a compact readout at
the trailing end of a status bar (the loop's state, the last frame's
time and frames a second) that opens the performance panel, today's
strip and frame inspector together, pinned above it.

**Done when.**

- [x] a `zui_widgets` test declares a readout beside siblings over
  frames whose values change width, and no sibling's rectangle moves
- [x] the tour's test does the same for the status bar over frames of
  different timings, on every screen
- [x] the readout passes the audit in every scheme and density, and is
  in `core/tests/instantiate.zig`

**Waits for** nothing.

**Spec.** §18.6, §19.2.

**Status.** Done. `zui_widgets.readout` formats its value into a fixed
buffer of `readout_value_capacity` (32) bytes kept in its state slot,
and declares it at the end of a slot as wide as `widest` measured in the
new `readout` part, the `numeric` role, then its unit in `readout_unit`;
a value wider than the slot, or past the buffer, shows the overflow
text. Its text changes at most every `hold_seconds` (0.25 s), and while
a newer value waits it asks for a frame at the instant it may show.
`zui_widgets`' tests hold a readout's siblings still over 9.8, 12.4,
1234.5 and 9.8, and check the hold, the frame it asks for, the overflow
and the numeric role's font; `previews.Readout` is in
`previews.feedback`, so it audits clean in every scheme and density. The
tour's strip and floating inspector gave way to a
`zui_widgets_data.statusBar` ending in three readouts (the loop's state,
the last frame's time and the frames of the last second) that open the
performance panel, a pinned `popover` above it holding the strip's
counters as readouts and the inspector's contents, also on Ctrl+I. The
tour's test holds the status bar, its readouts and the stage still on
every screen for all four fake renderers over 0.05 ms to 1234.57 ms
("999+"), 1 to 999 frames a second and every loop state, and opens and
closes the panel by click, Ctrl+I and Escape, inside the window above
the status bar. Core tests rose from 881 to 885 and the tour's from 33
to 35. Idle, the raylib tour declared 23 frames in 10 s against 19 to 20
before (0.86% of one core against 0.79% to 0.81%): a readout whose value
changes twice within its hold asks for one frame to show the newest.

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

## 11-polish:55-schedule-and-harbour — The schedule and the harbour map on the port

**Plan.** `apps/tour/STORYBOARD.md` §5.2 and §5.3 on the model of
`11-polish:52-port-model`: the model stepped by a producer through the
tour's sources (in `zuiLoader` where there are no threads), commands
back through a ring the tour owns; the Schedule's planning half taking
drags with the conflict check, the reporting half moved by the ships;
the Harbour map with its layers, lighting and `Map rendering`. Kanban,
the Gesture Arena and the Light Lab go.

**Done when.**

- [x] a test drags a vessel to the approach queue with the pointer
  (through the tour's harness, as `zui_testing.Driver` would), clears
  it, and sees it reach *Working cargo* on the board and its berth on
  the map;
- [x] a refused drop says why;
- [x] every page declares in pixels and in cells.

**Waits for** `11-polish:52-port-model`, `11-polish:54-tour-shell`.

**Spec.** §11.4, §11.5, §14, §19.2.

**Status.** Done. Slice 1 of 3 — the port model runs in the tour.
`apps/tour/src/port_feed.zig`'s `PortFeed` owns a `Port(.{})`, steps it
on a producer task by the time the app's `Io` reads, at 30× (real time,
10×, 120× and paused are values of `Speed`), or on the frames where the
`Io` has no concurrency, and publishes a `Snapshot` into a `Latest`, the
model's events into a 256-item `Stream` and its readings into a 512-item
`Stream` only while a page reads them; commands come back through a
32-command ring the tour owns, and the scenario restarts by stopping the
producer through its group. Pages see it as `shell.port`: the frame's
snapshot with `hasWater`, `nextTideWindow`, `forecastWindAt`,
`minimumTugsAt`, the frame's events, `readings`, `followMotion` and
`submit`. The title bar's clock, tide and wind, the status bar's
"Connected · N vessels tracked · grid N%" and the training banner's
scenario and speed read the snapshot; the banner's *Scenario* dropdown
and the port switcher restart the model. The producer sleeps until the
shown minute turns, or a command or a new speed nudges it, and wakes the
frame only when the minute, a count, the wind or a phase changes:
`--measure-idle` on the Overview with raylib went from 22 frames, 0
wakes and 79.6 ms of CPU in 10 s to 6 frames, 5 wakes and 22.5 ms, and
on the native host from 1 frame, 0 wakes and 2.8 ms to 6 frames, 5 wakes
and 15.0 ms: a frame for each minute the port's clock turns. The tour's
tests rose from 25 to 37: the model stepped on the frames equals the
model stepped alone, to the checksum, every run; a command through
`shell.port` reaches the model and a refusal comes back with its reason;
a full ring and a full stream refuse and count; the readouts hold still
as the model runs; both controls restart the model from the scenario's
start. Slice 2 done: the Schedule replaces Kanban as the tour's first
page. Its Board's seven columns follow each vessel's phase in the
snapshot; drags and the keyboard plan calls under a conflict check that
refuses in words and sends nothing; *Clear to approach* sends accept,
queue and clear, with Undo by `hold`; the model's refusals show in a
banner; Ctrl+Up/Down and drops reorder the queue through `reorder`;
cards open and close their room on springs; the Timeline shows each
berth's bookings, deep water, high waters, fronts and now. Tour tests 37
→ 46 in all three modes. raylib `--measure-idle` on the Schedule: 6
frames, 5 wakes, 0.18% of a core. The native cycle panics at frame 150
on Manifest's `overflow_while_shrinkable` in the window Hyprland tiles
it to, as it does on slice 1's commit: a core layout bug, not the
Schedule's. Slice 3 done: the Harbour map
(`apps/tour/src/screens/harbour_map.zig`) draws the port from the
model's snapshots: depth-graded sea, Hollis Bay's anchorage, the pilot
station, the channel with a safe band the tide and the rules narrow and
close, six berths, crane booms, yard and gate. Vessels are AIS triangles
turned to their heading (eight-way glyphs without `.transform`, arrows
in cells), gliding by a spring between snapshots. Click selection fills
a side panel in a `splitPane` (readouts, speed sparkline, *Hold at
anchor*, *Open schedule*); pen, Shift or chip lasso offers *Hold all at
anchor*. The context menu's *Measure distance* works and its hazards are
disabled until the model has them. Pan and zoom with momentum, double
tap and a minimap; layer chips, Weather off pausing the telemetry; lit
from the port clock, with *Map rendering* Full/Reduced/Flat in Settings
› Appearance, Flat matching command by command what a renderer with no
optional commands is given. The Gesture Arena and the Light Lab are
gone. Tour tests 46 → 58. `--measure-idle` on Harbour draws every frame
while a vessel moves (raylib 601 frames, 2.5 s of CPU in 10 s; native
631, 3.1 s), so the rail keeps the Schedule, which idles at 6 frames,
first. The test across both pages
(`apps/tour/src/schedule_and_harbour_tests.zig`) drags Aster Meridian
from Inbound to the Approach queue, clears her in the dialog, steps the
model until her card is in *Working cargo* and finds her drawn inside
her berth on the Harbour map, and sees a refused drop say why and send
nothing, on all four renderers, pixels and cells: tour tests 58 → 60.

## 11-polish:56-captain-portal — The captain portal

**Plan.** `apps/tour/STORYBOARD.md` §5.8 and §5.9, behind the role
switch on every host: *Request a berth* and *Voyage plan*, whose
submissions reach the harbourmaster's Schedule. Cabin Booking and Voyage
go.

**Done when.** A `Driver` test submits a request as the captain, finds
it in *Requested* as the harbourmaster, confirms it, and sees the
confirmation back in the portal.

**Waits for** `11-polish:55-schedule-and-harbour`.

**Spec.** §19.2.1.

**Status.** Done. The captain portal is
`apps/tour/src/screens/captain_portal.zig`: *Request a berth* (vessel,
arrival date and time with the nearest tide window from
`snapshot.nextTideWindow`, cargo, pilot, tugs held to `minimumTugsAt`
with the reason, fresh water, shore power, dangerous goods with a drop
zone for their manifest, contact, notes as a `textField` since zui has
no `textArea`, the tariff with its link; *Submit* only when valid; *Save
draft*; *My requests* following each request to "Berth N confirmed,
HH:MM" with a tide chart) and *Voyage plan* (route, a calendar range for
the passage, planned speed, progress from the model with a progress bar,
*Report a delay* saying whether she keeps her tide window, planned
against sailed speed in a chart, and the operator's line color for the
Harbour map). The rail follows the role, a strip under the title bar
shows the captain's role with a way back, and the bell counts requests
filed since the harbourmaster last opened it. Cabin Booking and Voyage
are gone. Tour tests rose to 67 (79 with the port's) in all three modes:
a request filed as the captain by pointer and keyboard is confirmed in
the Schedule's *Requested* and shows as confirmed in the portal, in
pixels and cells; validation; drafts; kept and lost tide windows after a
delay; the port keeps running across switches and the bell counts; both
pages fit, declare within limits and audit clean in light and dark.
Raylib cycle: `diagnostics ok: true`. Idle in 10 s: Request a berth 6
frames and 49.7 ms of CPU, Voyage plan 25 frames and 133.7 ms, about 19
of them the progress bar's first ease. The native cycle still panics at
frame 150 on Manifest's `overflow_while_shrinkable`, as before.

## 11-polish:57-operations-pages — Dashboard, vessels, manifests, inspections and cargo flow

**Plan.** `apps/tour/STORYBOARD.md` §5.1 and §5.4 to §5.7, each on the
model. Harbor, Harbor X-ray, Manifest, Photo Culling and Bridge go.

**Done when.** Releasing a vessel's containers for discharge moves its
Schedule card's progress; a customs hold cleared in Inspections lets it
depart; each in a `Driver` test.

**Waits for** `11-polish:55-schedule-and-harbour`.

**Spec.** §14, §19.2.1, §19.2.2.

**Status.** Done. Half 1 (330ec06): the Dashboard (§5.1) is the first
page of Operations and the tour opens on it. It reads only `shell.port`:
KPI cards with readouts and six-hour sparklines kept from snapshots,
*Needs you* (forecast wind banner, waiting requests to the Schedule, the
furthest-behind vessel to Vessels), the tide today with a 13 m draft's
windows from `nextTideWindow`, the berths (a row opens her on the
Harbour map through `HarbourMap.showVessel`), an activity feed declared
as a virtual list that keeps events from other pages, and *Export shift
report* as a `Task` with a `progressBar`. Vessels (§5.4) is the
12,400-vessel regional register made row by row, with the model's
vessels and their Δ against the booked ETA, in a sortable, resizable,
multi-select `table` with search and filter chips, and a vessel's page
with Voyage, Ship link (Bridge's log and a fuel chart), Papers
(`KeyedLoads` behind skeletons) and History. Harbor and Harbor X-ray are
retired with their sources. Tour tests went from 79 to 93.
`--measure-idle` on the Dashboard: 6 frames, 0.77% of a core over 10 s;
headlessly it declares at most 3 frames a port minute. *Copy* and
*Export* only toast, because the tour has no path to the host's
clipboard and file dialogs yet (a follow-up through `zuiLoader` and
`ServicesOf(Host)`); `zui_widgets_views.sparkline`'s flat span of 1e-6
is lost in f32 above about 8 and makes NaN geometry, worked around with
`.baseline = 0`, and needs an item of its own. Half 2 (8b1c428):
Manifests, Inspections and Cargo flow, in the Cargo section, retiring
Manifest, Photo Culling and Bridge. Manifests shows each vessel in port
in a holds tree, her containers in a virtual table at a thousand lines a
crane move (1.1 million rows for the Aster Meridian) with ISO 6346 check
digits, a property grid and a status bar of readouts. *Release for
discharge* submits `release_for_discharge`; *Customs hold* submits
`customs_hold` and records the boxes in a customs ledger, a `Latest`
source both pages publish; a `.csv` dropped on Import is parsed in a
`Task` with progress. Inspections shows 4,980 gate captures and the held
boxes in a virtual grid decoded through `KeyedLoads`, with C/D/H, bins,
Ctrl+Z and a loupe; *Clear* submits `clear_customs_hold`. Cargo flow
draws the terminal as a `nodeGraph` with flow-thick, labelled edges and
amber jams, and dragging a crane onto a berth submits `assign_crane`.
Tested: a release moves the vessel's Schedule card (pixels and cells); a
hold set in Manifests keeps her *Working* until Inspections clears it,
then she departs. Tour tests 93 → 108 in all three modes; raylib and
native cycles 0 layer overflows, diagnostics ok; raylib idle 0.785% of a
core. Left for later items: damage claims stay on Inspections (no model
event reaches the vessel's History); a reefer's set point is page state
(no model command); Import does not read the file's contents; yard, gate
and rail flows are derived from the cranes' rates. Found in code this
item did not write: a scrolling element passes its whole content height
up as its preferred size, so a table of about 800,000 rows trips
`overflow_while_shrinkable` (Manifests caps the table's height); a
selected `nodeGraph` node's port labels fail the contrast audit in light
mode (Lc 70.5).

## 11-polish:58-telemetry — Telemetry and the grid's balance

**Plan.** `apps/tour/STORYBOARD.md` §5.10: the model's feeds through a
`Stream`, in waves the tide and the grid make, and controls that change
the system they report on. Log Tail goes.

**Done when.** Pausing the crane shift lowers the grid's load and stalls
discharge, in a test; a burst past the stream's capacity is refused and
counted on the page.

- [x] Pausing the crane shift lowers the grid's load and stalls
  discharge, in a test.
- [x] A burst past the stream's capacity is refused and counted on the
  page.

**Waits for** `11-polish:52-port-model`, `11-polish:54-tour-shell`.

**Spec.** §14.

**Status.** Done. The Telemetry page
(`apps/tour/src/screens/telemetry.zig`) replaces Log Tail. The feed's
telemetry stream takes many producers: one task per
`port.TelemetrySource`, which the stepper hands its readings through a
mailbox of 512, started while a page reads that source
(`PortView.readingsOf`) and stopped when none does, so a feed chip
turned off stops its producer, and the Harbour map now keeps only the
weather's running. Where no task can start the stepper publishes itself.
A reading the full stream refuses is dropped and counted per source, not
kept, and the page's status line names the burst: "dropped N lines
during the AIS burst at 06:12". The page keeps a 4,096-line ring with
INFO and WARN tags, the grid controller's and the crane shift's events
among the readings, a chip per feed, a filter, follow-tail that holds
while scrolled up, each feed's lines a second as sparklines from a
`Latest` sampled 30 times a second, and the grid's load against its soft
cap in a chart. Its controls change the port: *Pause crane shift*;
*Restore reefers*, a new command, `put_reefers_first`, after which the
controller defers no reefer and sheds working cranes one at a time
instead (`Grid.shed_cranes`, events `reefer_priority_changed` and
`cranes_shed`); and the soft cap's stepper, through `set_rules`. The
breaker's rating falls from 6,500 to 5,000 kW: the most any scenario
draws in two days is 5,088 kW with no cap (Spring tides) and 4,448 kW
under the default rules, so a cap raised past the rating trips it and
the default rules never do, which a test checks. The model's checksum
for a day of Spring tides is now `0xa1428f491a57fa2d` with the grid's
new state hashed. Tests: in the model, the paused shift against a twin
(lower load, no crane moves or readings), reefers first (no deferral,
cranes shed and restored), and a trip over the rating; on the page,
pausing the shift (the load falls to the base and the reefers' draw,
discharge and the crane feed stop), a catch-up of 360 ticks refused and
counted with the notice on the page, a chip stopping its producer,
holding and *Jump to latest*, and the audit and fit in both windows. The
sokol renderer drew the first layout's seven sparklines inside a
scrolling panel with 5,085 layer overflows in the native cycle, so the
rates sit in a strip above the log, outside any scroll. Measured: the
tour's `test` passes, 118 tests, in Debug, ReleaseFast and ReleaseSafe,
and `check` natively and for `x86_64-windows`; the terminal's
`--dump --every-screen` cuts no text short; the raylib cycle drew 600
frames and the native one 300, each with 0 layer overflows, 0 glyph
atlas overflows and `diagnostics ok: true`; and the web host's `check`,
`test-demo` (Debug and ReleaseSafe) and `test-site` pass, the last
starting Telemetry's producers from the command palette and finishing
them on Inspections.

## 11-polish:59-incidents-and-stress — Incidents, stress scenarios and the watch window

**Plan.** `apps/tour/STORYBOARD.md` §5.11, §5.13 and §5.14: *Night
gale*'s allision replayed with a checksum and branched; stress scenarios
that push the map past its limits; the watch window, a window where the
host opens one and a pinned popover elsewhere. Time Machine, Break It
and Quiet Machine go.

**Done when.** The replay's checksum matches the recording; two tugs in
the branch avoid contact; the stress scenario's frames keep within their
limits and report what they dropped; the watch window idles.

- [x] The replay's checksum matches the recording, in a test that drives
  the Incidents page.
- [x] Two tugs kept fast in a branch from before 03:08 avoid contact, in
  a test.
- [x] A stress scenario past the limits keeps every frame within them,
  reports what it dropped, and recovers.
- [x] The watch window idles.

**Waits for** `11-polish:55-schedule-and-harbour`.

**Spec.** §6.6, §6.8, §17.2.

**Status.** Done. The Incidents page
(`apps/tour/src/screens/incidents.zig`) replaces Time Machine. It
records *Night gale* once, the first time it is shown: 240 ticks of a
copy of the port model, 02:40 to 03:20, on rings sized for the page
(`replay_capacity`, the tour's 96 vessels), keeping each tick's checksum
and what the replay draws of Kestrel Ore, and the markers her events
make: cleared 02:41:00, tugs fast 03:03:50, one tug cast off 03:08:00
and contact 03:15:10 at 1.42 m/s in a 31.4 kn gust (the storyboard said
03:12; the model puts it at 03:15:10, and the storyboard now does too).
A `timeline` scrubs it, Ctrl+Left and Right jump between the markers, a
button per marker jumps to it, and Play runs it at 60×, asking for a
frame only at each tick. Every seek steps the replay on, or again from
the scenario's start when it goes back, and a line under it says whether
its checksum is the recording's. *What if* copies the run to the
scrubber's instant with only the commands scripted before it, then keeps
the `numberStepper`'s tugs fast (1 or 2) instead of the rest, and runs
on for up to three hours: from 03:04:00 two tugs bring her alongside at
no more than 0.15 m/s and one strikes the quay again. The page also
keeps the live run's incidents from the model's events, on any page, and
lists them beside the recorded one with their account; their replay,
which needs the live model's command log, is left for later. (Carrying
them in the snapshot instead took `zui_wire`'s comptime check of the web
host's deliveries past its branch quota.) The storyboard's *Propose
rule* is left out until `11-polish:60-rules-that-spread` adds Settings ›
Port rules, the approach is drawn as a schematic of the channel and the
last 400 m rather than by the Harbour map, which draws only the live
snapshot, and the approach speed is not offered, since in the model it
changes how long she takes and not whether she touches. Tests
(`apps/tour/src/incidents_tests.zig`): at each marker, forward and back,
the replay's checksum is the recording's and that of the tour's own
`Model` stepped alone; a branch from 03:04:00 with two tugs has no
contact and with one has, and one from 02:40:00 begins at the
recording's checksum; Ctrl+Right and Left on the focused track jump
marker to marker; Play advances at most a tick a frame and stops at
03:20; an allision of the live run, on *Night gale*, is listed and
opens; and the page audits clean in light and dark, within 256 layers
from 1100×700 to 2560×1440.

*Settings › Developer* replaces Break It: `zui_debug`'s panel, and
*Stress scenarios*, two sliders the Harbour map follows. Up to 8,000
extra AIS targets are scattered on the chart, each where its number puts
it, and drawn to the map's display limit of 4,096, unclipped so that
they start no layer of their own; up to 24,000 range rings are declared
after the rest of the frame, so its element limit (16,384) drops them
and nothing else. Under the toolbar the map says "showing N of M
vessels: display limit" and how many rings the last frame kept; the
status bar's *Diagnostics* turn amber, and a click opens the performance
panel, which lists the limit; *Back to normal* recovers. The
storyboard's telemetry rate and container rows in view, and the *Peak
season* scenario's own controls, are left out: Telemetry already shows a
burst past its stream's capacity, and Manifests' table is virtual. Tests
(`apps/tour/src/stress_tests.zig`): both sliders driven to their ends,
in pixels and in cells, keep the frame within its element limit, the
shell, the map and the port's vessels whole, with both notices and the
warning shown and the panel opened by it, and after *Back to normal* the
frame is ok and every count is back; 6,000 targets add no more than 16
layers to the map's at any window size from 1100×700 to 2560×1440;
Settings › Developer and the stressed map audit clean; and the keyboard
reaches and changes the section's controls.

*Watch*, on the Dashboard and in *Settings › Developer*, replaces Quiet
Machine. Where the tour opens no window of its own, which is every host
today, the watch is a `popover` pinned above the status bar on every
page: the port clock, the tide, the wind, the next arrival's countdown
and the grid's load, each a `readout`, and in its foot the frames of the
last minute against a 60 Hz loop's 3,600; *Compare* asks for every
frame, and `--watch` opens it at start. A window of its own, on a host
that opens many, needs the tour's `zuiDeclare` and `zuiLoader` to take a
`zui.WindowId` in `zui_tour.App` and every target, so it is left for a
later item (ARCHITECTURE.md §7). Tests
(`apps/tour/src/watch_tests.zig`): the Dashboard's *Watch* opens it
pinned above the status bar on every page in both windows, in pixels and
in cells, a page changes beneath it, and *Close* closes it; following
the frames a sleeping host runs with the heartbeat off, each of 40 shows
a changed text or, the frames stepping the model, is the step whose wake
shows it next, 40 frames over some 40 s; *Compare* asks for frames at
once; the foot's count; and the watch audits clean within 16 layers of
its page from 1100×700 to 2560×1440. The rail's tenth page is now
Settings, so its shortcut test checks the ninth.

Measured: the tour's `test` passes, 140 tests, in Debug, ReleaseFast and
ReleaseSafe, and `check` natively (with `wasm32-freestanding`) and for
`x86_64-windows`; the terminal's `--dump --every-screen` cuts no text
short; the raylib cycle drew 600 frames and the native one 300, with and
without `--watch`, each with 0 layer overflows, 0 glyph atlas overflows
and `diagnostics ok: true`; raylib's `--measure-idle` on the Dashboard
used 55.5 ms of CPU over 10 s (0.555% of one core), 6 frames and 5
wakes, and 58.0 ms (0.580%), 6 frames and 5 wakes with the watch open;
and the web host's `check`, `test-demo` (Debug and ReleaseSafe) and
`test-site` pass.

## 11-polish:60-rules-that-spread — Port rules that spread, the handbook, About zui and the easter egg

**Plan.** `apps/tour/STORYBOARD.md` §4.2, §5.12's Port rules and
Simulation, §5.15 to §5.17, and the vessel's *Papers* in six views (§6).
The Overview, Tokens, Field Guide, Settings Form and One Declaration go,
`apps/tour/README.md` describes Berthline, and `docs/feature-tour.*` no
longer name the retired Kanban, Cabin Booking and Voyage.

**Done when.** Raising the under-keel clearance withdraws tide windows
in the Schedule, the map and the portal, in a test; no screen of the old
tour is left; the terminal's dump of every page passes.

**Waits for** `11-polish:56-captain-portal`,
`11-polish:57-operations-pages`, `11-polish:58-telemetry`,
`11-polish:59-incidents-and-stress`.

**Spec.** §18, §19.

**Status.** Done. *Settings › Port rules* is a `propertyGrid` over the
port's rules (`apps/tour/src/screens/settings.zig`), in metres, knots
and kilowatts, a dot marking a rule changed from the port's default: the
under-keel clearance, the berthing wind limit (the model holds one for
every berth, so the storyboard's "per berth" is one limit for all), the
tugs by length and in high wind, what a full grid keeps working and its
soft cap, with *Back to the scenario's rules*. Each change goes to the
model as `set_rules` or `put_reefers_first`, the grid showing what it
sent until the snapshot has it, and every page already plans by the
snapshot's rules: a raised clearance withdraws the Schedule's tide
windows ("no tide window" on a queued card), closes the Harbour map's
safe band and takes the captain portal's earliest window away. The
model's `rules_changed` now counts the tide windows a change withdrew
from the vessels bound in, and Telemetry keeps its line ("rules UKC 3.0
m and a 4500 kW soft cap applied, 1 tide window withdrawn") even while
another page is shown. *Settings › Simulation* chooses the scenario, the
speed, the weather's severity and the traffic's volume
(`port.Conditions`, a new `set_conditions` command, which the feed keeps
for each restart, and the snapshot carries for the forecast), and a
`banner`'s *Restart scenario* runs it again the same; at 100% the run is
the scenario as written, so no checksum moved. The Handbook
(`screens/handbook.zig`, F1 or the rail's More) replaces the Field
Guide: Start here, Berthing, Cargo, Weather, Systems and For developers
on `tabs`, `breadcrumbs`, interactive `card`s with their own menus and
`scrollArea`s, *For developers* listing the zui features each page leans
on and logging the gestures made on a pad. The first section is *Start
here*, not the storyboard's *Getting started*: in the breadcrumbs, the
WebGL drawing of that "g" differs from the CPU reference by 2 in a pixel
`test-draw` classes as a rectangle's interior, whose tolerance is 1.
*About zui*, a `dialog` from the account menu, the command palette's
Help and *Settings › About*, replaces the Overview, with the
storyboard's paragraph and a picture of the frame; chosen from the
palette it opens once the palette has given the focus back, so Escape
closes it. Three clicks on its wave, or "make waves" typed into the
palette, show Sea state 9, Clickable Chaos kept as it was, where the
renderer draws `.transform`; no rail, palette page or Ctrl+PgUp/PgDn
lists it, Escape goes back to the page it came from, and elsewhere the
wave does nothing. A vessel's Papers tab gains *Preview as the master
sees it*: her port dues statement declared once and shown in six views
of one state (`screens/dues_statement.zig`, One Declaration's approach).
The Overview, Tokens, Field Guide, Settings Form and One Declaration are
gone; the terminal's dump and the native remote's script start on the
Dashboard, the web host's checks walk the Handbook, Settings and "make
waves", and `test-draw` compares the thirteen pages. No widget had to be
added. Tests: driven by `zui_testing.Driver` with the loaders after each
frame, a clearance typed into Port rules withdraws Hollis Bay's window
on her Schedule card, closes the map's band and the portal's window, in
pixels and in cells (`apps/tour/src/rules_tests.zig`); two restarts
under chosen conditions give one checksum; the model's withdrawn count
and its conditions; About zui from its three places, the wave and the
words where transforms are drawn and where they are not, F1 and the
gesture log, and the Handbook and the dialog audited in light and dark
in pixels and in cells (`apps/tour/src/about_tests.zig`); the dues
statement's six views fit, settle together and audit clean
(`apps/tour/src/vessels_tests.zig`); and every Settings section, reached
and changed by keyboard. Measured: the tour's `test` passes, 160 tests,
in Debug, ReleaseFast and ReleaseSafe, and `check` natively (with
`wasm32-freestanding`) and for `x86_64-windows`; the terminal's
`--dump --every-screen` cuts nothing short on its 13 pages in four
designs; the raylib cycle drew 600 frames and the native one 300, each
with 0 layer overflows, 0 glyph atlas overflows and
`diagnostics ok: true`; `--measure-idle` on the Dashboard used 59.9 ms
of CPU over 10 s (0.599% of one core), 6 frames and 5 wakes on raylib,
and 26.5 ms (0.265%), 6 frames and 5 wakes on the native host; and the
web host's `check`, `test-demo` (Debug and ReleaseSafe), `test-host`,
`test-draw` and `test-site` pass.

## 11-polish:61-tour-host-services — Copy, Export and Import through the host

Berthline's *Copy IMO*, *Copy summary*, *Export shift report* and
Manifests' *Import* use the host's clipboard and file dialogs where the
host offers them.

**Grounding** (at `56ece10`). The tour reaches no host service: these
actions end in a toast saying the host gives Berthline no clipboard or
file dialog (`apps/tour/src/screens/dashboard.zig`, `vessels.zig`,
`manifests.zig`), and Import gives the inbound vessel the manifest the
port generates instead of reading the file.

**Plan.** A path from the tour's pages to the host's services through
`zuiLoader` in `apps/tour/src/root.zig`, guarded by `ServicesOf(Host)`
so a host without one keeps today's toast; Import's `.csv` read and
parsed in its `Task` with progress.

**Done when.**

- [x] a headless test with a host that offers a clipboard and file
  dialogs copies the IMO, exports the shift report, and imports a `.csv`
  whose rows reach Manifests
- [x] on a host without them, the toast stays, and the tour still
  compiles for `wasm32-freestanding`

**Waits for** `11-polish:57-operations-pages`.

**Spec.** §16.

**Status.** Done. A page asks for a service while it declares, through
`HostServices` (`apps/tour/src/host_services.zig`), which the shell
hands every page: a copy's text, kept in 1 KiB, or a file dialog, the
report's save dialog or the import's open dialog. `zui_tour.App` sets
what the host offers from `zui_app.ServicesOf(Host)` at `init`, and its
`zuiLoader` makes the calls after the frame, guarded by `has_clipboard`
and `has_file_dialogs`, so a host without them compiles no call. Each
answer comes back through a new source, `Sources.host_replies`, a
`Stream` of four `zui.ServiceReply(1024)`, into which the loader also
answers `.failed` for a call the host refused; the tour hands each reply
to the page that asked, whichever page is shown. *Copy IMO* and *Copy
summary* copy and say so in a toast; *Export shift report* opens the
save dialog when its task finishes and writes the report where it
points, and a dialog closed without a choice keeps the report for the
toast's *Copy*, which copies it whole. Manifests' *Import* opens the
dialog from its drop zone's *choose a file*; the chosen file, or one
dropped, is read in the loader into a 16 KiB buffer, and parsed 32 lines
after each frame in its `Task`, its progress the share of the file
parsed. A line is an ISO 6346 ID with its check digit, a size code, the
gross weight in tonnes and the contents; a first line that names no
container is the header, any other is refused and counted, and lines
past the 256 kept are left out and counted in the toast. The lines kept
take the place of the first lines of the next inbound vessel's manifest
in the table, the container's papers and the status bar's TEU; the rest
stay the port's. A file the host cannot read, one too large and a path
too long each end the import with a toast saying why. Reading and
writing go through `std.Io.Dir` only for a host with file dialogs, not
on `wasm32-freestanding`; a host without services, as in a test of the
tour alone, keeps today's toasts, which no longer say "yet". Tests
(`apps/tour/src/host_services_tests.zig`): `zui_app` runs the tour on a
host with a clipboard and file dialogs, which copies the IMO, exports
the report to a temporary file that matches `report()`, copies the
summary, keeps a cancelled report for *Copy* and copies it, and imports
a `.csv` with a byte-order mark, a header and a line whose check digit
is wrong, whose three lines reach the table; without a host, the toasts
stay and nothing is asked; and a line's parsing. Measured: the tour's
`test` passes, 146 tests, in Debug, ReleaseFast and ReleaseSafe, and
`check` natively and for `x86_64-windows`, which builds the tour for
`wasm32-freestanding`; the terminal's `tour -- --dump --every-screen`
passes; raylib's cycle draws 600 frames and the native host's 300 with 0
layer overflows, 0 glyph atlas overflows and diagnostics ok; the web
host's `check`, `test-demo` (Debug and ReleaseSafe), `test-site`,
`test-host` and `test-draw` pass, the web host's clipboard now taking
the tour's copies.

## 11-polish:62-port-model-gaps — Damage claims, reefer set points and the yard's flows in the port model

What Inspections, Manifests and Cargo flow show comes from the port
model rather than from the page.

**Grounding** (at `56ece10`). The port model (`apps/tour/src/port/`) has
no event for a damage claim, so a *Damage* verdict in Inspections stays
on that page and never reaches the vessel's History; no command for a
reefer's set point, so Manifests keeps it as page state; and no yard,
gate or rail flows, so Cargo flow derives the yard-to-gate (70%) and
yard-to-rail split and the gate's 06:00–22:00 hours from the cranes'
rates.

**Plan.** In the model, deterministic in integers and importing only
`std`: a damage-claim event, a set-point command that reefer telemetry
(`11-polish:58-telemetry`) can read, and the yard's flows to the gate
and the rail with the gate's hours; then the three pages read them.

**Done when.**

- [x] the model's tests cover each, and its checksum over a scenario
  stays deterministic
- [x] a *Damage* verdict shows in the vessel's History; a set point
  changed in Manifests reaches the model; Cargo flow's yard, gate and
  rail edges come from the snapshot

**Waits for** `11-polish:57-operations-pages`.

**Spec.** §14.

**Status.** Done. Three things the pages invented are the port model's.
A *Damage* verdict in Inspections sends a new command,
`raise_damage_claim` (the vessel's serial, 0 for a box by road, and the
box's line of her manifest), refused for a vessel not in the port's
care; the model counts it (`damage_claims`) and emits
`damage_claim_raised`, which the vessel's History in Vessels lists with
the box's ISO 6346 id. Manifests keeps no set points of its own: a
reefer box plugs into one of the yard's four reefer stacks, and its
papers show that stack's set point from the snapshot and send a change
as `set_reefer_set_point`, bounded to −30.0 to 20.0 °C
(`reefer_set_point_lowest_decidegrees` and
`reefer_set_point_highest_decidegrees`, which the property grid's slider
also takes) and refused out of range (`set_point_out_of_range`) or for
no stack (`no_such_reefer_stack`); the grid's controller cycles the
stack around it, a reefer reading reports it, and
`reefer_set_point_changed` (a `SetPointChange` packed in its value) is a
line of Telemetry's reefer feed. The page shows the value it sent until
the snapshot has it. The yard is the model's: five parts, the four
blocks the cranes fill in pairs (`yardBlockOfCrane`) and the reefer rows
a reefer ship's boxes go to, each counting its boxes and what it sent to
the gate and the rail; trucks take a box a minute from each part while
the gate is open, trains a box each 150 s from each block at any hour,
and the gate's hours are a rule (`Rules.gate_opens_at` and
`gate_closes_at`, 06:00 and 22:00), with `gate_changed` as it opens and
shuts. The snapshot carries the yard, and Cargo flow's yard-to-gate,
yard-to-rail and reefer-to-gate edges, its road and rail readouts and
the gate's state come from those counts, as rates over its half-hour
history, and from the rules; the 70% split and the page's 06:00–22:00
are gone, and a selected yard block, the reefer stack or the gate says
what it holds or its hours. Each is hashed into the checksum; a day of
Spring tides is now `0xb8a49b3fdabb3698`, re-derived from a run and the
same in Debug, ReleaseFast and ReleaseSafe. Tests: in the model, the
claims (hers, one by road, one refused), a set point the controller
holds the stack to and three refused, and a day of the yard (every
discharged box accounted for, none by road while the gate is shut, rail
at night, the gate's two changes at 06:00 and 22:00, and a rule that
shuts it); the determinism run gives both new commands. On the pages: a
held box judged *Damage* in Inspections shows in her History; a set
point moved in a reefer's papers reads back from the snapshot; Cargo
flow's yard edges are labelled while the gate is open, and its gate
edges empty, with *Out by road (gate shut)*, once a rule shuts it. The
snapshot's yard is an array of `YardPart` and the yard's progress stays
in the model, because `zui_wire`'s payload check walks every delivered
type's fields under Zig's default 1,000 backwards branches: the tour's
deliveries now sit exactly at it, so one more field anywhere in the
snapshot fails `hosts/web`'s `check` (`demo-stream`, `replay-input`).
Measured: the tour's `test` passes, 124 tests, in Debug, ReleaseFast and
ReleaseSafe, and `check` natively and for `x86_64-windows`; the
terminal's `--every-screen` cuts nothing short; the raylib cycle (600
frames) and the native one (300) print 0 layer overflows, 0 glyph atlas
overflows, diagnostics ok: true; `hosts/web`'s `check` and `test-demo`
in Debug and ReleaseSafe pass.

## 11-polish:63-color-adjustments-and-high-contrast — Color adjustments and high contrast, named as choices

Two preferences are named as what a user may turn on, not as how the
user differs: the colors the theme holds apart are a *color adjustment*
that is off by default, and contrast is *high contrast*, off, on or the
system's.

**Grounding** (at `244e609`).

- **Color vision is named against a norm.** `zui_design.ColorVision` is
  `enum { typical, protan, deutan, tritan, achromat }`
  (`core/zui_design/color_vision.zig:13`, SPEC.md §18.3), the default
  `.typical` in `Choices` and in `Preferences`
  (`core/zui_design/zui_design.zig:75`, `:93`), the permutations' axis
  (`core/zui_design/permutations.zig:30`) and the tour's choices
  (`apps/tour/src/kit.zig:187`). The tour's row is "Color vision" with a
  dropdown of the tags (`apps/tour/src/screens/settings.zig:224`),
  labeled by `labelFromIdentifier`, so it reads "Typical"; the
  storyboard draws it so (`apps/tour/STORYBOARD.md:664`).
- **The name reaches stored keys.** A permutation's key spells the axis,
  `color_vision=typical`, in 46 verdicts of
  `apps/review/snapshots/session.verdicts.zon`, in
  `core/zui_design/permutations_tests.zig:130` and in the review's
  README (`apps/review/README.md:93`, `:94`).
- **Contrast is named by its levels.** Since
  `11-polish:51-follow-the-system`, `Choices.contrast` is
  `?zui.Environment.Contrast`, null following the system's
  (`core/zui_design/zui_design.zig:63`), and the tour shows "Contrast"
  through `systemDropdown` (`apps/tour/src/screens/settings.zig:92`,
  `:196-197`), whose options are "System (Normal)" or "System (High)",
  "Normal" and "High" (`fixed_contrasts`, `:87`). Reduced motion and
  reduced transparency go through the same dropdown with "Off" and "On"
  (`fixed_switches`, `:88`). The core's `Environment.Contrast` is
  `enum(u8) { normal, high }` (`core/src/input.zig:344`), what the OS
  reports.

**Plan.**

- **`ColorAdjustment`.** `zui_design.ColorVision` becomes
  `zui_design.ColorAdjustment = enum { off, red_green_protan, red_green_deutan, blue_yellow, monochrome }`,
  `Choices.color_vision` and `Preferences.color_vision` become
  `.color_adjustment`, defaulting to `.off`, and the axis and its key
  become `color_adjustment=off`. What each does to the status roles is
  unchanged. The simulations' `Deficiency` keeps its clinical names: it
  is the audit's vocabulary, and no user chooses it.
- **The stored keys are rewritten,** not left to fail: the verdicts'
  keys are renamed in place, their hashes unchanged, since no drawing
  changes.
- **The tour's rows.** "Color adjustments", described as "Hold the
  colors that carry meaning apart, for the colors you tell apart least",
  a dropdown labeled Off, Red–green (protan), Red–green (deutan),
  Blue–yellow (tritan) and Monochrome, given as labels of its own rather
  than the tags'. "High contrast" keeps `systemDropdown`, the pattern
  `11-polish:51-follow-the-system` set for every preference the system
  reports: its label becomes "High contrast" and its fixed options Off
  and On, so its first option reads "System (On)" or "System (Off)", as
  reduced motion's does. `Choices.contrast` and the core's
  `Environment.Contrast` stay, as what the OS reports. The words match
  the code's spelling; `zui_locale` translates them later.

**Done when.**

- [x] no `typical` is left in an API, a key or a label, and
  `rg -n "color_vision|ColorVision"` finds nothing in the code, its
  tests, SPEC.md or the documents a user reads
- [x] the review's verdicts load under their new keys, every one still
  matching, and `zui_design`'s tests of the adaptation pass unchanged
  but for the names
- [x] the tour's Settings shows "Color adjustments" and "High contrast"
  with their choices, each changed by keyboard in the tour's test, in
  pixels and in cells
- [x] SPEC.md §18.3, the feature tour, the storyboard and the review's
  README name the new choices

**Waits for** nothing.

**Spec.** §7.2, §18.3.

**Status.** Done. `zui_design.ColorAdjustment` (`off`,
`red_green_protan`, `red_green_deutan`, `blue_yellow`, `monochrome`)
replaces `ColorVision` in `Choices`, `Preferences`, the permutations'
axis (`color_adjustment=off`), the repairs' kind and the tour's choices,
and `color_vision.zig` is `color_adjustment.zig`; what each does to the
status roles is unchanged, and `Deficiency` keeps its clinical names.
The review's 46 stored keys were renamed in place with their hashes
unchanged; the report's image names, which are made from the key,
changed with it, so `zig build approve` wrote `session.markdown.txt` and
`session.html` again, and nothing else in them changed. The tour's
Settings shows "Color adjustments" (Off, Red–green (protan), Red–green
(deutan), Blue–yellow (tritan), Monochrome) and "High contrast" through
`systemDropdown` with Off and On, so its first option reads "System
(On)" or "System (Off)"; `Choices.contrast` and `Environment.Contrast`
stay. Checked: `zui_design`'s tests, `themes`' tests and `apps/review`'s
test pass with only the names changed, the tour's test changes each row
by keyboard in pixels and in cells, and
`rg -n "color_vision|ColorVision"` finds nothing outside the roadmap's
history.
