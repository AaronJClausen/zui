## 34-consumers:09-guides-gaps — What the guides leave out

An agent found by reading zui's source what the guides should have told
it, and missed what they did not.

**Grounding** (at `b8259117`, a capability test of 2026-12-16 that
rebuilt a web page's animated sign-in in zui
(`zui-effect-capability-test`, `notes/zui-friction.md`)).

- **Not found:** application materials, a GLSL `zuiMaterialColor` given
  to `zui_gpu_renderer.Renderer(.{ .materials = … })`
  (`renderers/gpu/src/renderer.zig:30`, SPEC.md §16.8); the agent
  reported that zui has no application shaders. `plugins/zui/` names no
  material.
- **Found only in the source:** `zui_widgets.focusShown`
  (`core/zui_widgets/zui_widgets.zig:2027`) and `ui.focusVisible()`
  (`core/src/context.zig:3548`); a stream's capacities in the renderers;
  a stream drawn stretched (`16-defects:97-window-sized-streams`).
- **Not used:** `.unchecked(color, reason)` (SPEC.md:6694), for a
  brand's color the audit should list rather than fail.

**Plan.** One paragraph each in the guide that would send an agent
there: materials in `design.md`, with their limits; `focusShown` beside
`widgetState` in `components.md`; streams' capacities and stretching in
`live-data.md`; `.unchecked` in `quality.md`. Then add each to
`34-consumers:03-evals`' briefs so a later miss is seen.

**Done when.**

- [ ] each topic above is in its guide, with an example from the
  template's code
- [x] an agent asked to draw a shader backdrop finds materials from the
  guides alone

**Waits for** nothing.

**Spec.** None.

**Status.** Done. `design.md` has materials with their limits,
`components.md` `focusShown`, `live-data.md` the streams' capacities,
`TooLarge` and `lastStreamRefusal`, and `quality.md` `.unchecked`; each
claim was checked against its source, and `03-evals.md`'s plan names the
four topics.

On 2026-12-23 an agent that had not seen zui was asked for a window
whose backdrop is computed for each pixel on the GPU and moves, a card
and a button over it, and given only the guides. It found materials in
`design.md`, drew the backdrop with `PatternMaterial`'s aurora, and its
app passed `check` and `test` and ran 120 frames in a window on Vulkan.
It read zui's source for what the guides left out, which they now say:
the colors' type and the phase's unit, where an animation's time comes
from, that a moving drawing asks for each frame, that the field is
optional, that `look` shows the fallback, and how to drop the template's
settings screen.

**Changes.** The template has no material, stream or unchecked color, so
those topics are prose naming the options, not examples from its code,
which the template's check requires of every `zig` block.
