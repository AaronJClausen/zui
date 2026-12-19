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
- [ ] an agent asked to draw a shader backdrop finds materials from the
  guides alone

**Waits for** nothing.

**Spec.** None.

**Status.** Built, untested by an agent. `design.md` has materials with
their limits, `components.md` `focusShown`, `live-data.md` the streams'
capacities, `TooLarge` and `lastStreamRefusal`, and `quality.md`
`.unchecked`; each claim was checked against its source, and
`03-evals.md`'s plan names the four topics. The template has no
material, stream or unchecked color, so those snippets are not from its
code: materials quote `zui_gpu.Material.PatternMaterial` and
`zui_gpu.pipelines.material`'s doc comments, the stream and `.unchecked`
ones are written against the renderer options and `Design.pins`, and
`focusShown`'s is a one-line use. The template's agent-docs check
requires every `zig` block to be the template's code, so the material,
stream and `.unchecked` examples are prose naming the same options; the
`window.zig` changes they describe were not compiled. Remains: an agent
asked to draw a shader backdrop finding materials from the guides alone,
which the orchestrator judges.
