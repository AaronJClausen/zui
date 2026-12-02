## 23-accessibility:02-linux — Linux

A screen reader on Linux reads and works a zui application.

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

**Plan.** A bridge to the desktop's accessibility bus on the host's own
D-Bus client. It takes the semantics bridge from
`10-reach:01-linux-host`'s remainder.

**Done when.**

- [ ] the accessibility example is read and operated by Orca
- [ ] a client out of process toggles, sets, expands, selects, scrolls
  and invokes, as the Windows suite does

**Waits for** `23-accessibility:01-semantics`.

**Spec.** §13.5, §16.3.

**Status.** Not started.
