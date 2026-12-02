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

**Done when.**

- [ ] every widget reports its true role, and the rows of
  ARCHITECTURE.md §7 about nearest roles are closed
- [ ] a frame with unchanged semantics hands a host nothing
- [ ] with no client attached, semantics cost no more instructions than
  with the feature off, within CI's gate

**Waits for** `20-input:02-core-modules-adopt`.

**Spec.** §13.5, as `20-input:01-contract` writes it.

**Status.** Not started.
