## 17-draw:08-stacking-contexts — Stacking contexts

A floating element's layer counts within the subtree that encloses it,
so a part inside an overlay paints above the overlay without arithmetic,
a context's commands stay together for group opacity, and an overlay
that must paint above everything says so.

**Grounding** (at `d552051`).

- **The layer is the frame's.** SPEC.md §8.4: a floating element with
  `z = 1` inside one at 101 paints beneath it. Emission records each run
  of commands outside layer 0 (`core/src/emission.zig:422`) and
  `sortLayers` (`:456`) moves them as a stable sort by `z` alone would
  (`:303`).
- **The widgets count layers by hand.** `overlayLayer`, `enterOverlay`,
  `leaveOverlay` and `inEnclosingLayer`
  (`core/zui_widgets/zui_widgets.zig:6871-6924`) keep the enclosing
  overlay's layer in the context's state, and 38 lines of `zui_widgets`,
  `zui_widgets_data` and `zui_widgets_views` name them. An application's
  floating element inside a dialog that does not call `inEnclosingLayer`
  paints beneath the dialog, and nothing reports it.
- **Moving a run away from its ancestors costs three rules.** A floating
  element on another layer begins every transform around it again
  (SPEC.md §10.1; `core/src/emission.zig:685`, and `:615` for an exit
  ghost); `.clip = .target` pushes its clip again in its layer (§8.4);
  and the focus ring is kept aside and drawn after the rest of its layer
  with its clip and transforms begun again (§13.2;
  `core/src/emission.zig:34`, `:173`, `:1007`).
- **Hit testing follows the layer.** `topmostAt` takes the highest `z`,
  then the last painted (`core/src/interaction.zig:264-272`).
- **Group opacity needs a subtree drawn together.**
  `17-draw:07-vocabulary` composites a group offscreen; a floating
  descendant on a higher layer of the frame is drawn outside it.

**Plan.**

- **Contexts.** The root, every floating element, an element declaring
  `.isolate = true` and an element with group opacity start a stacking
  context. Within a context, its own content paints at 0 in declaration
  order, and the contexts it encloses paint by their `z`, stably, a
  negative one beneath its content. A context's commands are contiguous
  in `Frame.commands()`.
- **The escape.** `.stack = .frame` on a floating element puts it in the
  root's context, ordered by its `z` there, for a scrim, a dialog, a
  toast or a tooltip. It still starts a context of its own, so what
  floats inside it counts from it.
- **Order and hits.** Paint order is the walk of contexts, each sorted
  by `z` then declaration; the hit test takes the region painted last,
  so the two cannot disagree. The fast path stays: a frame whose
  floating elements all sit at `z = 0` sorts nothing, and a context
  whose layered runs already come in order moves nothing. Past the limit
  on layered runs a frame is sorted whole, as now, and counted.
- **What it removes.** The widgets' layer helpers, each part's
  `inEnclosingLayer`, and an overlay's layer counted from the one it is
  declared inside; transforms and `.clip = .target` are begun again only
  across the ancestors between a floating element and its context, or
  the whole tree for `.stack = .frame`. The focus ring is drawn at the
  end of its context.
- **Who reads layers.** `checkCommands` (SPEC.md §19.4) checks that each
  context's commands are contiguous instead of that layers never
  decrease; `zui_agent`'s outline (§19.14.3) names an element's context
  and its `z` in it in place of "layer".
- **Measured.** `zig build bench-compare -- d552051` on the box tree,
  the text wall and a scene of nested overlays added to
  `core/bench/bench.zig`, and `zig build counts`, within CI's 2%.

**Done when.**

- [x] the decision is under *Made* and its §22 question is gone
- [x] SPEC.md §8.4, §10.1, §11.1, §13.2, §13.6.3, §19.2 and §19.14.3
  state contexts, `.isolate`, `.stack = .frame` and the order
- [x] a floating element with `z = 1` inside a dialog paints and is hit
  above the dialog with no layer arithmetic, and one with
  `.stack = .frame` inside an isolated card paints above the card's
  siblings, each tested in `core/src/tests/layers.zig`
