# 15-charter: Charter

Stage 15 of SPEC.md §21, in wave 0 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.3): the scope, the layers and
these stages in the spec; the plan's items in the roadmap; a module
graph in place of the rule that a module imports only its own directory
and `zui`. The documents are changed before the code, because SPEC.md is
the contract and today it rules this work out.

**Done when:** the spec, the architecture and the roadmap name every
layer, stage and item; an import outside a module's declared graph fails
the build.

**Status.** Done: `15-charter:01-scope-in-spec`,
`15-charter:02-enter-the-roadmap` and `15-charter:03-module-graph`.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `15-charter:01-scope-in-spec` The new scope, in the spec | done |
| `15-charter:02-enter-the-roadmap` This plan, in the roadmap | done |
| `15-charter:03-module-graph` Modules that may build on modules | done |

---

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

## 15-charter:02-enter-the-roadmap — This plan, in the roadmap

The groups and items of the audit's §7 are the roadmap's, and the queue
is in wave order.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-25: Differences the core already knows and has not queued.**
  ARCHITECTURE.md §7 lists four differences with "not yet queued": past
  `max_render_commands` the emitter drops a `clip_end` whose
  `clip_begin` it kept (`core/src/emission.zig`); a pinch that begins on
  an element with a custom recognizer never zooms
  (`core/src/context.zig`); the inspector and the chrome regions do not
  cross the wire (`core/zui_debug/`, `core/zui_wire/`).
- **F-31: The queue builds on layers about to change.** ROADMAP.md's
  next rows are rich text and reordering, pickers, views, pixel hashes
  and text editing with IME. Rich text and text editing sit on the text
  contract and the input vocabulary that F-11 to F-16 replace; pixel
  hashes sit on rasterizers that F-27 replaces with one reference.

It carries D-16 (*The queue after the audit*), under *Made* in
`roadmap/decisions.md`.

**Plan.** One file in `roadmap/` for each new group, each item entered
with its Grounding, Plan and Done when from the audit. Order
ROADMAP.md's queue by the audit's §7.1. Hold
`11-polish:31-rich-text-and-reordering` and `11-polish:06-text-editing`
for the contracts they wait on, and redo `11-polish:41-pixel-hashes`,
`11-polish:43-test-card-review` and `11-polish:44-test-card-on-the-web`
on the CPU reference (the audit's §8). Give every "not yet queued" row
of ARCHITECTURE.md §7 an item or a reason.

**Done when.**

- [x] each group of the audit's §7 has its file, and ROADMAP.md's table
  of files lists it
- [x] the queue's first open row is the first open item of wave 0
- [x] each held row names the item it waits on
- [x] ARCHITECTURE.md §7 has no row marked "not yet queued", but for the
  two core rows `16-defects:01-core-limits` removes as it lands
- [x] CLAUDE.md's "Where things go" has a row for each new kind of
  change

**Waits for** `15-charter:01-scope-in-spec`.

**Spec.** §21.

**Status.** Done, in this commit, documents only, so nothing was
measured. A file in `roadmap/` for each new group, `15-charter` to
`25-audio`, each item with its Grounding, Plan, Done when, Waits for,
Spec and Status from the audit, its grounding checked against the code
at `b666d1a`; `12-font-system`'s six items and `14-macos:05-metal` in
their groups' files, with what D-02 replaces in the font system's rules.
ROADMAP.md's queue in the audit's waves, wave 0 first, with the audit's
§8 applied: `11-polish:31-rich-text-and-reordering` and
`11-polish:06-text-editing` held for the contracts they wait on,
`11-polish:41-pixel-hashes` and `11-polish:43-test-card-review`
replanned on `17-draw:03-cpu-reference`,
`11-polish:44-test-card-on-the-web` retired into `18-gpu:05-webgl2`,
`11-polish:10-samples` and `11-polish:12-developer-experience-audit`
after wave 2, and `10-reach:01-linux-host`'s remainder given to
`16-defects:03-linux-host`, `20-input:04-hosts-adopt` and
`23-accessibility:02-linux`. ARCHITECTURE.md §7's wire rows go to
`20-input:02-core-and-modules-adopt` (chrome regions) and
`13-later:03-inspector-over-the-wire`, recorded under *Made*; its two
core rows are `16-defects:01-core-limits`'s, which removes them.
CLAUDE.md's *Where things go* gains the planned packages' rows.

## 15-charter:03-module-graph — Modules that may build on modules

A module may import the modules beneath it, so vocabulary stops moving
into the core for want of a place to share it.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-29: The module boundary pushes vocabulary into the core.** A
  module imports only its own directory and `zui` (SPEC.md §3.3).
  Because of it, motion moved into the core, the design vocabulary and
  the icon names live there, `zui_design` carries its own OKLab
  conversions beside `zui_color`'s, and `zui_widgets_data` takes its
  `Widgets` as `anytype` (`roadmap/decisions.md`; SPEC.md §19.2.1).

It carries D-08 (*Modules on modules*), under *Made* in
`roadmap/decisions.md`.

**Plan.** Declare each module's allowed imports in `core/build.zig` as a
graph with no cycles, and let the compiler keep it as it keeps today's
boundary. Amend SPEC.md §3.3. Then undo what the old rule forced, each
where the counts allow.

**Done when.**

- [x] an import outside a module's declared graph fails the build,
  pinned by a test
- [x] `zui_design` takes its color math from `zui_color`
- [x] `zui_widgets_data` names the `Widgets` type it draws through
- [x] motion, the design vocabulary and the icon names are each moved
  out of the core, or their staying is recorded with its instruction
  counts

**Waits for** `15-charter:01-scope-in-spec`.

**Spec.** §3.3, which this item amends; §19.2.1.

**Status.** Done, in four commits. `ZuiModules` in `core/build.zig`
declares each module's imports and its tests' as a graph, which
`core/module_graph.zig` refuses at comptime when it has a cycle, a name
declared twice or an import of a module it does not declare, and builds
every module from, giving each only the imports it names; the
compile-error case `module_import_outside_graph` pins that a module
importing a declared module outside its edges fails to compile. SPEC.md
§3.3 and CLAUDE.md's module row say so. `zui_design` takes its OKLab
conversions from `zui_color`, which gained `Oklch.toLinearInGamut`,
`colorOfLinear`, `isInGamut` and `linear_of_byte`, and its own were
removed; every resolved color is unchanged, `zig build check` took a
median of 16.2 s against 16.0 s before, within the noise, and the
instruction counts did not change. `zui_widgets_data` imports
`zui_widgets`: `Data(Ui, Skin)` draws through the
`zui_widgets.Widgets(Ui, Skin)` it names, `of(widgets)` refuses a value
that is not one, and its tests are part of the module again. Motion, the
design vocabulary and the icon names stay in the core, recorded in
`roadmap/decisions.md` ("What stays in the core under the module graph")
with their counts: no frame of `zig build counts` reaches them, every
scenario was +0.00% across the item, and moving them would touch every
package that names `zui.design`, a follow-up of its own.
