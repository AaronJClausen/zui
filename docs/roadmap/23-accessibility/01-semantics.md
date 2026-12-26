## 23-accessibility:01-semantics — Semantics that say enough

A frame's semantics describe every control zui ships, cheaply.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-20: Accessibility is bridged on one host.** Only the Windows host
  declares `zuiSemantics`. It copies every node and its text each frame,
  client or no client (`hosts/native/windows/accessibility.zig:79`),
  finds an element by a linear scan under a lock (`:250`), and has no
  text, grid, table or tree pattern, no live regions and refuses
  `SetValue` (`:1133`). `zui.SemanticRole` has no tab, grid, row, tree
  or spin button (`core/src/semantics.zig:6`), so widgets report the
  nearest wrong role (ARCHITECTURE.md §7). The Linux host has no bridge,
  and the web page is one canvas (`hosts/web/web/index.html:12`).

**Plan.** Implement what `20-input:01-contract` specified: the missing
roles, text with its caret and selection, live regions and relations. A
host is given what changed, and nothing while no assistive technology
listens.

A field's text carries where its characters are, as the owner chose on
2026-12-26 (decision 3, `docs/roadmap/decisions.md`), so a tool can box,
magnify or find by touch the word it reads:

- **What.** Each line's box and byte range, and where each character
  stands in it, from the run that already places the caret
  (`TextRun.caretX`, §9.4). A wrapped line's end is told too, without
  which no reader can read by line. SPEC.md §13.5 names the fields
  first, right-to-left and mixed lines among what they must say.
- **For what.** A `text_field` or `search_field` alone. Other text keeps
  its node's bounds until `36-selection:01-text-selection` is settled.
- **How much.** The lines in view, so a long text costs what is shown. A
  range out of view has no rectangles.
- **When.** Only while `Environment.assistive_technology` is true, and
  sent only when they changed.
- **Never for a concealed field:** its characters' widths would hint at
  a password. It answers with its bounds and its caret.

**Done when.**

- [ ] every widget reports its true role, and the rows of
  ARCHITECTURE.md §7 about nearest roles are closed
- [ ] a test finds a word's rectangle in a wrapped field, a scrolled one
  and a right-to-left one, equal to where it is drawn, and none in a
  concealed field
- [ ] what the positions cost a frame is measured, in a long text, with
  assistive technology on and off
- [ ] a frame with unchanged semantics hands a host nothing
- [ ] with no client attached, semantics cost no more instructions than
  with the feature off, within CI's gate

**Waits for** `20-input:02-core-modules-adopt`.

**Spec.** §13.5, as `20-input:01-contract` writes it.

**Status.** Not started: decision 3 made on 2026-12-26.
