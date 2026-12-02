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
