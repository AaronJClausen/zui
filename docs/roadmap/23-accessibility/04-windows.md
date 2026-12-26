## 23-accessibility:04-windows — Windows, completed

The Windows bridge covers text, tables, trees and announcements.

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

**Plan.** The text, grid, table and tree patterns, live regions, setting
a value, and a lookup that does not scan. The text pattern answers a
range's rectangles, and the character at a point, from the positions
`23-accessibility:01-semantics` sends.

**Done when.**

- [ ] Narrator reads a text field by character, word and line, and
  announces a toast
- [ ] Magnifier's reading and Narrator's highlight land on the word
  read, in a field of several lines
- [ ] a table and a tree are navigated as such
- [ ] the bridge's cost for a frame is measured, with and without a
  client

**Waits for** `23-accessibility:01-semantics`.

**Spec.** §13.5, §16.3.

**Status.** Not started.
