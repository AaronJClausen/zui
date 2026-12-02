## 15-charter:01-scope-in-spec — The new scope, in the spec

SPEC.md and ARCHITECTURE.md state that zui owns its windowing, its GPU
backends, its drawing and its text, and name the layers of the audit's
§3.2.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-01: One call owns the device, the swapchain, presentation and the
  drawing.** The renderer contract is `zuiSubmit(surface, frame)` and
  `zui_surfaces` (SPEC.md §16.2). `renderers/sokol/src/renderer.zig` is
  one struct that makes the device, keeps a swapchain per window,
  tessellates, draws text and presents. An image handle is a sokol id,
  so an application calls sokol_gfx to make one
  (`renderers/sokol/src/root.zig:21`).
- **F-32: Scope that does not exist yet.** There is no audio anywhere.
  There are no mobile hosts. macOS is set aside for want of hardware
  (`roadmap/14-macos.md`), and Metal with it. None of this was audited,
  since there is no code.

It carries D-01 to D-18, under *Made* in `roadmap/decisions.md`.

**Plan.** Rewrite SPEC.md's principle 1 and the non-goals' rows for
rendering, windows and fonts, keeping the rule that the core produces
data and draws nothing. Add the GPU and draw layers to SPEC.md §3.1 and
the new packages to §3.2. Add the stages of this plan to SPEC.md §21.
Record every row of the audit's §6 in `roadmap/decisions.md`. The
contracts themselves are written by the first item of each group, not
here.

**Done when.**

- [x] SPEC.md §1, the non-goals, §3 and §21 state the scope, the layers
  and the stages of the audit
- [x] ARCHITECTURE.md §1, §4, §6 and §8 map them, and ARCHITECTURE.md §7
  lists each difference the new spec opens, with its item
- [x] `roadmap/decisions.md` records D-01 to D-18 under *Made*, and
  SPEC.md §22's physical-keys question is closed
- [x] README.md's status and its packages table agree

**Waits for** nothing.

**Spec.** §1, §3.1, §3.2, §21, §22.

**Status.** Done, in `b666d1a`, documents only, so nothing was measured.
SPEC.md's opening, principle 1 and the non-goals say that the core
produces data and draws nothing and that zui owns its windowing, its GPU
backends, its drawing and its text, and principle 12 that every target
does natively what it can; §3.1 adds the Draw, GPU and Audio layers and
the layer diagram, §3.2 the planned `draw/` and `gpu/` packages and what
becomes of `renderers/`, `text/` and `hosts/`; §21 adds stages 12 and 14
to 25 in wave order, replaces "One breaking release" with two breaking
changes, the second `20-input:01-contract`, and adds "Bridge, then
replace"; §22's physical-keys question is closed by D-12, leaving none
open. `roadmap/decisions.md` records D-01 to D-18 under *Made*.
ARCHITECTURE.md maps the new layers (§1), the planned contracts (§4),
each new stage's features (§6) and the planned packages (§8), and §7
gains 24 rows, each naming its item; README.md's status line agrees.
ARCHITECTURE.md §7's closing sentence, which counts the module boundary
among what is unchanged, is left for `15-charter:03-module-graph`.
