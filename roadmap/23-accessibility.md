# 23-accessibility: Accessibility

Stage 23 of SPEC.md §21, in wave 6 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.12): semantics that say
enough, sent as changes; bridges on Linux and the web; the Windows
bridge completed. `23-accessibility:01-semantics` is queued ahead of
wave 6, before `29-agents`, which reads and acts by semantics.

**Done when:** every widget reports its true role; Orca, a browser's
screen reader and Narrator each read and operate the accessibility
example; unchanged semantics hand a host nothing.

**Status.** Not started.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `23-accessibility:01-semantics` Semantics that say enough | not started |
| `23-accessibility:02-linux` Linux | not started |
| `23-accessibility:03-web` The web | not started |
| `23-accessibility:04-windows` Windows, completed | not started |

---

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

**Waits for** `20-input:02-core-and-modules-adopt`.

**Spec.** §13.5, as `20-input:01-contract` writes it.

**Status.** Not started.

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

## 23-accessibility:03-web — The web

A zui page is a page to assistive technology.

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
- **F-26: The web path.** The host needs cross-origin isolation and
  throws without it (`hosts/web/web/host_page.mjs:30`), though its
  workers take turns one at a time (`hosts/web/src/stepped_io.zig:128`);
  there is no single-threaded build. Every `keydown` on the canvas is
  cancelled (`hosts/web/web/input_recorder.mjs:136`), which traps Tab
  and the browser's shortcuts. Two ways of running exist, a thin client
  over `zui_wire` and the host in a worker, and only the second is
  published (`hosts/web/build.zig:259`). The client is fixed to one
  context's shape (`hosts/web/src/browser.zig:9`), the package exports
  no module (`hosts/web/build.zig:160`), and the drawer's constants are
  copied by hand between Zig and JavaScript
  (`renderers/webgl/web/frame_drawer.mjs:1`). There is no URL, history,
  file dialog or fullscreen, and text entry on a phone is unproven.

**Plan.** A mirror of the semantic tree in the document, kept in step by
changes, over the canvas: roles, names, states, links and form fields.
Its actions come back as action events.

**Done when.**

- [ ] a browser's accessibility tree shows every control of the
  accessibility example
- [ ] a screen reader operates it in Chromium, Firefox and Safari
- [ ] a link in the mirror opens in a new tab as any link does

**Waits for** `23-accessibility:01-semantics`,
`22-web:01-one-way-to-run`.

**Spec.** §13.5, §16.3.

**Status.** Not started.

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
a value, and a lookup that does not scan.

**Done when.**

- [ ] Narrator reads a text field by character, word and line, and
  announces a toast
- [ ] a table and a tree are navigated as such
- [ ] the bridge's cost for a frame is measured, with and without a
  client

**Waits for** `23-accessibility:01-semantics`.

**Spec.** §13.5, §16.3.

**Status.** Not started.