- [x] no widget computes a layer from another overlay's, and the four
  helpers are gone
- [x] the tour's screenshots and the test card's approved images are
  unchanged but for the dialog's `z`, and the tour's cycle prints
  `diagnostics ok: true`
- [x] the counts grow by no more than 2%, and `bench-compare` shows no
  slowdown: the counts are within 2%; `bench-compare` called two
  slowdowns, which the owner accepted on 2026-12-01

**Waits for** nothing. The owner chose contexts with the escape on
2026-11-29 ("Stacking contexts" under *Made* in `roadmap/decisions.md`).

**Spec.** §8.4, §10.1, §11.1, §13.2, §13.6.3, §19.2, §19.4, §19.14.3.

**Status.** Done.
`setarch -R zig build bench-compare -- b4a64c3 f0f2190 --core 3 --require-quiet`
on 2026-12-01, in benchmarking mode set by `zui-profile setup` (3,699 to
3,700 MHz over every run), over 100 rounds against the noise bands a
calibration of the same setup then measured (a commit against itself
within 0.5%, so every band at its 2% floor), called two scenarios
slower: the box tree's declaration +2.6% (+2.3% to +2.8%), 57.6 µs to
59.0 µs, still within its 69 µs budget, and the documents view's
`endFrame` +3.0% (+2.7% to +3.2%), 5.3 µs to 5.4 µs. Every other time
was within 2%, among them the box tree's `endFrame` +0.9%, warm text
+0.9% and `init` −2.2%; the nested overlays are new at `f0f2190`, 17.2
µs to declare and 40.0 µs to lay out and emit. The owner accepted both
slowdowns on 2026-12-01 rather than profile them first. The owner moved
it ahead of `17-draw:05-renderers-on-zui-draw`. The root, every floating
element and an element declaring `.isolate = true` start a stacking
context; group opacity does not exist yet, and SPEC.md §8.4 says it will
start one when `17-draw:07-vocabulary` brings it. Emission keeps a stack
of open contexts and, for each floating element its context moves (a `z`
other than 0, or `.stack = .frame` inside another context), a block of
its commands and regions; a context sorts its blocks around its own
commands when it ends, an escaping block moving past them toward the
root's, and the root sorts at the end of the frame. A command's `z` is
that of its outermost context but the root's, so `z` still never
decreases and the whole-frame sort past 64 blocks orders the root's
context exactly (`Diagnostics.sorted_whole_frame`); a context inside it
that cannot keep its blocks reports `Diagnostics.unordered_contexts`.
Each hit region keeps where its commands are painted, moved with them,
and `topmostAt` takes the one painted last. `ElementFlags` grew to 32
bits for `isolate`, since keeping `captures_pointer` as a flag kept the
walk's hit-region test one mask, which the counts needed. In
`zui_widgets`, a dialog, a toast, the command palette and a tooltip
declare `.stack = .frame`, dialogs moving from layer 50 to 102 and
toasts from 60 to 104, above the popups' 100 and 101, so a dialog opened
in a popover or declared inside an isolated card covers everything, and
a dialog's scrim and panel share a `z`, so one opened in another covers
it; menus, popovers, dropdowns and the slider's bubble nest in the
context they open in. The owner chose on 2026-11-30 that dialogs take
the frame, and the test card's approved dialog snapshots were approved
again, their scrim and panel moving from `z` 50 and 51 to 102 with no
other change. `zui_testing.checkCommands(frame)` checks each context's
commands contiguous from the element tree. `zig build counts` against
`b4a64c3`, with the new scene "1000 cells, nested overlays" at 443,594
instructions per `endFrame`: the 4096 interactive boxes +1.52%, 4000
children of one parent +1.13%, the 1000 message lookups +1.54% (11
instructions a frame), the box tree +0.21%, the documents view +0.43%,
the tooltip scenes +0.04% and 0.00%, every text scene and depth 64
lower, by up to 1.62%; every row within 2%. The tour's and the test
card's tests pass unchanged, and `zig build smoke` in `hosts/native/`
and `renderers/terminal/` prints `diagnostics ok: true`. `17-draw:09`
and `17-draw:10` build on the rule.
