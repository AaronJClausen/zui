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
